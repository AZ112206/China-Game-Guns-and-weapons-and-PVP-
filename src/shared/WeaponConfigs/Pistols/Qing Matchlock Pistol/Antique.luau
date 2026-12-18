-- Qing Matchlock Pistol weapon configuration
-- The visual model for this weapon is the sibling Model named the same as this folder.
local folder = script.Parent

local WeaponConfig = {}

WeaponConfig.Name = folder.Name
WeaponConfig.Model = folder:FindFirstChild(folder.Name)

-- Combat stats
WeaponConfig.Damage = 25
WeaponConfig.FireRate = 1 -- shots per second
WeaponConfig.MagazineSize = 1 -- single-shot muzzle loader
WeaponConfig.ReloadTime = 2.5
WeaponConfig.Range = 150
WeaponConfig.EquipTime = 0.5

return WeaponConfig