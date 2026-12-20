--!strict

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GunSetup = require(ReplicatedStorage.Shared.WeaponConfigs.GunSetup)

local BIND_NAME = "QingViewModel"
local FIRST_PERSON_DISTANCE = 1
local HIP_OFFSET = Vector3.new(0.8, -0.62, -2.1)
-- Aiming pulls the hand (on the grip) forward and lowers it so the gun's
-- muzzle line rides just under the crosshair. The Y part is overridden per
-- gun by the muzzle-sight height, keeping the hold natural for every shape.
local AIM_OFFSET = Vector3.new(0.05, -0.3, -1.35)
local SIGHT_DROP = 0.08
local AIM_SPEED = 14
-- While aiming the hands move apart and down (camera space) so the arms flank
-- thin guns instead of covering them; each arm chain hangs from its wrist.
local AIM_HAND_SPREAD = 0.1
local AIM_HAND_DROP = -0.3

-- First-person arm placement. The right hand is mirrored from the live rig
-- (its Tool weld position is the real third-person grip); the left hand copies
-- its pose at the support position, and every segment beyond a wrist is synthesized in
-- camera space, because the default tool-hold animation swings real upper
-- arms through the camera when mirrored literally. R6 rigs have no separate
-- hand part, so their whole straight-armed tool pose is mirrored instead.
local ARM_MIRROR_RIGHT = "RightHand"
local ARM_MIRROR_LEFT = "LeftHand"
local R6_ARMS = { "Right Arm", "Left Arm" }
-- Matches the live right hand's palm-space pose (fingers forward, wrist back); the left mesh is already mirrored.
local SUPPORT_HAND_ROTATION = CFrame.Angles(math.rad(90), 0, 0)
-- Wrist -> elbow directions in camera space (right, down, back); the aim
-- variants tuck the arms steeper under the sight line while ADSing.
-- Sealed-chasing constants: chain segments bury into each other (no wedge
-- holes at bent joints) and stretch so sleeves run off the bottom screen edge
-- instead of ending mid-air.
local JOINT_OVERLAP = 0.3
local CHAIN_STRETCH = 1.8
local CAP_TUCK = 0.12 -- how far a wrist cap sinks into its junction
local FOREARM_DIR_RIGHT = Vector3.new(0.3, -1.0, 0.65).Unit
local FOREARM_DIR_LEFT = Vector3.new(0.5, -1.0, 0.65).Unit
local UPPERARM_DIR_RIGHT = Vector3.new(0.35, -0.95, 0.7).Unit
local UPPERARM_DIR_LEFT = Vector3.new(0.45, -0.95, 0.7).Unit
local FOREARM_DIR_RIGHT_AIM = Vector3.new(0.45, -1.0, 0.35).Unit
local FOREARM_DIR_LEFT_AIM = Vector3.new(-0.45, -1.0, 0.35).Unit
local UPPERARM_DIR_RIGHT_AIM = Vector3.new(0.5, -0.95, 0.4).Unit
local UPPERARM_DIR_LEFT_AIM = Vector3.new(-0.5, -0.95, 0.4).Unit

type ArmEntry = {
	part: BasePart,
	source: BasePart?, -- live rig part, for mirrored entries
	kind: "mirror" | "fixed" | "synth" | "cap",
	anchor: BasePart?, -- hand/segment clone the chain hangs from, for synth
	dirCamera: Vector3?, -- wrist -> elbow direction at hip, camera space
	dirAim: Vector3?, -- tuck variant while aiming, camera space
	relative: CFrame?, -- gun-relative placement, for fixed entries
	side: number?, -- +1 right hand, -1 left hand; spreads apart while aiming
}

local ViewModel = {}

local tool: Tool? = nil
local model: Model? = nil
local gunParts: { { part: BasePart, relative: CFrame } } = {}
local armParts: { ArmEntry } = {}
local sightPalmY: number? = nil -- muzzle-line height above the palm, from the mesh
local aiming = false
local aimAlpha = 0
local hidingReal = false
-- Palm-space reload offset (ReloadAnimator), rides the handle placement and
-- the mirrored arms with it.
local reloadOffset: CFrame? = nil

local function setRealVisibility(character: Model?, hidden: boolean)
	local value = if hidden then 1 else 0
	if tool then
		for _, descendant in tool:GetDescendants() do
			if descendant:IsA("BasePart") then
				descendant.LocalTransparencyModifier = value
			end
		end
	end
	-- The whole rig hides: Roblox's camera scripts flip some parts (accessory
	-- handles especially) back to visible, so this re-applies every frame.
	if character then
		for _, descendant in character:GetDescendants() do
			if descendant:IsA("BasePart") then
				descendant.LocalTransparencyModifier = value
			end
		end
	end
	hidingReal = hidden
end

-- Camera-anchored clones must not drag along joints that point at the live
-- rig; they are repositioned every frame instead. Avatar arms read huge
-- against a two-stud pistol, so the clones scale down to viewmodel size; the
-- chain segments additionally stretch along the limb so sleeves reach past
-- the bottom screen edge.
local VIEWMODEL_ARM_SCALE = 0.45

