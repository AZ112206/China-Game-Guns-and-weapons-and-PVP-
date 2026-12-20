--!strict
local WeaponTypes = require(script.Parent.Parent.Parent.WeaponConfig)

local QingJingal: WeaponTypes.WeaponConfig = {
	Id = "QingJingal",
	DisplayName = "Qing Jingal Sharpshooter",
	WeaponClass = "Rifle",
	ToolName = "Qing Jingal Sharpshooter Rifile",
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
	Reload = {
		-- Dropping open the lever: the gun rolls down and aside, holds while the
		-- breech is open, then a crisp forward settle and a smooth lift.
		Poses = {
			{ t = 0, Pitch = 0, Roll = 0, Yaw = 0, Drop = 0 },
			{ t = 0.25, Pitch = 25, Roll = 25, Yaw = 0, Drop = 0.3 },
			{ t = 0.55, Pitch = 24, Roll = 25, Yaw = 0, Drop = 0.3 },
			{ t = 0.7, Pitch = 18, Roll = 0, Yaw = 0, Drop = 0.15 },
			{ t = 1, Pitch = 0, Roll = 0, Yaw = 0, Drop = 0 },
		},
		Events = {
			{ t = 0.25, Name = "Bounce", Strength = 0.9 },
			{ t = 0.7, Name = "JoltForward", Strength = 0.6 },
		},
	},
	Sounds = { Fire = "", Reload = "", Empty = "" },
}

return QingJingal
