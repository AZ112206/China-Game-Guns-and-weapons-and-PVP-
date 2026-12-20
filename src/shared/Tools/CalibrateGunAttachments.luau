--!strict
-- Studio Edit-Mode Command-Bar tool module (stop the playtest first, Studio must be in Edit mode).
--   require(game.ReplicatedStorage.Shared.Tools.CalibrateGunAttachments).Run()
-- Studio Command Bar only: manually inspect and position both attachments first.
-- This records their existing mesh-local frames; it never creates or moves them.

local function Run(): ()
local RunService = game:GetService("RunService")
local Selection = game:GetService("Selection")

assert(RunService:IsStudio() and not RunService:IsRunning(),
	"[GunCalibration] Stop the playtest and run this in Studio edit mode.")

local ATTRIBUTE_NAMES = {
	"GunAttachmentCalibrationMeshId",
	"GunAttachmentCalibrationSize",
	"MuzzleAttachmentCFrame",
	"EjectAttachmentCFrame",
}
local VERIFIED = "GunAttachmentCalibrationVerified"

local function finite(value: number): boolean
	return value == value and value > -math.huge and value < math.huge
end

local function finiteFrame(frame: CFrame): boolean
	for _, value in { frame:GetComponents() } do
		if not finite(value) then
			return false
		end
	end
	return true
end

local function frameText(frame: CFrame): string
	local values = { frame:GetComponents() }
	local text = {}
	for _, value in values do
		table.insert(text, string.format("%.17g", value))
	end
	return "CFrame.new(" .. table.concat(text, ", ") .. ")"
end

-- Match GunSetup: geometry_0 must be a unique direct child of the gun.
-- Selecting that MeshPart directly resolves to its Tool/Model parent.
local function resolveGun(selected: Instance): (Instance?, string?)
	if selected:IsA("Tool") or selected:IsA("Model") then
		return selected, nil
	end
	if selected:IsA("MeshPart") and selected.Name == "geometry_0" then
		local parent = selected.Parent
		if parent and (parent:IsA("Tool") or parent:IsA("Model")) then
			return parent, nil
		end
		return nil, "geometry_0 must be a direct child of a gun Tool or Model"
	end
	return nil, "select a gun Tool, Model, or its geometry_0 MeshPart"
end

local function capture(gun: Instance): (boolean, string?)
	local geometry: Instance? = nil
	for _, child in gun:GetChildren() do
		if child.Name == "geometry_0" then
			if geometry then
				return false, "duplicate geometry_0 children"
			end
			geometry = child
		end
	end
	if not geometry or not geometry:IsA("MeshPart") then
		return false, "missing or wrong-type geometry_0 MeshPart"
	end
	local mesh = geometry :: MeshPart
	local meshId = mesh.MeshId
	if meshId == "" or not string.find(meshId, "%S") then
		return false, "geometry_0 MeshId is empty"
	end
	local size = mesh.Size
	if not finite(size.X) or not finite(size.Y) or not finite(size.Z)
		or size.X <= 0 or size.Y <= 0 or size.Z <= 0 then
		return false, "geometry_0 size must be finite and positive on every axis"
	end

	local attachments: { [string]: Attachment } = {}
	for _, name in { "MuzzleAttachment", "EjectAttachment" } do
		local match: Instance? = nil
		-- The runtime audit checks the whole gun, not only direct mesh children.
		for _, descendant in gun:GetDescendants() do
			if descendant.Name == name then
				if match then
					return false, "duplicate " .. name .. " instances"
				end
				match = descendant
			end
		end
		if not match or not match:IsA("Attachment") or match.Parent ~= mesh then
			return false, name .. " must be an existing Attachment directly under geometry_0"
		end
		local attachment = match :: Attachment
		if not finiteFrame(attachment.CFrame) then
			return false, name .. " has a non-finite local CFrame"
		end
		attachments[name] = attachment
	end

	local muzzle = attachments.MuzzleAttachment.CFrame
	local eject = attachments.EjectAttachment.CFrame
	local values: { [string]: any } = {
		GunAttachmentCalibrationMeshId = meshId,
		GunAttachmentCalibrationSize = size,
		MuzzleAttachmentCFrame = muzzle,
		EjectAttachmentCFrame = eject,
	}
	local previous: { [string]: any } = { [VERIFIED] = mesh:GetAttribute(VERIFIED) }
	for _, name in ATTRIBUTE_NAMES do
		previous[name] = mesh:GetAttribute(name)
	end

	-- No yields: invalidate before replacing the record and publish Verified last.
	-- If a write fails, restore the original record; never publish a partial one.
	local ok, err = pcall(function()
		mesh:SetAttribute(VERIFIED, false)
		for _, name in ATTRIBUTE_NAMES do
			mesh:SetAttribute(name, values[name])
		end
		mesh:SetAttribute(VERIFIED, true)
	end)
	if not ok then
		local rollbackOk, rollbackErr = pcall(function()
			mesh:SetAttribute(VERIFIED, false)
			for _, name in ATTRIBUTE_NAMES do
				mesh:SetAttribute(name, previous[name])
			end
			mesh:SetAttribute(VERIFIED, previous[VERIFIED])
		end)
		if not rollbackOk then
			return false, "attribute write failed: " .. tostring(err)
				.. "; rollback also failed: " .. tostring(rollbackErr)
				.. "; inspect the calibration attributes before saving"
		end
		return false, "attribute write failed; previous attributes restored: " .. tostring(err)
	end

	print("[GunCalibration] " .. mesh:GetFullName()
		.. " | MeshId: " .. meshId
		.. string.format(" | Size: (%.17g, %.17g, %.17g)", size.X, size.Y, size.Z))
	print("[GunCalibration] MuzzleAttachment local: " .. frameText(muzzle))
	print("[GunCalibration] EjectAttachment local: " .. frameText(eject))
	return true, nil
end

local selected = Selection:Get()
local seen: { [Instance]: { success: boolean, failure: string? } } = {}
local calibrated, failed, duplicates = 0, 0, 0
if #selected == 0 then
	warn("[GunCalibration] Nothing selected; select one or more manually inspected guns.")
end
for _, instance in selected do
	local gun, reason = resolveGun(instance)
	if not gun then
		failed += 1
		warn("[GunCalibration] " .. instance:GetFullName() .. ": " .. (reason or "invalid selection"))
	elseif seen[gun] then
		duplicates += 1
		local previousResult = seen[gun]
		if not previousResult.success then
			failed += 1
			warn("[GunCalibration] " .. instance:GetFullName() .. ": " .. (previousResult.failure or "calibration failed"))
		end
	else
		local ok, success, failure = pcall(capture, gun)
		if ok and success then
			seen[gun] = { success = true }
			calibrated += 1
		else
			local message = tostring(if ok then failure else success)
			seen[gun] = { success = false, failure = message }
			failed += 1
			warn("[GunCalibration] " .. instance:GetFullName() .. ": " .. message)
		end
	end
end
print(string.format("[GunCalibration] Recorded %d gun(s); %d failed selection(s); %d duplicate selection(s) skipped. Save the Studio place.",
	calibrated, failed, duplicates))
end

return { Run = Run }
