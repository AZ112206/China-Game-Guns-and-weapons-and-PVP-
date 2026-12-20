--!strict
-- Studio Command-Bar verification module. Do not paste - require and run it:
--   Client file:   client Command Bar, Play (Client), with the gun equipped: require(game.ReplicatedStorage.Shared.Verification.Shotguns.VerifyCoachGunClientFX).Run()
-- Run alone and do not fire or generate other gun effects during this test.
-- This synthesizes MuzzleFX.GunFX; it does NOT shoot or exercise real input,
-- server validation, raycasting, or the RemoteEvent. A separate real-input test
-- and visual inspection remain required.

local function Run(): ()
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local PREFIX = "[CoachGunClientFX Verify] "
local GUN_NAME = "Double-Barrel Coach Gun Shotgun"
local TOLERANCE = 0.00001
local OBSERVE_SECONDS = 4.8 -- exceeds the casing's four-second lifetime
local SPAWN_WAIT = 0.35
local SHOT_DISTANCE = 600 -- two seconds at AmmoFX's 300 studs/second
local passed, blockers = 0, 0
local blockerNames: { string } = {}
local connection: RBXScriptConnection? = nil
local invokedAt: number? = nil
local recorded: { Instance } = {}
local rounds: { Instance } = {}
local casings: { Instance } = {}
local muzzles: { Instance } = {}
local tracers: { Instance } = {}
local seen: { [Instance]: boolean } = {}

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

local function meshIn(parent: Instance): MeshPart
	local mesh = uniqueChild(parent, "geometry_0")
	assert(mesh:IsA("MeshPart"), parent:GetFullName() .. ".geometry_0 must be a MeshPart")
	return mesh
end

local function surface(mesh: MeshPart): SurfaceAppearance?
	local found: SurfaceAppearance? = nil
	for _, child in mesh:GetChildren() do
		if child:IsA("SurfaceAppearance") then
			assert(not found, "multiple SurfaceAppearance instances on " .. mesh:GetFullName())
			found = child
		end
	end
	return found
end

local function explicitTexture(mesh: MeshPart)
	local appearance = surface(mesh)
	assert(mesh.TextureID ~= "" or (appearance and appearance.ColorMap ~= ""),
		"no explicit TextureID or SurfaceAppearance ColorMap; texture source and appearance remain unverified")
end

local function compareAppearance(actual: MeshPart, source: MeshPart)
	assert(actual.MeshId == source.MeshId, "clone MeshId differs from master")
	assert(actual.MeshSize == source.MeshSize and actual.MeshSize.X > 0
		and actual.MeshSize.Y > 0 and actual.MeshSize.Z > 0, "clone native mesh geometry is missing or changed")
	assert(actual.TextureID == source.TextureID, "clone TextureID differs from master")
	assert(actual.Material == source.Material, "clone material differs from master")
	assert(actual.Color == source.Color, "clone color differs from master")
	local a, b = surface(actual), surface(source)
	assert((a ~= nil) == (b ~= nil), "SurfaceAppearance presence differs from master")
	if a and b then
		assert(a.ColorMap == b.ColorMap and a.NormalMap == b.NormalMap
			and a.RoughnessMap == b.RoughnessMap and a.MetalnessMap == b.MetalnessMap
			and a.AlphaMode == b.AlphaMode, "SurfaceAppearance differs from master")
	end
end

local function finite(value: number): boolean
	return value == value and math.abs(value) < math.huge
end

local function finiteVector(value: Vector3): boolean
	return finite(value.X) and finite(value.Y) and finite(value.Z)
end

local function finiteFrame(frame: CFrame): boolean
	for _, value in { frame:GetComponents() } do
		if not finite(value) then return false end
	end
	return true
end

local function near(a: number, b: number): boolean
	return finite(a) and finite(b) and math.abs(a - b) <= TOLERANCE
end

local function sameFrame(a: CFrame, b: CFrame): boolean
	local first, second = { a:GetComponents() }, { b:GetComponents() }
	for index, value in first do
		if not near(value, second[index]) then return false end
	end
	return true
end

local function marker(mesh: MeshPart, name: string): Attachment
	local attachment = uniqueChild(mesh, name)
	assert(attachment:IsA("Attachment"), name .. " must be an Attachment directly under geometry_0")
	assert(finiteFrame(attachment.WorldCFrame), name .. " WorldCFrame is not finite")
	return attachment
end

local function record(instance: Instance, list: { Instance })
	if not seen[instance] then
		seen[instance] = true
		table.insert(list, instance)
		table.insert(recorded, instance)
	end
