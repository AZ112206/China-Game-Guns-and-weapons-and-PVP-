--!strict
local WeaponTypes = require(script.Parent.Parent.WeaponConfig)

local ImperialCarbine: WeaponTypes.WeaponConfig = {
	Id = "ImperialCarbine",
	DisplayName = "Imperial Cavalry Carbine",
	WeaponClass = "Rifle",
	PurchaseType = "Robux",
	BodyDamage = 55,
	HeadshotDamage = 105,
	Pellets = 1,
	MagSize = 5,
	ReserveAmmo = 35,
	FireRateRPM = 55,
	ReloadTime = 2.2,
	HipSpreadDeg = 2.0,
	AimSpreadDeg = 0.20,
	RecoilKick = 4.5,
	Range = 380,
	PowderType = "Smokeless",
	Sounds = { Fire = "", Reload = "", Empty = "" },
}

return ImperialCarbine
