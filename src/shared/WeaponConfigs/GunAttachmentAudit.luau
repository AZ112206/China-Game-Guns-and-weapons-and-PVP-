--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local StarterPack = game:GetService("StarterPack")
local StarterPlayer = game:GetService("StarterPlayer")
local Workspace = game:GetService("Workspace")

local GunSetup = require(script.Parent.GunSetup)
local WeaponRegistry = require(script.Parent.WeaponRegistry)

local GunAttachmentAudit = {}
local started = false

-- Values contain no instance references, so destroyed guns can be collected.
local lastReport: { [Instance]: string } = setmetatable({}, { __mode = "k" }) :: any
local pending: { [Instance]: boolean } = setmetatable({}, { __mode = "k" }) :: any

local function registryConfig(name: string): any
	local baseName = name:gsub(" Pickup$", "")
	return WeaponRegistry.ByToolName[baseName]
		or WeaponRegistry.ByDisplayName[baseName]
		or WeaponRegistry.ById[baseName]
end

local function isAmmunition(instance: Instance): boolean
	local current: Instance? = instance
	while current and current ~= game do
		local name = string.lower(current.Name)
		if string.find(name, "ammunition", 1, true)
			or string.find(name, "ammo", 1, true)
			or string.find(name, "cartridge", 1, true)
			or string.find(name, "live round", 1, true)
			or string.find(name, "spent casing", 1, true) then
			return true
		end
		current = current.Parent
	end
	return false
end

-- Search broad services for explicitly named viewmodel containers; ordinary
-- Workspace and ReplicatedStorage contents are not themselves audit roots.
local function scope(instance: Instance): (boolean, boolean)
	local current: Instance? = instance
	local viewmodel = false
	while current and current ~= game do
		if string.find(string.lower(current.Name), "viewmodel", 1, true) then
			viewmodel = true
		end
		local parent = current.Parent
		if parent == Workspace and (current.Name == "GunPickups" or current.Name == "GunPickupsLive") then
			return true, true
		end
		if parent == ReplicatedStorage and current.Name == "WeaponConfigs" then
			return true, false
		end
		if current.Name == "WeaponConfigs" and parent and parent.Name == "Shared" and parent.Parent == ReplicatedStorage then
			return true, false
		end
		if current == StarterPack or current == ServerStorage then
			return true, false
		end
		if current == Workspace or current == ReplicatedStorage or current == StarterPlayer then
			return viewmodel, false
		end
		current = parent
	end
	return false, false
end

local function candidate(instance: Instance): (boolean, any)
	if not (instance:IsA("Tool") or instance:IsA("Model")) then
		return false, nil
	end
	local inside, pickup = scope(instance)
	if not inside or isAmmunition(instance) then
		return false, nil
	end
	local config = registryConfig(instance.Name)
	return config ~= nil or instance:GetAttribute("IsGun") == true
		or instance:FindFirstChild("geometry_0") ~= nil
		or (pickup and instance:IsA("Tool")), config
end

local function signature(path: string, muzzle: string, eject: string): string
	return path .. "\0" .. muzzle .. "\0" .. eject
end

local function inspect(instance: Instance, found: { [string]: boolean }?)
	local isCandidate, config = candidate(instance)
	if not isCandidate then
		return
	end
	if config and found then
		found[config.ToolName] = true
	end
	local path = instance:GetFullName()
	local beforeMuzzle, beforeEject = GunSetup.GetAttachmentStatus(instance)
	if lastReport[instance] == signature(path, beforeMuzzle, beforeEject) then
		return
	end
	if not config then
		warn("[GunAttachmentAudit] Unrecognized gun-like " .. instance.ClassName .. ": " .. path)
	end
	local verified = GunSetup.VerifyAttachments(instance)
	local afterMuzzle, afterEject = GunSetup.GetAttachmentStatus(instance)
	lastReport[instance] = signature(path, afterMuzzle, afterEject)
	print(string.format(
		"[GunAttachmentAudit] %s | MuzzleAttachment: %s -> %s | EjectAttachment: %s -> %s | calibrated: %s",
		path, beforeMuzzle, afterMuzzle, beforeEject, afterEject,
		if verified then "attested; physical alignment requires Studio inspection" else "NO"
	))
end

local function schedule(instance: Instance)
	if pending[instance] then
		return
	end
	pending[instance] = true
	task.defer(function()
		pending[instance] = nil
		inspect(instance, nil)
	end)
end

local function onDescendantAdded(instance: Instance)
	local inside = scope(instance)
	if not inside then
		return
	end
	if instance:IsA("Tool") or instance:IsA("Model") then
		schedule(instance)
	end
	-- The gun can have been parented before its mesh or attachments were built.
	if instance.Name == "geometry_0" then
		local parent = instance.Parent
		if parent and (parent:IsA("Tool") or parent:IsA("Model")) then
			schedule(parent)
		end
	elseif instance.Name == "MuzzleAttachment" or instance.Name == "EjectAttachment" then
		local current = instance.Parent
		while current and current ~= game do
			if current:IsA("Tool") or current:IsA("Model") then
				schedule(current)
			end
			current = current.Parent
		end
	end
end

-- Call on the server before GunService converts and destroys source pickups.
-- The first inventory is synchronous; subsequent additions are deferred.
function GunAttachmentAudit.Start()
	assert(RunService:IsServer(), "GunAttachmentAudit.Start must run on the server")
	if started then
		return
	end
	started = true

	local services = { Workspace, ReplicatedStorage, ServerStorage, StarterPack, StarterPlayer }
	for _, service in services do
		service.DescendantAdded:Connect(onDescendantAdded)
	end

	if not Workspace:FindFirstChild("GunPickups") then
		warn("[GunAttachmentAudit] Audit root absent: Workspace.GunPickups")
	end
	local shared = ReplicatedStorage:FindFirstChild("Shared")
	if not (shared and shared:FindFirstChild("WeaponConfigs")) then
		warn("[GunAttachmentAudit] Audit root absent: ReplicatedStorage.Shared.WeaponConfigs")
	end

	local found: { [string]: boolean } = {}
	for _, service in services do
		for _, instance in service:GetDescendants() do
			inspect(instance, found)
		end
	end
	for _, config in WeaponRegistry.All do
		if found[config.ToolName] then
			print("[GunAttachmentAudit] Registered gun found: " .. config.ToolName)
		else
			warn("[GunAttachmentAudit] Registered gun absent from initial audited roots: " .. config.ToolName)
		end
	end
	print("[GunAttachmentAudit] Initial inventory complete; calibration attestation does not prove physical alignment.")
end

return GunAttachmentAudit