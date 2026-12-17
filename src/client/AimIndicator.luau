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
local shootCursor: Vector2? = nil -- cursor-aim mode wins between hip and center
local lastDotPosition: Vector2? = nil -- HUD-space position of the visible dot

local function firstPerson(camera: Camera): boolean
	local attribute = Players.LocalPlayer:GetAttribute("FirstPerson")
	if attribute ~= nil then
		return attribute
	end
	return (camera.CFrame.Position - camera.Focus.Position).Magnitude < FIRST_PERSON_DISTANCE
end

local function showDot(position: Vector2)
	lastDotPosition = position
	GunUIBuilder.SetAimDotPosition(position)
	GunUIBuilder.SetAimDotVisible(true)
end

local function hideDot()
	lastDotPosition = nil
	GunUIBuilder.SetAimDotVisible(false)
end

local function update()
	local activeTool, activeMesh = tool, mesh
	local camera = workspace.CurrentCamera
	if not (activeTool and activeMesh and camera) then
		return
	end
	local inset = GuiService:GetGuiInset()

	-- Cursor-aim first: while RMB aiming in third person the gun cursor pops
	-- up at the OS cursor's pixel ("like in first person" — the crosshair is
	-- the pointer). Only the center-lock (first-person ADS) checks `aiming`.
	if shootCursor then
		showDot(shootCursor)
		return
	end
	if aiming then
		showDot(camera.ViewportSize * 0.5 - inset)
		return
	end
	if firstPerson(camera) then
		showDot(camera.ViewportSize * 0.5 - inset)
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
		showDot(Vector2.new(projected.X, projected.Y) - inset)
	else
		hideDot()
	end
end

local AimIndicator = {}

-- While the controller is in cursor-aim mode it feeds the cursor's HUD-space
-- position; nil returns the dot to hip/center behavior.
function AimIndicator.SetShootCursor(screenPos: Vector2?)
	shootCursor = screenPos
end

-- HUD-space position the dot is currently showing, or nil while hidden.
-- The gun fires at this point, so the shot always lands on the indicator.
function AimIndicator.GetAimDotScreenPosition(): Vector2?
	return lastDotPosition
end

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
	shootCursor = nil
	lastDotPosition = nil
	pcall(function()
		GunUIBuilder.SetAimDotVisible(false)
	end)
end

return AimIndicator
