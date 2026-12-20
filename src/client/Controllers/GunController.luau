--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")

local GunUIBuilder = require(ReplicatedStorage.Shared.WeaponConfigs["Gun UI"].GunUIBuilder)
local WeaponRegistry = require(ReplicatedStorage.Shared.WeaponConfigs.WeaponRegistry)
local ReloadAnimator = require(script.Parent.Parent.Animations.ReloadAnimator)
local MuzzleFX = require(script.Parent.Parent.Effects.MuzzleFX)
local GunSetup = require(ReplicatedStorage.Shared.WeaponConfigs.GunSetup)
local ViewModel = require(script.Parent.Parent.ViewModels.ViewModel)
local AimIndicator = require(script.Parent.Parent.UI.AimIndicator)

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
local nextShotId = 0
local fireRemote: RemoteEvent? = nil
local baseGrip: CFrame? = nil
local aimMode: string? = nil -- "cursor" = RMB cursor-aim in third person
local characterConnections: { RBXScriptConnection } = {}

-- Client-side ammo: shells tracked per equipped gun name, initialized from
-- the weapon config on first equip. Server-side ammo is a later system.
type AmmoState = { Mag: number, Reserve: number }
local ammo: { [string]: AmmoState } = {}
local reloading = false

local function reloadInterrupted(): boolean
	if not reloading then
		return false
	end
	reloading = false
	ReloadAnimator.Cancel()
	ViewModel.SetReloadOffset(nil)
	GunUIBuilder.SetReloadProgress(0, false)
	-- Bleed the residual springs/shake: decay only advances inside Update.
	task.spawn(function()
		for _ = 1, 21 do
			ReloadAnimator.Update(0, task.wait(1 / 60))
		end
	end)
	return true
end

-- Transfers shells from the reserve into the magazine while the gun follows
-- the config's Reload keyframe profile; firing is blocked for the duration.
local function startReload()
	local tool = current
	local config = currentConfig
	if reloading or not (tool and config) then
		return
	end
	local state = ammo[tool.Name]
	if not state or state.Mag >= config.MagSize or state.Reserve <= 0 then
		return
	end
	reloading = true
	GunUIBuilder.SetReloadProgress(0, true)
	task.spawn(function()
		ReloadAnimator.Begin(config.Reload, config.ReloadTime)
		local elapsed = 0
		while reloading and current == tool do
			local dt = task.wait()
			if not reloading or current ~= tool then
				break
			end
			elapsed += dt
			local alpha = math.min(elapsed / config.ReloadTime, 1)
			ViewModel.SetReloadOffset(ReloadAnimator.Update(elapsed, dt))
			GunUIBuilder.SetReloadProgress(alpha, true)
			if alpha >= 1 then
				break
			end
		end
		reloading = false
		ViewModel.SetReloadOffset(nil)
		GunUIBuilder.SetReloadProgress(0, false)
		-- Bleed residual springs/shake after the clock stops ticking.
		task.spawn(function()
			for _ = 1, 21 do
				ReloadAnimator.Update(0, task.wait(1 / 60))
			end
		end)
		if current == tool and baseGrip then
			current.Grip = baseGrip
		end
		local finishState = ammo[tool.Name]
		if current == tool and finishState then
			local take = math.min(config.MagSize - finishState.Mag, finishState.Reserve)
			finishState.Mag += take
			finishState.Reserve -= take
			GunUIBuilder.UpdateAmmo(finishState.Mag, finishState.Reserve)
		end
	end)
end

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
	local muzzle = mesh.CFrame * GunSetup.MuzzleCFrame(spec, mesh.Size)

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

-- Fires one shot wherever the aim indicator is pointing. All shot VFX (flash,
-- smoke, tracer, impact) comes from the server's GunFX broadcast for everyone.
local function shoot()
	local tool = current
	local config = currentConfig
	local remote = fireRemote
	local camera = workspace.CurrentCamera
	local state = tool and ammo[tool.Name]
	if not (tool and config and remote and camera and state) then
		return
	end
	if reloading or state.Mag <= 0 then
		return
	end
	local mesh = tool:FindFirstChild("geometry_0")
	local muzzle = mesh and mesh:FindFirstChild("MuzzleAttachment")
	local eject = mesh and mesh:FindFirstChild("EjectAttachment")
	if not (muzzle and muzzle:IsA("Attachment")) then
		warn("[GunController] Gun " .. tool.Name .. ": missing MuzzleAttachment")
		return
	end
	if not (eject and eject:IsA("Attachment")) then
		warn("[GunController] Gun " .. tool.Name .. ": missing EjectAttachment")
	end
	if config.WeaponClass ~= "Pistol" and config.WeaponClass ~= "Rifle" and config.WeaponClass ~= "Shotgun" then
		warn("[GunController] Gun " .. tool.Name .. ": missing or invalid WeaponClass " .. tostring(config.WeaponClass))
	end
	local visible, visibleMuzzle, visibleEject = ViewModel.GetShotAttachments(tool.Name)
	if visible and not visibleMuzzle then
		warn("[GunController] Gun " .. tool.Name .. ": missing viewmodel MuzzleAttachment")
		return
	end
	if visible and not visibleEject then
		warn("[GunController] Gun " .. tool.Name .. ": missing viewmodel EjectAttachment")
	end
	local now = os.clock()
	local cooldown = 1 / math.max((config.FireRateRPM or 60) / 60, 0.1)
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

	nextShotId += 1
	if visible then
		MuzzleFX.SaveShot(nextShotId, tool.Name, visibleMuzzle, visibleEject)
	end
	remote:FireServer(ray.Origin + ray.Direction * 500, aiming, tool, nextShotId)

	state.Mag -= 1
	GunUIBuilder.UpdateAmmo(state.Mag, state.Reserve)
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
	-- Restore the normal pre-aim cursor state: a free mouse with the default
	-- arrow icon visible. In first person the default camera scripts re-lock
	-- the center and hide the icon on the following frame, so this is safe there.
	UserInputService.MouseBehavior = Enum.MouseBehavior.Default
	UserInputService.MouseIconEnabled = true
	AimIndicator.SetShootCursor(nil)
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
	local config = WeaponRegistry.GetByToolName(tool.Name)
	if not (config and config.MagSize) then
		warn("GunController: no weapon config for " .. tool.Name)
		return
	end
	local state = ammo[tool.Name]
	if not state then
		state = { Mag = config.MagSize, Reserve = config.ReserveAmmo }
		ammo[tool.Name] = state
	end
	current = tool
	currentConfig = config
	moving, aiming, firing = false, false, false
	reloadInterrupted()
	baseGrip = tool.Grip
	aimMode = nil
	GunUIBuilder.SetWeapon(string.upper(tool.Name), config.WeaponClass :: any, config.MagSize)
	GunUIBuilder.UpdateAmmo(state.Mag, state.Reserve)
	GunUIBuilder.SetVisible(true)
	ViewModel.Show(tool)
	AimIndicator.Start(tool)
