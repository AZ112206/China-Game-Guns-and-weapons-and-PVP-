--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local GunSetup = require(ReplicatedStorage.Shared.Guns.GunSetup)
local WeaponRegistry = require(ReplicatedStorage.Shared.Guns.WeaponRegistry)
local AmmoTemplates = require(ReplicatedStorage.Shared.Ammunition.AmmoTemplates)
local GunAttachmentAudit = require(ReplicatedStorage.Shared.Guns.GunAttachmentAudit)

local PICKUP_DISTANCE = 8
local PICKUP_HOLD_SECONDS = 0.8
local DROP_COOLDOWN = 0.5
local DROP_HOVER = 1.3
-- Starter rack: place-file pickups (Workspace.GunPickups) keep their spots;
-- every registered gun they leave out takes the next slot on this row instead,
-- so rifles and shotguns are always pickable like the pistols.
local RACK_ORIGIN = Vector3.new(-12, 0, -10)
local RACK_SPACING = 4

local templates = Instance.new("Folder")
templates.Name = "GunTemplates"
local livePickups = Instance.new("Folder")
livePickups.Name = "GunPickupsLive"
local lastDrop: { [Player]: number } = {}
local lastShot: { [Player]: number } = {}
local fxRemote: RemoteEvent? = nil
local buyAmmoRemote: RemoteEvent? = nil

local GunService = {}

local function aliveParts(player: Player): (Model?, BasePart?)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if character and root and root:IsA("BasePart") and humanoid and humanoid.Health > 0 then
		return character, root
	end
	return nil, nil
end

local function holdsGun(player: Player, gunName: string): boolean
	local backpack = player:FindFirstChildOfClass("Backpack")
	return (backpack ~= nil and backpack:FindFirstChild(gunName) ~= nil)
		or (player.Character ~= nil and player.Character:FindFirstChild(gunName) ~= nil)
end

-- Whether the player owns any gun of the given class (Pistol/Rifle/Shotgun).
local function ownsGunOfClass(player: Player, ammoClass: string): boolean
	local function matches(tool: Instance): boolean
		return tool:IsA("Tool")
			and tool:GetAttribute("IsGun") == true
			and tool:GetAttribute("GunClass") == ammoClass
	end
	local backpack = player:FindFirstChildOfClass("Backpack")
	if backpack then
		for _, tool in backpack:GetChildren() do
			if matches(tool) then
				return true
			end
		end
	end
	if player.Character then
		for _, tool in player.Character:GetChildren() do
			if matches(tool) then
				return true
			end
		end
	end
	return false
end

-- Weapon config lookup: the 12 registered weapons keyed by Studio tool name.
local function findConfig(gunName: string): any
	return WeaponRegistry.GetByToolName(gunName)
end

-- Impact surface class for the FX payload, from the material the ray landed on.
local function materialHitType(material: Enum.Material): string?
	if material == Enum.Material.Ground
		or material == Enum.Material.Slate
		or material == Enum.Material.Grass
		or material == Enum.Material.Sand
		or material == Enum.Material.Rock
		or material == Enum.Material.Concrete
		or material == Enum.Material.Brick
		or material == Enum.Material.Pebble
		or material == Enum.Material.Basalt
		or material == Enum.Material.Limestone
		or material == Enum.Material.Pavement then
		return "Dust"
	elseif material == Enum.Material.Wood
		or material == Enum.Material.WoodPlanks then
		return "Wood"
	elseif material == Enum.Material.Metal
		or material == Enum.Material.CorrodedMetal
		or material == Enum.Material.DiamondPlate
		or material == Enum.Material.Foil then
		return "Metal"
	end
	return nil
end

