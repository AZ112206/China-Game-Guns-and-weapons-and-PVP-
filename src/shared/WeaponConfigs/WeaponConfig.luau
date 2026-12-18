--!strict

export type WeaponClass = "Pistol" | "Rifle" | "Shotgun"
export type PurchaseType = "Starter" | "Silver" | "Robux"
export type PowderType = "BlackPowder" | "Smokeless"

export type WeaponSounds = {
	Fire: string,
	Reload: string,
	Empty: string,
}

export type WeaponConfig = {
	Id: string,
	DisplayName: string,
	WeaponClass: WeaponClass,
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
	Sounds: WeaponSounds, -- asset ids, empty until the Foley is uploaded
}

return {}
