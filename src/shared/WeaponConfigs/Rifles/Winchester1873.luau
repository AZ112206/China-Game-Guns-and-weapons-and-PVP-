--!strict
local WeaponTypes = require(script.Parent.Parent.WeaponConfig)

local Winchester1873: WeaponTypes.WeaponConfig = {
	Id = "Winchester1873",
	DisplayName = "Winchester 1873",
	WeaponClass = "Rifle",
	PurchaseType = "Silver",
	BodyDamage = 40,
	HeadshotDamage = 75,
	Pellets = 1,
	MagSize = 10,
	ReserveAmmo = 50,
	FireRateRPM = 110,
	ReloadTime = 2.6,
	HipSpreadDeg = 2.4,
	AimSpreadDeg = 0.35,
	RecoilKick = 3.2,
	Range = 300,
	PowderType = "Smokeless",
	Sounds = { Fire = "", Reload = "", Empty = "" },
}

return Winchester1873
