-- Colt Single-Action Revolver weapon configuration
-- The visual model for this weapon is the sibling Model named the same as this folder.
local folder = script.Parent

local WeaponConfig = {}

WeaponConfig.Name = folder.Name
WeaponConfig.Model = folder:FindFirstChild(folder.Name)

-- Combat stats
WeaponConfig.Damage = 32
WeaponConfig.FireRate = 1.8 -- shots per second
WeaponConfig.MagazineSize = 6 -- six-shot cylinder
WeaponConfig.ReloadTime = 2.2
WeaponConfig.Range = 230
WeaponConfig.EquipTime = 0.5

return WeaponConfig