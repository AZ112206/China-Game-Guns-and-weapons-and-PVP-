--!strict
local WeaponTypes = require(script.Parent.Parent.Parent.WeaponConfig)

local Winchester1873: WeaponTypes.WeaponConfig = {
	Id = "Winchester1873",
	DisplayName = "Winchester 1873",
	WeaponClass = "Rifle",
	ToolName = "Winchester 1873 Lever-Action Carbine Rifle",
	PurchaseType = "Silver",
	BodyDamage = 40,
	HeadshotDamage = 75,
	Pellets = 1,
	MagSize = 10,
	ReserveAmmo = 50,
	FireRateRPM = 110,
	ReloadTime = 2.6,
	HipSpreadDeg = 2.4,
	AimSpreadDeg = 0.35,
	RecoilKick = 3.2,
	Range = 300,
	PowderType = "Smokeless",
	Reload = {
		-- Held angled across the body for the side-gate loads, then a smooth
		-- two-step lever rack levels the barrel back onto the shoulder.
		Poses = {
			{ t = 0, Pitch = 0, Roll = 0, Yaw = 0, Drop = 0 },
			{ t = 0.2, Pitch = 10, Roll = 18, Yaw = 12, Drop = 0.2 },
			{ t = 0.55, Pitch = 10, Roll = 16, Yaw = 10, Drop = 0.2 },
			{ t = 1, Pitch = 0, Roll = 0, Yaw = 0, Drop = 0 },
		},
		Events = {
			{ t = 0.3, Name = "Tap", Strength = 0.6 },
			{ t = 0.45, Name = "Tap", Strength = 0.6 },
			{ t = 0.68, Name = "JoltBack", Strength = 0.9 },
			{ t = 0.78, Name = "JoltForward", Strength = 0.9 },
		},
	},
	Sounds = { Fire = "", Reload = "", Empty = "" },
}

return Winchester1873
