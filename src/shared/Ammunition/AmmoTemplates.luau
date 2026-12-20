--!strict

-- Server initialization must finish before fire remotes are exposed. These
-- are the actual replicated masters, never the transient shot-effect clones.
local AssetService = game:GetService("AssetService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

export type TemplateSpec = {
	Class: string,
	Kind: string,
	Folder: string,
	Name: string,
	TargetLongest: number,
}

local specs: { TemplateSpec } = {
	-- The pistol class is the user-anchored reference look (0.16 round with a
	-- 0.0515 cross at scale; 0.14 casing) and is never re-calibrated here.
	{ Class = "Pistol", Kind = "LiveRound", Folder = "Live Round", Name = "Pistol Live Round", TargetLongest = 0.16 },
	{ Class = "Pistol", Kind = "SpentCasing", Folder = "Spent Casing", Name = "Pistol Spent Casing", TargetLongest = 0.14 },
	-- Long-gun ammo is anchored to the pistol's absolute look (the user
	-- repeatedly rejected larger candidates: 0.30/0.26 barrel-proportional
	-- and 0.18/0.15 half-cut were both read as too big). Rifle meshes are
	-- slimmer-aspect (cross/length 0.167) than the pistol round (0.32), so
	-- at pistol lengths their cross-sections drop to about half — the user
	-- accepted that reading: same length as the pistol, slimmer in the bore.
	{ Class = "Rifle", Kind = "LiveRound", Folder = "Live Round", Name = "Rifile Live Round", TargetLongest = 0.16 },
	{ Class = "Rifle", Kind = "SpentCasing", Folder = "Spent Casing", Name = "Rifile Spent Casing", TargetLongest = 0.13 },
	{ Class = "Shotgun", Kind = "LiveRound", Folder = "Live Round", Name = "Shotgun Live Round", TargetLongest = 0.15 },
	{ Class = "Shotgun", Kind = "SpentCasing", Folder = "Spent Casing", Name = "Shotgun Spent Casing", TargetLongest = 0.13 },
}
for _, spec in specs do
	table.freeze(spec)
end
table.freeze(specs)

local ROOT_PATH = "ReplicatedStorage.Shared.Ammunition"
local READY_ATTRIBUTE = "AmmoTemplatesReady"
local MODEL_READY_ATTRIBUTE = "AmmoTemplateReady"
local TOLERANCE = 0.00001 -- studs, for floating-point and engine sizing differences
local STRIPE_NAME = "AmmoClassStripe"
local STRIPE_COLORS: { [string]: Color3 } = {
	Pistol = Color3.fromRGB(235, 55, 55),
	Rifle = Color3.fromRGB(55, 200, 80),
	Shotgun = Color3.fromRGB(55, 120, 245),
}

-- Reject ambiguous names instead of initializing an arbitrary sibling.
local function findUnique(parent: Instance, name: string, path: string): Instance?
	local match: Instance? = nil
	for _, child in parent:GetChildren() do
		if child.Name == name then
			if match then
				warn("[AmmoTemplates] Duplicate instances at " .. path)
				return nil
			end
			match = child
		end
	end
	if not match then
		warn("[AmmoTemplates] Missing " .. path)
	end
	return match
end

local function isPositiveFinite(value: number): boolean
	return value > 0 and value < math.huge
end

local function longestExtent(size: Vector3): number
	assert(isPositiveFinite(size.X) and isPositiveFinite(size.Y) and isPositiveFinite(size.Z), "zero or non-finite extent")
	return math.max(size.X, size.Y, size.Z)
end

