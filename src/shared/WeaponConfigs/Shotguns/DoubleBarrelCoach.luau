--!strict
local WeaponTypes = require(script.Parent.Parent.WeaponConfig)

local DoubleBarrelCoach: WeaponTypes.WeaponConfig = {
	Id = "DoubleBarrelCoach",
	DisplayName = "Double-Barrel Coach Gun",
	WeaponClass = "Shotgun",
	PurchaseType = "Robux",
	-- Single-shell totals; the shooting script divides by Pellets per raycast hit (~9 body / ~15 head per pellet).
	BodyDamage = 63,
	HeadshotDamage = 105,
	Pellets = 7,
	MagSize = 2,
	ReserveAmmo = 16,
	FireRateRPM = 240,
	ReloadTime = 2.4,
	HipSpreadDeg = 9.0,
	AimSpreadDeg = 6.5,
	RecoilKick = 6.8,
	Range = 65,
	PowderType = "Smokeless",
	Sounds = { Fire = "", Reload = "", Empty = "" },
}

return DoubleBarrelCoach
