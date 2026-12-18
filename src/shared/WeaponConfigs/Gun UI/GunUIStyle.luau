--!strict

-- Shared visual constants for the Late Qing gun HUD.
export type WeaponClass = "Pistol" | "Rifle" | "Shotgun"
export type ClassStyle = {
	Chinese: string,
	English: string,
	SealColor: Color3,
}

-- Lacquer, smoked bronze, aged metal, cinnabar, parchment, bamboo jade, and porcelain blue.
local Colors = {
	Lacquer = Color3.fromRGB(26, 17, 14),
	Bronze = Color3.fromRGB(45, 31, 24),
	Brass = Color3.fromRGB(201, 162, 75),
	Cinnabar = Color3.fromRGB(181, 43, 39),
	Parchment = Color3.fromRGB(232, 213, 181),
	Jade = Color3.fromRGB(64, 122, 79),
	Porcelain = Color3.fromRGB(52, 98, 156),
}

-- Each class supplies only its seal (label, color); the ammo display is shared.
-- Rifles carry a jade green seal, shotguns a porcelain blue one; pistols keep cinnabar red.
local Classes: { [WeaponClass]: ClassStyle } = {
	Pistol = {
		Chinese = "手銃",
		English = "PISTOL",
		SealColor = Colors.Cinnabar,
	},
	Rifle = {
		Chinese = "步槍",
		English = "RIFLE",
		SealColor = Colors.Jade,
	},
	Shotgun = {
		Chinese = "散彈",
		English = "SHOTGUN",
		SealColor = Colors.Porcelain,
	},
}

-- Dimensions are pixels unless described as a fraction.
return {
	Colors = Colors,
	Classes = Classes,
	-- One chamber-pip design for every gun: brass round dots.
	Pip = {
		Width = 8,
		Height = 8,
		Color = Colors.Brass,
		Round = true,
	},
	Fonts = {
		Serif = Enum.Font.Antique,
		SansBold = Enum.Font.SourceSansBold,
	},
	-- Display labels only; the weapon controller owns the actual input bindings.
	Keybinds = {
		Fire = { Key = "[LMB]", Action = "FIRE" },
		Aim = { Key = "[RMB]", Action = "AIM" },
		Reload = { Key = "[R]", Action = "RELOAD" },
		Drop = { Key = "[Z]", Action = "DROP" },
	},
	Layout = {
		CardWidth = 384,
		CardHeight = 197,
		ScreenPadding = 18,
		CardTransparency = 0.2,
		LowAmmoFraction = 0.25,
	},
	Animation = {
		ReloadDuration = 0.12,
		LowAmmoPulseDuration = 0.75,
		CrosshairDuration = 0.1,
		CrosshairRestGap = 9,
		CrosshairAimReduction = 6,
		CrosshairMoveExpansion = 4,
		CrosshairFireExpansion = 7,
		CrosshairTickLength = 9,
		CrosshairTickThickness = 2,
	},
}