--!strict
local WeaponTypes = require(script.Parent.Parent.WeaponConfig)

local BrassFlintlock: WeaponTypes.WeaponConfig = {
	Id = "BrassFlintlock",
	DisplayName = "Engraved Brass Flintlock Pistol",
	WeaponClass = "Pistol",
	PurchaseType = "Robux",
	BodyDamage = 65,
	HeadshotDamage = 110,
	Pellets = 1,
	MagSize = 1,
	ReserveAmmo = 24,
	FireRateRPM = 25,
	ReloadTime = 3.2,
	HipSpreadDeg = 4.0,
	AimSpreadDeg = 1.2,
	RecoilKick = 5.5,
	Range = 150,
	PowderType = "BlackPowder",
	Sounds = { Fire = "", Reload = "", Empty = "" },
}

return BrassFlintlock
