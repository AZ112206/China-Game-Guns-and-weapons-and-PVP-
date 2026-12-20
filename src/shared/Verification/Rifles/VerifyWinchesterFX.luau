--!strict
-- Studio Command-Bar verification module. Do not paste - require and run it:
--   Server file:   server Command Bar, Play (Server): require(game.ReplicatedStorage.Shared.Verification.Rifles.VerifyWinchesterFX).Run()
-- Read-only inspection of the Winchester 1873 Lever-Action Carbine Rifle and its rifile ammo masters.
-- Disposable clones are never parented; no calibration or FX are performed.

local function Run(): ()
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local PREFIX = "[WinchesterFX Verify] "
local GUN_NAME = "Winchester 1873 Lever-Action Carbine Rifle"
local passed, blockers = 0, 0
local blockerNames: { string } = {}

local function check(name: string, callback: () -> ())
	local ok, err = pcall(callback)
	if ok then
		passed += 1
		print(PREFIX .. "PASS " .. name)
	else
		blockers += 1
		table.insert(blockerNames, name)
		warn(PREFIX .. "BLOCKER " .. name .. ": " .. tostring(err))
	end
end

local function uniqueChild(parent: Instance, name: string): Instance
	local found: Instance? = nil
	for _, child in parent:GetChildren() do
		if child.Name == name then
			assert(not found, "duplicate " .. name .. " under " .. parent:GetFullName())
			found = child
		end
	end
	assert(found, "missing " .. name .. " under " .. parent:GetFullName())
	return found
end

local function moduleAt(parent: Instance, name: string): any
	local module = uniqueChild(parent, name)
	assert(module:IsA("ModuleScript"), name .. " must be a ModuleScript")
	return require(module)
end

local function meshIn(container: Instance): MeshPart
	local mesh = uniqueChild(container, "geometry_0")
	assert(mesh:IsA("MeshPart"), container:GetFullName() .. ".geometry_0 must be a MeshPart")
	return mesh
end

-- Equality here means these properties were preserved, not that they are correct
-- for the original asset or that their appearance has been visually inspected.
local function snapshot(mesh: MeshPart): { [string]: any }
	return {
		MeshId = mesh.MeshId,
		MeshSize = mesh.MeshSize,
		TextureID = mesh.TextureID,
		Material = mesh.Material,
		Color = mesh.Color,
		Size = mesh.Size,
		Parent = mesh.Parent,
	}
end

local function compareProperties(mesh: MeshPart, expected: { [string]: any }, label: string)
	assert(mesh.MeshId == expected.MeshId, label .. " MeshId changed")
	assert(mesh.MeshSize == expected.MeshSize, label .. " native mesh dimensions changed")
	assert(mesh.TextureID == expected.TextureID, label .. " TextureID changed")
	assert(mesh.Material == expected.Material, label .. " material changed")
	assert(mesh.Color == expected.Color, label .. " color changed")
	assert(mesh.Size == expected.Size, label .. " size changed")
end

local function surfaceAppearance(mesh: MeshPart): SurfaceAppearance?
	local found: SurfaceAppearance? = nil
	for _, child in mesh:GetChildren() do
		if child:IsA("SurfaceAppearance") then
			assert(not found, "multiple SurfaceAppearance instances on " .. mesh:GetFullName())
			found = child
		end
	end
	return found
end

local function compareSurface(mesh: MeshPart, expected: { [string]: any }?, label: string)
	local surface = surfaceAppearance(mesh)
	if not expected then
		assert(not surface, label .. " unexpectedly gained SurfaceAppearance")
		return
	end
	assert(surface, label .. " lost SurfaceAppearance")
	assert(surface.ColorMap == expected.ColorMap and surface.NormalMap == expected.NormalMap
		and surface.RoughnessMap == expected.RoughnessMap and surface.MetalnessMap == expected.MetalnessMap
		and surface.AlphaMode == expected.AlphaMode, label .. " SurfaceAppearance changed")
end

