--!strict
local WeaponTypes = require(script.Parent.Parent.WeaponConfig)

local MauserC96: WeaponTypes.WeaponConfig = {
	Id = "MauserC96",
	DisplayName = "Mauser C96",
	WeaponClass = "Pistol",
	PurchaseType = "Silver",
	BodyDamage = 26,
	HeadshotDamage = 52,
	Pellets = 1,
	MagSize = 10,
	ReserveAmmo = 50,
	FireRateRPM = 320,
	ReloadTime = 2.1,
	HipSpreadDeg = 3.5,
	AimSpreadDeg = 1.1,
	RecoilKick = 2.1,
	Range = 160,
	PowderType = "Smokeless",
	Sounds = { Fire = "", Reload = "", Empty = "" },
}

return MauserC96