end

-- The only place in this module that reads AmmoTemplates.Specs: both the
-- master checks and the clone-dimension checks resolve their pins through it,
-- so a recalibrated class target needs no re-pinning here.
local function ammoSpec(templates: any, kind: string): any
	local spec = nil
	for _, candidate in templates.Specs do
		if candidate.Class == "Shotgun" and candidate.Kind == kind then
			assert(not spec, "duplicate Shotgun " .. kind .. " spec")
			spec = candidate
		end
	end
	assert(spec, "missing or duplicate Shotgun " .. kind .. " spec")
	return spec
end

local function ammoMaster(root: Instance, templates: any, kind: string, folderName: string, name: string, meshId: string): Model
	local spec = ammoSpec(templates, kind)
	assert(spec.Folder == folderName and spec.Name == name, "missing or incorrect Shotgun " .. kind .. " spec")
	local folder = uniqueChild(root, folderName)
	assert(folder:IsA("Folder"), folderName .. " must be a Folder")
	local model = uniqueChild(folder, name)
	assert(model:IsA("Model") and model:GetAttribute(templates.ModelReadyAttribute) == true, name .. " is not a ready Model")
	local mesh = meshIn(model)
	assert(mesh.MeshId == meshId, name .. " MeshId differs from the supplied shotgun asset")
	assert(finiteVector(mesh.MeshSize) and mesh.MeshSize.X > 0 and mesh.MeshSize.Y > 0 and mesh.MeshSize.Z > 0,
		name .. " native mesh geometry is missing or invalid")
	local stripe = uniqueChild(mesh, "AmmoClassStripe")
	assert(stripe:IsA("CylinderHandleAdornment") and stripe.Adornee == mesh, name .. " stripe is not ready")
	local size = model:GetExtentsSize()
	assert(finiteVector(size) and size.X > 0 and size.Y > 0 and size.Z > 0
		and math.abs(math.max(size.X, size.Y, size.Z) - spec.TargetLongest) <= templates.Tolerance,
		name .. " master extents are not ready")
	return model
end

