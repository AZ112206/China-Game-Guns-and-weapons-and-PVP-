--!strict
local WeaponTypes = require(script.Parent.Parent.Parent.WeaponConfig)

local MauserC96: WeaponTypes.WeaponConfig = {
	Id = "MauserC96",
	DisplayName = "Mauser C96",
	WeaponClass = "Pistol",
	ToolName = "Mauser C96 Box Cannon Pistol",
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
	Reload = {
		-- Angles slightly toward the camera as the stripper-clip slides into the
		-- top receiver, then snaps straight back onto target.
		Poses = {
			{ t = 0, Pitch = 0, Roll = 0, Yaw = 0, Drop = 0 },
			{ t = 0.3, Pitch = 18, Roll = 5, Yaw = 10, Drop = 0.1 },
			{ t = 0.6, Pitch = 16, Roll = 5, Yaw = 10, Drop = 0.12 },
			{ t = 0.75, Pitch = 4, Roll = 0, Yaw = 0, Drop = 0 },
			{ t = 1, Pitch = 0, Roll = 0, Yaw = 0, Drop = 0 },
		},
		Events = {
			{ t = 0.75, Name = "Snap", Strength = 0.8 },
		},
	},
	Sounds = { Fire = "", Reload = "", Empty = "" },
}

return MauserC96
