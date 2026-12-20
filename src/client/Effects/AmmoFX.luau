
--!strict

-- Client-only visuals; the server raycast remains authoritative.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Debris = game:GetService("Debris")

local shared = ReplicatedStorage.Shared
local AmmoTemplates = require(shared.Ammunition.AmmoTemplates)
local CasingMotion = require(script.Parent.CasingMotion)

local FLIGHT_SPEED = 300 -- studs/second
local FLIGHT_CLEANUP_GRACE = 0.25
local END_HOLD = 0.03
local CASING_LIFETIME = 4
-- After a surface impact the live round falls, tumbles and rolls like the
-- casing; this lifetime covers the drop and the visible roll before cleanup.
local ROUND_ROLL_LIFETIME = 5
local CASING_SPIN = Vector3.new(0.5, 0.5, 0.5) -- radians/second in eject-frame space
local TEMPLATE_WAIT_SECONDS = 2
-- Enable the new visuals only after each gun's muzzle and ejection point
-- have been inspected against its own geometry. Each entry maps the gun's
-- ToolName to the ammo class whose calibrated visuals it is enabled for.
local CALIBRATED_GUNS: { [string]: string } = {
	["Qing Matchlock Pistol"] = "Pistol",
	["Engraved Brass Flintlock Pistol"] = "Pistol",
	["Colt Single-Action Revolver"] = "Pistol",
	["Webley Mk IV Revolver"] = "Pistol",
	["Schofield Frontier Revolver"] = "Pistol",
	["Mauser C96 Box Cannon Pistol"] = "Pistol",
	["Hanyang 88 Bolt-Action Rifle"] = "Rifle",
	["Winchester 1873 Lever-Action Carbine Rifle"] = "Rifle",
	["Qing Jingal Sharpshooter Rifile"] = "Rifle",
	["Imperial Cavalry Carbine Rifile"] = "Rifle",
	["Double-Barrel Coach Gun Shotgun"] = "Shotgun",
	["Qing Niǎoqiāng (Bird Gun) Shotgun"] = "Shotgun",
}

local fxContainer: Folder? = nil
local function getContainer(): Folder
	if fxContainer and fxContainer.Parent then
		return fxContainer
	end
	local container = Instance.new("Folder")
	container.Name = "AmmoFX"
	container.Parent = workspace
	fxContainer = container
	return container
end

local function isFinite(value: number): boolean
	return value == value and math.abs(value) < math.huge
end

local function finiteVector(value: Vector3): boolean
	return isFinite(value.X) and isFinite(value.Y) and isFinite(value.Z)
end

local function finiteCFrame(value: CFrame): boolean
	for _, component in { value:GetComponents() } do
		if not isFinite(component) then
			return false
		end
	end
	return true
end

-- Reject duplicate names rather than choosing an arbitrary replica.
local function uniqueChild(parent: Instance, name: string): Instance?
	local found: Instance? = nil
	for _, child in parent:GetChildren() do
		if child.Name == name then
			if found then
				return nil
			end
			found = child
		end
	end
	return found
end

local function cloneTemplate(gunName: string, ammoClass: string, kind: string, anchored: boolean): Model?
	local spec: AmmoTemplates.TemplateSpec? = nil
	for _, candidate in AmmoTemplates.Specs do
		if candidate.Class == ammoClass and candidate.Kind == kind then
			spec = candidate
			break
		end
	end
	if not spec then
		warn(string.format("[AmmoFX] Gun %s: missing template spec for class %s, kind %s", gunName, ammoClass, kind))
		return nil
	end

	local path = AmmoTemplates.RootPath .. "." .. spec.Folder .. "." .. spec.Name
	local deadline = os.clock() + TEMPLATE_WAIT_SECONDS
	local template: Model? = nil
	local reason = "missing or ambiguous master"
	repeat
		local root = uniqueChild(shared, "Ammunition")
		local folder = if root and root:IsA("Folder") then uniqueChild(root, spec.Folder) else nil
		local candidate = if folder and folder:IsA("Folder") then uniqueChild(folder, spec.Name) else nil
		if candidate and candidate:IsA("Model") then
			local part = candidate:FindFirstChildWhichIsA("BasePart", true)
			local stripe = part and part:FindFirstChild("AmmoClassStripe")
			local ok, size = pcall(function() return candidate:GetExtentsSize() end)
			if candidate:GetAttribute(AmmoTemplates.ModelReadyAttribute) ~= true then
				reason = "master readiness attribute"
			elseif not part then
				reason = "master BasePart"
			elseif not stripe or not stripe:IsA("CylinderHandleAdornment") or stripe.Adornee ~= part then
				reason = "AmmoClassStripe or its Adornee"
			elseif not ok or typeof(size) ~= "Vector3" or not finiteVector(size)
				or size.X <= 0 or size.Y <= 0 or size.Z <= 0
				or math.abs(math.max(size.X, size.Y, size.Z) - spec.TargetLongest) > AmmoTemplates.Tolerance then
				reason = "scaled master extents"
			else
				template = candidate
				break
			end
		end
		if os.clock() < deadline then RunService.Heartbeat:Wait() end
	until os.clock() >= deadline
	if not template then
		warn(string.format("[AmmoFX] Gun %s, class %s: missing or unready %s in %s", gunName, ammoClass, reason, path))
		return nil
	end

	local model = template:Clone()
	if not model then
		warn(string.format("[AmmoFX] Gun %s, class %s: template %s cannot be cloned", gunName, ammoClass, path))
		return nil
	end
	model.PrimaryPart = model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart", true)
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.Anchored = anchored
			part.CanCollide = false -- also avoids collisions with the gun; no ground bounce
			part.CanQuery = false
			part.CanTouch = false
			part.CastShadow = false
		elseif CALIBRATED_GUNS[gunName] == ammoClass
			and part.Name == "AmmoClassStripe" and part:IsA("CylinderHandleAdornment") then
			-- The real artwork already has its own markings. The
			-- diagnostic stripe must not cover the artwork on shot clones.
			part.Visible = false
		end
	end
	return model
