--!strict
local WeaponTypes = require(script.Parent.Parent.Parent.WeaponConfig)

local ColtSAA: WeaponTypes.WeaponConfig = {
	Id = "ColtSAA",
	DisplayName = "Colt SAA Revolver",
	WeaponClass = "Pistol",
	ToolName = "Colt Single-Action Revolver",
	PurchaseType = "Silver",
	BodyDamage = 34,
	HeadshotDamage = 68,
	Pellets = 1,
	MagSize = 6,
	ReserveAmmo = 36,
	FireRateRPM = 150,
	ReloadTime = 2.8,
	HipSpreadDeg = 3.2,
	AimSpreadDeg = 0.9,
	RecoilKick = 3.0,
	Range = 165,
	PowderType = "Smokeless",
	Reload = {
		-- Tilts left while six rhythmic wrist-bounces load each round into the
		-- cylinder, then rolls back upright.
		Poses = {
			{ t = 0, Pitch = 0, Roll = 0, Yaw = 0, Drop = 0 },
			{ t = 0.25, Pitch = 8, Roll = -35, Yaw = 6, Drop = 0.1 },
			{ t = 0.85, Pitch = 8, Roll = -35, Yaw = 6, Drop = 0.1 },
			{ t = 1, Pitch = 0, Roll = 0, Yaw = 0, Drop = 0 },
		},
		Events = {
			{ t = 0.38, Name = "Bounce", Strength = 0.7 },
			{ t = 0.46, Name = "Bounce", Strength = 0.7 },
			{ t = 0.54, Name = "Bounce", Strength = 0.7 },
			{ t = 0.62, Name = "Bounce", Strength = 0.7 },
			{ t = 0.7, Name = "Bounce", Strength = 0.7 },
			{ t = 0.78, Name = "Bounce", Strength = 0.7 },
		},
	},
	Sounds = { Fire = "", Reload = "", Empty = "" },
}

return ColtSAA
