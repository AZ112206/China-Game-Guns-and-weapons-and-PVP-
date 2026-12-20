--!strict
local WeaponTypes = require(script.Parent.WeaponConfig)

export type WeaponConfig = WeaponTypes.WeaponConfig

local All: { WeaponConfig } = {
	require(script.Parent.Pistols["Qing Matchlock Pistol"].GameplayConfig),
	require(script.Parent.Pistols["Colt Single-Action Revolver"].GameplayConfig),
	require(script.Parent.Pistols["Webley Mk IV Revolver"].GameplayConfig),
	require(script.Parent.Pistols["Mauser C96 Box Cannon Pistol"].GameplayConfig),
	require(script.Parent.Pistols["Engraved Brass Flintlock Pistol"].GameplayConfig),
	require(script.Parent.Pistols["Schofield Frontier Revolver"].GameplayConfig),
	require(script.Parent.Rifles["Qing Jingal Sharpshooter Rifile"].GameplayConfig),
	require(script.Parent.Rifles["Hanyang 88 Bolt-Action Rifle"].GameplayConfig),
	require(script.Parent.Rifles["Winchester 1873 Lever-Action Carbine Rifle"].GameplayConfig),
	require(script.Parent.Rifles["Imperial Cavalry Carbine Rifile"].GameplayConfig),
	require(script.Parent.Shotguns["Qing Niǎoqiāng (Bird Gun) Shotgun"].GameplayConfig),
	require(script.Parent.Shotguns["Double-Barrel Coach Gun Shotgun"].GameplayConfig),
}

local ById: { [string]: WeaponConfig } = {}
local ByDisplayName: { [string]: WeaponConfig } = {}
local ByToolName: { [string]: WeaponConfig } = {}

for _, config in All do
	assert(ById[config.Id] == nil, "Duplicate weapon Id: " .. config.Id)
	assert(ByDisplayName[config.DisplayName] == nil, "Duplicate weapon DisplayName: " .. config.DisplayName)
	assert(ByToolName[config.ToolName] == nil, "Duplicate weapon ToolName: " .. config.ToolName)
	ById[config.Id] = config
	ByDisplayName[config.DisplayName] = config
	ByToolName[config.ToolName] = config
end

local WeaponRegistry = {
	All = All,
	ById = ById,
	ByDisplayName = ByDisplayName,
	ByToolName = ByToolName,
}

function WeaponRegistry.GetById(id: string): WeaponConfig?
	return ById[id]
end

function WeaponRegistry.GetByDisplayName(displayName: string): WeaponConfig?
	return ByDisplayName[displayName]
end

function WeaponRegistry.GetByToolName(toolName: string): WeaponConfig?
	return ByToolName[toolName]
end

return WeaponRegistry
