--!strict

export type Spec = {
	Class: "Pistol" | "Rifle" | "Shotgun",
	Length: number, -- studs, muzzle to rear
	Flip: boolean?, -- true when the mesh muzzle points toward handle -X
	Pitch: number?, -- degrees, positive raises the muzzle
	GripBack: number?, -- palm distance forward of the rear, as a fraction of length
	GripHeight: number?, -- palm height above the mesh bottom, as a fraction of height
	LengthAxis: "X" | "Z"?, -- mesh local axis carrying the barrel (default X)
}

local DEFAULT_SPEC: Spec = { Class = "Pistol", Length = 1.5 }

-- Lengths target an equal bounding-box diagonal (~2.07 studs for pistols, set
-- by the Flintlock) so every gun reads the same size on the character and at
-- the first-person sight line. Rifles are two-handed long guns; their shared
-- diagonal (~3.3) comes from each mesh's aspect ratio so they also match.
local Specs: { [string]: Spec } = {
	["Engraved Brass Flintlock Pistol"] = { Class = "Pistol", Length = 1.8 },
	["Qing Matchlock Pistol"] = { Class = "Pistol", Length = 2.0, Flip = true },
	["Webley Mk IV Revolver"] = { Class = "Pistol", Length = 1.75 },
	["Schofield Frontier Revolver"] = { Class = "Pistol", Length = 1.9 },
	["Mauser C96 Box Cannon Pistol"] = { Class = "Pistol", Length = 1.8, Flip = true },
	["Colt Single-Action Revolver"] = { Class = "Pistol", Length = 1.85, Flip = true },
	-- Rifle handles sit at the stock; X-long rifle meshes have the muzzle at -X, hence Flip.
	["Hanyang 88 Bolt-Action Rifle"] = { Class = "Rifle", Length = 3.26, Flip = true, GripBack = 0.19, GripHeight = 0.4 },
	["Imperial Cavalry Carbine Rifile"] = { Class = "Rifle", Length = 3.25, Flip = true, GripBack = 0.19, GripHeight = 0.4 },
	["Winchester 1873 Lever-Action Carbine Rifle"] = { Class = "Rifle", Length = 3.23, Flip = true, GripBack = 0.19, GripHeight = 0.4 },
	["Qing Jingal Sharpshooter Rifile"] = { Class = "Rifle", Length = 3.27, LengthAxis = "Z", GripBack = 0.19, GripHeight = 0.4 },
	-- Shotgun meshes share the rifle layout: handle at the stock, muzzle at -X.
	["Double-Barrel Coach Gun Shotgun"] = { Class = "Shotgun", Length = 3.2, Flip = true, GripBack = 0.19, GripHeight = 0.4 },
	["Qing Niǎoqiāng (Bird Gun) Shotgun"] = { Class = "Shotgun", Length = 3.26, Flip = true, GripBack = 0.19, GripHeight = 0.4 },
}

-- Support hand in palm space, beside and just ahead of the grip hand. Every gun
-- class shares it so both arms lie together as one slab with no gap.
local SUPPORT_HAND = Vector3.new(-0.1, 0.05, -0.15)

local GunSetup = {}

function GunSetup.GetSpec(gunName: string): Spec
	return Specs[gunName] or DEFAULT_SPEC
end

-- Mesh-space CFrame of the muzzle's center: the barrel's far end on the long
-- axis at barrel height. Callers place it through the mesh's world CFrame.
function GunSetup.MuzzleCFrame(spec: Spec, meshSize: Vector3): CFrame
	local direction = if spec.Flip then -1 else 1
	if spec.LengthAxis == "Z" then
		return CFrame.new(0, 0, direction * meshSize.Z / 2)
	end
	return CFrame.new(direction * meshSize.X / 2, 0, 0)
end

-- Mesh-space CFrame of the muzzle's top corner (the sight line's far end).
function GunSetup.SightCornerCFrame(spec: Spec, meshSize: Vector3): CFrame
	local direction = if spec.Flip then -1 else 1
	if spec.LengthAxis == "Z" then
		-- Cross axis is X for Z-barrel guns.
		return CFrame.new(0, meshSize.Y / 2, direction * (meshSize.Z / 2 - 0.05))
	end
	return CFrame.new(direction * (meshSize.X / 2 - 0.05), meshSize.Y / 2, 0)
