--!strict

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local BIND_NAME = "QingViewModel"
local FIRST_PERSON_DISTANCE = 1
local HIP_OFFSET = Vector3.new(0.8, -0.62, -2.1)
local AIM_OFFSET = Vector3.new(0, -0.36, -1.9)
local AIM_SPEED = 14

-- First-person arm placement. The right hand is mirrored from the live rig
-- (its Tool weld position is the real third-person grip); the left hand is
-- fixed under the grip, and every segment beyond a wrist is synthesized in
-- camera space, because the default tool-hold animation swings real upper
-- arms through the camera when mirrored literally. R6 rigs have no separate
-- hand part, so their whole straight-armed tool pose is mirrored instead.
local ARM_MIRROR_RIGHT = "RightHand"
local ARM_MIRROR_LEFT = "LeftHand"
local R6_ARMS = { "Right Arm", "Left Arm" }
-- Support-grip position of the left hand, relative to the gun handle
-- (+X barrel forward, +Y up), with a mirrored yaw so the palm wraps the grip.
local LEFT_HAND_RELATIVE = CFrame.new(0.03, -0.5, 0.1) * CFrame.Angles(0, math.rad(180), 0)
-- Wrist -> elbow directions in camera space (right, down, back).
local FOREARM_DIR_RIGHT = Vector3.new(0.3, -1.0, 0.65).Unit
local FOREARM_DIR_LEFT = Vector3.new(-0.3, -1.0, 0.65).Unit
local UPPERARM_DIR_RIGHT = Vector3.new(0.35, -0.95, 0.7).Unit
local UPPERARM_DIR_LEFT = Vector3.new(-0.35, -0.95, 0.7).Unit

type ArmEntry = {
	part: BasePart,
	source: BasePart?, -- live rig part, for mirrored entries
	kind: "mirror" | "fixed" | "synth",
	anchor: BasePart?, -- hand/segment clone the chain hangs from, for synth
	dirCamera: Vector3?, -- wrist -> elbow direction, camera space
	relative: CFrame?, -- gun-relative placement, for fixed entries
}

local ViewModel = {}

local tool: Tool? = nil
local model: Model? = nil
local gunParts: { { part: BasePart, relative: CFrame } } = {}
local armParts: { ArmEntry } = {}
local aiming = false
local aimAlpha = 0
local hidingReal = false

-- Includes both rig families so the live rig is hidden in first person either way.
local ARM_NAMES = { "RightUpperArm", "RightLowerArm", "RightHand", "LeftUpperArm", "LeftLowerArm", "LeftHand", "Right Arm", "Left Arm" }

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

-- Camera-anchored clones must not drag along joints that point at the live
-- rig; they are repositioned every frame instead.
local function cloneArmPart(source: BasePart): BasePart
	local clone = source:Clone()
	clone.Name = "FirstPerson" .. source.Name
	clone.Anchored = true
	clone.CanCollide = false
	clone.CanQuery = false
	clone.CanTouch = false
	clone.CanTouch = false
	clone.CastShadow = false
	clone.Massless = true
	for _, child in clone:GetDescendants() do
		if child:IsA("JointInstance") or child:IsA("WeldConstraint") or child:IsA("Attachment") then
			child:Destroy()
		end
	end
	return clone
end

