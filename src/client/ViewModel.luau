--!strict

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local BIND_NAME = "QingViewModel"
local FIRST_PERSON_DISTANCE = 1
local HIP_OFFSET = Vector3.new(0.8, -0.62, -2.1)
local AIM_OFFSET = Vector3.new(0, -0.36, -1.9)
local AIM_SPEED = 14
local HAND_COLOR = Color3.fromRGB(236, 236, 240)
local ARM_NAMES = { "RightUpperArm", "RightLowerArm", "RightHand", "LeftUpperArm", "LeftLowerArm", "LeftHand", "Right Arm", "Left Arm" }

-- Limbs are defined in palm space, where the palm is the origin and -Z points forward.
local function limb(from: Vector3, to: Vector3, thickness: number): { size: Vector3, offset: CFrame }
	return { size = Vector3.new(thickness, thickness, (to - from).Magnitude), offset = CFrame.lookAt((from + to) / 2, to) }
end

local ARM_BLOCKS: { { size: Vector3, offset: CFrame } } = {
	limb(Vector3.new(0.55, -1.0, 1.4), Vector3.new(0.04, -0.12, 0.1), 0.42),
	limb(Vector3.new(-0.9, -1.0, 1.3), Vector3.new(-0.25, -0.4, -0.2), 0.4),
	{ size = Vector3.new(0.38, 0.38, 0.42), offset = CFrame.new(0, -0.08, 0.1) },
	{ size = Vector3.new(0.34, 0.34, 0.4), offset = CFrame.new(-0.25, -0.4, -0.2) },
}

local ViewModel = {}

local tool: Tool? = nil
local model: Model? = nil
local gunParts: { { part: BasePart, relative: CFrame } } = {}
local armParts: { { part: BasePart, offset: CFrame } } = {}
local aiming = false
local aimAlpha = 0
local hidingReal = false

local function makePart(name: string, size: Vector3?): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	if size then
		part.Size = size
	end
	return part
end

local function setRealVisibility(character: Model?, hidden: boolean)
	local value = if hidden then 1 else 0
	if tool then
		for _, descendant in tool:GetDescendants() do
			if descendant:IsA("BasePart") then
				descendant.LocalTransparencyModifier = value
			end
		end
	end
	if character then
		for _, name in ARM_NAMES do
			local arm = character:FindFirstChild(name)
			if arm and arm:IsA("BasePart") then
				arm.LocalTransparencyModifier = value
			end
		end
	end
	hidingReal = hidden
end

local function update(dt: number)
	local activeTool, activeModel = tool, model
	local camera = workspace.CurrentCamera
	if not (activeTool and activeModel and camera) then
		return
	end

	local firstPerson = (camera.CFrame.Position - camera.Focus.Position).Magnitude < FIRST_PERSON_DISTANCE
	activeModel.Parent = if firstPerson then camera else nil
	-- Re-applied every frame because the default camera scripts reset arm transparency.
	if firstPerson then
		setRealVisibility(Players.LocalPlayer.Character, true)
	elseif hidingReal then
		setRealVisibility(Players.LocalPlayer.Character, false)
		return
	else
		return
	end
	aimAlpha += ((if aiming then 1 else 0) - aimAlpha) * math.min(1, dt * AIM_SPEED)
	local palm = camera.CFrame * CFrame.new(HIP_OFFSET:Lerp(AIM_OFFSET, aimAlpha))
	local handle = palm * activeTool.Grip:Inverse()
	for _, entry in gunParts do
		entry.part.CFrame = handle * entry.relative
	end
	for _, entry in armParts do
		entry.part.CFrame = palm * entry.offset
	end
end

function ViewModel.Hide()
	RunService:UnbindFromRenderStep(BIND_NAME)
	if model then
		model:Destroy()
	end
	setRealVisibility(Players.LocalPlayer.Character, false)
	tool, model = nil, nil
	table.clear(gunParts)
	table.clear(armParts)
	aiming = false
	aimAlpha = 0
end

function ViewModel.Show(equipped: Tool)
	ViewModel.Hide()
	local handle = equipped:FindFirstChild("Handle")
	local mesh = equipped:FindFirstChild("geometry_0")
	if not (handle and handle:IsA("BasePart") and mesh and mesh:IsA("MeshPart")) then
		return
	end

	local built = Instance.new("Model")
	built.Name = "QingViewModel"

	local handleCopy = handle:Clone()
	handleCopy:ClearAllChildren()
	handleCopy.Anchored = true
	handleCopy.Transparency = 1
	handleCopy.Parent = built
	table.insert(gunParts, { part = handleCopy, relative = CFrame.identity })

	local meshCopy = mesh:Clone()
	meshCopy:ClearAllChildren()
	meshCopy.Anchored = true
	meshCopy.CanCollide = false
	meshCopy.CanQuery = false
	meshCopy.CanTouch = false
	meshCopy.CastShadow = false
	meshCopy.Parent = built
	table.insert(gunParts, { part = meshCopy, relative = handle.CFrame:ToObjectSpace(mesh.CFrame) })

	for index, block in ARM_BLOCKS do
		local arm = makePart("Arm" .. index, block.size)
		arm.Color = HAND_COLOR
		arm.Material = Enum.Material.SmoothPlastic
		arm.Parent = built
		table.insert(armParts, { part = arm, offset = block.offset })
	end

	tool, model = equipped, built
	RunService:BindToRenderStep(BIND_NAME, Enum.RenderPriority.Camera.Value + 1, update)
end

function ViewModel.SetAiming(isAiming: boolean)
	aiming = isAiming
end

return ViewModel