end

-- World-space fire direction of the barrel (unit vector).
function GunSetup.BarrelDirection(mesh: MeshPart, spec: Spec): Vector3
	local direction = if spec.Flip then -1 else 1
	if spec.LengthAxis == "Z" then
		return -mesh.CFrame.LookVector * direction
	end
	return mesh.CFrame.RightVector * direction
end

-- Palm-space position of the left hand (-Z forward, Y up).
function GunSetup.SupportHand(): CFrame
	return CFrame.new(SUPPORT_HAND)
end

-- Calibration is deliberately opt-in and belongs on geometry_0:
-- GunAttachmentCalibrationVerified: boolean, set only after visual inspection
-- GunAttachmentCalibrationMeshId: string, exactly the inspected MeshId
-- GunAttachmentCalibrationSize: Vector3, mesh size at inspection
-- MuzzleAttachmentCFrame / EjectAttachmentCFrame: CFrame, mesh-local frames
-- A directly authored attachment can instead be individually attested by setting
-- its GunAttachmentCalibrated attribute to true. Neither form proves that a
-- human's calibration is correct; inspect the barrel and breech in Studio.
local ATTACHMENT_NAMES = { "MuzzleAttachment", "EjectAttachment" }
local CALIBRATION_TOLERANCE = 0.0001

local function finite(value: number): boolean
	return value == value and value > -math.huge and value < math.huge
end

local function finiteCFrame(frame: CFrame): boolean
	for _, component in { frame:GetComponents() } do
		if not finite(component) then
			return false
		end
	end
	return true
end

local function scaledFrame(frame: CFrame, factor: number): CFrame
	return CFrame.new(frame.Position * factor) * (frame - frame.Position)
end

local function framesMatch(first: CFrame, second: CFrame): boolean
	local a = { first:GetComponents() }
	local b = { second:GetComponents() }
	for index, value in a do
		if math.abs(value - b[index]) > CALIBRATION_TOLERANCE then
			return false
		end
	end
	return true
end

local function calibrationFrame(mesh: MeshPart, name: string): (CFrame?, string)
	if mesh:GetAttribute("GunAttachmentCalibrationVerified") ~= true then
		return nil, "no verified stored calibration"
	end
	local meshId = mesh:GetAttribute("GunAttachmentCalibrationMeshId")
	local referenceSize = mesh:GetAttribute("GunAttachmentCalibrationSize")
	local frame = mesh:GetAttribute(name .. "CFrame")
	if typeof(meshId) ~= "string" or meshId == "" or meshId ~= mesh.MeshId then
		return nil, "calibration MeshId missing or mismatched"
	end
	if typeof(referenceSize) ~= "Vector3" or typeof(frame) ~= "CFrame" then
		return nil, "calibration reference size or " .. name .. " CFrame missing"
	end
	if not finiteCFrame(frame) then
		return nil, "calibration CFrame is not finite"
	end
	local size = mesh.Size
	for _, value in { referenceSize.X, referenceSize.Y, referenceSize.Z, size.X, size.Y, size.Z } do
		if not finite(value) or value <= 0 then
			return nil, "calibration or mesh size is invalid"
		end
	end
	local x, y, z = size.X / referenceSize.X, size.Y / referenceSize.Y, size.Z / referenceSize.Z
	if not finite(x) or not finite(y) or not finite(z)
		or math.abs(y / x - 1) > CALIBRATION_TOLERANCE
		or math.abs(z / x - 1) > CALIBRATION_TOLERANCE then
		return nil, "mesh size is not a uniform scale of the calibration"
	end
	local scaled = scaledFrame(frame, x)
	if not finiteCFrame(scaled) then
		return nil, "scaled calibration CFrame is not finite"
	end
	return scaled, "verified stored calibration"
end

