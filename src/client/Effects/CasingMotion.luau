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
-- Bounce and roll tuning: fast contacts bounce a little, a soft contact lands
-- the casing, and it then rolls along the surface while friction drains its
-- tangent speed until it settles.
local BOUNCE_RESTITUTION = 0.35 -- kept fraction of normal speed on a bounce
local BOUNCE_TANGENT_KEEP = 0.6 -- kept fraction of tangent speed on contact
local ROLL_FRICTION = 3.2 -- exponential decay rate of roll speed per second
local ROLL_MIN_SPEED = 1.2 -- below this roll speed the casing settles
local SETTLE_MIN_NORMAL = 0.5 -- below this contact normal speed it lands rather than bounces
local ANCHOR_MARGIN = 0.1 -- studs past the box radius that the ground probe reaches
local AXIS_EPSILON = 1e-4 -- below this cross magnitude the roll axis is degenerate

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
-- initialVelocity is optional: when given, it drives the first contact instead of
-- the eject-frame default (Look·8 + Up·4 + Right·2), so the same bounce-and-roll
-- body also serves a live round hand-off after a surface impact.
function CasingMotion.Start(model: Model, eject: CFrame, lifetime: number, initialVelocity: Vector3?): ()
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

	-- Half extent of the bounding box along a world direction, so a casing
	-- lying on its side rests with its true contact radius, not its length.
	local function halfExtent(atRotation: CFrame, direction: Vector3): number
		local boxRotation = atRotation * relativeBounds.Rotation
		return 0.5 * (math.abs(direction:Dot(boxRotation.RightVector)) * size.X
			+ math.abs(direction:Dot(boxRotation.UpVector)) * size.Y
			+ math.abs(direction:Dot(boxRotation.LookVector)) * size.Z)
	end

	-- An explicit initial velocity (the live-round hand-off) is honored only
	-- when it is finite; anything else falls back to the eject-frame default.
	local velocity: Vector3 = eject.LookVector * 8 + eject.UpVector * 4 + eject.RightVector * 2
	if initialVelocity then
		local v = initialVelocity :: Vector3
		if v.X == v.X and v.Y == v.Y and v.Z == v.Z
			and math.abs(v.X) < math.huge and math.abs(v.Y) < math.huge and math.abs(v.Z) < math.huge then
			velocity = v
		end
	end
	local position = eject.Position
	local rotation = eject.Rotation
	local elapsed = 0
	local deadline = os.clock() + lifetime
	local rolling = false
	local groundNormal: Vector3? = nil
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
			local nextRotation = rotation
			local displacement = Vector3.zero

			if rolling and workspace.Gravity <= 1e-6 then
				-- A grounded roll is meaningless without gravity; the explicit
				-- ground probe below also needs a unit gravity direction.
				rolling = false
			end
			if rolling then
				local speed = velocity.Magnitude
				if speed < ROLL_MIN_SPEED then
					velocity = Vector3.zero
				else
					-- Roll toward the travel direction on the carried-over
					-- contact normal, at the speed a rolling body keeps.
					velocity = velocity * math.exp(-ROLL_FRICTION * step)
					local normal = groundNormal
					if normal and velocity.Magnitude > AXIS_EPSILON then
						local axis = normal:Cross(velocity.Unit)
						if axis.Magnitude > AXIS_EPSILON then
							local contactRadius = math.max(halfExtent(rotation, normal), 0.05)
							nextRotation = rotation * CFrame.fromAxisAngle(
								axis.Unit, velocity.Magnitude * step / contactRadius)
						end
					end
				end
				-- While rolling, gravity only presses toward the surface; the
				-- tangential speed carries the motion. The explicit ground
				-- probe below re-anchors every step, so the glue holds at any
				-- frame rate regardless of how small the gravity drift is.
				displacement = velocity * step + gravity * (0.5 * step * step)
			else
				-- Tumble freely in the air around the eject-frame spin axis.
				nextRotation = rotation * CFrame.Angles(SPIN.X * step, SPIN.Y * step, SPIN.Z * step)
				displacement = velocity * step + gravity * (0.5 * step * step)
			end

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

			rotation = nextRotation
			local settled = false
			if result then
				local normal = result.Normal
				local normalSpeed = velocity:Dot(normal)
				local tangent = velocity - normal * normalSpeed
				if rolling then
					-- Glue to the surface: drop the normal component; friction
					-- in the roll step drains the tangential speed.
					velocity = tangent
				elseif math.abs(normalSpeed) > SETTLE_MIN_NORMAL then
					-- A fast hit deflects: damped tangent plus a small reflected
					-- normal component leaving along the surface normal, still
					-- tumbling. The normal points out of the surface toward the
					-- clone, so the reflected part must be positive along it.
					velocity = tangent * BOUNCE_TANGENT_KEEP + normal * (math.abs(normalSpeed) * BOUNCE_RESTITUTION)
				else
					-- A soft contact lands the casing: roll along the surface.
					rolling = true
					velocity = tangent * BOUNCE_TANGENT_KEEP
				end
				groundNormal = normal
				-- Rest the bounding box above the hit plane for the next step.
				local radius = halfExtent(rotation, normal)
				local centerOffset = rotation:VectorToWorldSpace(relativeBounds.Position)
				position = result.Position + normal * (radius + SURFACE_GAP) - centerOffset
				if velocity.Magnitude < AXIS_EPSILON then
					settled = true
				end
			end

			if not result then
				position += displacement
				if rolling then
					-- The surface is below: probe straight down far enough to
					-- reach it regardless of frame rate and re-anchor the box.
					local down = gravity.Unit
					local reach = halfExtent(rotation, down) + SURFACE_GAP + 0.5 * workspace.Gravity * step * step
							+ ANCHOR_MARGIN
					local probe = workspace:Raycast(position, down * reach, params)
					if probe then
						groundNormal = probe.Normal
						local radius = halfExtent(rotation, probe.Normal)
						local centerOffset = rotation:VectorToWorldSpace(relativeBounds.Position)
						position = probe.Position + probe.Normal * (radius + SURFACE_GAP) - centerOffset
						if velocity.Magnitude < AXIS_EPSILON then
							model:PivotTo(CFrame.new(position) * rotation)
							disconnect()
							return
						end
					else
						-- Left the surface (a ledge or edge): fall freely again.
						rolling = false
						velocity += gravity * step
					end
				else
					-- Kinematically exact gravity update for the next segment.
					velocity += gravity * step
				end
			elseif settled then
				model:PivotTo(CFrame.new(position) * rotation)
				disconnect()
				return
			end
			elapsed += step
		end
		model:PivotTo(CFrame.new(position) * rotation)
		if elapsed >= lifetime then disconnect() end
	end)
end

return CasingMotion