local function update(dt: number)
	local activeTool, activeModel = tool, model
	local camera = workspace.CurrentCamera
	if not (activeTool and activeModel and camera) then
		return
	end

	-- CameraController publishes the FirstPerson attribute; zoom distance is the fallback.
	local attribute = Players.LocalPlayer:GetAttribute("FirstPerson")
	local firstPerson = if attribute ~= nil then attribute
		else (camera.CFrame.Position - camera.Focus.Position).Magnitude < FIRST_PERSON_DISTANCE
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

	-- The real (hidden) rig still animates; the mirrored hand copies its weld
	-- pose gun-relative, then synthesized segments chain outward camera-space.
	local realHandle = activeTool:FindFirstChild("Handle")
	if realHandle and realHandle:IsA("BasePart") then
		local fromReal = realHandle.CFrame:Inverse()
		for _, entry in armParts do
			if entry.kind == "mirror" then
				if entry.source and entry.source.Parent then
					entry.part.CFrame = handle * fromReal * entry.source.CFrame
				end
			elseif entry.kind == "fixed" then
				entry.part.CFrame = handle * (entry.relative or CFrame.identity)
			else
				local anchor = entry.anchor
				if anchor and anchor.Parent then
					local wrist = anchor.CFrame * CFrame.new(0, anchor.Size.Y / 2, 0)
					local dirWorld = camera.CFrame:VectorToWorldSpace(entry.dirCamera or Vector3.new(0, -1, 0))
					local center = wrist.Position + dirWorld * (entry.part.Size.Y / 2 - 0.05)
					-- Rig parts extend along +Y from wrist toward elbow.
					entry.part.CFrame = CFrame.lookAt(center, wrist.Position) * CFrame.Angles(math.rad(90), 0, 0)
				end
			end
		end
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

	local character = Players.LocalPlayer.Character
	if character then
		local rightHand = character:FindFirstChild(ARM_MIRROR_RIGHT)
		local upperRight = character:FindFirstChild("RightUpperArm")
		if rightHand and rightHand:IsA("BasePart") and upperRight then
			local handClone = cloneArmPart(rightHand)
			handClone.Parent = built
			table.insert(armParts, { part = handClone, source = rightHand, kind = "mirror" })

			local forearm = cloneArmPart(character:FindFirstChild("RightLowerArm"))
			forearm.Parent = built
			table.insert(armParts, { part = forearm, kind = "synth", anchor = handClone, dirCamera = FOREARM_DIR_RIGHT })

			local upper = cloneArmPart(upperRight)
			upper.Parent = built
			table.insert(armParts, { part = upper, kind = "synth", anchor = forearm, dirCamera = UPPERARM_DIR_RIGHT })

			local leftHand = character:FindFirstChild(ARM_MIRROR_LEFT)
			local lowerLeft = character:FindFirstChild("LeftLowerArm")
			if leftHand and leftHand:IsA("BasePart") and lowerLeft then
				local leftHandClone = cloneArmPart(leftHand)
				leftHandClone.Parent = built
				table.insert(armParts, { part = leftHandClone, kind = "fixed", relative = LEFT_HAND_RELATIVE })

				local leftForearm = cloneArmPart(lowerLeft)
				leftForearm.Parent = built
				table.insert(armParts, { part = leftForearm, kind = "synth", anchor = leftHandClone, dirCamera = FOREARM_DIR_LEFT })

				local leftUpper = cloneArmPart(character:FindFirstChild("LeftUpperArm"))
				leftUpper.Parent = built
				table.insert(armParts, { part = leftUpper, kind = "synth", anchor = leftForearm, dirCamera = UPPERARM_DIR_LEFT })
			end
		else
			-- R6: mirror the whole arms; the straight tool pose reads fine.
			for _, name in R6_ARMS do
				local arm = character:FindFirstChild(name)
				if arm and arm:IsA("BasePart") then
					local armCopy = cloneArmPart(arm)
					armCopy.Parent = built
					table.insert(armParts, { part = armCopy, source = arm, kind = "mirror" })
				end
			end
		end
	end

	tool, model = equipped, built
	RunService:BindToRenderStep(BIND_NAME, Enum.RenderPriority.Camera.Value + 1, update)
end

function ViewModel.SetAiming(isAiming: boolean)
	aiming = isAiming
end

-- World CFrame of the viewmodel handle for the currently shown gun, if any.
function ViewModel.GetMuzzle(): CFrame?
	local first = gunParts[1]
	if first then
		return first.part.CFrame
	end
	return nil
end

return ViewModel