-- A shot request from the client: the aim point is where its indicator points,
-- and isAiming tells the server which spread cone to apply. The server
-- re-checks everything, applies per-pellet damage itself, and broadcasts one
-- FX payload to every client through the GunFX remote.
local function onFireGun(player: Player, aimPoint: Vector3, isAiming: boolean?, requestedTool: Tool?, shotId: number?)
	if typeof(aimPoint) ~= "Vector3" then
		return
	end
	local character = player.Character
	if not character then
		return
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local tool = character:FindFirstChildOfClass("Tool")
	if not (humanoid and humanoid.Health > 0 and tool and tool:GetAttribute("IsGun")) then
		return
	end
	if requestedTool ~= tool or typeof(shotId) ~= "number" or shotId % 1 ~= 0 or shotId < 1 then
		return
	end
	local config = findConfig(tool.Name)
	if not config then
		warn("[GunService] Gun " .. tool.Name .. ": missing weapon config")
		return
	end

	local now = os.clock()
	-- Configs carry FireRateRPM; shots-per-second keeps the old gate shape.
	local fireRatePerSecond = (config.FireRateRPM or 60) / 60
	local cooldown = 1 / math.max(fireRatePerSecond, 0.1)
	if now - (lastShot[player] or 0) < cooldown * 0.8 then
		return
	end
	local mesh = tool:FindFirstChild("geometry_0")
	if not (mesh and mesh:IsA("MeshPart")) then
		warn("[GunService] Gun " .. tool.Name .. ": missing geometry_0 MeshPart")
		return
	end

	-- Never invent a firing origin when the muzzle marker is missing.
	local meshMuzzle = mesh:FindFirstChild("MuzzleAttachment")
	if not (meshMuzzle and meshMuzzle:IsA("Attachment")) then
		warn("[GunService] Gun " .. tool.Name .. ": missing MuzzleAttachment on " .. mesh:GetFullName())
		return
	end
	local muzzleCFrame = meshMuzzle.WorldCFrame
	local muzzle = muzzleCFrame.Position

	local ejectCFrame: CFrame? = nil
	local meshEject = mesh:FindFirstChild("EjectAttachment")
	if meshEject and meshEject:IsA("Attachment") then
		ejectCFrame = meshEject.WorldCFrame
	else
		warn("[GunService] Gun " .. tool.Name .. ": missing EjectAttachment on " .. mesh:GetFullName())
	end

	local direction = aimPoint - muzzle
	if direction.Magnitude < 0.5 then
		return
	end
	lastShot[player] = now

	local pellets = math.max(1, config.Pellets or 1)
	local bodyBase = config.BodyDamage or 20
	local perBody = bodyBase / pellets
	local perHead = (config.HeadshotDamage or bodyBase) / pellets

	local spreadDeg = if isAiming == true then (config.AimSpreadDeg or 1) else (config.HipSpreadDeg or 3)
	local maxAngle = math.rad(spreadDeg / 2)

	local range = config.Range or 220
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character }

	-- First-pellet ray doubles as the visual tracer, so remember what it did.
	local firstHitPos: Vector3? = nil
	local firstVictimModel: Model? = nil
	local firstHitType: string? = nil
	local tracerEnd: Vector3? = nil

	for pellet = 1, pellets do
		-- Cone jitter: two small sqrt-ish rotations off the true aim direction.
		local deviation = maxAngle * (math.random() ^ 0.7)
		local pitch = if math.random() < 0.5 then deviation else -deviation
		local yawDeviation = maxAngle * (math.random() ^ 0.7)
		local yaw = if math.random() < 0.5 then yawDeviation else -yawDeviation
		local dir = (CFrame.new(Vector3.zero, direction.Unit) * CFrame.Angles(pitch, yaw, 0))
			:VectorToWorldSpace(-Vector3.zAxis)

		local hit = Workspace:Raycast(muzzle, dir * range, params)
		if pellet == 1 then
			tracerEnd = if hit then hit.Position else muzzle + dir * range
		end
		if hit then
			local victimModel = hit.Instance:FindFirstAncestorOfClass("Model")
			local isHead = hit.Instance.Name == "Head"
				or (victimModel ~= nil and victimModel:FindFirstChild("Head") == hit.Instance)
			local victim = victimModel and victimModel:FindFirstChildOfClass("Humanoid")
			if victim and victim.Health > 0 then
				victim:TakeDamage(if isHead then perHead else perBody)
				if firstHitPos == nil then
					firstVictimModel = victimModel
				end
			end
			if firstHitPos == nil then
				firstHitPos = hit.Position
				firstHitType = if victim and victim.Health > 0 then "Character" else materialHitType(hit.Material)
			end
		end
	end

	local payload: { [string]: any } = {
		GunName = tool.Name,
		ShooterUserId = player.UserId,
		ShotId = shotId,
		MuzzlePos = muzzle,
		MuzzleCFrame = muzzleCFrame,
		EjectCFrame = ejectCFrame,
		TracerEnd = tracerEnd,
		ImpactPos = firstHitPos,
		HitType = firstHitType,
		PowderType = config.PowderType or "Smokeless",
	}
	local weaponClass: any = config.WeaponClass
	if weaponClass == "Pistol" or weaponClass == "Rifle" or weaponClass == "Shotgun" then
		payload.AmmoClass = weaponClass
	else
		warn("[GunService] Missing or invalid WeaponClass "
			.. tostring(weaponClass)
			.. " on tool "
			.. tool.Name
			.. "; skipping Live Round / Spent Casing FX")
	end
	if firstVictimModel then
		payload.HitType = "Character"
		payload.VictimName = firstVictimModel.Name
	end
	if fxRemote then
		fxRemote:FireAllClients(payload)
	end
