--!strict
local WeaponTypes = require(script.Parent.Parent.Parent.WeaponConfig)

local Hanyang88: WeaponTypes.WeaponConfig = {
	Id = "Hanyang88",
	DisplayName = "Hanyang 88",
	WeaponClass = "Rifle",
	ToolName = "Hanyang 88 Bolt-Action Rifle",
	PurchaseType = "Silver",
	BodyDamage = 55,
	HeadshotDamage = 105,
	Pellets = 1,
	MagSize = 5,
	ReserveAmmo = 35,
	FireRateRPM = 55,
	ReloadTime = 2.2,
	HipSpreadDeg = 2.0,
	AimSpreadDeg = 0.20,
	RecoilKick = 4.5,
	Range = 380,
	PowderType = "Smokeless",
	Reload = {
		-- Subtle roll left as the en-bloc clip is pushed in from the top, then a
		-- sharp two-step bolt-rack jolt to chamber the round.
		Poses = {
			{ t = 0, Pitch = 0, Roll = 0, Yaw = 0, Drop = 0 },
			{ t = 0.25, Pitch = 10, Roll = -12, Yaw = 0, Drop = 0.12 },
			{ t = 0.6, Pitch = 10, Roll = -10, Yaw = 0, Drop = 0.12 },
			{ t = 1, Pitch = 0, Roll = 0, Yaw = 0, Drop = 0 },
		},
		Events = {
			{ t = 0.72, Name = "JoltBack", Strength = 1 },
			{ t = 0.84, Name = "JoltForward", Strength = 1 },
		},
	},
	Sounds = { Fire = "", Reload = "", Empty = "" },
}

return Hanyang88
