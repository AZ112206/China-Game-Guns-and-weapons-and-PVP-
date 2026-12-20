--!strict

-- Double-Barrel Coach Gun Shotgun weapon configuration
-- The visual model for this weapon is the sibling Model named the same as this folder.
local folder = script.Parent

local WeaponConfig = {}

WeaponConfig.Name = folder.Name
WeaponConfig.Model = folder:FindFirstChild(folder.Name)

-- Combat stats
WeaponConfig.Damage = 80
WeaponConfig.FireRate = 1.2 -- shots per second
WeaponConfig.MagazineSize = 2 -- two barrels
WeaponConfig.ReloadTime = 3.5
WeaponConfig.Range = 90
WeaponConfig.EquipTime = 0.8

return WeaponConfig
