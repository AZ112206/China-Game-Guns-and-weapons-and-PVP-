--!strict
-- Studio Command-Bar verification module. Do not paste - require and run it:
--   Client file:   client Command Bar, Play (Client), with the gun equipped: require(game.ReplicatedStorage.Shared.Verification.WallTest.VerifyWallBlockFX).Run()
-- Run once per gun. This synthesizes MuzzleFX.GunFX toward a temporary wall; it
-- does NOT shoot or exercise real input, server validation, or the RemoteEvent.
-- It creates and removes a temporary wall part; do not fire other FX during the test.

local function Run(): ()
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local PREFIX = "[WallBlockFX Verify] "
local WALL_DISTANCE = 12 -- studs from the muzzle to the wall's front face
local WALL_SIZE = Vector3.new(24, 12, 1)
local WALL_NAME = "WallBlockVerifyWall"
local SPAWN_WAIT = 0.4
-- The live round now keeps its post-impact presentation after the hit: it
-- falls, tumbles and rolls for ROUND_ROLL_LIFETIME (5 s in AmmoFX) after a
-- flight of ~0.04 s, so observation must outlast the casing (~4 s) and the
-- round (~5.05 s) alike.
local OBSERVE_SECONDS = 6.2
-- A tiny slack for the round's center pivot versus its nose: the pivot stops
-- exactly at TracerEnd on the surface, but the mesh may extend a hair past it.
local CROSS_SLACK = 0.35
local SETTLE_SPEED = 0.05 -- studs/second below which a moving clone counts as still
local FELL_MIN_DROP = 0.2 -- studs the round must drop below the hit point (it fell down)
local LEFT_IMPACT_MIN = 0.1 -- studs the round must travel away from the hit point

local passed, blockers = 0, 0
local blockerNames: { string } = {}
local rounds: { Instance } = {}
local casings: { Instance } = {}
local impacts: { Instance } = {}
local seen: { [Instance]: boolean } = {}
local maxRoundDepth = -math.huge
local maxCasingDepth = -math.huge
local casingSamples: { { number, Vector3 } } = {}
local roundSamples: { { number, Vector3 } } = {}
-- Held as a Run() local so the xpcall handler can remove the wall even when an
-- assert aborts before run()'s own cleanup at the end.
local wall: Part? = nil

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
			if found then
				error("duplicate " .. name .. " under " .. parent:GetFullName())
			end
			found = child
		end
	end
	if not found then
		error("missing " .. name .. " under " .. parent:GetFullName())
	end
	return found :: Instance
end

local function moduleAt(parent: Instance, name: string): any
	local module = uniqueChild(parent, name)
	assert(module:IsA("ModuleScript"), name .. " must be a ModuleScript")
	return require(module)
end

local function record(instance: Instance, list: { Instance })
	if not seen[instance] then
		seen[instance] = true
		table.insert(list, instance)
	end
end

local function meshIn(container: Instance): MeshPart
	local mesh = uniqueChild(container, "geometry_0")
	assert(mesh:IsA("MeshPart"), container:GetFullName() .. ".geometry_0 must be a MeshPart")
	return mesh
end