end

local function unequip(tool: Tool)
	if tool ~= current then
		return
	end
	moving, aiming, firing = false, false, false
	reloadInterrupted()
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
	local gunFxRemote = ReplicatedStorage:WaitForChild("GunRemotes"):WaitForChild("GunFX") :: RemoteEvent
	gunFxRemote.OnClientEvent:Connect(MuzzleFX.GunFX)

	local context = Instance.new("InputContext")
	context.Name = "GunContext"
	local drop = bindAction(context, "DropGun", Enum.KeyCode.Z)
	local aim = bindAction(context, "AimGun", Enum.KeyCode.MouseRightButton)
	local fire = bindAction(context, "FireGun", Enum.KeyCode.MouseLeftButton)
	local reload = bindAction(context, "ReloadGun", Enum.KeyCode.R)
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
		if not current then
			return
		end
		if reloading then
			return
		end
		local state = ammo[current.Name]
		if state and state.Mag <= 0 then
			-- An empty trigger press starts the reload instead.
			startReload()
			return
		end
		firing = true
		GunUIBuilder.SetCrosshairState(moving, aiming, firing)
		-- Fire immediately, then keep firing at the weapon's rate while held.
		task.spawn(function()
			while firing and current and not reloading do
				local state = current and ammo[current.Name]
				if state and state.Mag <= 0 then
					break
				end
				shoot()
				local config = currentConfig
				local cooldown = if config and config.FireRateRPM
					then 1 / math.max(config.FireRateRPM / 60, 0.1)
					else 0.5
				task.wait(cooldown)
			end
		end)
	end)
	reload.Pressed:Connect(function()
		if current and UserInputService:GetFocusedTextBox() == nil then
			startReload()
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
					local reload = if reloading then ReloadAnimator.CurrentOffset() else CFrame.identity
					current.Grip = baseGrip * CFrame.Angles(-targetPitch, 0, 0) * reload
				end
			end
		elseif aimMode ~= "cursor" then
			AimIndicator.SetShootCursor(nil)
		end

		-- Third-person reload pose: pivot the gun on the grip hand (the viewmodel
		-- handles first person); the aim branch above composes it when both run.
		if aimMode ~= "cursor" and reloading and current and baseGrip then
			current.Grip = baseGrip * ReloadAnimator.CurrentOffset()
		end

		-- FOV pull while aiming; framewise lerp restores it on release. The
		-- reload's shake event adds a short decaying pulse on top.
		local camera = workspace.CurrentCamera
		if camera then
			local targetFov = FIELD_OF_VIEW
			if current and aiming then
				targetFov = if isThirdPerson() then FIELD_OF_VIEW_AIM_THIRD else FIELD_OF_VIEW_AIM_FIRST
			end
			local fov = camera.FieldOfView
			camera.FieldOfView = fov + (targetFov - fov) * math.min(deltaTime * FIELD_OF_VIEW_SPEED, 1)
				+ ReloadAnimator.GetShake()
		end
	end)

	-- Dying drops the gun server-side; the removal drives unequip.
	player.CharacterAdded:Connect(watchCharacter)
	if player.Character then
		watchCharacter(player.Character)
	end
end

-- Applies purchased ammo to every owned gun of the given class. The server has
-- already verified ownership; this only raises the local reserve and refreshes
-- the HUD when the equipped gun is affected.
function GunController.GrantAmmo(ammoClass: string, quantity: number)
	local backpack = player:FindFirstChildOfClass("Backpack")
	local guns: { Tool } = {}
	if backpack then
		for _, item in backpack:GetChildren() do
			if item:IsA("Tool") and item:GetAttribute("IsGun") == true then
				table.insert(guns, item)
			end
		end
	end
	if player.Character then
		for _, item in player.Character:GetChildren() do
			if item:IsA("Tool") and item:GetAttribute("IsGun") == true then
				table.insert(guns, item)
			end
		end
	end
	for _, tool in guns do
		local config = WeaponRegistry.GetByToolName(tool.Name)
		if config and config.WeaponClass == ammoClass then
			local state = ammo[tool.Name]
			if not state then
				state = { Mag = config.MagSize, Reserve = config.ReserveAmmo }
				ammo[tool.Name] = state
			end
			state.Reserve += quantity
			if tool == current then
				GunUIBuilder.UpdateAmmo(state.Mag, state.Reserve)
			end
		end
	end
end

return GunController
