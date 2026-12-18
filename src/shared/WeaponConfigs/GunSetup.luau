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
	["Flintlock Pistol"] = { Class = "Pistol", Length = 1.8 },
	["Antique Pistol"] = { Class = "Pistol", Length = 2.0, Flip = true },
	["Service Revolver"] = { Class = "Pistol", Length = 1.75 },
	["Top break Revolver"] = { Class = "Pistol", Length = 1.9 },
	["Vintage Pistol"] = { Class = "Pistol", Length = 1.8, Flip = true },
	["Western Revolver"] = { Class = "Pistol", Length = 1.85, Flip = true },
	["Hanyang 88 Bolt-Action Rifle"] = { Class = "Rifle", Length = 3.26, Flip = false, GripBack = 0.12, GripHeight = 0.3 },
	["Imperial Cavalry Carbine Rifile"] = { Class = "Rifle", Length = 3.25, GripBack = 0.12, GripHeight = 0.3 },
	["Winchester 1873 Lever-Action Carbine Rifle"] = { Class = "Rifle", Length = 3.23, GripBack = 0.12, GripHeight = 0.3 },
	["Qing Jingal Sharpshooter Rifile"] = { Class = "Rifle", Length = 3.27, LengthAxis = "Z", GripBack = 0.12, GripHeight = 0.3 },
}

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
		return mesh.CFrame.LookVector * direction
	end
	return mesh.CFrame.RightVector * direction
end

-- Mutates a Tool that is not parented to the workspace; the source place is never edited.
function GunSetup.Prepare(tool: Tool)
	local handle = tool:FindFirstChild("Handle")
	local mesh = tool:FindFirstChild("geometry_0")
	assert(handle and handle:IsA("BasePart") and mesh and mesh:IsA("MeshPart"), "GunSetup: " .. tool.Name .. " needs Handle and geometry_0")

	local spec = GunSetup.GetSpec(tool.Name)
	local factor = spec.Length / (if spec.LengthAxis == "Z" then mesh.Size.Z else mesh.Size.X)
	local relative = handle.CFrame:ToObjectSpace(mesh.CFrame)

	for _, child in handle:GetChildren() do
		if child:IsA("WeldConstraint") then
			child:Destroy()
		end
	end

	mesh.Size = mesh.Size * factor
	mesh.CFrame = handle.CFrame * CFrame.new(relative.Position * factor) * (relative - relative.Position)

	local weld = Instance.new("WeldConstraint")
	weld.Part0 = handle
	weld.Part1 = mesh
	weld.Parent = handle

	for _, part in { handle, mesh } do
		part.Anchored = false
		part.CanCollide = false
		part.Massless = true
	end

	-- Mesh axes match the handle: the spec's long axis is the barrel and Y is
	-- up. The handle itself is built with +X along that long axis.
	local center = relative.Position * factor
	local half = mesh.Size / 2
	local direction = if spec.Flip then -1 else 1
	local gripBackOff = direction * (spec.GripBack or 0.2) * spec.Length
	local gripHeight = center.Y - half.Y + (spec.GripHeight or 0.22) * mesh.Size.Y
	local palm: Vector3
	if spec.LengthAxis == "Z" then
		palm = Vector3.new(center.X, gripHeight, center.Z - direction * half.Z + gripBackOff)
	else
		palm = Vector3.new(center.X - direction * half.X + gripBackOff, gripHeight, center.Z)
	end

	-- Handle axes expressed in the palm frame, where -Z is the hand's forward.
	local handleInPalm = CFrame.Angles(math.rad(spec.Pitch or 0), 0, 0) * CFrame.Angles(0, math.rad(if spec.Flip then 270 else 90), 0)
	tool.Grip = CFrame.new(palm) * handleInPalm:Inverse()
	tool.CanBeDropped = false
	tool:SetAttribute("IsGun", true)
	tool:SetAttribute("GunClass", spec.Class)
end

return GunSetup
