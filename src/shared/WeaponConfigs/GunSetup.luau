--!strict

export type Spec = {
	Class: "Pistol" | "Rifle" | "Shotgun",
	Length: number, -- studs, muzzle to rear
	Flip: boolean?, -- true when the mesh muzzle points toward handle -X
	Pitch: number?, -- degrees, positive raises the muzzle
	GripBack: number?, -- palm distance forward of the rear, as a fraction of length
	GripHeight: number?, -- palm height above the mesh bottom, as a fraction of height
}

local DEFAULT_SPEC: Spec = { Class = "Pistol", Length = 1.5 }

-- Lengths target an equal bounding-box diagonal (~2.07 studs, set by the
-- Flintlock) so every gun reads the same size on the character and at the
-- first-person sight line. Diagonal/Length ratio comes from each mesh's shape.
local Specs: { [string]: Spec } = {
	["Flintlock Pistol"] = { Class = "Pistol", Length = 1.8 },
	["Antique Pistol"] = { Class = "Pistol", Length = 2.0, Flip = true },
	["Service Revolver"] = { Class = "Pistol", Length = 1.75 },
	["Top break Revolver"] = { Class = "Pistol", Length = 1.9 },
	["Vintage Pistol"] = { Class = "Pistol", Length = 1.8, Flip = true },
	["Western Revolver"] = { Class = "Pistol", Length = 1.85, Flip = true },
}

local GunSetup = {}

function GunSetup.GetSpec(gunName: string): Spec
	return Specs[gunName] or DEFAULT_SPEC
end

-- Mutates a Tool that is not parented to the workspace; the source place is never edited.
function GunSetup.Prepare(tool: Tool)
	local handle = tool:FindFirstChild("Handle")
	local mesh = tool:FindFirstChild("geometry_0")
	assert(handle and handle:IsA("BasePart") and mesh and mesh:IsA("MeshPart"), "GunSetup: " .. tool.Name .. " needs Handle and geometry_0")

	local spec = GunSetup.GetSpec(tool.Name)
	local factor = spec.Length / mesh.Size.X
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

	-- Mesh axes match the handle: X is the barrel axis and Y is up.
	local center = relative.Position * factor
	local half = mesh.Size / 2
	local direction = if spec.Flip then -1 else 1
	local rearX = center.X - direction * half.X
	local palm = Vector3.new(
		rearX + direction * (spec.GripBack or 0.2) * spec.Length,
		center.Y - half.Y + (spec.GripHeight or 0.22) * mesh.Size.Y,
		center.Z
	)

	-- Handle axes expressed in the palm frame, where -Z is the hand's forward.
	local handleInPalm = CFrame.Angles(math.rad(spec.Pitch or 0), 0, 0) * CFrame.Angles(0, math.rad(if spec.Flip then 270 else 90), 0)
	tool.Grip = CFrame.new(palm) * handleInPalm:Inverse()
	tool.CanBeDropped = false
	tool:SetAttribute("IsGun", true)
	tool:SetAttribute("GunClass", spec.Class)
end

return GunSetup