local function verifyClone(source: Instance)
	local sourceMesh = meshIn(source)
	local before = snapshot(sourceMesh)
	local sourceParent = source.Parent
	local sourceSurface = surfaceAppearance(sourceMesh)
	local surfaceBefore = if sourceSurface then {
		ColorMap = sourceSurface.ColorMap,
		NormalMap = sourceSurface.NormalMap,
		RoughnessMap = sourceSurface.RoughnessMap,
		MetalnessMap = sourceSurface.MetalnessMap,
		AlphaMode = sourceSurface.AlphaMode,
	} else nil
	assert(source.Archivable and sourceMesh.Archivable, "source or geometry_0 is not archivable")
	assert(not sourceSurface or sourceSurface.Archivable, "source SurfaceAppearance is not archivable")
	local clone = source:Clone()
	assert(clone, "source could not be cloned")
	local ok, err = pcall(function()
		assert(clone.Parent == nil, "clone unexpectedly parented")
		local cloneMesh = meshIn(clone)
		assert(cloneMesh ~= sourceMesh, "clone unexpectedly shares source mesh instance")
		compareProperties(cloneMesh, before, "clone")
		compareSurface(cloneMesh, surfaceBefore, "clone")
	end)
	local cleaned, cleanupError = pcall(function() clone:Destroy() end)
	local unchanged, sourceError = pcall(function()
		assert(source.Parent == sourceParent and sourceMesh.Parent == before.Parent, "source hierarchy changed")
		assert(meshIn(source) == sourceMesh, "source geometry_0 changed")
		compareProperties(sourceMesh, before, "source")
		assert(surfaceAppearance(sourceMesh) == sourceSurface, "source SurfaceAppearance instance changed")
		compareSurface(sourceMesh, surfaceBefore, "source")
	end)
	assert(cleaned, "clone cleanup failed: " .. tostring(cleanupError))
	assert(unchanged, "source mutation detected: " .. tostring(sourceError))
	assert(ok, tostring(err))
end

local function verifyExplicitTexture(mesh: MeshPart)
	local hasTexture = mesh.TextureID ~= ""
	local surface = surfaceAppearance(mesh)
	if surface and surface.ColorMap ~= "" then hasTexture = true end
	assert(hasTexture, "no explicit TextureID or SurfaceAppearance ColorMap; texture source and appearance remain unverified")
end

if not (RunService:IsStudio() and RunService:IsRunning() and RunService:IsServer()) then
	blockers += 1
	warn(PREFIX .. "BLOCKER Run in the Studio Play server Command Bar, not Edit or Client.")
	print(string.format(PREFIX .. "SUMMARY: %d passed, %d blocker(s).", passed, blockers))
	return
end

local configs: Instance? = nil
local ammoRoot: Instance? = nil
local registry: any = nil
local ammoTemplates: any = nil
local gunSetup: any = nil
local gun: Instance? = nil

check("weapon configuration root", function()
	local shared = uniqueChild(ReplicatedStorage, "Shared")
	configs = uniqueChild(shared, "Guns")
	ammoRoot = uniqueChild(shared, "Ammunition")
end)

check("Winchester 1873 Lever-Action Carbine Rifle registered gameplay config: Rifle and Smokeless", function()
	assert(configs, "Guns unavailable")
	local rifles = uniqueChild(configs, "Rifles")
	local folder = uniqueChild(rifles, GUN_NAME)
	local gameplay = moduleAt(folder, "GameplayConfig")
	registry = moduleAt(configs, "WeaponRegistry")
	local actual = registry.GetByToolName(GUN_NAME)
	assert(actual and actual == gameplay, "registry does not resolve to this GameplayConfig")
	assert(actual.ToolName == GUN_NAME and actual.Id == "Winchester1873", "wrong weapon identity")
	assert(actual.WeaponClass == "Rifle", "WeaponClass is " .. tostring(actual.WeaponClass))
	assert(actual.PowderType == "Smokeless", "PowderType is " .. tostring(actual.PowderType))
end)

check("Winchester 1873 Lever-Action Carbine Rifle gun template", function()
	local templates = uniqueChild(ServerStorage, "GunTemplates")
	assert(templates:IsA("Folder"), "GunTemplates must be a Folder")
	local candidate = uniqueChild(templates, GUN_NAME)
	assert(candidate:IsA("Tool"), GUN_NAME .. " must be a Tool")
	gun = candidate
	local mesh = meshIn(candidate)
	assert(mesh.MeshId ~= "", "gun MeshId is absent")
end)

check("gun clone appearance and unchanged source", function()
	assert(gun, "gun template unavailable")
	verifyClone(gun)
end)
check("gun explicit texture reference", function()
	assert(gun, "gun template unavailable")
	verifyExplicitTexture(meshIn(gun))
end)

