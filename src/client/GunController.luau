--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")

local GunUIBuilder = require(ReplicatedStorage.Shared.WeaponConfigs["Gun UI"].GunUIBuilder)
local GunSetup = require(ReplicatedStorage.Shared.WeaponConfigs.GunSetup)
local ViewModel = require(script.Parent.ViewModel)
local AimIndicator = require(script.Parent.AimIndicator)

local CLASS_FOLDERS: { [string]: GunUIBuilder.WeaponClass } = {
	Pistols = "Pistol",
	Rifles = "Rifle",
	Shotguns = "Shotgun",
}
-- No ammo system exists yet, so the HUD shows a full magazine and this reserve.
local PLACEHOLDER_RESERVE = 24

-- Field-of-view zoom while holding aim: narrowest for first person ADS, a
-- gentle pull for third person, Roblox default otherwise.
local FIELD_OF_VIEW = 70
local FIELD_OF_VIEW_AIM_THIRD = 62
local FIELD_OF_VIEW_AIM_FIRST = 50
local FIELD_OF_VIEW_SPEED = 8

-- RMB aim: the cursor is freed for aiming and firing; the camera itself
-- stays with the default scripts (bind only re-asserts the mouse state).
local SHOOT_BIND = "QingCursorAim"

local player = Players.LocalPlayer
local GunController = {}

local current: Tool? = nil
local currentConfig: any? = nil -- weapon config of the equipped gun (FireRate, Range, ...)
local moving = false
local aiming = false
local firing = false
local shooting = false
local lastFire = 0
local fireRemote: RemoteEvent? = nil
local baseGrip: CFrame? = nil
local aimMode: string? = nil -- "cursor" = RMB cursor-aim in third person
local characterConnections: { RBXScriptConnection } = {}
local characterConnections: { RBXScriptConnection } = {}

local function isThirdPerson(): boolean
	local attribute = player:GetAttribute("FirstPerson")
	if attribute ~= nil then
		return not attribute
	end
	local camera = workspace.CurrentCamera
	return camera == nil or (camera.CFrame.Position - camera.Focus.Position).Magnitude >= 1
end

-- Elevation to pitch the muzzle by so the barrel meets the aim ray's target.
-- The horizontal alignment comes from the root being yawed to the target.
local function aimElevation(tool: Tool, origin: Vector3, direction: Vector3): number?
	local mesh = tool:FindFirstChild("geometry_0")
	if not mesh or not mesh:IsA("MeshPart") then
		return nil
	end
	local spec = GunSetup.GetSpec(tool.Name)
	local sign = if spec.Flip then -1 else 1
	local muzzle = mesh.CFrame * CFrame.new(sign * mesh.Size.X / 2, 0, 0)

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { player.Character, workspace.CurrentCamera }
	local hit = workspace:Raycast(origin, direction * 500, params)
	local target = if hit then hit.Position else origin + direction * 500

	local toTarget = target - muzzle.Position
	local flat = Vector3.new(toTarget.X, 0, toTarget.Z)
	if flat.Magnitude < 0.5 then
		return nil
	end
	return math.clamp(math.atan2(toTarget.Y, flat.Magnitude), -1.05, 1.05)
end

-- World position of the gun's muzzle.
local function muzzlePosition(tool: Tool): Vector3?
	local mesh = tool:FindFirstChild("geometry_0")
	if not mesh or not mesh:IsA("MeshPart") then
		return nil
	end
	local spec = GunSetup.GetSpec(tool.Name)
	local sign = if spec.Flip then -1 else 1
	return (mesh.CFrame * CFrame.new(sign * mesh.Size.X / 2, 0, 0)).Position
end

local TRACER_TIME = 0.07

-- Client-side tracer from the muzzle to the shot's impact point.
local function drawTracer(from: Vector3, aimPoint: Vector3)
	local distance = (aimPoint - from).Magnitude
	if distance < 0.5 then
		return
	end
	local tracer = Instance.new("Part")
	tracer.Anchored = true
	tracer.CanCollide = false
	tracer.CanQuery = false
	tracer.CastShadow = false
	tracer.Material = Enum.Material.Neon
	tracer.Color = Color3.fromRGB(255, 205, 120)
	tracer.Transparency = 0.25
	tracer.Size = Vector3.new(0.05, 0.05, distance)
	tracer.CFrame = CFrame.lookAt(from, aimPoint) * CFrame.new(0, 0, -distance / 2)
	tracer.Parent = workspace
	task.delay(TRACER_TIME, function()
		tracer:Destroy()
	end)
end

