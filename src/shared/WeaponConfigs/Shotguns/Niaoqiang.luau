--!strict
local WeaponTypes = require(script.Parent.Parent.WeaponConfig)

local Niaoqiang: WeaponTypes.WeaponConfig = {
	Id = "Niaoqiang",
	DisplayName = "Qing Niǎoqiāng",
	WeaponClass = "Shotgun",
	PurchaseType = "Silver",
	-- Single-shell totals; the shooting script divides by Pellets per raycast hit (~12 body / ~20 head per pellet).
	BodyDamage = 84,
	HeadshotDamage = 140,
	Pellets = 7,
	MagSize = 1,
	ReserveAmmo = 16,
	FireRateRPM = 35,
	ReloadTime = 1.6,
	HipSpreadDeg = 6.5,
	AimSpreadDeg = 4.0,
	RecoilKick = 7.5,
	Range = 75,
	PowderType = "BlackPowder",
	Sounds = { Fire = "", Reload = "", Empty = "" },
}

return Niaoqiang