-- A short buried cylinder at each wrist seam: the hand's rotated pose leaves
-- tiny triangular gaps against the flat forearm end, and the cap fills them.
-- It sits fully inside the junction, colored to the outfit so nothing shows.
local function makeWristCap(handClone: BasePart, sourceSegment: BasePart?, dirCamera: Vector3, dirAim: Vector3): ArmEntry
	local cap = Instance.new("Part")
	cap.Name = "FirstPersonWristCap" .. handClone.Name
	cap.Size = Vector3.new(handClone.Size.X * 0.75, 0.5, handClone.Size.Z * 0.75)
	cap.Color = handClone.Color:Lerp(sourceSegment and sourceSegment.Color or handClone.Color, 0.5)
	cap.Material = Enum.Material.SmoothPlastic
	cap.Anchored = true
	cap.CanCollide = false
	cap.CanQuery = false
	cap.CanTouch = false
	cap.CastShadow = false
	cap.Massless = true
	return { part = cap, kind = "cap", dirCamera = dirCamera, dirAim = dirAim }
end

local function cloneArmPart(source: BasePart, stretchY: number?): BasePart
	local clone = source:Clone()
	clone.Name = "FirstPerson" .. source.Name
	clone.Size = Vector3.new(clone.Size.X * VIEWMODEL_ARM_SCALE, clone.Size.Y * VIEWMODEL_ARM_SCALE * (stretchY or 1), clone.Size.Z * VIEWMODEL_ARM_SCALE)
	clone.Anchored = true
	clone.CanCollide = false
	clone.CanQuery = false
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
	-- The muzzle line (top barrel corner above the palm) lands SIGHT_DROP
	-- under the camera axis while aiming.
	local aimY = if sightPalmY then -(sightPalmY + SIGHT_DROP) else AIM_OFFSET.Y
	local palmAim = Vector3.new(AIM_OFFSET.X, aimY, AIM_OFFSET.Z)
	local palm = camera.CFrame * CFrame.new(HIP_OFFSET:Lerp(palmAim, aimAlpha))
	local handle = palm * activeTool.Grip:Inverse()
	-- Reload offset applies on top of the hold/aim pose, so gunParts placement
	-- and the mirrored-arm `fromReal` chain both ride the reload.
	if reloadOffset then
		handle = handle * reloadOffset
	end
	for _, entry in gunParts do
		entry.part.CFrame = handle * entry.relative
	end

	-- The real (hidden) rig still animates; the mirrored hand copies its weld
	-- pose gun-relative, then synthesized segments chain outward camera-space.
	local realHandle = activeTool:FindFirstChild("Handle")
	if realHandle and realHandle:IsA("BasePart") then
		local fromReal = realHandle.CFrame:Inverse()
		for _, entry in armParts do
			local aimShift = camera.CFrame:VectorToWorldSpace(Vector3.new((entry.side or 0) * AIM_HAND_SPREAD, AIM_HAND_DROP, 0) * aimAlpha)
			if entry.kind == "mirror" then
				if entry.source and entry.source.Parent then
					entry.part.CFrame = handle * fromReal * entry.source.CFrame + (if entry.side then aimShift else Vector3.zero)
				end
			elseif entry.kind == "fixed" then
				entry.part.CFrame = handle * (entry.relative or CFrame.identity) + (if entry.side then aimShift else Vector3.zero)
			else
				local anchor = entry.anchor
				if anchor and anchor.Parent then
					local wrist = anchor.CFrame * CFrame.new(0, anchor.Size.Y / 2, 0)
					local dirHip = entry.dirCamera or Vector3.new(0, -1, 0)
					local dirLocal = dirHip:Lerp(entry.dirAim or dirHip, aimAlpha)
					local dirWorld = camera.CFrame:VectorToWorldSpace(dirLocal)
					-- Segments bury JOINT_OVERLAP into the part before them,
					-- sealing the V-notch that bent joints would otherwise open;
					-- wrist caps sink in only slightly (they sit at the seam).
					local reach = entry.part.Size.Y / 2 - (if entry.kind == "cap" then CAP_TUCK else JOINT_OVERLAP)
					local center = wrist.Position + dirWorld * reach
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
	sightPalmY = nil
	aiming = false
	aimAlpha = 0
	reloadOffset = nil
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
	-- Keep the two gun markers: first-person effects must originate from the
	-- visible viewmodel, not from its hidden third-person counterpart.
	for _, child in meshCopy:GetChildren() do
		if not (child:IsA("Attachment") and (child.Name == "MuzzleAttachment" or child.Name == "EjectAttachment")) then
			child:Destroy()
		end
	end
	meshCopy.Anchored = true
	meshCopy.CanCollide = false
	meshCopy.CanQuery = false
	meshCopy.CanTouch = false
	meshCopy.CastShadow = false
	meshCopy.Parent = built
	local meshInHandle = handle.CFrame:ToObjectSpace(mesh.CFrame)
	table.insert(gunParts, { part = meshCopy, relative = meshInHandle })

	-- Measure the muzzle line (barrel's far top corner) in palm space so the
	-- aim raise puts every gun's line the same distance under the crosshair.
	local spec = GunSetup.GetSpec(equipped.Name)
	local muzzleCornerInPalm = equipped.Grip:Inverse() * (meshInHandle * GunSetup.SightCornerCFrame(spec, mesh.Size))
	sightPalmY = muzzleCornerInPalm.Position.Y

	local character = Players.LocalPlayer.Character
	if character then
		local rightHand = character:FindFirstChild(ARM_MIRROR_RIGHT)
		local upperRight = character:FindFirstChild("RightUpperArm")
		if rightHand and rightHand:IsA("BasePart") and upperRight then
			local handClone = cloneArmPart(rightHand)
			handClone.Parent = built
			table.insert(armParts, { part = handClone, source = rightHand, kind = "mirror", side = 1 })

			local forearmSource = character:FindFirstChild("RightLowerArm")
			local forearm = cloneArmPart(forearmSource, CHAIN_STRETCH)
			forearm.Parent = built
			table.insert(armParts, { part = forearm, kind = "synth", anchor = handClone, dirCamera = FOREARM_DIR_RIGHT, dirAim = FOREARM_DIR_RIGHT_AIM })
			local rightCap = makeWristCap(handClone, forearmSource, FOREARM_DIR_RIGHT, FOREARM_DIR_RIGHT_AIM)
			rightCap.part.Parent = built
			table.insert(armParts, rightCap)

			local upper = cloneArmPart(upperRight, CHAIN_STRETCH)
			upper.Parent = built
			table.insert(armParts, { part = upper, kind = "synth", anchor = forearm, dirCamera = UPPERARM_DIR_RIGHT, dirAim = UPPERARM_DIR_RIGHT_AIM })

			local leftHand = character:FindFirstChild(ARM_MIRROR_LEFT)
			local lowerLeft = character:FindFirstChild("LeftLowerArm")
			local upperLeft = character:FindFirstChild("LeftUpperArm")
			if leftHand and leftHand:IsA("BasePart") and lowerLeft and upperLeft then
				local leftHandClone = cloneArmPart(leftHand)
				leftHandClone.Parent = built
				local supportRelative = equipped.Grip * GunSetup.SupportHand() * SUPPORT_HAND_ROTATION
				table.insert(armParts, { part = leftHandClone, kind = "fixed", relative = supportRelative, side = -1 })

				local leftForearm = cloneArmPart(lowerLeft, CHAIN_STRETCH)
				leftForearm.Parent = built
				table.insert(armParts, { part = leftForearm, kind = "synth", anchor = leftHandClone, dirCamera = FOREARM_DIR_LEFT, dirAim = FOREARM_DIR_LEFT_AIM })
				local leftCap = makeWristCap(leftHandClone, lowerLeft, FOREARM_DIR_LEFT, FOREARM_DIR_LEFT_AIM)
				leftCap.part.Parent = built
				table.insert(armParts, leftCap)

				local leftUpper = cloneArmPart(upperLeft, CHAIN_STRETCH)
				leftUpper.Parent = built
				table.insert(armParts, { part = leftUpper, kind = "synth", anchor = leftForearm, dirCamera = UPPERARM_DIR_LEFT, dirAim = UPPERARM_DIR_LEFT_AIM })
			end
		else
			-- R6: mirror both arms; the straight tool pose reads fine.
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

-- Palm-space offset applied on top of the normal hold/aim pose while reloading.
function ViewModel.SetReloadOffset(offset: CFrame?)
	reloadOffset = offset
end

-- World CFrame of the viewmodel handle for the currently shown gun, if any.
function ViewModel.GetMuzzle(): CFrame?
	local first = gunParts[1]
	if first then
		return first.part.CFrame
	end
	return nil
end

-- True only when this weapon's viewmodel is currently visible. Missing
-- attachments are returned as nil so the caller can report them explicitly.
function ViewModel.GetShotAttachments(gunName: string): (boolean, CFrame?, CFrame?)
	local camera = workspace.CurrentCamera
	if not (tool and tool.Name == gunName and model and camera and model.Parent == camera) then
		return false, nil, nil
	end
	local mesh = model:FindFirstChild("geometry_0")
	local sourceMesh = tool:FindFirstChild("geometry_0")
	local function syncMarker(name: string): Attachment?
		local source = sourceMesh and sourceMesh:FindFirstChild(name)
		local copy = mesh and mesh:FindFirstChild(name)
		if not (mesh and source and source:IsA("Attachment")) then
			if copy then copy:Destroy() end
			return nil
		end
		if not (copy and copy:IsA("Attachment")) then
			if copy then copy:Destroy() end
			copy = source:Clone()
			if not copy then return nil end
			copy.Parent = mesh
		end
		(copy :: Attachment).CFrame = source.CFrame
		return copy :: Attachment
	end
	local muzzle = syncMarker("MuzzleAttachment")
	local eject = syncMarker("EjectAttachment")
	return true,
		if muzzle and muzzle:IsA("Attachment") then muzzle.WorldCFrame else nil,
		if eject and eject:IsA("Attachment") then eject.WorldCFrame else nil
end

return ViewModel