-- Fires one shot at wherever the aim indicator is pointing.
local function shoot()
	local tool = current
	local config = currentConfig
	local remote = fireRemote
	local camera = workspace.CurrentCamera
	if not (tool and config and remote and camera) then
		return
	end
	local now = os.clock()
	local cooldown = 1 / math.max(config.FireRate or 1, 0.1)
	if now - lastFire < cooldown then
		return
	end
	lastFire = now

	-- The shot ray goes through the aim indicator's dot; fall back to the
	-- screen center when the dot is hidden.
	local dot = AimIndicator.GetAimDotScreenPosition()
	local point: Vector2
	if dot then
		point = dot + GuiService:GetGuiInset()
	else
		point = camera.ViewportSize * 0.5
	end
	local ray = camera:ViewportPointToRay(point.X, point.Y)

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { player.Character, camera }
	local hit = workspace:Raycast(ray.Origin, ray.Direction * 500, params)
	local aimPoint = if hit then hit.Position else ray.Origin + ray.Direction * 500

	remote:FireServer(aimPoint)

	local from = muzzlePosition(tool)
	if from then
		drawTracer(from, aimPoint)
	end
end

local function endFollow()
	if current and baseGrip then
		current.Grip = baseGrip
	end
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.AutoRotate = true
	end
end

-- Third-person aim: frees the cursor so the aim and shots follow it while
-- the camera itself stays put (no takeover). Re-asserted every frame because
-- the default camera resets the mouse state.
local function startCursorAim()
	if shooting then
		return
	end
	shooting = true
	RunService:BindToRenderStep(SHOOT_BIND, Enum.RenderPriority.Camera.Value + 1, function()
		if not shooting then
			return
		end
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		-- The gun cursor replaces the arrow: it rides the free-moving mouse
		-- pixel while the default cursor stays hidden.
		UserInputService.MouseIconEnabled = false
	end)
end

local function stopCursorAim()
	if not shooting then
		return
	end
	shooting = false
	RunService:UnbindFromRenderStep(SHOOT_BIND)
	UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
	UserInputService.MouseIconEnabled = false
	AimIndicator.SetShootCursor(nil)
end

local function findConfig(gunName: string): (any, GunUIBuilder.WeaponClass?)
	local configs = ReplicatedStorage.Shared.WeaponConfigs
	for folderName, class in CLASS_FOLDERS do
		local classFolder = configs:FindFirstChild(folderName)
		local gunFolder = classFolder and classFolder:FindFirstChild(gunName)
		if gunFolder then
			for _, child in gunFolder:GetChildren() do
				if child:IsA("ModuleScript") then
					return require(child) :: any, class
				end
			end
		end
	end
	return nil, nil
end

local function bindAction(context: InputContext, name: string, keyCode: Enum.KeyCode): InputAction
	local action = Instance.new("InputAction")
	action.Name = name
	action.Type = Enum.InputActionType.Bool
	local binding = Instance.new("InputBinding")
	binding.KeyCode = keyCode
	binding.Parent = action
	action.Parent = context
	return action
end

local function setAiming(value: boolean)
	aiming = value
	GunUIBuilder.SetAiming(value)
	ViewModel.SetAiming(value)
	AimIndicator.SetAiming(value)
end

local function equip(tool: Tool)
	local config, class = findConfig(tool.Name)
	if not (config and config.MagazineSize and class) then
		warn("GunController: no weapon config for " .. tool.Name)
		return
	end
	local magazine = config.MagazineSize
	current = tool
	currentConfig = config
	moving, aiming, firing = false, false, false
	baseGrip = tool.Grip
	aimMode = nil
	GunUIBuilder.SetWeapon(string.upper(tool.Name), class, magazine)
	GunUIBuilder.UpdateAmmo(magazine, PLACEHOLDER_RESERVE)
	GunUIBuilder.SetVisible(true)
	ViewModel.Show(tool)
	AimIndicator.Start(tool)
end

local function unequip(tool: Tool)
	if tool ~= current then
		return
	end
	moving, aiming, firing = false, false, false
	stopCursorAim()
	endFollow()
	current = nil
	currentConfig = nil
	aimMode = nil
	GunUIBuilder.SetVisible(false)
	ViewModel.Hide()
	AimIndicator.Stop()
end

local function watchCharacter(character: Model)
	for _, connection in characterConnections do
		connection:Disconnect()
	end
	table.clear(characterConnections)

	table.insert(characterConnections, character.ChildAdded:Connect(function(child)
		if child:IsA("Tool") and child:GetAttribute("IsGun") then
			equip(child)
		end
	end))
	table.insert(characterConnections, character.ChildRemoved:Connect(function(child)
		if child:IsA("Tool") then
			unequip(child)
		end
	end))
	for _, child in character:GetChildren() do
		if child:IsA("Tool") and child:GetAttribute("IsGun") then
			equip(child)
		end
	end
end

