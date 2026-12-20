--!strict
-- Studio Play (Server) Command-Bar verification module (start the playtest first, Server selected).
-- Do not paste - require and run it:
--   Server file:   server Command Bar, Play (Server): require(game.ReplicatedStorage.Shared.Tools.VerifyWeaponFX).Run()
-- Real masters and gun templates are read only. Test clones are never parented.

local function Run(): ()
local RunService = game:GetService("RunService")
assert(RunService:IsStudio() and RunService:IsRunning() and RunService:IsServer(),
	"[WeaponFX Verify] Run in the Studio Play server command bar, not Edit or Client.")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local shared = ReplicatedStorage:FindFirstChild("Shared")
local configs = shared and shared:FindFirstChild("Guns")
local ammoRoot = shared and shared:FindFirstChild("Ammunition")
assert(configs, "[WeaponFX Verify] ReplicatedStorage.Shared.Guns is missing; start the game first.")
assert(ammoRoot, "[WeaponFX Verify] ReplicatedStorage.Shared.Ammunition is missing; start the game first.")
local ammoModule = ammoRoot:FindFirstChild("AmmoTemplates")
local gunModule = configs:FindFirstChild("GunSetup")
local registryModule = configs:FindFirstChild("WeaponRegistry")
assert(ammoModule and gunModule and registryModule, "[WeaponFX Verify] Required weapon modules are missing.")
local AmmoTemplates = require(ammoModule)
local GunSetup = require(gunModule)
local WeaponRegistry = require(registryModule)

-- Independent expectations: colors stay independent of the API, while size
-- targets are no longer hard-coded here — the live AmmoTemplates specs are the
-- single pinned source for every class target (see specFor below).
local expected = {
	{ Class = "Pistol", Kind = "LiveRound", Folder = "Live Round", Name = "Pistol Live Round" },
	{ Class = "Pistol", Kind = "SpentCasing", Folder = "Spent Casing", Name = "Pistol Spent Casing" },
	{ Class = "Rifle", Kind = "LiveRound", Folder = "Live Round", Name = "Rifile Live Round" },
	{ Class = "Rifle", Kind = "SpentCasing", Folder = "Spent Casing", Name = "Rifile Spent Casing" },
	{ Class = "Shotgun", Kind = "LiveRound", Folder = "Live Round", Name = "Shotgun Live Round" },
	{ Class = "Shotgun", Kind = "SpentCasing", Folder = "Spent Casing", Name = "Shotgun Spent Casing" },
}
local colors = {
	Pistol = Color3.fromRGB(235, 55, 55),
	Rifle = Color3.fromRGB(55, 200, 80),
	Shotgun = Color3.fromRGB(55, 120, 245),
}
local tolerance = AmmoTemplates.Tolerance
local passed, failed, warnings = 0, 0, 0

-- The one place in this tool that resolves a class target from the live
-- AmmoTemplates.Specs; recalibrating a class target never requires editing here.
local function specFor(class: string, kind: string): any
	local spec = nil
	for _, candidate in AmmoTemplates.Specs do
		if candidate.Class == class and candidate.Kind == kind then
			assert(not spec, "duplicate " .. class .. " " .. kind .. " specification")
			spec = candidate
		end
	end
	assert(spec, "missing " .. class .. " " .. kind .. " specification")
	return spec
end

local function warning(message: string)
	warnings += 1
	warn("[WeaponFX Verify] " .. message)
end

local function check(name: string, callback: () -> ())
	local ok, err = pcall(callback)
	if ok then
		passed += 1
		print("[WeaponFX Verify] PASS " .. name)
	else
		failed += 1
		warning("FAIL " .. name .. ": " .. tostring(err))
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

-- Destroy even when an assertion inside the callback fails.
local function withClone(source: Instance, callback: (Instance) -> ())
	local clone = source:Clone()
	assert(clone, "cannot clone " .. source:GetFullName())
	local ok, err = pcall(callback, clone)
	local cleaned, cleanupError = pcall(function() clone:Destroy() end)
	assert(cleaned, "clone cleanup failed: " .. tostring(cleanupError))
	assert(ok, tostring(err))
end

