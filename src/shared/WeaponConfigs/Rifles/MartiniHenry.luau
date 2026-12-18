--!strict
local WeaponTypes = require(script.Parent.Parent.WeaponConfig)

local MartiniHenry: WeaponTypes.WeaponConfig = {
	Id = "MartiniHenry",
	DisplayName = "Qing Martini-Henry",
	WeaponClass = "Rifle",
	PurchaseType = "Starter",
	BodyDamage = 78,
	HeadshotDamage = 130,
	Pellets = 1,
	MagSize = 1,
	ReserveAmmo = 20,
	FireRateRPM = 28,
	ReloadTime = 2.5,
	HipSpreadDeg = 2.2,
	AimSpreadDeg = 0.25,
	RecoilKick = 6.5,
	Range = 350,
	PowderType = "BlackPowder",
	Sounds = { Fire = "", Reload = "", Empty = "" },
}

return MartiniHenry
