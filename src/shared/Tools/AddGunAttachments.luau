--!strict
-- Studio Command-Bar tool module (Edit mode for marker placement; also audits live guns during a Play test).
--   require(game.ReplicatedStorage.Shared.Tools.AddGunAttachments).Run()
-- It inventories gun instances and restores or realigns markers only from verified mesh-local
-- calibration. It never guesses positions or edits ammunition.
-- See GunSetup for the calibration attributes and attestation contract.

local function Run(): ()
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local StarterPack = game:GetService("StarterPack")
local StarterPlayer = game:GetService("StarterPlayer")
local Players = game:GetService("Players")

local shared = ReplicatedStorage:FindFirstChild("Shared")
local configs = shared and shared:FindFirstChild("Guns")
assert(configs, "[GunAttachments] ReplicatedStorage.Shared.Guns is missing")
local setupModule = configs:FindFirstChild("GunSetup")
local registryModule = configs:FindFirstChild("WeaponRegistry")
assert(setupModule and setupModule:IsA("ModuleScript"), "[GunAttachments] GunSetup ModuleScript is missing")
assert(registryModule and registryModule:IsA("ModuleScript"), "[GunAttachments] WeaponRegistry ModuleScript is missing")
local GunSetup = require(setupModule)
local WeaponRegistry = require(registryModule)

local roots: { { instance: Instance, pickup: boolean } } = {}
local function addRoot(root: Instance?, label: string, pickup: boolean)
	if root then
		table.insert(roots, { instance = root, pickup = pickup })
		print("[GunAttachments] Audit root: " .. root:GetFullName())
	else
		warn("[GunAttachments] Audit root absent: " .. label)
	end
end

addRoot(Workspace:FindFirstChild("GunPickups"), "Workspace.GunPickups", true)
addRoot(configs, "ReplicatedStorage.Shared.Guns", false)
local alternate = ReplicatedStorage:FindFirstChild("Guns")
if alternate and alternate ~= configs then
	addRoot(alternate, "ReplicatedStorage.Guns", false)
end
addRoot(StarterPack, "StarterPack", false)
local livePickups = Workspace:FindFirstChild("GunPickupsLive")
if livePickups then
	addRoot(livePickups, "Workspace.GunPickupsLive", true)
end
local templates = ServerStorage:FindFirstChild("GunTemplates")
if templates then
	addRoot(templates, "ServerStorage.GunTemplates", false)
end

-- Viewmodel template locations are not standardized. Find explicitly named
-- containers throughout common template/runtime services. Also audit equipped
-- and backpack copies in Play without processing individual arms or effects.
for _, service in { ReplicatedStorage, ServerStorage, StarterPlayer, Workspace, Players } do
	for _, instance in service:GetDescendants() do
		if (instance:IsA("Folder") or instance:IsA("Model") or instance:IsA("Tool"))
			and string.find(string.lower(instance.Name), "viewmodel", 1, true) then
			addRoot(instance, instance:GetFullName(), false)
		end
	end
end
for _, player in Players:GetPlayers() do
	local backpack = player:FindFirstChildOfClass("Backpack")
	if backpack then
		addRoot(backpack, backpack:GetFullName(), false)
	end
	if player.Character then
		addRoot(player.Character, player.Character:GetFullName(), false)
	end
end

local seen: { [Instance]: boolean } = {}
local found: { [string]: boolean } = {}
local count = 0
local verifiedCount = 0

local function registryConfig(name: string): any
	local baseName = name:gsub(" Pickup$", "")
	return WeaponRegistry.ByToolName[baseName]
		or WeaponRegistry.ByDisplayName[baseName]
		or WeaponRegistry.ById[baseName]
end

local function inAmmunition(instance: Instance): boolean
	local ancestor: Instance? = instance
	while ancestor do
		if ancestor.Name == "Ammunition" then
			return true
		end
		ancestor = ancestor.Parent
	end
	return false
end

local function inspect(instance: Instance, pickup: boolean)
	if seen[instance] or inAmmunition(instance) or not (instance:IsA("Tool") or instance:IsA("Model")) then
		return
	end
	local config = registryConfig(instance.Name)
	local geometry = instance:FindFirstChild("geometry_0")
	local inConfigs = instance:IsDescendantOf(configs)
		or (alternate ~= nil and instance:IsDescendantOf(alternate))
	local isCandidate = config ~= nil or instance:GetAttribute("IsGun") == true or geometry ~= nil
		or pickup or (inConfigs and instance:IsA("Model"))
	if not isCandidate then
		return
	end
	seen[instance] = true
	count += 1
	if config then
		found[config.ToolName] = true
	else
		warn("[GunAttachments] Unrecognized gun-like " .. instance.ClassName .. ": " .. instance:GetFullName())
	end
	local beforeMuzzle, beforeEject = GunSetup.GetAttachmentStatus(instance)
	local verified = GunSetup.VerifyAttachments(instance)
	local afterMuzzle, afterEject = GunSetup.GetAttachmentStatus(instance)
	if verified then
		verifiedCount += 1
	end
	print(string.format(
		"[GunAttachments] %s | MuzzleAttachment: %s -> %s | EjectAttachment: %s -> %s | calibrated: %s",
		instance:GetFullName(), beforeMuzzle, afterMuzzle, beforeEject, afterEject,
		if verified then "yes (attested; inspect in Studio)" else "NO"
	))
end

for _, root in roots do
	inspect(root.instance, root.pickup)
	for _, instance in root.instance:GetDescendants() do
		inspect(instance, root.pickup)
	end
end

local missing = 0
for _, config in WeaponRegistry.All do
	if not found[config.ToolName] then
		missing += 1
		warn("[GunAttachments] Registered gun absent from audited roots: " .. config.ToolName)
	end
end
print(string.format(
	"[GunAttachments] Audited %d gun instances; %d explicitly calibrated; %d registered guns absent. Physical alignment still requires Studio inspection.",
	count, verifiedCount, missing
))
end

return { Run = Run }
