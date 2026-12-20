--!strict

-- Winchester 1873 Lever-Action Carbine Rifle weapon configuration
-- The visual model for this weapon is the sibling Model named the same as this folder.
local folder = script.Parent

local WeaponConfig = {}

WeaponConfig.Name = folder.Name
WeaponConfig.Model = folder:FindFirstChild(folder.Name)

-- Combat stats
WeaponConfig.Damage = 40
WeaponConfig.FireRate = 1.6 -- shots per second
WeaponConfig.MagazineSize = 10
WeaponConfig.ReloadTime = 3
WeaponConfig.Range = 200
WeaponConfig.EquipTime = 0.8

return WeaponConfig