local function repairPistolMesh(model: Model)
	local mesh: MeshPart? = nil
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			assert(descendant:IsA("MeshPart") and descendant.Parent == model and not mesh,
				"expected exactly one directly parented MeshPart")
			mesh = descendant
		end
	end
	assert(mesh, "pistol master has no directly parented MeshPart")

	local meshId = mesh.MeshId
	assert(meshId ~= "", "pistol mesh is missing MeshId")
	if mesh.MeshSize ~= Vector3.zero then
		longestExtent(mesh.MeshSize)
		return
	end

	local originalSize = mesh.Size
	local originalTexture = mesh.TextureID
	longestExtent(originalSize)
	local reference: MeshPart? = nil
	local applyAttempted = false
	local ok, result = pcall(function()
		reference = AssetService:CreateMeshPartAsync(Content.fromUri(meshId))
		assert(reference.MeshId == meshId, "reference mesh ID does not match pistol mesh")
		longestExtent(reference.MeshSize)
		applyAttempted = true
		mesh:ApplyMesh(reference)
	end)
	local restored, restoreError = true, nil
	if applyAttempted then
		restored, restoreError = pcall(function()
			mesh.Size = originalSize
			mesh.TextureID = originalTexture
		end)
	end
	if reference then
		reference:Destroy()
	end
	assert(ok, tostring(result))
	assert(restored, tostring(restoreError))
	assert(mesh.MeshId == meshId, "repaired pistol mesh ID changed")
	longestExtent(mesh.MeshSize)
	assert(mesh.Size == originalSize and mesh.TextureID == originalTexture,
		"repaired pistol mesh size or texture changed")
end

local function printExtents(model: Model, path: string): boolean
	local ok, result = pcall(function()
		return model:GetExtentsSize()
	end)
	if ok then
		local size = result :: Vector3
		print(string.format("[AmmoTemplates] %s GetExtentsSize() = (%.17g, %.17g, %.17g)", path, size.X, size.Y, size.Z))
		return true
	else
		print("[AmmoTemplates] " .. path .. " GetExtentsSize() unavailable")
		warn("[AmmoTemplates] Could not measure " .. path .. ": " .. tostring(result))
		return false
	end
end

local function addClassStripe(model: Model, spec: TemplateSpec)
	-- The six supplied masters each have exactly one, directly parented mesh.
	local mesh: MeshPart? = nil
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			assert(descendant:IsA("MeshPart") and descendant.Parent == model and not mesh,
				"expected exactly one directly parented MeshPart")
			mesh = descendant
		end
	end
	assert(mesh and model.Archivable and mesh.Archivable, "master or mesh missing or not archivable")
	local color = STRIPE_COLORS[spec.Class]
	assert(color, "unknown ammunition class")

	local existing: Instance? = nil
	for _, child in mesh:GetChildren() do
		if child.Name == STRIPE_NAME then
			assert(not existing, "duplicate ammunition class stripes")
			existing = child
		end
	end
	assert(not existing or existing:IsA("CylinderHandleAdornment"), "stripe name already used by another instance")
	local stripe = if existing then existing :: CylinderHandleAdornment else Instance.new("CylinderHandleAdornment")

	-- One uniform mechanic for every class: the stripe runs along the mesh's
	-- longest axis, however the asset was authored (X or Y).
	local size = mesh.Size
	local alongX = size.X >= size.Y and size.X >= size.Z
	local length = if alongX then size.X else size.Y
	local width = if alongX then math.max(size.Y, size.Z) else math.max(size.X, size.Z)
	assert(isPositiveFinite(length) and isPositiveFinite(width), "invalid mesh dimensions for stripe")
	-- CylinderHandleAdornment is assumed to extend along local Z; rotate that
	-- axis to the mesh's long axis. Verify the final appearance in Studio.
	local offset = if alongX then CFrame.new(-length * 0.15, 0, 0) else CFrame.new(0, -length * 0.15, 0)
	local rotation = if alongX then CFrame.Angles(0, math.pi / 2, 0) else CFrame.Angles(math.pi / 2, 0, 0)
	stripe.Name = STRIPE_NAME
	stripe.Archivable = true
	stripe.Adornee = mesh
	stripe.CFrame = offset * rotation
	stripe.SizeRelativeOffset = Vector3.zero
	stripe.Height = length * 0.12
	stripe.Radius = width * 0.515
	stripe.InnerRadius = 0
	stripe.Angle = 360
	stripe.Color3 = color
	stripe.Transparency = 0
	stripe.Visible = true
	stripe.AlwaysOnTop = false
	stripe.Parent = mesh

	-- Check the actual clone path before advertising this master as ready.
	local clone = model:Clone()
	assert(clone, "ammunition master could not be cloned")
	local clonedMesh = clone:FindFirstChildWhichIsA("MeshPart")
	local clonedStripe = clonedMesh and clonedMesh:FindFirstChild(STRIPE_NAME)
	local cloneReady = clonedStripe and clonedStripe:IsA("CylinderHandleAdornment") and clonedStripe.Adornee == clonedMesh
	clone:Destroy()
	assert(cloneReady, "cloned stripe is missing or does not reference the cloned mesh")
