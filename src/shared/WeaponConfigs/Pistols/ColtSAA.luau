--!strict
local WeaponTypes = require(script.Parent.Parent.WeaponConfig)

local ColtSAA: WeaponTypes.WeaponConfig = {
	Id = "ColtSAA",
	DisplayName = "Colt SAA Revolver",
	WeaponClass = "Pistol",
	PurchaseType = "Silver",
	BodyDamage = 34,
	HeadshotDamage = 68,
	Pellets = 1,
	MagSize = 6,
	ReserveAmmo = 36,
	FireRateRPM = 150,
	ReloadTime = 2.8,
	HipSpreadDeg = 3.2,
	AimSpreadDeg = 0.9,
	RecoilKick = 3.0,
	Range = 165,
	PowderType = "Smokeless",
	Sounds = { Fire = "", Reload = "", Empty = "" },
}

return ColtSAA
