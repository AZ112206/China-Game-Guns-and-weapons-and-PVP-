--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local GunUIBuilder = require(ReplicatedStorage.Shared.WeaponConfigs["Gun UI"].GunUIBuilder)
local ViewModel = require(script.Parent.ViewModel)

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
local characterConnections: { RBXScriptConnection } = {}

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
end

local function equip(tool: Tool)
	local magazine, class = findMagazine(tool.Name)
	if not (magazine and class) then
		warn("GunController: no weapon config for " .. tool.Name)
		return
	end
	current = tool
	moving, aiming, firing = false, false, false
	GunUIBuilder.SetWeapon(string.upper(tool.Name), class, magazine)
	GunUIBuilder.UpdateAmmo(magazine, PLACEHOLDER_RESERVE)
	GunUIBuilder.SetVisible(true)
	ViewModel.Show(tool)
end

local function unequip(tool: Tool)
	if tool ~= current then
		return
	end
	current = nil
	moving, aiming, firing = false, false, false
	GunUIBuilder.SetVisible(false)
	ViewModel.Hide()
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
	end)

	player.CharacterAdded:Connect(watchCharacter)
	if player.Character then
		watchCharacter(player.Character)
	end
end

return GunController
