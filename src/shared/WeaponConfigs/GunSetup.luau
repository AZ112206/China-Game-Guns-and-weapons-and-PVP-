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
	-- Rifle handles sit at the stock; X-long rifle meshes have the muzzle at -X, hence Flip.
	["Hanyang 88 Bolt-Action Rifle"] = { Class = "Rifle", Length = 3.26, Flip = true, GripBack = 0.19, GripHeight = 0.4 },
	["Imperial Cavalry Carbine Rifile"] = { Class = "Rifle", Length = 3.25, Flip = true, GripBack = 0.19, GripHeight = 0.4 },
	["Winchester 1873 Lever-Action Carbine Rifle"] = { Class = "Rifle", Length = 3.23, Flip = true, GripBack = 0.19, GripHeight = 0.4 },
	["Qing Jingal Sharpshooter Rifile"] = { Class = "Rifle", Length = 3.27, LengthAxis = "Z", GripBack = 0.19, GripHeight = 0.4 },
}

-- Support hand on long guns: fraction of length forward of the palm, and studs below it.
local SUPPORT_REACH = 0.34
local SUPPORT_DROP = 0.3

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

-- Palm-space pose (-Z forward, Y up) of the support hand on long guns, or nil
-- for pistols, which keep the fixed two-hand grip.
function GunSetup.SupportHand(spec: Spec): CFrame?
	if spec.Class == "Pistol" then
		return nil
	end
	return CFrame.new(0, -SUPPORT_DROP, -SUPPORT_REACH * spec.Length)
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
