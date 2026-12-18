--!strict
local WeaponTypes = require(script.Parent.Parent.WeaponConfig)

local QingMatchlock: WeaponTypes.WeaponConfig = {
	Id = "QingMatchlock",
	DisplayName = "Qing Matchlock",
	WeaponClass = "Pistol",
	PurchaseType = "Starter",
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

return QingMatchlock