end

local function weldToPrimary(model: Model, primary: BasePart)
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") and part ~= primary then
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = primary
			weld.Part1 = part
			weld.Parent = primary
		end
	end
end

local function drawRound(gunName: string, ammoClass: string, muzzle: CFrame, goal: Vector3)
	local model = cloneTemplate(gunName, ammoClass, "LiveRound", true)
	if not model then
		return
	end

	-- The +Y nose is an assumption, not a visual verification. A CFrame
	-- attribute AmmoNoseRotation supplies an asset-local rotation after the
	-- default alignment; its translation is deliberately ignored.
	local calibration = model:GetAttribute("AmmoNoseRotation")
	local rotation = CFrame.Angles(-math.pi / 2, 0, 0)
	if calibration ~= nil then
		if typeof(calibration) == "CFrame" and finiteCFrame(calibration) then
			rotation *= calibration.Rotation
		else
			warn(string.format("[AmmoFX] Gun %s, class %s: invalid AmmoNoseRotation on %s", gunName, ammoClass, model.Name))
		end
	end

	local origin = muzzle.Position
	local offset = goal - origin
	local distance = offset.Magnitude
	if not finiteVector(offset) or not isFinite(distance) then
		warn(string.format("[AmmoFX] Gun %s, class %s: invalid distance from MuzzleCFrame to TracerEnd", gunName, ammoClass))
		model:Destroy()
		return
	end
	-- Spawn at the exact marker position with the round's nose on the shot line.
	local initial = if distance > 0 then CFrame.lookAt(origin, goal) * rotation else muzzle * rotation
	model:PivotTo(initial)
	model.Parent = getContainer()
	if distance == 0 then
		Debris:AddItem(model, END_HOLD)
		return
	end

	local direction = offset / distance
	local duration = distance / FLIGHT_SPEED
	local elapsed = 0
	-- At the impact the round hands off to the casing's audited bounce and
	-- roll motion with a share of its flight speed; the failsafe below must
	-- not destroy the model after that hand-off.
	local handedOff = false
	local heartbeat: RBXScriptConnection? = nil
	heartbeat = RunService.Heartbeat:Connect(function(dt: number)
		if not model.Parent then
			if heartbeat then heartbeat:Disconnect() end
			return
		end
		elapsed += dt
		local position = if elapsed >= duration then goal else origin + direction * (elapsed * FLIGHT_SPEED)
		-- lookAt points local -Z forward. Rx(-pi/2) maps asset +Y to -Z;
		-- the opposite sign would point its assumed nose backwards.
		model:PivotTo(CFrame.lookAt(position, position + direction) * rotation)
		if elapsed >= duration then
			if heartbeat then heartbeat:Disconnect() end
			handedOff = true
			-- The goal sits exactly on the hit surface; pull the round's whole
			-- box back onto the shooter side for the hand-off, otherwise the
			-- first contact sweep can miss the face its origin lies on.
			local _, roundSize = model:GetBoundingBox()
			local pullback = math.max(roundSize.X, roundSize.Y, roundSize.Z) * 0.5 + 0.05
			-- The impact frame keeps the round's nose down the shot line;
			-- CasingMotion bounces the remainder off the surface and takes over.
			CasingMotion.Start(model, CFrame.lookAt(goal - direction * pullback, goal + direction) * rotation,
				ROUND_ROLL_LIFETIME, direction * (FLIGHT_SPEED * 0.15))
		end
	end)
	-- Failsafe also disconnects if the visual is destroyed or frames stop; it
	-- must leave the model alone once the post-impact roll owns its cleanup.
	task.delay(duration + FLIGHT_CLEANUP_GRACE, function()
		if heartbeat then heartbeat:Disconnect() end
		if not handedOff and model.Parent then model:Destroy() end
	end)
