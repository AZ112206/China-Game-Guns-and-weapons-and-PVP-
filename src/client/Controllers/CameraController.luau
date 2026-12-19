--!strict

-- CameraController: Left Shift toggles between first person and third person.
-- In third person the camera can orbit and zoom out, but CameraMinZoomDistance
-- keeps the scroll wheel from ever reaching first person; only Shift returns to it.
--
-- Owned by the repo (Rojo); the leftover Studio-side StarterPlayerScripts.CameraController
-- LocalScript stays disabled so only this copy runs.

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local THIRD_PERSON_MIN_ZOOM = 6

local player = Players.LocalPlayer
local CameraController = {}

local firstPerson = false

local function applyMode()
	-- Other systems (viewmodel, aim indicator) follow this attribute instead of
	-- guessing from camera zoom distance.
	player:SetAttribute("FirstPerson", firstPerson)
	if firstPerson then
		player.CameraMode = Enum.CameraMode.LockFirstPerson
	else
		player.CameraMode = Enum.CameraMode.Classic
		player.CameraMinZoomDistance = THIRD_PERSON_MIN_ZOOM
		if player.CameraMaxZoomDistance < THIRD_PERSON_MIN_ZOOM then
			player.CameraMaxZoomDistance = THIRD_PERSON_MIN_ZOOM
		end
	end
end

local function toggle()
	firstPerson = not firstPerson
	applyMode()
end

function CameraController.Start()
	-- Shift is not game-processed while chat has focus is checked explicitly;
	-- shift lock is disabled because Shift now owns the camera toggle.
	UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if input.KeyCode ~= Enum.KeyCode.LeftShift then
			return
		end
		if gameProcessed and UserInputService:GetFocusedTextBox() ~= nil then
			return
		end
		toggle()
	end)

	-- Start in third person with the zoom clamp applied on every spawn.
	local function onCharacterAdded()
		firstPerson = false
		applyMode()
	end
	player.CharacterAdded:Connect(onCharacterAdded)
	if player.Character then
		onCharacterAdded()
	else
		applyMode()
	end
end

return CameraController
