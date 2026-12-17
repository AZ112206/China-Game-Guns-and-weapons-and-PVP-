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

-- Cursor-aim shooting: how fast the orbit camera follows the mouse.
local ORBIT_SPEED = 0.005
local ORBIT_PITCH_LIMIT = 0.7 -- radians; about +-40 degrees
local ORBIT_MIN_HEIGHT = 1.2 -- studs the camera stays above the terrain
local SHOOT_BIND = "QingShootCamera"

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
local aimMode: string? = nil -- "center" = RMB locked aim, "cursor" = LMB shoot mode
local orbit: { distance: number, yaw: number, pitch: number }? = nil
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

-- Third-person shoot mode: a free cursor the mouse can drag the camera with,
-- since Roblox stops auto-rotating the camera once the mouse is unlocked.
local function startShooting()
	if shooting then
		return
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local camera = workspace.CurrentCamera
	if not (root and root:IsA("BasePart") and camera) then
		return
	end
	local look = camera.CFrame.LookVector
	shooting = true
	orbit = {
		distance = (camera.CFrame.Position - root.Position).Magnitude,
		yaw = math.atan2(-look.X, -look.Z),
		pitch = math.asin(math.clamp(look.Y, -1, 1)),
	}
	RunService:BindToRenderStep(SHOOT_BIND, Enum.RenderPriority.Camera.Value + 1, function()
		local activeOrbit = orbit
		local activeRoot = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		local camera = workspace.CurrentCamera
		if not (shooting and activeOrbit and activeRoot and activeRoot:IsA("BasePart") and camera) then
			return
		end

		local delta = UserInputService:GetMouseDelta()
		activeOrbit.yaw -= delta.X * ORBIT_SPEED
		activeOrbit.pitch = math.clamp(activeOrbit.pitch - delta.Y * ORBIT_SPEED, -ORBIT_PITCH_LIMIT, ORBIT_PITCH_LIMIT)

		local cosPitch = math.cos(activeOrbit.pitch)
		local dir = Vector3.new(-math.sin(activeOrbit.yaw) * cosPitch, math.sin(activeOrbit.pitch), -math.cos(activeOrbit.yaw) * cosPitch)
		local distance = activeOrbit.distance
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = { player.Character, camera }
		local hit = workspace:Raycast(activeRoot.Position, dir * distance, params)
		if hit then
			-- Pull in when terrain or props would swallow the camera.
			distance = math.max((hit.Position - activeRoot.Position).Magnitude * 0.9, 2)
		end
		local position = activeRoot.Position + dir * distance
		-- Clamp above the terrain so a steep pitch can't dive underground.
		local ground = workspace:Raycast(position + Vector3.new(0, 60, 0), Vector3.new(0, -120, 0), params)
		if ground and position.Y - ORBIT_MIN_HEIGHT < ground.Position.Y then
			position = Vector3.new(position.X, ground.Position.Y + ORBIT_MIN_HEIGHT, position.Z)
		end
		camera.CFrame = CFrame.lookAt(position, position + dir)

		-- Re-asserted every frame because the default camera resets it.
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		UserInputService.MouseIconEnabled = true
	end)
end

local function stopShooting()
	if not shooting then
		return
	end
	shooting = false
	orbit = nil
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
	stopShooting()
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
		end
	end)
	aim.Released:Connect(function()
		if current then
			setAiming(false)
		end
	end)
	fire.Pressed:Connect(function()
		if current then
			firing = true
			if isThirdPerson() then
				startShooting()
			end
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
			stopShooting()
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

		-- Third-person aiming: RMB locks onto the screen-center, LMB aims at
		-- the cursor while its shoot mode orbits the camera. RMB wins.
		local mode: string? = nil
		if current and isThirdPerson() and humanoid then
			if aiming then
				mode = "center"
			elseif shooting then
				mode = "cursor"
			end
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
