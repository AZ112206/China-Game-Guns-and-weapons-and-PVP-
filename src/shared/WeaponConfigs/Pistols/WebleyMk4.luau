--!strict
local WeaponTypes = require(script.Parent.Parent.WeaponConfig)

local WebleyMk4: WeaponTypes.WeaponConfig = {
	Id = "WebleyMk4",
	DisplayName = "Webley Mk IV",
	WeaponClass = "Pistol",
	PurchaseType = "Silver",
	BodyDamage = 42,
	HeadshotDamage = 78,
	Pellets = 1,
	MagSize = 6,
	ReserveAmmo = 36,
	FireRateRPM = 180,
	ReloadTime = 1.8,
	HipSpreadDeg = 2.8,
	AimSpreadDeg = 0.8,
	RecoilKick = 3.4,
	Range = 170,
	PowderType = "Smokeless",
	Sounds = { Fire = "", Reload = "", Empty = "" },
}

return WebleyMk4
