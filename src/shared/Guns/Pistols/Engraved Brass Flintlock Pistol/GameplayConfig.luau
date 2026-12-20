--!strict
local WeaponTypes = require(script.Parent.Parent.Parent.WeaponConfig)

local BrassFlintlock: WeaponTypes.WeaponConfig = {
	Id = "BrassFlintlock",
	DisplayName = "Engraved Brass Flintlock Pistol",
	WeaponClass = "Pistol",
	ToolName = "Engraved Brass Flintlock Pistol",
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
	Reload = {
		-- Muzzleloader pour: barrel angles up as powder pours in, then a brief
		-- ramrod-style dip and a crisp snap back to ready.
		Poses = {
			{ t = 0, Pitch = 0, Roll = 0, Yaw = 0, Drop = 0 },
			{ t = 0.3, Pitch = 50, Roll = -6, Yaw = 0, Drop = 0.15 },
			{ t = 0.5, Pitch = 48, Roll = -6, Yaw = 0, Drop = 0.18 },
			{ t = 0.68, Pitch = 8, Roll = 0, Yaw = 0, Drop = 0.05 },
			{ t = 0.78, Pitch = -15, Roll = 0, Yaw = 0, Drop = 0.1 },
			{ t = 0.88, Pitch = 4, Roll = 0, Yaw = 0, Drop = 0 },
			{ t = 1, Pitch = 0, Roll = 0, Yaw = 0, Drop = 0 },
		},
		Events = {
			{ t = 0.68, Name = "Tap", Strength = 0.6 },
			{ t = 0.88, Name = "Snap", Strength = 1 },
		},
	},
	Sounds = { Fire = "", Reload = "", Empty = "" },
}

return BrassFlintlock
