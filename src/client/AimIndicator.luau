--!strict

-- Moves the HUD aim dot: it rides the real barrel trajectory while hip-firing
-- in third person and centers on the screen when aiming or in first person,
-- where the viewmodel is already camera-locked.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GunUIBuilder = require(ReplicatedStorage.Shared.WeaponConfigs["Gun UI"].GunUIBuilder)
local GunSetup = require(ReplicatedStorage.Shared.WeaponConfigs.GunSetup)

local BIND_NAME = "QingAimIndicator"
local FIRST_PERSON_DISTANCE = 1
local TRACE_DISTANCE = 300

local tool: Tool? = nil
local mesh: MeshPart? = nil
local aiming = false

local function firstPerson(camera: Camera): boolean
	local attribute = Players.LocalPlayer:GetAttribute("FirstPerson")
	if attribute ~= nil then
		return attribute
	end
	return (camera.CFrame.Position - camera.Focus.Position).Magnitude < FIRST_PERSON_DISTANCE
end

local function update()
	local activeTool, activeMesh = tool, mesh
	local camera = workspace.CurrentCamera
	if not (activeTool and activeMesh and camera) then
		return
	end

	if aiming or firstPerson(camera) then
		GunUIBuilder.SetAimDotPosition(camera.ViewportSize * 0.5)
		GunUIBuilder.SetAimDotVisible(true)
		return
	end

	-- Hip fire in third person: the dot follows the actual barrel trajectory.
	local spec = GunSetup.GetSpec(activeTool.Name)
	local direction = if spec.Flip then -1 else 1
	local muzzle = activeMesh.CFrame * CFrame.new(direction * activeMesh.Size.X / 2, 0, 0)
	local barrel = activeMesh.CFrame.RightVector * direction

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { Players.LocalPlayer.Character, camera }
	local hit = workspace:Raycast(muzzle.Position, barrel * TRACE_DISTANCE, params)
	local point = if hit then hit.Position else muzzle.Position + barrel * TRACE_DISTANCE

	local projected, onScreen = camera:WorldToViewportPoint(point)
	if onScreen and projected.Z > 0 then
		local inset = GuiService:GetGuiInset()
		GunUIBuilder.SetAimDotPosition(Vector2.new(projected.X, projected.Y) - inset)
		GunUIBuilder.SetAimDotVisible(true)
	else
		GunUIBuilder.SetAimDotVisible(false)
	end
end

local AimIndicator = {}

function AimIndicator.Start(equipped: Tool)
	AimIndicator.Stop()
	local handle = equipped:FindFirstChild("Handle")
	local source = equipped:FindFirstChild("geometry_0")
	if not (handle and handle:IsA("BasePart") and source and source:IsA("MeshPart")) then
		return
	end
	tool, mesh = equipped, source
	RunService:BindToRenderStep(BIND_NAME, Enum.RenderPriority.Camera.Value + 2, update)
end

function AimIndicator.SetAiming(isAiming: boolean)
	aiming = isAiming
end

function AimIndicator.Stop()
	RunService:UnbindFromRenderStep(BIND_NAME)
	tool, mesh = nil, nil
	aiming = false
	pcall(function()
		GunUIBuilder.SetAimDotVisible(false)
	end)
end

return AimIndicator