end

-- Ammo purchase: the client shows a confirm dialog and, on Yes, sends the shop
-- box's class + quantity. The server verifies ownership of a matching gun and
-- returns granted (true) or denied (false) to that one client.
local function onBuyAmmo(player: Player, ammoClass: string, quantity: number)
	if typeof(ammoClass) ~= "string" or typeof(quantity) ~= "number" then
		return
	end
	if ammoClass ~= "Pistol" and ammoClass ~= "Rifle" and ammoClass ~= "Shotgun" then
		return
	end
	if quantity < 1 or quantity > 1000 or quantity % 1 ~= 0 then
		return
	end
	if buyAmmoRemote then
		buyAmmoRemote:FireClient(player, ownsGunOfClass(player, ammoClass), ammoClass, quantity)
	end
end

-- Builds a floating display copy of a gun; the Tool itself is only handed out on pickup.
local function spawnPickup(gunName: string, handleCFrame: CFrame): boolean
	local template = templates:FindFirstChild(gunName)
	if not (template and template:IsA("Tool")) then
		return false
	end
	local handle = template:FindFirstChild("Handle")
	local source = template:FindFirstChild("geometry_0")
	if not (handle and handle:IsA("BasePart") and source and source:IsA("MeshPart")) then
		return false
	end

	local mesh = source:Clone()
	mesh.CFrame = handleCFrame * handle.CFrame:ToObjectSpace(source.CFrame)
	mesh.Anchored = true
	mesh.CanCollide = false
	mesh.CanTouch = false

	local model = Instance.new("Model")
	model.Name = gunName .. " Pickup"
	mesh.Parent = model
	model.PrimaryPart = mesh

	local gunClass = template:GetAttribute("GunClass")
	local prompt = Instance.new("ProximityPrompt")
	prompt.ObjectText = gunName
	prompt.ActionText = "Pick Up"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.HoldDuration = PICKUP_HOLD_SECONDS
	prompt.MaxActivationDistance = PICKUP_DISTANCE
	prompt.RequiresLineOfSight = false
	prompt.Style = Enum.ProximityPromptStyle.Custom
	prompt:SetAttribute("GunName", gunName)
	prompt:SetAttribute("GunClass", gunClass)
	prompt.Parent = mesh

	prompt.Triggered:Connect(function(player)
		local _, root = aliveParts(player)
		local backpack = player:FindFirstChildOfClass("Backpack")
		if not (root and backpack) or model.Parent == nil or holdsGun(player, gunName) then
			return
		end
		-- Slack over the prompt range covers latency between the client prompt and this check.
		if (root.Position - mesh.Position).Magnitude > PICKUP_DISTANCE + 6 then
			return
		end
		model:Destroy()
		template:Clone().Parent = backpack
	end)

	model.Parent = livePickups
	return true