local function gunMesh(gun: Instance): (MeshPart?, string)
	if gun:IsA("MeshPart") and gun.Name == "geometry_0" then
		return gun, ""
	end
	local matches: { Instance } = {}
	for _, child in gun:GetChildren() do
		if child.Name == "geometry_0" then
			table.insert(matches, child)
		end
	end
	if #matches > 1 then
		return nil, "conflicting geometry_0 instances"
	end
	if #matches == 0 or not matches[1]:IsA("MeshPart") then
		return nil, "missing or invalid geometry_0 MeshPart"
	end
	return matches[1] :: MeshPart, ""
end

local function inspectAttachments(gun: Instance, repair: boolean, emitWarnings: boolean): (string, string, boolean)
	local mesh, meshError = gunMesh(gun)
	if not mesh then
		if emitWarnings then
			warn("[GunSetup] " .. gun:GetFullName() .. ": " .. meshError .. "; MuzzleAttachment and EjectAttachment unavailable")
		end
		return meshError, meshError, false
	end

	local statuses: { string } = {}
	local allVerified = true
	for _, name in ATTACHMENT_NAMES do
		local matches: { Instance } = {}
		for _, descendant in gun:GetDescendants() do
			if descendant.Name == name then
				table.insert(matches, descendant)
			end
		end
		local frame, reason = calibrationFrame(mesh, name)
		local status: string
		if #matches > 1 then
			status = "conflict: duplicate name"
		elseif #matches == 1 and (not matches[1]:IsA("Attachment") or matches[1].Parent ~= mesh) then
			status = "conflict: wrong type or parent at " .. matches[1]:GetFullName()
		elseif #matches == 0 then
			if repair and frame then
				local attachment = Instance.new("Attachment")
				attachment.Name = name
				attachment.CFrame = frame
				attachment.Parent = mesh
				status = "verified: restored from stored calibration"
			else
				status = "missing: " .. reason
			end
		else
			local attachment = matches[1] :: Attachment
			if not finiteCFrame(attachment.CFrame) then
				status = "invalid: non-finite CFrame"
			elseif frame and framesMatch(attachment.CFrame, frame) then
				status = "verified: matches stored calibration"
			elseif frame then
				if repair then
					if emitWarnings then
						warn("[GunSetup] " .. gun:GetFullName() .. ": " .. name .. " drifted; restoring verified calibration")
					end
					attachment.CFrame = frame
					status = "verified: realigned to stored calibration"
				else
					status = "unverified: differs from stored calibration"
				end
			elseif mesh:GetAttribute("GunAttachmentCalibrationVerified") == true then
				status = "unverified: " .. reason .. " (preserved)"
			elseif attachment:GetAttribute("GunAttachmentCalibrated") == true then
				status = "verified: author-attested marker"
			else
				status = "unverified: existing marker (preserved)"
			end
		end
		table.insert(statuses, status)
		if string.sub(status, 1, 9) ~= "verified:" then
			allVerified = false
			if emitWarnings then
				warn("[GunSetup] " .. gun:GetFullName() .. ": " .. name .. " " .. status)
			end
		end
	end
	return statuses[1], statuses[2], allVerified
end

-- Read-only statuses, in muzzle/eject order, for Studio audits.
function GunSetup.GetAttachmentStatus(gun: Instance): (string, string)
	local muzzle, eject = inspectAttachments(gun, false, false)
	return muzzle, eject
end

-- Returns true only if both uniquely owned markers are explicitly calibrated.
-- Missing or drifted markers are restored only from matching, explicitly
-- verified mesh-local attributes; unverified existing markers are preserved.
function GunSetup.VerifyAttachments(gun: Instance): boolean
	local _, _, verified = inspectAttachments(gun, true, true)
	return verified
end

