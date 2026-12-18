-- Webley Mk IV Revolver weapon configuration
-- The visual model for this weapon is the sibling Model named the same as this folder.
local folder = script.Parent

local WeaponConfig = {}

WeaponConfig.Name = folder.Name
WeaponConfig.Model = folder:FindFirstChild(folder.Name)

-- Combat stats
WeaponConfig.Damage = 28
WeaponConfig.FireRate = 2 -- shots per second
WeaponConfig.MagazineSize = 6 -- six-shot cylinder
WeaponConfig.ReloadTime = 2
WeaponConfig.Range = 220
WeaponConfig.EquipTime = 0.45

return WeaponConfig