--!strict
-- Studio Command-Bar tuning tool for the live-play ammo masters. Rescale one
-- master in the current session and refire to compare — no playtest restart
-- needed; future clones take the new size immediately, and nothing is changed
-- on disk (AmmoTemplates.Specs still governs the next Play until the value is
-- committed there).
--
--   local tune = require(game.ReplicatedStorage.Shared.Tools.TuneAmmoSize)
--   tune.Info()                          -- print every master's longest extent
--   tune.SetLongest("Rifile Live Round", 0.13)
--   tune.SetLongest("Rifile Spent Casing", 0.10)
--
-- Names are the master model names (see AmmoTemplates.Specs): "Pistol/Rifile/
-- Shotgun Live Round" and "… Spent Casing". Only this session is resized;
-- the next Play re-derives from the on-disk spec value.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local TOLERANCE = 0.00001

local TuneAmmoSize = {}

local function findMaster(name: string): Model?
	assert(RunService:IsRunning(), "run while a Play session holds the live tree")
	local ammo = ReplicatedStorage:FindFirstChild("Shared")
		and (ReplicatedStorage.Shared :: any):FindFirstChild("Ammunition")
	if not ammo then
		return nil
	end
	for _, folderName in { "Live Round", "Spent Casing" } do
		local folder = (ammo :: Instance):FindFirstChild(folderName)
		local master = folder and folder:FindFirstChild(name)
		if master and master:IsA("Model") then
			return master
		end
	end
	return nil
end

-- Read-only survey of the current in-session sizes.
function TuneAmmoSize.Info(): ()
	assert(RunService:IsRunning(), "run while a Play session holds the live tree")
	local ammo = ReplicatedStorage:FindFirstChild("Shared")
	if not ammo then
		warn("[TuneAmmoSize] ReplicatedStorage.Shared is unavailable")
		return
	end
	local ammunition = (ammo :: Instance):FindFirstChild("Ammunition")
	if not ammunition then
		warn("[TuneAmmoSize] ReplicatedStorage.Shared.Ammunition is unavailable")
		return
	end
	for _, folder in (ammunition :: Instance):GetChildren() do
		if folder:IsA("Folder") and (folder.Name == "Live Round" or folder.Name == "Spent Casing") then
			for _, master in folder:GetChildren() do
				if master:IsA("Model") then
					local ok, size = pcall(function()
						return master:GetExtentsSize()
					end)
					if ok then
						local s = size :: Vector3
						local longest = math.max(s.X, s.Y, s.Z)
						print(string.format("[TuneAmmoSize] %-22s longest=%.4f  scale=%.6f  size=(%.3f, %.3f, %.3f)",
							master.Name, longest, master:GetScale(), s.X, s.Y, s.Z))
					end
				end
			end
		end
	end
end

-- Set one master's longest extent for the rest of this Play session.
function TuneAmmoSize.SetLongest(name: string, targetLongest: number): ()
	assert(typeof(name) == "string" and #name > 0, "pass a master model name, e.g. \"Rifile Live Round\"")
	assert(typeof(targetLongest) == "number" and targetLongest > 0 and targetLongest < 5,
		"target longest must be a positive stud length")
	assert(RunService:IsRunning(), "run while a Play session holds the live tree")
	local master = findMaster(name)
	if not master then
		warn("[TuneAmmoSize] no master named " .. name .. " under Shared.Ammunition")
		return
	end
	local ok, size = pcall(function()
		local s = master:GetExtentsSize()
		return { s.X, s.Y, s.Z }
	end)
	if not ok then
		warn("[TuneAmmoSize] cannot measure " .. name .. ": " .. tostring(size))
		return
	end
	local dims = size :: { number }
	local longest = math.max(dims[1], dims[2], dims[3])
	if math.abs(longest - targetLongest) <= TOLERANCE then
		print(string.format("[TuneAmmoSize] %s already at longest %.4f", name, longest))
		return
	end
	local nextScale = master:GetScale() * (targetLongest / longest)
	master:ScaleTo(nextScale)
	local after = master:GetExtentsSize()
	local afterLongest = math.max(after.X, after.Y, after.Z)
	print(string.format("[TuneAmmoSize] %s: longest %.4f -> %.4f (scale %.6f), size now (%.3f, %.3f, %.3f)",
		name, longest, afterLongest, nextScale, after.X, after.Y, after.Z))
	assert(math.abs(afterLongest - targetLongest) <= 0.0005,
		"the engine did not hold the requested longest extent; report this output")
end

return TuneAmmoSize
