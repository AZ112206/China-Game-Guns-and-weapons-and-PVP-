--!strict
local WeaponTypes = require(script.Parent.Parent.Parent.WeaponConfig)

local Niaoqiang: WeaponTypes.WeaponConfig = {
	Id = "Niaoqiang",
	DisplayName = "Qing Niǎoqiāng",
	WeaponClass = "Shotgun",
	ToolName = "Qing Niǎoqiāng (Bird Gun) Shotgun",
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
	Reload = {
		-- Quick smooth break-open for a single shell/charge drop, then a crisp
		-- whip back upright.
		Poses = {
			{ t = 0, Pitch = 0, Roll = 0, Yaw = 0, Drop = 0 },
			{ t = 0.2, Pitch = -32, Roll = 0, Yaw = 0, Drop = 0.12 },
			{ t = 0.45, Pitch = -30, Roll = 0, Yaw = 0, Drop = 0.15 },
			{ t = 0.65, Pitch = 10, Roll = 0, Yaw = 0, Drop = 0 },
			{ t = 0.75, Pitch = -2, Roll = 0, Yaw = 0, Drop = 0 },
			{ t = 1, Pitch = 0, Roll = 0, Yaw = 0, Drop = 0 },
		},
		Events = {
			{ t = 0.65, Name = "Snap", Strength = 1 },
		},
	},
	Sounds = { Fire = "", Reload = "", Empty = "" },
}

return Niaoqiang