local function run()
	assert(RunService:IsStudio() and RunService:IsRunning() and RunService:IsClient(),
		"run in the Studio Play CLIENT Command Bar, not Edit or Server")
	local player = Players.LocalPlayer
	assert(player and player.Character, "local player or character unavailable")
	assert(#Players:GetPlayers() == 1, "use a solo playtest to avoid confusing other players' effects with this test")
	local tool = uniqueChild(player.Character, GUN_NAME)
	assert(tool:IsA("Tool"), GUN_NAME .. " must be equipped as a Tool in the character")
	local gunMesh = meshIn(tool)
	assert(gunMesh.MeshId ~= "", "equipped gun has no MeshId")
	local muzzle = marker(gunMesh, "MuzzleAttachment")
	local eject = marker(gunMesh, "EjectAttachment")
	local sharedRoot = uniqueChild(ReplicatedStorage, "Shared")
	local configs = uniqueChild(sharedRoot, "Guns")
	local gunSetup = moduleAt(configs, "GunSetup")
	local root = uniqueChild(sharedRoot, "Ammunition")
	assert(root, "Ammunition unavailable")
	assert(root:IsA("Folder"), "Ammunition must be a Folder")
	local templates = moduleAt(root, "AmmoTemplates")
	local roundMaster = ammoMaster(root, templates, "LiveRound", "Live Round", "Shotgun Live Round", "rbxassetid://139776473021939")
	local casingMaster = ammoMaster(root, templates, "SpentCasing", "Spent Casing", "Shotgun Spent Casing", "rbxassetid://99832313627428")
	local sourceRound, sourceCasing = meshIn(roundMaster), meshIn(casingMaster)
	local playerScripts = uniqueChild(player, "PlayerScripts")
	local effects = uniqueChild(uniqueChild(playerScripts, "Client"), "Effects")
	local muzzleFX = moduleAt(effects, "MuzzleFX")
	assert(type(muzzleFX.GunFX) == "function", "MuzzleFX.GunFX unavailable")
	print(PREFIX .. "READY equipped " .. GUN_NAME .. ", mesh markers, shotgun ammo masters and client MuzzleFX")

	check("DoubleBarrelCoach registered gameplay config: Shotgun and Smokeless", function()
		local gameplay = moduleAt(uniqueChild(uniqueChild(configs, "Shotguns"), GUN_NAME), "GameplayConfig")
		local registry = moduleAt(configs, "WeaponRegistry")
		local actual = registry.GetByToolName(GUN_NAME)
		assert(actual and actual == gameplay, "registry does not resolve to this GameplayConfig")
		assert(actual.ToolName == GUN_NAME and actual.Id == "DoubleBarrelCoach", "wrong weapon identity")
		assert(actual.WeaponClass == "Shotgun", "WeaponClass is " .. tostring(actual.WeaponClass))
		assert(actual.PowderType == "Smokeless", "PowderType is " .. tostring(actual.PowderType))
	end)
	check("gun explicit texture reference", function() explicitTexture(gunMesh) end)
	check("live round is deliberately untextured", function()
		assert(sourceRound.TextureID == "", "live round has a texture although none is recorded on disk")
		assert(not surface(sourceRound) or surface(sourceRound).ColorMap == "", "live round has SurfaceAppearance artwork")
	end)
	print(PREFIX .. "Shotgun Spent Casing is untextured pending a shotgun casing texture asset id; appearance judged in the visual pass.")
	check("spent casing is deliberately untextured", function()
		assert(sourceCasing.TextureID == "", "casing has a texture although none is recorded on disk")
		assert(not surface(sourceCasing) or surface(sourceCasing).ColorMap == "", "casing has SurfaceAppearance artwork")
	end)
	local muzzleStatus, ejectStatus = gunSetup.GetAttachmentStatus(tool)
	for _, item in {
		{ Name = "MuzzleAttachment", Status = muzzleStatus },
		{ Name = "EjectAttachment", Status = ejectStatus },
	} do
		check(item.Name .. " calibration attestation", function()
			assert(type(item.Status) == "string", "attachment status unavailable")
			print(PREFIX .. item.Name .. ": " .. item.Status)
			assert(string.sub(item.Status, 1, 9) == "verified:", item.Status)
		end)
	end

	-- Record only model roots and top-level VFX parts; monitor through cleanup.
	connection = workspace.DescendantAdded:Connect(function(instance: Instance)
		local parent = instance.Parent
		if not parent then return end
		if parent.Name == "AmmoFX" and parent.Parent == workspace then
			if instance.Name == "Shotgun Live Round" then record(instance, rounds) end
			if instance.Name == "Shotgun Spent Casing" then record(instance, casings) end
		elseif parent == workspace then
			if instance.Name == "MuzzleFX" then record(instance, muzzles) end
			if instance.Name == "TracerStart" or instance.Name == "TracerEnd" then record(instance, tracers) end
		end
	end)

	local muzzleFrame, ejectFrame = muzzle.WorldCFrame, eject.WorldCFrame
	assert(finiteFrame(muzzleFrame) and finiteFrame(ejectFrame), "marker WorldCFrame became non-finite")
	local endpoint = muzzleFrame.Position + muzzleFrame.LookVector * SHOT_DISTANCE
	assert(finiteVector(endpoint), "synthetic endpoint is not finite")
	print(PREFIX .. "SYNTHETIC MuzzleFX.GunFX call; this is not shooting. Do not fire during observation.")
	invokedAt = os.clock()
	muzzleFX.GunFX({
		GunName = GUN_NAME,
		MuzzlePos = muzzleFrame.Position,
		MuzzleCFrame = muzzleFrame,
		EjectCFrame = ejectFrame,
		TracerEnd = endpoint,
		AmmoClass = "Shotgun",
		PowderType = "Smokeless",
	})
	task.wait(SPAWN_WAIT)

	check("one live round, one casing and one muzzle particle part observed", function()
		assert(#rounds == 1 and #casings == 1 and #muzzles == 1,
			string.format("observed %d rounds, %d casings, %d muzzle parts; other gun FX invalidate this test", #rounds, #casings, #muzzles))
		assert(rounds[1]:IsA("Model") and casings[1]:IsA("Model") and muzzles[1]:IsA("Part"), "unexpected effect instance class")
	end)
	check("muzzle part uses actual marker and Smokeless emitter setup", function()
		assert(#muzzles == 1 and muzzles[1]:IsA("Part"), "unique muzzle part unavailable")
		local part = muzzles[1] :: Part
		assert(sameFrame(part.CFrame, muzzleFrame), "muzzle part does not match marker WorldCFrame")
		local origin = uniqueChild(part, "MuzzleOrigin")
		assert(origin:IsA("Attachment"), "MuzzleOrigin is not an Attachment")
		local textures: { [string]: boolean } = {}
		local count = 0
		for _, child in origin:GetChildren() do
			if child:IsA("ParticleEmitter") then count += 1; textures[child.Texture] = true end
		end
		assert(count == 2 and textures["rbxasset://textures/particles/fire_main.dds"]
			and textures["rbxasset://textures/particles/smoke_main.dds"]
			and not textures["rbxasset://textures/particles/sparkles_main.dds"], "Smokeless emitter setup differs")
	end)
	check("round and casing mesh IDs and source appearance preserved", function()
		assert(#rounds == 1 and #casings == 1 and rounds[1]:IsA("Model") and casings[1]:IsA("Model"), "unique ammo models unavailable")
		assert(sourceRound.TextureID == "", "live round has a texture although none is recorded on disk")
		compareAppearance(meshIn(rounds[1]), sourceRound)
		compareAppearance(meshIn(casings[1]), sourceCasing)
	end)
	check("diagnostic stripes do not cover the shotgun surfaces", function()
		assert(#rounds == 1 and #casings == 1, "unique ammo models unavailable")
		for _, model in { rounds[1], casings[1] } do
			local stripe = uniqueChild(meshIn(model), "AmmoClassStripe")
			assert(stripe:IsA("CylinderHandleAdornment") and not stripe.Visible, "shot clone stripe is visible")
		end
	end)
	check("clone dimensions match calibrated shotgun masters", function()
		assert(#rounds == 1 and #casings == 1 and rounds[1]:IsA("Model") and casings[1]:IsA("Model"), "unique ammo models unavailable")
		local r, c = meshIn(rounds[1]).Size, meshIn(casings[1]).Size
		-- The shotgun masters' long axis has not been visually verified, so the
		-- dimension check stays axis-agnostic and pins each clone to its master.
		local roundSpec = ammoSpec(templates, "LiveRound")
		local casingSpec = ammoSpec(templates, "SpentCasing")
		assert(near(math.max(r.X, r.Y, r.Z), roundSpec.TargetLongest), "live round clone's longest extent differs from its AmmoTemplates spec")
		assert(near(math.max(c.X, c.Y, c.Z), casingSpec.TargetLongest), "casing clone's longest extent differs from its AmmoTemplates spec")
		assert(r == sourceRound.Size, "live round clone dimensions differ from the shotgun master")
		assert(c == sourceCasing.Size, "casing clone dimensions differ from the shotgun master")
	end)
	check("casing remains anchored with finite world position after motion", function()
		assert(#casings == 1 and casings[1]:IsA("Model") and casings[1]:IsDescendantOf(workspace), "unique casing unavailable")
		local casing = casings[1] :: Model
		local mesh = meshIn(casing)
		assert(mesh.Anchored and finiteVector(mesh.Position) and finiteFrame(casing:GetPivot()), "casing is unanchored or its world position is non-finite")
		print(PREFIX .. "Casing position after motion: " .. tostring(mesh.Position) .. "; no ground-contact assertion was made.")
	end)
end

local ok, err = xpcall(run, debug.traceback)
if not ok then
	blockers += 1
	table.insert(blockerNames, "integration setup or execution")
	warn(PREFIX .. "BLOCKER integration setup or execution: " .. tostring(err))
end

-- Let the actual effects clean themselves up even on error; never destroy
-- name-matched instances that could belong to someone else's work.
if invokedAt then
	local remaining = OBSERVE_SECONDS - (os.clock() - invokedAt)
	if remaining > 0 then task.wait(remaining) end
end
if connection then connection:Disconnect() end

if invokedAt then
	check("final observed effect counts", function()
		assert(#rounds == 1 and #casings == 1 and #muzzles == 1,
			string.format("observed %d rounds, %d casings, %d muzzle parts; concurrent FX invalidate this test", #rounds, #casings, #muzzles))
	end)
	check("recorded effects cleaned up after more than four seconds", function()
		assert(os.clock() - (invokedAt :: number) > 4, "observation interval was too short")
		assert(#recorded > 0, "no effects were recorded")
		for _, instance in recorded do
			assert(not instance:IsDescendantOf(workspace), instance.Name .. " still remains in Workspace")
		end
	end)
end

print(string.format(PREFIX .. "SUMMARY: %d passed, %d blocker(s).", passed, blockers))
for _, name in blockerNames do warn(PREFIX .. "SUMMARY BLOCKER: " .. name) end
print(PREFIX .. "Synthetic client integration only: no real input, server/remote path, visual appearance, barrel fit, marker alignment or ground contact was verified.")
print(PREFIX .. "A separate real-input playtest and visual calibration are still required; concurrent gun effects invalidate these counts.")
end

return { Run = Run }
