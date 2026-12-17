--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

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

local player = Players.LocalPlayer
local GunController = {}

local current: Tool? = nil
local moving = false
local aiming = false
local firing = false
local baseGrip: CFrame? = nil
local aimApplied = false
local characterConnections: { RBXScriptConnection } = {}

local function isThirdPerson(): boolean
	local attribute = player:GetAttribute("FirstPerson")
	if attribute ~= nil then
		return not attribute
	end
	local camera = workspace.CurrentCamera
	return camera == nil or (camera.CFrame.Position - camera.Focus.Position).Magnitude >= 1
end

-- Vertical muzzle convergence toward the crosshair; horizontal alignment comes
-- from the root being yawed to the camera while aiming.
local function aimPitch(tool: Tool): number?
	local camera = workspace.CurrentCamera
	local mesh = tool:FindFirstChild("geometry_0")
	if not (camera and mesh and mesh:IsA("MeshPart")) then
		return nil
	end
	local spec = GunSetup.GetSpec(tool.Name)
	local direction = if spec.Flip then -1 else 1
	local muzzle = mesh.CFrame * CFrame.new(direction * mesh.Size.X / 2, 0, 0)

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { player.Character, workspace.CurrentCamera }
	local look = camera.CFrame.LookVector
	local hit = workspace:Raycast(camera.CFrame.Position, look * 500, params)
	local target = if hit then hit.Position else camera.CFrame.Position + look * 500

	local toTarget = target - muzzle.Position
	local flat = Vector3.new(toTarget.X, 0, toTarget.Z)
	if flat.Magnitude < 0.5 then
		return nil
	end
	return math.clamp(math.atan2(toTarget.Y, flat.Magnitude), -1.05, 1.05)
end

local function restoreHold()
	if current and baseGrip then
		current.Grip = baseGrip
	end
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.AutoRotate = true
	end
	baseGrip = nil
end

local function findMagazine(gunName: string): (number?, GunUIBuilder.WeaponClass?)
	local configs = ReplicatedStorage.Shared.WeaponConfigs
	for folderName, class in CLASS_FOLDERS do
		local classFolder = configs:FindFirstChild(folderName)
		local gunFolder = classFolder and classFolder:FindFirstChild(gunName)
		if gunFolder then
			for _, child in gunFolder:GetChildren() do
				if child:IsA("ModuleScript") then
					local config = require(child) :: any
					return config.MagazineSize, class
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
	local magazine, class = findMagazine(tool.Name)
	if not (magazine and class) then
		warn("GunController: no weapon config for " .. tool.Name)
		return
	end
	current = tool
	moving, aiming, firing = false, false, false
	baseGrip = tool.Grip
	aimApplied = false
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
	restoreHold()
	current = nil
	aimApplied = false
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
			GunUIBuilder.SetCrosshairState(moving, aiming, firing)
		end
	end)
	fire.Released:Connect(function()
		if current then
			firing = false
			GunUIBuilder.SetCrosshairState(moving, aiming, firing)
		end
	end)

	RunService.Heartbeat:Connect(function()
		local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		local isMoving = humanoid ~= nil and humanoid.MoveDirection.Magnitude > 0.1
		if current and isMoving ~= moving then
			moving = isMoving
			GunUIBuilder.SetCrosshairState(moving, aiming, firing)
		end

		-- Third-person hold-aim: face the camera and converge the muzzle on the
		-- crosshair; first-person aiming is handled by the viewmodel instead.
		local follow = current ~= nil and aiming and isThirdPerson() and humanoid ~= nil
		if follow ~= aimApplied then
			aimApplied = follow
			if follow then
				humanoid.AutoRotate = false
			else
				if humanoid then
					humanoid.AutoRotate = true
				end
				if current and baseGrip then
					current.Grip = baseGrip
				end
			end
		end
		if aimApplied and current and humanoid then
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			local camera = workspace.CurrentCamera
			if root and root:IsA("BasePart") and camera then
				local look = camera.CFrame.LookVector
				local flat = Vector3.new(look.X, 0, look.Z)
				if flat.Magnitude > 0.01 then
					root.CFrame = CFrame.lookAt(root.Position, root.Position + flat.Unit)
				end
			end
			local pitch = aimPitch(current)
			if pitch and baseGrip then
				-- Right-multiplied Y rotations raise the muzzle, so a target
				-- below the muzzle needs the negated elevation.
				current.Grip = baseGrip * CFrame.Angles(-pitch, 0, 0)
			end
		end
	end)

	player.CharacterAdded:Connect(watchCharacter)
	if player.Character then
		watchCharacter(player.Character)
	end
end

return GunController