function GunController.Start()
	GunUIBuilder.CreateHUD(player:WaitForChild("PlayerGui"))

	local dropRemote = ReplicatedStorage:WaitForChild("GunRemotes"):WaitForChild("DropGun") :: RemoteEvent
	fireRemote = ReplicatedStorage:WaitForChild("GunRemotes"):WaitForChild("FireGun") :: RemoteEvent

	local context = Instance.new("InputContext")
	context.Name = "GunContext"
	local drop = bindAction(context, "DropGun", Enum.KeyCode.Z)
	local aim = bindAction(context, "AimGun", Enum.KeyCode.MouseRightButton)
	local fire = bindAction(context, "FireGun", Enum.KeyCode.MouseLeftButton)
	context.Parent = ReplicatedStorage

	drop.Pressed:Connect(function()
		if current and UserInputService:GetFocusedTextBox() == nil then
			dropRemote:FireServer()
		end
	end)
	aim.Pressed:Connect(function()
		if current then
			setAiming(true)
			-- Third-person aim frees the cursor (aim + shots follow it) without
			-- touching the camera; first person keeps the viewmodel ADS.
			if isThirdPerson() then
				startCursorAim()
			end
		end
	end)
	aim.Released:Connect(function()
		if current then
			setAiming(false)
			stopCursorAim()
		end
	end)
	fire.Pressed:Connect(function()
		if current then
			firing = true
			GunUIBuilder.SetCrosshairState(moving, aiming, firing)
			-- Fire immediately, then keep firing at the weapon's rate while held.
			task.spawn(function()
				while firing and current do
					shoot()
					local config = currentConfig
					local cooldown = if config and config.FireRate
						then 1 / math.max(config.FireRate, 0.1)
						else 0.5
						task.wait(cooldown)
				end
			end)
		end
	end)
	fire.Released:Connect(function()
		if current then
			firing = false
			GunUIBuilder.SetCrosshairState(moving, aiming, firing)
		end
	end)

	RunService.Heartbeat:Connect(function(deltaTime: number)
		local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		local isMoving = humanoid ~= nil and humanoid.MoveDirection.Magnitude > 0.1
		if current and isMoving ~= moving then
			moving = isMoving
			GunUIBuilder.SetCrosshairState(moving, aiming, firing)
		end

		-- Third-person aim follows the cursor (RMB frees it); the camera stays
		-- with the default scripts. Firing never changes the view.
		local mode: string? = nil
		if current and aiming and isThirdPerson() and humanoid then
			mode = "cursor"
		end
		if mode ~= aimMode then
			if aimMode then
				endFollow()
			end
			aimMode = mode
			if mode and humanoid then
				humanoid.AutoRotate = false
			end
		end
		-- Debug/telemetry signal: which aim mode (if any) is currently engaged.
		if aimMode ~= (player:GetAttribute("GunAimMode") or nil) then
			player:SetAttribute("GunAimMode", aimMode)
		end
		if mode and current then
			local camera = workspace.CurrentCamera
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if camera and root and root:IsA("BasePart") then
				local origin, direction
				if mode == "cursor" then
					-- The ray through the (inset-corrected) cursor pixel.
					local screenPoint = UserInputService:GetMouseLocation() - GuiService:GetGuiInset()
					local ray = camera:ViewportPointToRay(screenPoint.X, screenPoint.Y)
					origin, direction = ray.Origin, ray.Direction
					AimIndicator.SetShootCursor(screenPoint)
				else
					origin, direction = camera.CFrame.Position, camera.CFrame.LookVector
				end
				local targetPitch = aimElevation(current, origin, direction)
				local rayHit = workspace:Raycast(origin, direction * 500, (function()
					local params = RaycastParams.new()
					params.FilterType = Enum.RaycastFilterType.Exclude
					params.FilterDescendantsInstances = { player.Character, camera }
					return params
				end)())
				local aimPoint = if rayHit then rayHit.Position else origin + direction * 500

				local toPoint = aimPoint - root.Position
				local flat = Vector3.new(toPoint.X, 0, toPoint.Z)
				if flat.Magnitude > 0.01 then
					root.CFrame = CFrame.lookAt(root.Position, root.Position + flat.Unit)
				end
				if targetPitch and baseGrip then
					-- Right-multiplied Y rotations raise the muzzle, so a
					-- target below the muzzle needs the negated elevation.
					current.Grip = baseGrip * CFrame.Angles(-targetPitch, 0, 0)
				end
			end
		elseif aimMode ~= "cursor" then
			AimIndicator.SetShootCursor(nil)
		end

		-- FOV pull while aiming; framewise lerp restores it on release.
		local camera = workspace.CurrentCamera
		if camera then
			local targetFov = FIELD_OF_VIEW
			if current and aiming then
				targetFov = if isThirdPerson() then FIELD_OF_VIEW_AIM_THIRD else FIELD_OF_VIEW_AIM_FIRST
			end
			local fov = camera.FieldOfView
			camera.FieldOfView = fov + (targetFov - fov) * math.min(deltaTime * FIELD_OF_VIEW_SPEED, 1)
		end
	end)

	-- Dying drops the gun server-side; the removal drives unequip.
	player.CharacterAdded:Connect(watchCharacter)
	if player.Character then
		watchCharacter(player.Character)
	end
end

return GunController