end

local function initializeModel(model: Model, spec: TemplateSpec, path: string): boolean
	local ok, result = pcall(function()
		assert(model:FindFirstChildWhichIsA("BasePart", true), "model has no BasePart")
		if spec.Class == "Pistol" then
			repairPistolMesh(model)
		end
		local currentLongest = longestExtent(model:GetExtentsSize())
		local currentScale = model:GetScale()
		assert(isPositiveFinite(currentScale), "invalid model scale")
		if math.abs(currentLongest - spec.TargetLongest) > TOLERANCE then
			local desiredScale = currentScale * spec.TargetLongest / currentLongest
			assert(isPositiveFinite(desiredScale), "invalid target model scale")
			model:ScaleTo(desiredScale)
		end
		local measuredLongest = longestExtent(model:GetExtentsSize())
		assert(math.abs(measuredLongest - spec.TargetLongest) <= TOLERANCE,
			string.format("target longest %.17g studs, measured %.17g studs (engine may have clamped the size)", spec.TargetLongest, measuredLongest))
		local beforeStripe = model:GetExtentsSize()
		addClassStripe(model, spec)
		assert((model:GetExtentsSize() - beforeStripe).Magnitude <= TOLERANCE, "stripe changed model extents")
	end)
	local logged = printExtents(model, path)
	if not ok then
		warn("[AmmoTemplates] Failed to initialize " .. path .. ": " .. tostring(result))
		return false
	end
	return logged
end

local AmmoTemplates = {
	Specs = specs,
	RootPath = ROOT_PATH,
	ReadyAttribute = READY_ATTRIBUTE,
	ModelReadyAttribute = MODEL_READY_ATTRIBUTE,
	Tolerance = TOLERANCE,
}

function AmmoTemplates.Initialize(): boolean
	if not RunService:IsServer() then
		warn("[AmmoTemplates] Initialize must run on the server")
		return false
	end

	local shared = findUnique(ReplicatedStorage, "Shared", "ReplicatedStorage.Shared")
	local root = shared and findUnique(shared, "Ammunition", ROOT_PATH)
	if not root then
		warn("[AmmoTemplates] Cannot set " .. READY_ATTRIBUTE .. ": " .. ROOT_PATH .. " is unavailable or ambiguous")
		return false
	end
	root:SetAttribute(READY_ATTRIBUTE, false)
	if not root:IsA("Folder") then
		warn("[AmmoTemplates] Expected Folder at " .. ROOT_PATH .. ", got " .. root.ClassName)
		return false
	end

	local folders: { [string]: Instance? } = {}
	for _, name in { "Live Round", "Spent Casing" } do
		local folder = findUnique(root, name, ROOT_PATH .. "." .. name)
		if folder and not folder:IsA("Folder") then
			warn("[AmmoTemplates] Expected Folder at " .. ROOT_PATH .. "." .. name .. ", got " .. folder.ClassName)
			folder = nil
		end
		folders[name] = folder
	end

	local allReady = true
	for _, spec in specs do
		local path = ROOT_PATH .. "." .. spec.Folder .. "." .. spec.Name
		local folder = folders[spec.Folder]
		local instance = folder and findUnique(folder, spec.Name, path)
		if not instance then
			print("[AmmoTemplates] " .. path .. " GetExtentsSize() unavailable")
			warn("[AmmoTemplates] Required master unavailable at " .. path)
			allReady = false
		elseif not instance:IsA("Model") then
			print("[AmmoTemplates] " .. path .. " GetExtentsSize() unavailable")
			warn("[AmmoTemplates] Expected Model at " .. path .. ", got " .. instance.ClassName)
			allReady = false
		else
			instance:SetAttribute(MODEL_READY_ATTRIBUTE, false)
			local ready = initializeModel(instance, spec, path)
			instance:SetAttribute(MODEL_READY_ATTRIBUTE, ready)
			if not ready then
				allReady = false
			end
		end
	end

	root:SetAttribute(READY_ATTRIBUTE, allReady)
	return allReady
end

return AmmoTemplates