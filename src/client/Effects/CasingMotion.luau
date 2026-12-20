--!strict

-- Client-only motion for an existing, already-sized casing clone.
local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local MAX_STEP = 1 / 30
local MAX_STEPS_PER_FRAME = 120
local MAX_IGNORED_HITS = 64
local SURFACE_GAP = 0.01
local SPIN = Vector3.new(0.5, 0.5, 0.5)

local function ignoredAncestor(instance: Instance): Instance?
	local current: Instance? = instance
	while current and current ~= workspace do
		if current:IsA("Tool") or current:IsA("Camera") then
			return current
		end
		local name = string.lower(current.Name)
		if name == "ammofx" or name == "fx" or name == "effects"
			or string.find(name, "viewmodel", 1, true) then
			return current
		end
		current = current.Parent
	end
	return nil
end

local CasingMotion = {}

-- Parent the clone before calling, or it will be parented to Workspace.
-- The caller owns cloning and sizing; this function never creates another model.
function CasingMotion.Start(model: Model, eject: CFrame, lifetime: number): ()
	if lifetime ~= lifetime or lifetime == math.huge or lifetime <= 0 then
		model:Destroy()
		return
	end
	if not model:FindFirstChildWhichIsA("BasePart", true) then
		model:Destroy()
		return
	end

	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.Anchored = true
			descendant.CanCollide = false
			descendant.CanQuery = false
			descendant.CanTouch = false
		end
	end
	model:PivotTo(eject)
	if not model.Parent then
		model.Parent = workspace
	end

	-- Keep the bounding box relative to the pivot so off-center pivots and
	-- rotated multi-part models rest above the hit plane rather than inside it.
	local bounds, size = model:GetBoundingBox()
	local relativeBounds = eject:ToObjectSpace(bounds)
	local velocity = eject.LookVector * 8 + eject.UpVector * 4 + eject.RightVector * 2
	local position = eject.Position
	local rotation = eject.Rotation
	local elapsed = 0
	local deadline = os.clock() + lifetime
	local heartbeat: RBXScriptConnection? = nil
	local destroying: RBXScriptConnection? = nil
	local function disconnect()
		if heartbeat then heartbeat:Disconnect(); heartbeat = nil end
		if destroying then destroying:Disconnect(); destroying = nil end
	end

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true

	-- Debris owns the clone even after motion stops; the delayed callback also
	-- disconnects if Heartbeat stops or the clone is removed before expiration.
	Debris:AddItem(model, lifetime)
	task.delay(lifetime, disconnect)
	destroying = model.Destroying:Connect(disconnect)
	heartbeat = RunService.Heartbeat:Connect(function(dt: number)
		if not model.Parent or os.clock() >= deadline then
			disconnect()
			return
		end
		local remaining = math.min(math.max(dt, 0), lifetime - elapsed)
		if remaining <= 0 then
			if elapsed >= lifetime then disconnect() end
			return
		end

		local excluded: { Instance } = { model }
		local camera = workspace.CurrentCamera
		if camera then table.insert(excluded, camera) end
		for _, player in Players:GetPlayers() do
			if player.Character then table.insert(excluded, player.Character) end
		end
		for _, name in { "AmmoFX", "FX", "Effects" } do
			local folder = workspace:FindFirstChild(name)
			if folder and folder:IsA("Folder") then table.insert(excluded, folder) end
		end

		-- Consume the whole frame rather than discarding time. Normally each
		-- segment is <= MAX_STEP; exceptionally long frames use a bounded
		-- number of longer, still-swept segments rather than slowing the effect.
		local steps = math.min(MAX_STEPS_PER_FRAME, math.max(1, math.ceil(remaining / MAX_STEP)))
		local step = remaining / steps
		for _ = 1, steps do
			local gravity = Vector3.new(0, -workspace.Gravity, 0)
			local displacement = velocity * step + gravity * (0.5 * step * step)
			local nextRotation = rotation * CFrame.Angles(SPIN.X * step, SPIN.Y * step, SPIN.Z * step)
			local result: RaycastResult? = nil
			if displacement.Magnitude > 0 then
				local exhausted = true
				for _ = 1, MAX_IGNORED_HITS do
					params.FilterDescendantsInstances = excluded
					local hit = workspace:Raycast(position, displacement, params)
					if not hit then
						exhausted = false
						break
					end
					local ignored = ignoredAncestor(hit.Instance)
					if not ignored then
						result = hit
						exhausted = false
						break
					end
					table.insert(excluded, ignored)
				end
				-- If filtering is overwhelmed, stop instead of tunneling through
				-- a potentially valid surface behind the ignored instances.
				if exhausted then disconnect(); return end
			end
			if result then
				local boxRotation = nextRotation * relativeBounds.Rotation
				local normal = result.Normal
				local radius = (math.abs(normal:Dot(boxRotation.RightVector)) * size.X
					+ math.abs(normal:Dot(boxRotation.UpVector)) * size.Y
					+ math.abs(normal:Dot(boxRotation.LookVector)) * size.Z) * 0.5
				local centerOffset = nextRotation:VectorToWorldSpace(relativeBounds.Position)
				local restingPosition = result.Position + normal * (radius + SURFACE_GAP) - centerOffset
				model:PivotTo(CFrame.new(restingPosition) * nextRotation)
				disconnect()
				return
			end
			position += displacement
			velocity += gravity * step
			rotation = nextRotation
		end
		elapsed += remaining
		model:PivotTo(CFrame.new(position) * rotation)
		if elapsed >= lifetime then disconnect() end
	end)
end

return CasingMotion