local muzzleStatus, ejectStatus: string? = nil, nil
check("read-only attachment status lookup", function()
	assert(configs and gun, "Guns or gun template unavailable")
	gunSetup = moduleAt(configs, "GunSetup")
	muzzleStatus, ejectStatus = gunSetup.GetAttachmentStatus(gun)
	assert(type(muzzleStatus) == "string" and type(ejectStatus) == "string", "invalid attachment status response")
end)
for _, marker in {
	{ Name = "MuzzleAttachment", Status = muzzleStatus },
	{ Name = "EjectAttachment", Status = ejectStatus },
} do
	check(marker.Name .. " verification status", function()
		local status = marker.Status
		assert(type(status) == "string", "status unavailable")
		print(PREFIX .. marker.Name .. ": " .. status)
		assert(string.sub(status, 1, 9) == "verified:", status)
	end)
end

check("ammo specification module", function()
	assert(configs, "Guns unavailable")
	assert(ammoRoot, "Ammunition unavailable")
	ammoTemplates = moduleAt(ammoRoot, "AmmoTemplates")
end)

-- The Rifile Live Round shares the verified pistol round mesh; its texture is
-- the backup pistol round texture. The Rifile Spent Casing has no texture yet:
-- its asset id is not recorded anywhere, so it is deliberately untextured.
for _, item in {
	{ Kind = "LiveRound", Folder = "Live Round", Name = "Rifile Live Round", MeshId = "rbxassetid://134090834460877", TextureId = "rbxassetid://94332046990703" },
	{ Kind = "SpentCasing", Folder = "Spent Casing", Name = "Rifile Spent Casing", MeshId = "rbxassetid://98547347794254", TextureId = nil },
} do
	local master: Instance? = nil
	check(item.Name .. " matching Rifle spec", function()
		assert(ammoTemplates and type(ammoTemplates.Specs) == "table", "ammo specifications unavailable")
		local matches = 0
		for _, spec in ammoTemplates.Specs do
			if spec.Class == "Rifle" and spec.Kind == item.Kind then
				matches += 1
				assert(spec.Folder == item.Folder and spec.Name == item.Name, "spec points to a different master")
			end
		end
		assert(matches == 1, "missing or duplicate Rifle " .. item.Kind .. " spec")
	end)
	check(item.Name .. " master identity and readiness", function()
		assert(ammoRoot and ammoTemplates, "Ammunition or AmmoTemplates unavailable")
		local root = ammoRoot
		assert(root:IsA("Folder"), "Ammunition must be a Folder")
		local folder = uniqueChild(root, item.Folder)
		assert(folder:IsA("Folder"), item.Folder .. " must be a Folder")
		local candidate = uniqueChild(folder, item.Name)
		assert(candidate:IsA("Model"), "ammo master must be a Model")
		master = candidate
		local mesh = meshIn(candidate)
		assert(mesh.MeshId == item.MeshId, "master MeshId differs from the supplied rifile asset")
		local native = mesh.MeshSize
		assert(native.X > 0 and native.Y > 0 and native.Z > 0
			and native.X < math.huge and native.Y < math.huge and native.Z < math.huge,
			"native mesh geometry is missing or invalid")
		assert(candidate:GetAttribute(ammoTemplates.ModelReadyAttribute) == true, "ammo master is not ready")
	end)
	check(item.Name .. " clone appearance and unchanged source", function()
		assert(master, "ammo master unavailable")
		verifyClone(master)
	end)
	check(item.Name .. " explicit texture reference", function()
		assert(master, "ammo master unavailable")
		local mesh = meshIn(master)
		if item.TextureId then
			verifyExplicitTexture(mesh)
			assert(mesh.TextureID == item.TextureId, "texture differs from the verified source artwork")
		else
			local surface = surfaceAppearance(mesh)
			assert(mesh.TextureID == "", "casing unexpectedly has a texture; the rifile casing texture asset id is not on disk")
			assert(not surface or surface.ColorMap == "", "casing unexpectedly has SurfaceAppearance artwork")
			print(PREFIX .. item.Name .. " is untextured pending a rifle casing texture asset id")
		end
	end)
end

print(string.format(PREFIX .. "SUMMARY: %d passed, %d blocker(s); Winchester 1873 Lever-Action Carbine Rifle only.", passed, blockers))
for _, name in blockerNames do
	warn(PREFIX .. "SUMMARY BLOCKER: " .. name)
end
print(PREFIX .. "Property and attestation checks only: no visuals, bore fit, physical marker alignment, or fired FX were tested.")
end

return { Run = Run }