local function stripeAndMesh(model: Model, color: Color3): (MeshPart, CylinderHandleAdornment)
	local mesh: MeshPart? = nil
	local stripe: CylinderHandleAdornment? = nil
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			assert(descendant:IsA("MeshPart") and descendant.Parent == model and not mesh,
				"expected one directly parented MeshPart")
			mesh = descendant
		end
		if descendant.Name == "AmmoClassStripe" then
			assert(not stripe and descendant:IsA("CylinderHandleAdornment"), "duplicate or invalid AmmoClassStripe")
			stripe = descendant
		end
	end
	assert(mesh and stripe, "missing mesh or AmmoClassStripe")
	assert(stripe.Parent == mesh and stripe.Adornee == mesh, "stripe must adorn its own mesh")
	assert(stripe.Color3 == color, "incorrect ammunition class stripe color")
	assert(stripe.Visible and stripe.Transparency == 0 and stripe.Height > 0 and stripe.Radius > 0,
		"stripe is not visible or has invalid dimensions")
	return mesh, stripe
end

check("ammo specification and class colors", function()
	assert(typeof(tolerance) == "number" and tolerance > 0 and tolerance < math.huge, "invalid tolerance")
	assert(#AmmoTemplates.Specs == #expected, "expected exactly six ammo specifications")
	assert(colors.Pistol ~= colors.Rifle and colors.Pistol ~= colors.Shotgun and colors.Rifle ~= colors.Shotgun,
		"ammunition class colors must be distinct")
	for _, item in expected do
		local spec = specFor(item.Class, item.Kind)
		assert(spec.Folder == item.Folder and spec.Name == item.Name,
			"unexpected specification for " .. item.Name)
		assert(typeof(spec.TargetLongest) == "number" and spec.TargetLongest > 0 and spec.TargetLongest < math.huge,
			item.Name .. " spec TargetLongest must be a positive number")
	end
end)

local root = ammoRoot
check("ammo root readiness", function()
	assert(ammoRoot, "Ammunition unavailable")
	root = ammoRoot
	assert(root:IsA("Folder"), "Ammunition must be a Folder")
	assert(root:GetAttribute(AmmoTemplates.ReadyAttribute) == true, "ammo root is not ready")
end)

for _, item in expected do
	check(item.Name, function()
		assert(ammoRoot, "Ammunition unavailable")
		local folder = uniqueChild(ammoRoot, item.Folder)
		assert(folder:IsA("Folder"), item.Folder .. " must be a Folder")
		local master = uniqueChild(folder, item.Name)
		assert(master:IsA("Model"), "master must be a Model")
		assert(master:GetAttribute(AmmoTemplates.ModelReadyAttribute) == true, "master is not ready")
		local spec = specFor(item.Class, item.Kind)
		local size = master:GetExtentsSize()
		local longest = math.max(size.X, size.Y, size.Z)
		assert(size.X > 0 and size.Y > 0 and size.Z > 0 and longest < math.huge, "invalid master extents")
		assert(math.abs(longest - spec.TargetLongest) <= tolerance,
			string.format("longest %.9g, expected %.9g ± %.9g", longest, spec.TargetLongest, tolerance))
		local masterMesh, masterStripe = stripeAndMesh(master, colors[item.Class])
		withClone(master, function(copy)
			assert(copy:IsA("Model"), "clone must be a Model")
			local cloneSize = copy:GetExtentsSize()
			assert((cloneSize - size).Magnitude <= tolerance, "clone extents differ from master")
			local cloneMesh, cloneStripe = stripeAndMesh(copy, colors[item.Class])
			assert(cloneMesh ~= masterMesh and cloneStripe ~= masterStripe and cloneStripe.Adornee == cloneMesh,
				"clone stripe must reference the cloned mesh, not the master")
		end)
		print(string.format("[WeaponFX Verify] %s extents (%.9g, %.9g, %.9g), target %.9g",
			item.Name, size.X, size.Y, size.Z, spec.TargetLongest))
	end)
end

local templates = ServerStorage:FindFirstChild("GunTemplates")
local registeredCount, unverifiedCount = 0, 0
local repairCandidate: Instance? = nil
check("registered gun template inventory", function()
	local folder = uniqueChild(ServerStorage, "GunTemplates")
	assert(folder:IsA("Folder"), "GunTemplates must be a Folder")
	templates = folder
	local missing = 0
	for _, config in WeaponRegistry.All do
		local matches = {}
		for _, child in folder:GetChildren() do
			if child.Name == config.ToolName then
				table.insert(matches, child)
			end
		end
		if #matches ~= 1 or not matches[1]:IsA("Tool") then
			missing += 1
			warning(string.format("Registered gun %s: expected one Tool, found %d matching instance(s)", config.ToolName, #matches))
		else
			local gun = matches[1]
			registeredCount += 1
			local muzzleStatus, ejectStatus = GunSetup.GetAttachmentStatus(gun)
			if string.sub(muzzleStatus, 1, 9) ~= "verified:" or string.sub(ejectStatus, 1, 9) ~= "verified:" then
				unverifiedCount += 1
				warning(string.format("Unverified %s | muzzle: %s | eject: %s", gun.Name, muzzleStatus, ejectStatus))
			else
				print(string.format("[WeaponFX Verify] %s | muzzle: %s | eject: %s", gun.Name, muzzleStatus, ejectStatus))
			end
			-- Choose a cloneable gun with unique existing markers for the repair test.
			local mesh = gun:FindFirstChild("geometry_0")
			local muzzle = mesh and mesh:FindFirstChild("MuzzleAttachment")
			local eject = mesh and mesh:FindFirstChild("EjectAttachment")
			local geometryCount, muzzleCount, ejectCount = 0, 0, 0
			for _, child in gun:GetChildren() do
				if child.Name == "geometry_0" then geometryCount += 1 end
			end
			for _, descendant in gun:GetDescendants() do
				if descendant.Name == "MuzzleAttachment" then muzzleCount += 1 end
				if descendant.Name == "EjectAttachment" then ejectCount += 1 end
			end
			if not repairCandidate and gun.Archivable and mesh and mesh:IsA("MeshPart") and mesh.Archivable
				and mesh.MeshId ~= "" and muzzle and muzzle:IsA("Attachment") and muzzle.Archivable
				and eject and eject:IsA("Attachment") and eject.Archivable
				and geometryCount == 1 and muzzleCount == 1 and ejectCount == 1 then
				repairCandidate = gun
			end
		end
	end
	print(string.format("[WeaponFX Verify] Registered gun templates: %d / %d; unverified: %d",
		registeredCount, #WeaponRegistry.All, unverifiedCount))
	assert(missing == 0, string.format("%d registered gun template(s) missing, ambiguous, or invalid", missing))
end)

check("clone-only attachment restoration and realignment", function()
	assert(templates and repairCandidate, "no registered cloneable gun template with both unique markers")
	withClone(repairCandidate, function(copy)
		local mesh = uniqueChild(copy, "geometry_0")
		assert(mesh:IsA("MeshPart"), "clone geometry_0 must be a MeshPart")
		local muzzle = uniqueChild(mesh, "MuzzleAttachment")
		local eject = uniqueChild(mesh, "EjectAttachment")
		assert(muzzle:IsA("Attachment") and eject:IsA("Attachment"), "clone markers must be Attachments")
		local muzzleFrame, ejectFrame = muzzle.CFrame, eject.CFrame
		-- Mock attestation exists only on this disposable clone; it is not calibration.
		mesh:SetAttribute("GunAttachmentCalibrationVerified", false)
		mesh:SetAttribute("GunAttachmentCalibrationMeshId", mesh.MeshId)
		mesh:SetAttribute("GunAttachmentCalibrationSize", mesh.Size)
		mesh:SetAttribute("MuzzleAttachmentCFrame", muzzleFrame)
		mesh:SetAttribute("EjectAttachmentCFrame", ejectFrame)
		mesh:SetAttribute("GunAttachmentCalibrationVerified", true)
		muzzle:Destroy()
		eject.CFrame = ejectFrame * CFrame.new(1, 0, 0)
		assert(eject.CFrame ~= ejectFrame, "test did not displace eject marker")
		assert(GunSetup.VerifyAttachments(copy), "mock-calibrated clone did not verify")
		local restored = uniqueChild(mesh, "MuzzleAttachment")
		assert(restored:IsA("Attachment") and restored.CFrame == muzzleFrame, "muzzle not restored exactly")
		assert(uniqueChild(mesh, "EjectAttachment") == eject and eject.CFrame == ejectFrame,
			"eject not realigned exactly")
		print("[WeaponFX Verify] Clone repair source: " .. repairCandidate.Name .. " (mock calibration only)")
	end)
end)

print(string.format("[WeaponFX Verify] SUMMARY: %d passed, %d failed, %d warning(s); %d/%d registered templates, %d unverified.",
	passed, failed, warnings, registeredCount, #WeaponRegistry.All, unverifiedCount))
if unverifiedCount > 0 then
	warn("[WeaponFX Verify] Unverified gun markers still need manual inspection and calibration; clone test does not verify physical alignment.")
end
end

return { Run = Run }
