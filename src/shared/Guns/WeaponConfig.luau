--!strict

export type WeaponClass = "Pistol" | "Rifle" | "Shotgun"
export type PurchaseType = "Starter" | "Silver" | "Robux"
export type PowderType = "BlackPowder" | "Smokeless"

export type WeaponSounds = {
	Fire: string,
	Reload: string,
	Empty: string,
}

-- One keyframe of the reload pose. t is normalized (real duration = ReloadTime);
-- Pitch raises the muzzle when positive; Yaw turns the gun across the body;
-- Roll tilts around the barrel axis; Drop sinks the gun toward the player.
export type ReloadPose = {
	t: number,
	Pitch: number,
	Roll: number,
	Yaw: number,
	Drop: number,
}

-- Timed impulses the animator turns into springs: rhythmic bounces (revolver
-- cylinder loads), short taps, the bolt/lever two-step rack, the hinge snap,
-- and the coach gun's heavy snap-shut screen shake.
export type ReloadEvent = {
	t: number,
	Name: "Bounce" | "JoltBack" | "JoltForward" | "Tap" | "Shake" | "Snap",
	Strength: number?,
}

-- Poses are sorted by t and smoothstep-interpolated piecewise; Events fire
-- once each as the reload clock crosses their t.
export type ReloadProfile = {
	Poses: { ReloadPose },
	Events: { ReloadEvent }?,
}

export type WeaponConfig = {
	Id: string,
	DisplayName: string,
	WeaponClass: WeaponClass,
	ToolName: string, -- Studio Tool (pickup) name this config binds to
	PurchaseType: PurchaseType,
	-- Total single-shot damage. Shotguns: total per shell; the shooting script divides it by Pellets per raycast hit.
	BodyDamage: number,
	-- Total single-shot damage. Shotguns: total per shell; the shooting script divides it by Pellets per raycast hit.
	HeadshotDamage: number,
	Pellets: number, -- 1 for pistols and rifles, 7 for shotguns
	MagSize: number,
	ReserveAmmo: number,
	FireRateRPM: number, -- rounds per minute
	ReloadTime: number, -- seconds
	HipSpreadDeg: number,
	AimSpreadDeg: number,
	RecoilKick: number, -- camera pitch kick per shot
	Range: number, -- studs
	PowderType: PowderType, -- black powder: thick lingering smoke; smokeless: sharp modern flash
	Reload: ReloadProfile, -- per-gun keyframe pose + events played across ReloadTime
	Sounds: WeaponSounds, -- asset ids, empty until the Foley is uploaded
}

return {}