end

local function dropEquippedGun(player: Player)
	local now = os.clock()
	if now - (lastDrop[player] or 0) < DROP_COOLDOWN then
		return
	end
	local character, root = aliveParts(player)
	if not character or not root then
		return
	end
	local tool = character:FindFirstChildOfClass("Tool")
	if not tool or not tool:GetAttribute("IsGun") then
		return
	end

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character, livePickups }
	local origin = (root.CFrame * CFrame.new(0, 0, -3)).Position
	local hit = Workspace:Raycast(origin, Vector3.new(0, -12, 0), params)
	local ground = if hit then hit.Position else origin - Vector3.new(0, 2.5, 0)

	local yaw = math.rad(root.Orientation.Y)
	if spawnPickup(tool.Name, CFrame.new(ground + Vector3.new(0, DROP_HOVER, 0)) * CFrame.Angles(0, yaw, 0)) then
		lastDrop[player] = now
		tool:Destroy()
	end
end

-- One starter-rack slot: a downward ground probe from well above, the same
-- pattern as dropEquippedGun, landing the pickup DROP_HOVER above the floor.
-- Spawns are excluded so the probe always reads the real floor, never a
-- neighbouring pickup's hover shell, even with unusual template geometry.
local function rackSlotCFrame(slotOrigin: Vector3): CFrame
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { livePickups }
	local probe = Workspace:Raycast(slotOrigin + Vector3.new(0, 24, 0), Vector3.new(0, -48, 0), params)
	local groundY = if probe then probe.Position.Y else slotOrigin.Y
	return CFrame.new(slotOrigin.X, groundY + DROP_HOVER, slotOrigin.Z)
end

