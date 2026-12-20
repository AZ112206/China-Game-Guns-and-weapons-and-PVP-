--!strict

-- Imperial Cavalry Carbine Rifile weapon configuration
-- The visual model for this weapon is the sibling Model named the same as this folder.
local folder = script.Parent

local WeaponConfig = {}

WeaponConfig.Name = folder.Name
WeaponConfig.Model = folder:FindFirstChild(folder.Name)

-- Combat stats
WeaponConfig.Damage = 48
WeaponConfig.FireRate = 0.9 -- shots per second
WeaponConfig.MagazineSize = 6
WeaponConfig.ReloadTime = 3.5
WeaponConfig.Range = 220
WeaponConfig.EquipTime = 0.9

return WeaponConfig