-- Mutates a Tool that is not parented to the workspace; the source place is never edited.
function GunSetup.Prepare(tool: Tool)
	local handle = tool:FindFirstChild("Handle")
	local mesh, meshError = gunMesh(tool)
	assert(handle and handle:IsA("BasePart") and mesh, "GunSetup: " .. tool:GetFullName() .. " needs Handle and an unambiguous geometry_0: " .. meshError)

	local spec = Specs[tool.Name:gsub(" Pickup$", "")]
	if not spec then
		warn("[GunSetup] " .. tool:GetFullName() .. ": unknown gun spec; preparation and resizing skipped")
		GunSetup.VerifyAttachments(tool)
		return
	end
	GunSetup.VerifyAttachments(tool)
	local factor = spec.Length / (if spec.LengthAxis == "Z" then mesh.Size.Z else mesh.Size.X)
	assert(finite(factor) and factor > 0, "GunSetup: invalid mesh scale for " .. tool:GetFullName())
	local relative = handle.CFrame:ToObjectSpace(mesh.CFrame)
	local originalSize = mesh.Size
	local attachmentFrames: { [Attachment]: CFrame } = {}
	for _, child in mesh:GetChildren() do
		if child:IsA("Attachment") and (child.Name == "MuzzleAttachment" or child.Name == "EjectAttachment") then
			attachmentFrames[child] = child.CFrame
		end
	end

	for _, child in handle:GetChildren() do
		if child:IsA("WeldConstraint") then
			child:Destroy()
		end
	end

	mesh.Size = originalSize * factor
	mesh.CFrame = handle.CFrame * CFrame.new(relative.Position * factor) * (relative - relative.Position)
	local actualSize = mesh.Size
	local x, y, z = actualSize.X / originalSize.X, actualSize.Y / originalSize.Y, actualSize.Z / originalSize.Z
	if finite(x) and finite(y) and finite(z) and x > 0
		and math.abs(y / x - 1) <= CALIBRATION_TOLERANCE
		and math.abs(z / x - 1) <= CALIBRATION_TOLERANCE then
		for attachment, frame in attachmentFrames do
			attachment.CFrame = scaledFrame(frame, x)
		end
		if math.abs(x / factor - 1) > CALIBRATION_TOLERANCE then
			warn("[GunSetup] " .. tool:GetFullName() .. ": mesh resize was clamped; markers scaled by actual size")
		end
		factor = x
		mesh.CFrame = handle.CFrame * CFrame.new(relative.Position * factor) * (relative - relative.Position)
		GunSetup.VerifyAttachments(tool)
	else
		mesh.Size = originalSize
		mesh.CFrame = handle.CFrame * relative
		for attachment, frame in attachmentFrames do
			attachment.CFrame = frame
		end
		factor = 1
		warn("[GunSetup] " .. tool:GetFullName() .. ": mesh resize was nonuniform or invalid; original size and marker CFrames restored")
	end

	local weld = Instance.new("WeldConstraint")
	weld.Part0 = handle
	weld.Part1 = mesh
	weld.Parent = handle

	for _, part in { handle, mesh } do
		part.Anchored = false
		part.CanCollide = false
		part.Massless = true
	end

	-- Palm and barrel are measured in mesh space, then mapped into handle space,
	-- so a mesh rotated against the handle (the Z-long rifle) grips the same way.
	local meshInHandle = CFrame.new(relative.Position * factor) * (relative - relative.Position)
	local axis = if spec.LengthAxis == "Z" then Vector3.zAxis else Vector3.xAxis
	local direction = if spec.Flip then -1 else 1
	local half = mesh.Size / 2
	local alongBarrel = (spec.GripBack or 0.2) * spec.Length - (if spec.LengthAxis == "Z" then half.Z else half.X)
	local palmInMesh = axis * (direction * alongBarrel) + Vector3.new(0, -half.Y + (spec.GripHeight or 0.22) * mesh.Size.Y, 0)
	local palm = meshInHandle * palmInMesh

	-- Palm frame in handle space: -Z is the hand's forward, which is the muzzle direction.
	local forward = meshInHandle:VectorToWorldSpace(axis * direction)
	local up = meshInHandle.UpVector
	local palmAxes = CFrame.fromMatrix(Vector3.zero, forward:Cross(up), up, -forward)
	tool.Grip = CFrame.new(palm) * palmAxes * CFrame.Angles(-math.rad(spec.Pitch or 0), 0, 0)
	tool.CanBeDropped = false
	tool:SetAttribute("IsGun", true)
	tool:SetAttribute("GunClass", spec.Class)
end

return GunSetup
