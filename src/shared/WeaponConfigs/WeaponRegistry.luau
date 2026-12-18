--!strict
local WeaponTypes = require(script.Parent.WeaponConfig)

export type WeaponConfig = WeaponTypes.WeaponConfig

local All: { WeaponConfig } = {
	require(script.Parent.Pistols.QingMatchlock),
	require(script.Parent.Pistols.ColtSAA),
	require(script.Parent.Pistols.WebleyMk4),
	require(script.Parent.Pistols.MauserC96),
	require(script.Parent.Pistols.BrassFlintlock),
	require(script.Parent.Pistols.Schofield),
	require(script.Parent.Rifles.MartiniHenry),
	require(script.Parent.Rifles.Hanyang88),
	require(script.Parent.Rifles.Winchester1873),
	require(script.Parent.Rifles.ImperialCarbine),
	require(script.Parent.Shotguns.Niaoqiang),
	require(script.Parent.Shotguns.DoubleBarrelCoach),
}

local ById: { [string]: WeaponConfig } = {}
local ByDisplayName: { [string]: WeaponConfig } = {}

for _, config in All do
	assert(ById[config.Id] == nil, "Duplicate weapon Id: " .. config.Id)
	assert(ByDisplayName[config.DisplayName] == nil, "Duplicate weapon DisplayName: " .. config.DisplayName)
	ById[config.Id] = config
	ByDisplayName[config.DisplayName] = config
end

local WeaponRegistry = {
	All = All,
	ById = ById,
	ByDisplayName = ByDisplayName,
}

function WeaponRegistry.GetById(id: string): WeaponConfig?
	return ById[id]
end

function WeaponRegistry.GetByDisplayName(displayName: string): WeaponConfig?
	return ByDisplayName[displayName]
end

return WeaponRegistry
