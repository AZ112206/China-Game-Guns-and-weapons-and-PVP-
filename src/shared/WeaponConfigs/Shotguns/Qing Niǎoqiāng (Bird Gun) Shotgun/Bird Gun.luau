--!strict

-- Qing Niǎoqiāng (Bird Gun) Shotgun weapon configuration
-- The visual model for this weapon is the sibling Model named the same as this folder.
local folder = script.Parent

local WeaponConfig = {}

WeaponConfig.Name = folder.Name
WeaponConfig.Model = folder:FindFirstChild(folder.Name)

-- Combat stats
WeaponConfig.Damage = 70
WeaponConfig.FireRate = 0.6 -- shots per second
WeaponConfig.MagazineSize = 1 -- single-shot muzzle loader
WeaponConfig.ReloadTime = 4.5
WeaponConfig.Range = 110
WeaponConfig.EquipTime = 1

return WeaponConfig
