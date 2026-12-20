--!strict

-- Hanyang 88 Bolt-Action Rifle weapon configuration
-- The visual model for this weapon is the sibling Model named the same as this folder.
local folder = script.Parent

local WeaponConfig = {}

WeaponConfig.Name = folder.Name
WeaponConfig.Model = folder:FindFirstChild(folder.Name)

-- Combat stats
WeaponConfig.Damage = 60
WeaponConfig.FireRate = 0.7 -- shots per second
WeaponConfig.MagazineSize = 5
WeaponConfig.ReloadTime = 4
WeaponConfig.Range = 260
WeaponConfig.EquipTime = 1

return WeaponConfig