-- After the place-file pickups are handled, spawn every missing registered gun
-- onto the starter rack so rifles and shotguns are always present with the
-- pistols. Templates persist in ServerStorage.GunTemplates across sessions;
-- a gun without one needs a single manual placement in Workspace.GunPickups.
local function spawnMissingGunsOnRack(): ()
	-- A pickup counts as present if it lives in ANY pickup folder: the fresh
	-- live folder, a leftover saved "GunPickupsLive", or the source folder.
	local function pickupPresent(toolName: string): boolean
		for _, folder in Workspace:GetChildren() do
			if folder:IsA("Folder") and (folder.Name == "GunPickups" or folder.Name == "GunPickupsLive") then
				for _, existing in folder:GetChildren() do
					if existing:IsA("Model") and existing.Name == toolName .. " Pickup" then
						return true
					end
				end
			end
		end
		return false
	end

	local rackSpawned: { string } = {}
	local nextSlot = RACK_ORIGIN
	for _, config in WeaponRegistry.All do
		if pickupPresent(config.ToolName) then
			continue
		end
		if not templates:FindFirstChild(config.ToolName) then
			warn("[GunService] Starter rack: no template for " .. config.ToolName
				.. "; place its pickup once in Workspace.GunPickups and rerun to adopt it")
		elseif spawnPickup(config.ToolName, rackSlotCFrame(nextSlot) * CFrame.Angles(0, math.rad(90), 0)) then
			table.insert(rackSpawned, config.DisplayName)
		else
			warn("[GunService] Starter rack: " .. config.ToolName
				.. " template is unusable; place its pickup once in Workspace.GunPickups and rerun")
		end
		nextSlot += Vector3.new(RACK_SPACING, 0, 0)
	end
	if #rackSpawned > 0 then
		print(string.format("[GunService] Starter rack: spawned %d gun(s) near (x=%.1f, z=%.1f, spacing %.1f): ",
			#rackSpawned, RACK_ORIGIN.X, RACK_ORIGIN.Z, RACK_SPACING) .. table.concat(rackSpawned, ", "))
	end
end

-- Dying would otherwise delete carried guns for good, so they fall as pickups.
local function dropOnDeath(player: Player, character: Model)
	local humanoid = character:WaitForChild("Humanoid", 10)
	local root = character:WaitForChild("HumanoidRootPart", 10)
	if not (humanoid and humanoid:IsA("Humanoid") and root and root:IsA("BasePart")) then
		return
	end
	humanoid.Died:Connect(function()
		local backpack = player:FindFirstChildOfClass("Backpack")
		local carried: { Instance } = character:GetChildren()
		if backpack then
			table.move(backpack:GetChildren(), 1, #backpack:GetChildren(), #carried + 1, carried)
		end
		local dropped = 0
		for _, item in carried do
			if item:IsA("Tool") and item:GetAttribute("IsGun") then
				dropped += 1
				local fan = CFrame.Angles(0, dropped * 1.3, 0) * CFrame.new(0, 0, -2)
				spawnPickup(item.Name, CFrame.new(root.Position + fan.Position))
			end
		end
	end)
end

function GunService.Start()
	-- Complete scaling before clients can fire or receive the GunFX remote.
	AmmoTemplates.Initialize()
	GunAttachmentAudit.Start()
	local source = Workspace:FindFirstChild("GunPickups")
	templates.Parent = ServerStorage
	livePickups.Parent = Workspace

	local remotes = Instance.new("Folder")
	remotes.Name = "GunRemotes"
	local dropRemote = Instance.new("RemoteEvent")
	dropRemote.Name = "DropGun"
	dropRemote.Parent = remotes
	local fireRemote = Instance.new("RemoteEvent")
	fireRemote.Name = "FireGun"
	fireRemote.Parent = remotes
	local gunFxRemote = Instance.new("RemoteEvent")
	gunFxRemote.Name = "GunFX"
	gunFxRemote.Parent = remotes
	remotes.Parent = ReplicatedStorage
	dropRemote.OnServerEvent:Connect(dropEquippedGun)
	fireRemote.OnServerEvent:Connect(onFireGun)
	fxRemote = gunFxRemote

	local buyRemote = Instance.new("RemoteEvent")
	buyRemote.Name = "BuyAmmo"
	buyRemote.Parent = remotes
	buyRemote.OnServerEvent:Connect(onBuyAmmo)
	buyAmmoRemote = buyRemote

	if source then
		for _, tool in source:GetChildren() do
			local handle = tool:FindFirstChild("Handle")
			if tool:IsA("Tool") and handle and handle:IsA("BasePart") then
				local gunName = string.gsub(tool.Name, " Pickup$", "")
				local origin = handle.CFrame
				local template = tool:Clone()
				template.Name = gunName
				GunSetup.Prepare(template)
				template.Parent = templates
				tool:Destroy()
				spawnPickup(gunName, origin)
			end
		end
	end

	-- Then fill the gaps: any registered gun the place file lacks joins the
	-- starter rack, so rifles and shotguns spawn beside the pistols.
	spawnMissingGunsOnRack()

	local function track(player: Player)
		player.CharacterAdded:Connect(function(character)
			dropOnDeath(player, character)
		end)
		if player.Character then
			task.spawn(dropOnDeath, player, player.Character)
		end
	end
	Players.PlayerAdded:Connect(track)
	for _, player in Players:GetPlayers() do
		track(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		lastDrop[player] = nil
		lastShot[player] = nil
	end)
end

return GunService
