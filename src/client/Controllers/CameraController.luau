--!strict

-- CameraController: Hold Left Shift for first person; release returns to
-- third person. In third person the camera can orbit and zoom out, but
-- CameraMinZoomDistance keeps the scroll wheel from ever reaching first
-- person; only Shift enters it.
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

local function setFirstPerson(want: boolean)
	if firstPerson == want then
		return
	end
	firstPerson = want
	applyMode()
end

function CameraController.Start()
	-- Hold to look: Shift goes to first person while held, and releasing it
	-- returns to third person (shift lock is not used because Shift owns the camera).
	UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if input.KeyCode ~= Enum.KeyCode.LeftShift then
			return
		end
		-- Ignore presses that went to a focused chat/input box, but still honor
		-- ordinary gameplay presses.
		if gameProcessed and UserInputService:GetFocusedTextBox() ~= nil then
			return
		end
		setFirstPerson(true)
	end)

	UserInputService.InputEnded:Connect(function(input)
		if input.KeyCode ~= Enum.KeyCode.LeftShift then
			return
		end
		-- Releasing the key always returns to third person.
		setFirstPerson(false)
	end)

	-- Start in third person with the zoom clamp applied on every spawn.
	local function onCharacterAdded()
		setFirstPerson(false)
	end
	player.CharacterAdded:Connect(onCharacterAdded)
	if player.Character then
		onCharacterAdded()
	else
		applyMode()
	end
end

return CameraController
