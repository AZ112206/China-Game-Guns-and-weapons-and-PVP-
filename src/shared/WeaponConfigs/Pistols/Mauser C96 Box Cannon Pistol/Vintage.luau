-- Mauser C96 Box Cannon Pistol weapon configuration
-- The visual model for this weapon is the sibling Model named the same as this folder.
local folder = script.Parent

local WeaponConfig = {}

WeaponConfig.Name = folder.Name
WeaponConfig.Model = folder:FindFirstChild(folder.Name)

-- Combat stats
WeaponConfig.Damage = 20
WeaponConfig.FireRate = 3 -- shots per second
WeaponConfig.MagazineSize = 8
WeaponConfig.ReloadTime = 1.5
WeaponConfig.Range = 200
WeaponConfig.EquipTime = 0.4

return WeaponConfig