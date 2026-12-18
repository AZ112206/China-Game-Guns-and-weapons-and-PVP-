--!strict
local WeaponTypes = require(script.Parent.Parent.Parent.WeaponConfig)

local Schofield: WeaponTypes.WeaponConfig = {
	Id = "Schofield",
	DisplayName = "Model 3 Schofield",
	WeaponClass = "Pistol",
	ToolName = "Schofield Frontier Revolver",
	PurchaseType = "Robux",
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
	Reload = {
		-- Top-break: the barrel dips briskly as the hinge opens, holds to dump
		-- spent shells, then snaps upward decisively to lock it shut.
		Poses = {
			{ t = 0, Pitch = 0, Roll = 0, Yaw = 0, Drop = 0 },
			{ t = 0.12, Pitch = -28, Roll = 0, Yaw = 0, Drop = 0.15 },
			{ t = 0.5, Pitch = -26, Roll = 0, Yaw = 0, Drop = 0.18 },
			{ t = 0.62, Pitch = 10, Roll = 0, Yaw = 0, Drop = 0.05 },
			{ t = 0.72, Pitch = -3, Roll = 0, Yaw = 0, Drop = 0 },
			{ t = 1, Pitch = 0, Roll = 0, Yaw = 0, Drop = 0 },
		},
		Events = {
			{ t = 0.62, Name = "Snap", Strength = 1 },
		},
	},
	Sounds = { Fire = "", Reload = "", Empty = "" },
}

return Schofield
