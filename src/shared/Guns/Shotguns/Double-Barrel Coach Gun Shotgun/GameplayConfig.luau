--!strict
local WeaponTypes = require(script.Parent.Parent.Parent.WeaponConfig)

local DoubleBarrelCoach: WeaponTypes.WeaponConfig = {
	Id = "DoubleBarrelCoach",
	DisplayName = "Double-Barrel Coach Gun",
	WeaponClass = "Shotgun",
	ToolName = "Double-Barrel Coach Gun Shotgun",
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
	Reload = {
		-- Wide dramatic break-open with two distinct loading taps inside the
		-- pause, then a heavy upward snap-shut that shakes the screen.
		Poses = {
			{ t = 0, Pitch = 0, Roll = 0, Yaw = 0, Drop = 0 },
			{ t = 0.15, Pitch = -40, Roll = 8, Yaw = -12, Drop = 0.35 },
			{ t = 0.55, Pitch = -38, Roll = 8, Yaw = -12, Drop = 0.35 },
			{ t = 0.68, Pitch = 6, Roll = 0, Yaw = 0, Drop = 0.1 },
			{ t = 0.76, Pitch = -5, Roll = 0, Yaw = 0, Drop = 0 },
			{ t = 1, Pitch = 0, Roll = 0, Yaw = 0, Drop = 0 },
		},
		Events = {
			{ t = 0.3, Name = "Tap", Strength = 0.7 },
			{ t = 0.44, Name = "Tap", Strength = 0.7 },
			{ t = 0.68, Name = "Snap", Strength = 1 },
			{ t = 0.68, Name = "Shake", Strength = 0.8 },
		},
	},
	Sounds = { Fire = "", Reload = "", Empty = "" },
}

return DoubleBarrelCoach