local run = function()
	assert(RunService:IsStudio() and RunService:IsRunning() and RunService:IsClient(),
		"run in the Studio Play CLIENT Command Bar, not Edit or Server")
	local player = Players.LocalPlayer
	assert(player and player.Character, "local player or character unavailable")
	assert(#Players:GetPlayers() == 1, "use a solo playtest to avoid confusing other players' effects with this test")

	local configs = uniqueChild(uniqueChild(ReplicatedStorage, "Shared"), "Guns")
	local registry = moduleAt(configs, "WeaponRegistry")
	local playerScripts = uniqueChild(player, "PlayerScripts")
	local muzzleFX = moduleAt(uniqueChild(uniqueChild(playerScripts, "Client"), "Effects"), "MuzzleFX")
	assert(type(muzzleFX.GunFX) == "function", "MuzzleFX.GunFX unavailable")

	-- Identify the equipped registered gun and its ammo class and powder.
	local gunName: string? = nil
	local ammoClass: string? = nil
	local powder: string? = nil
	for _, child in player.Character:GetChildren() do
		if child:IsA("Tool") and registry.GetByToolName(child.Name) then
			local config = registry.GetByToolName(child.Name)
			gunName = child.Name
			ammoClass = config.WeaponClass
			powder = config.PowderType
			break
		end
	end
	assert(gunName, "equip one of the twelve registered guns before running")
	local tool = uniqueChild(player.Character, gunName :: string)
	local gunMesh = meshIn(tool)
	local muzzle = uniqueChild(gunMesh, "MuzzleAttachment")
	assert(muzzle:IsA("Attachment"), "MuzzleAttachment must be an Attachment")
	local eject = uniqueChild(gunMesh, "EjectAttachment")
	assert(eject:IsA("Attachment"), "EjectAttachment must be an Attachment")
	print(PREFIX .. "READY equipped " .. gunName .. ", class " .. (ammoClass :: string) .. ", powder " .. (powder :: string))

	local muzzleFrame = muzzle.WorldCFrame
	local ejectFrame = eject.WorldCFrame
	local look = muzzleFrame.LookVector
	local origin = muzzleFrame.Position

	-- Build the temporary wall with its front face exactly WALL_DISTANCE ahead.
	local localWall = Instance.new("Part")
	wall = localWall -- also recorded for the abort handler below
	local wall = localWall
	wall.Name = WALL_NAME
	localWall.Anchored = true
	localWall.CanCollide = true
	localWall.Material = Enum.Material.DiamondPlate
	localWall.Size = WALL_SIZE
	localWall.CFrame = CFrame.lookAt(origin + look * (WALL_DISTANCE + WALL_SIZE.Z / 2), origin)
	localWall.Parent = workspace

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	-- The wall is the target of this ray; only the shooter is excluded.
	params.FilterDescendantsInstances = { player.Character }
	local rayHit: RaycastResult? = workspace:Raycast(origin, look * 500, params)
	assert(rayHit, "the muzzle's line does not reach the wall; stand clear of obstacles and rerun")
	local hitPart = rayHit.Instance
	assert(hitPart == wall or hitPart:IsDescendantOf(wall), "the muzzle's line hits "
		.. hitPart:GetFullName() .. ", not the wall; the gun's muzzle view is blocked - rerun after clearing it")
	local tracerEnd = rayHit.Position

	local watchFor = function(instance)
		local parent = instance.Parent
		if not parent then return end
		if parent.Name == "AmmoFX" and parent.Parent == workspace then
			if string.match(instance.Name, "Live Round$") then
				record(instance, rounds)
			end
			if string.match(instance.Name, "Spent Casing$") then
				record(instance, casings)
			end
		elseif parent == workspace then
			if instance.Name == "ImpactFX" then
				record(instance, impacts)
			end
		end
	end
	local added = workspace.DescendantAdded:Connect(watchFor)

	local monitor = function()
		for _, round in rounds do
			if not round.Parent then continue end
			local pivot = round:GetPivot().Position
			local depth = (pivot - origin):Dot(look)
			if depth > maxRoundDepth then maxRoundDepth = depth end
			table.insert(roundSamples, { os.clock(), pivot })
		end
		for _, casing in casings do
			if not casing.Parent then continue end
			local pivot = casing:GetPivot().Position
			local depth = (pivot - origin):Dot(look)
			if depth > maxCasingDepth then maxCasingDepth = depth end
			table.insert(casingSamples, { os.clock(), pivot })
		end
	end
	local heartbeat = RunService.Heartbeat:Connect(monitor)

	local payload = {
		GunName = gunName,
		MuzzlePos = origin,
		MuzzleCFrame = muzzleFrame,
		EjectCFrame = ejectFrame,
		TracerEnd = tracerEnd,
		AmmoClass = ammoClass,
		PowderType = powder,
		ImpactPos = tracerEnd,
		HitType = "Metal",
	}
	print(PREFIX .. "SYNTHETIC MuzzleFX.GunFX call at the wall; this is not shooting.")
	local invokedAt = os.clock()
	muzzleFX.GunFX(payload)
	task.wait(SPAWN_WAIT)

	check("one live round, one casing and one impact part observed", function()
		assert(#rounds == 1 and #casings == 1 and #impacts == 1,
			string.format("observed %d rounds, %d casings, %d impact parts; other FX invalidate this test",
				#rounds, #casings, #impacts))
	end)
	check("impact puff anchored at the wall hit point", function()
		assert(#impacts == 1, "unique impact part unavailable")
		local part = impacts[1] :: Instance
		local distance = (part:GetPivot().Position - tracerEnd).Magnitude
		assert(distance < 1.5, "impact part is " .. tostring(distance) .. " studs away from the wall hit point")
	end)
	check("live round and casing never crossed the wall's front face", function()
		assert(maxRoundDepth ~= -math.huge, "no live round was observed in flight")
		assert(maxRoundDepth <= WALL_DISTANCE + CROSS_SLACK,
			string.format("round reached %.3f studs, wall face is at %.3f", maxRoundDepth, WALL_DISTANCE))
		assert(maxCasingDepth ~= -math.huge, "no casing was observed")
		assert(maxCasingDepth <= WALL_DISTANCE + CROSS_SLACK,
			string.format("casing reached %.3f studs, wall face is at %.3f", maxCasingDepth, WALL_DISTANCE))
		print(string.format(PREFIX .. "max depths: round %.3f, casing %.3f, face %.3f",
			maxRoundDepth, maxCasingDepth, WALL_DISTANCE))
	end)

	-- Keep monitoring while the casing finishes its bounce-and-roll and the
	-- live round does the same after its impact, past both lifetimes.
	local remaining = OBSERVE_SECONDS - (os.clock() - invokedAt)
	if remaining > 0 then task.wait(remaining) end
	heartbeat:Disconnect()
	added:Disconnect()

	check("casing moved away from the eject point", function()
		assert(#casingSamples >= 2, "no casing samples were recorded")
		local first = casingSamples[1][2]
		local moved = 0
		for _, sample in casingSamples do
			moved = math.max(moved, (sample[2] - first).Magnitude)
		end
		assert(moved > 0.05, "the casing barely moved; bounce-and-roll did not run")
		print(PREFIX .. string.format("casing travel: %.3f studs across %d samples", moved, #casingSamples))
	end)
	check("casing settled before the observation window closed", function()
		assert(#casingSamples >= 4, "too few casing samples")
		-- The last samples must be effectively motionless, spacing of >0.6 s.
		local cutoff = casingSamples[#casingSamples][1] - 0.6
		local latest: { { number, Vector3 } } = {}
		for _, sample in casingSamples do
			if sample[1] >= cutoff then table.insert(latest, sample) end
		end
		assert(#latest >= 3, "not enough settling samples near the end")
		local reference = latest[1][2]
		for _, sample in latest do
			assert((sample[2] - reference).Magnitude <= SETTLE_SPEED * 0.6 + 0.01,
				"the casing was still moving; it never settled")
		end
	end)
	check("live round fell down and rolled away after the wall impact", function()
		assert(#roundSamples >= 4, "no live-round samples were recorded")
		-- Judge only the post-impact samples: anything near/at the wall face
		-- after the first contact proves the fall and the roll away from it;
		-- including the flight samples would satisfy the travel bound for free.
		local near: { { number, Vector3 } } = {}
		local lowestY = math.huge
		for _, sample in roundSamples do
			if (sample[2] - origin):Dot(look) >= WALL_DISTANCE - 1 then
				table.insert(near, sample)
			end
			lowestY = math.min(lowestY, sample[2].Y)
		end
		-- It must fall below the hit point and travel away from it while rolling.
		assert(tracerEnd.Y - lowestY >= FELL_MIN_DROP,
			string.format("the round dropped only %.3f studs below the hit point; it did not fall",
				tracerEnd.Y - lowestY))
		assert(#near >= 1, "no samples were taken near the impact; rerun")
		local leftImpact = 0
		for _, sample in near do
			leftImpact = math.max(leftImpact, (sample[2] - tracerEnd).Magnitude)
		end
		assert(leftImpact >= LEFT_IMPACT_MIN,
			string.format("the round travelled only %.3f studs from the hit point; it did not roll away",
				leftImpact))
		print(PREFIX .. string.format("round post-hit: fell %.3f, moved %.3f studs (%d near-impact samples)",
			tracerEnd.Y - lowestY, leftImpact, #near))
	end)
	check("live round settled after its post-impact roll", function()
		assert(#roundSamples >= 4, "too few round samples")
		-- The round's roll is cleaned up by Debris at ~5 s; judge the trailing
		-- 0.6 s of its life the same way as the casing's.
		local cutoff = roundSamples[#roundSamples][1] - 0.6
		local latest: { { number, Vector3 } } = {}
		for _, sample in roundSamples do
			if sample[1] >= cutoff then table.insert(latest, sample) end
		end
		assert(#latest >= 3, "not enough settling samples near the end")
		local reference = latest[1][2]
		for _, sample in latest do
			assert((sample[2] - reference).Magnitude <= SETTLE_SPEED * 0.6 + 0.01,
				"the round was still moving; it never settled")
		end
	end)

	-- Remove the temporary wall; recorded effects clean themselves up via Debris.
	if wall.Parent then wall:Destroy() end
end

local ok, err = xpcall(run, debug.traceback)
if not ok then
	blockers += 1
	table.insert(blockerNames, "integration setup or execution")
	warn(PREFIX .. "BLOCKER integration setup or execution: " .. tostring(err))
	-- Never leave the temporary wall behind on an abort: the next run's raycast
	-- would find the stale wall and its diagnostics would blame the wrong part.
	if wall and wall.Parent then
		wall:Destroy()
	end
end

print(string.format(PREFIX .. "SUMMARY: %d passed, %d blocker(s).", passed, blockers))
for _, name in blockerNames do warn(PREFIX .. "SUMMARY BLOCKER: " .. name) end
print(PREFIX .. "Synthetic wall test only: no real input, server/remote path, or visual appearance verified.")
print(PREFIX .. "A separate real-input playtest at the wall remains required; concurrent FX invalidate these counts.")
end

return { Run = Run }