end

local function ejectCasing(gunName: string, ammoClass: string, eject: CFrame)
	-- Untested guns keep their existing presentation until calibrated.
	local calibrated = CALIBRATED_GUNS[gunName] == ammoClass
	local model = cloneTemplate(gunName, ammoClass, "SpentCasing", calibrated)
	if not model then
		return
	end
	local primary = model.PrimaryPart
	if not primary then
		warn(string.format("[AmmoFX] Gun %s, class %s: cloned casing %s has no BasePart", gunName, ammoClass, model.Name))
		model:Destroy()
		return
	end
	if calibrated then
		if ammoClass == "Pistol" then
			-- The supplied pistol round is Y-long and the casing is X-long.
			-- Match the clone's length and cross-section without changing either
			-- master, its mesh ID, or its appearance properties.
			local round = cloneTemplate(gunName, ammoClass, "LiveRound", true)
			local roundPart = round and round.PrimaryPart
			if roundPart and primary:IsA("MeshPart") and roundPart:IsA("MeshPart") then
				local size = roundPart.Size
				primary.Size = Vector3.new(size.Y, size.X, size.Z)
				local stripe = primary:FindFirstChild("AmmoClassStripe")
				if stripe and stripe:IsA("CylinderHandleAdornment") then
					stripe.Height = primary.Size.X * 0.12
					stripe.Radius = math.max(primary.Size.Y, primary.Size.Z) * 0.515
					stripe.CFrame = CFrame.new(-primary.Size.X * 0.15, 0, 0) * CFrame.Angles(0, math.pi / 2, 0)
				end
			else
				warn(string.format("[AmmoFX] Gun %s: cannot match casing dimensions to pistol round", gunName))
			end
			if round then round:Destroy() end
		else
			-- Rifle and shotgun casings are Y-long like their rounds and keep
			-- their calibrated master dimensions as-is.
		end
		model.Parent = getContainer()
		CasingMotion.Start(model, eject, CASING_LIFETIME)
		return
	end
	weldToPrimary(model, primary)
	model:PivotTo(eject)
	model.Parent = getContainer()
	-- For an outward-facing eject attachment: Look is outward, Up is gun up,
	-- and Right is gun forward (not the ejection direction).
	primary.AssemblyLinearVelocity = eject.LookVector * 8 + eject.UpVector * 4 + eject.RightVector * 2
	primary.AssemblyAngularVelocity = eject:VectorToWorldSpace(CASING_SPIN)
	Debris:AddItem(model, CASING_LIFETIME)
end

local AmmoFX = {}

function AmmoFX.ShotFX(payload: {
	GunName: string?,
	MuzzleCFrame: CFrame?,
	EjectCFrame: CFrame?,
	TracerEnd: Vector3,
	AmmoClass: string?,
})
	if typeof(payload) ~= "table" then
		warn("[AmmoFX] Gun <unknown>, class <unknown>: invalid ShotFX payload")
		return
	end
	local gunName = if type(payload.GunName) == "string" and payload.GunName ~= "" then payload.GunName else "<unknown>"
	local ammoClass = payload.AmmoClass
	if type(ammoClass) ~= "string" or (ammoClass ~= "Pistol" and ammoClass ~= "Rifle" and ammoClass ~= "Shotgun") then
		warn(string.format("[AmmoFX] Gun %s: missing or invalid AmmoClass %s", gunName, tostring(ammoClass)))
		return
	end

	local muzzle = payload.MuzzleCFrame
	local tracerEnd = payload.TracerEnd
	local validMuzzle = typeof(muzzle) == "CFrame" and finiteCFrame(muzzle)
	local validEnd = typeof(tracerEnd) == "Vector3" and finiteVector(tracerEnd)
	if not validMuzzle then
		warn(string.format("[AmmoFX] Gun %s, class %s: missing or invalid MuzzleCFrame (MuzzleAttachment)", gunName, ammoClass))
	end
	if not validEnd then
		warn(string.format("[AmmoFX] Gun %s, class %s: missing or invalid TracerEnd", gunName, ammoClass))
	end
	if validMuzzle and validEnd then
		task.spawn(drawRound, gunName, ammoClass, muzzle :: CFrame, tracerEnd :: Vector3)
	end

	local eject = payload.EjectCFrame
	if typeof(eject) == "CFrame" and finiteCFrame(eject) then
		task.spawn(ejectCasing, gunName, ammoClass, eject)
	else
		warn(string.format("[AmmoFX] Gun %s, class %s: missing or invalid EjectCFrame (EjectAttachment)", gunName, ammoClass))
	end
end

return AmmoFX
