--!strict

-- Qing Jingal Sharpshooter Rifile weapon configuration
-- The visual model for this weapon is the sibling Model named the same as this folder.
local folder = script.Parent

local WeaponConfig = {}

WeaponConfig.Name = folder.Name
WeaponConfig.Model = folder:FindFirstChild(folder.Name)

-- Combat stats
WeaponConfig.Damage = 95
WeaponConfig.FireRate = 0.4 -- shots per second
WeaponConfig.MagazineSize = 1
WeaponConfig.ReloadTime = 6
WeaponConfig.Range = 350
WeaponConfig.EquipTime = 1.2

return WeaponConfig
