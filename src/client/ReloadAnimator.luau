--!strict

-- Procedural reload animation: samples a weapon's ReloadProfile (pose
-- keyframes + timed impulse events) into a palm-space offset CFrame that
-- ViewModel and GunController layer on top of the normal hold/aim pose.
-- Poses interpolate smoothstep between neighboring keyframes; events kick
-- small springs (bounce, tap, jolt, snap) whose decay sells the mechanical
-- weight of each reload gesture, and Shake events feed GetShake() for an
-- additive camera FieldOfView jitter.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local WeaponTypes = require(ReplicatedStorage.Shared.WeaponConfigs.WeaponConfig)

type ReloadProfile = WeaponTypes.ReloadProfile
type ReloadEvent = WeaponTypes.ReloadEvent
type ReloadPose = WeaponTypes.ReloadPose

-- Spring kick magnitudes (initial velocities): peaks land where the reload
-- gesture reads as a small, subtle mechanical jolt.
local BOUNCE_DROP_VEL = 1.7 -- studs/s; drop peaks near 0.08 studs at stiffness 120 (revolver cylinder loads)
local TAP_DROP_VEL = 0.7 -- studs/s; drop peaks near 0.03 studs at stiffness 90 (shell/charge taps)
local JOLT_BACK_VEL = 1.1 -- studs/s; forward/back peaks near 0.06 studs (bolt/lever rack)
local SNAP_PITCH_VEL = 85 -- deg/s; pitch peaks near 4 degrees muzzle-up (hinge snap-shut)
local JOLT_PITCH_VEL = 50 -- deg/s; pitch peaks near 3 degrees muzzle-up, riding the rack
-- Impulse springs return to rest on these characteristics.
local STIFFNESS_HARD = 120 -- Bounce/Snap: snappier, lighter return
local STIFFNESS_SOFT = 90 -- Tap/Jolt: looser, heavier return
local SPRING_DAMPING = 12 -- fraction of spring velocity bled off per second
local SHAKE_DECAY = 0.25 -- seconds for a Shake's amplitude to die out
local SHAKE_MAX_DEG = 0.8 -- peak random FieldOfView jitter while the shake is strong

local activeProfile: ReloadProfile? = nil
local activeDuration = 1
local eventIndex = 0
local lastOffset: CFrame = CFrame.identity
local shakeAmplitude = 0

-- Impulse springs (studs for drop/back, degrees for pitch), all at rest
-- between reloads. Drop sinks toward the ground, back is palm-space Z
-- (positive toward the player), pitch raises the muzzle when positive.
local dropPos, dropVel = 0, 0
local dropStiffness = STIFFNESS_SOFT
local backPos, backVel = 0, 0
local pitchPos, pitchVel = 0, 0
local pitchStiffness = STIFFNESS_HARD

local function stepSpring(pos: number, vel: number, stiffness: number, dt: number): (number, number)
	pos += vel * dt
	vel = vel * (1 - math.min(SPRING_DAMPING * dt, 1)) - pos * stiffness * dt
	return pos, vel
end

local function fireEvent(event: ReloadEvent)
	local strength = event.Strength or 1
	local name = event.Name
	if name == "Bounce" then
		-- Rhythmic wrist-bounce: kicks the gun downward, springy return.
		dropVel -= BOUNCE_DROP_VEL * strength
		dropStiffness = STIFFNESS_HARD
	elseif name == "Tap" then
		-- Small loading tap: lighter downward kick.
		dropVel -= TAP_DROP_VEL * strength
		dropStiffness = STIFFNESS_SOFT
	elseif name == "JoltBack" then
		-- Bolt/lever rack: first step throws the gun toward the player.
		backVel += JOLT_BACK_VEL * strength
		pitchVel += JOLT_PITCH_VEL * strength
		pitchStiffness = STIFFNESS_SOFT
	elseif name == "JoltForward" then
		-- Second rack step slams it back onto target, muzzle up a touch.
		backVel -= JOLT_BACK_VEL * strength
		pitchVel += JOLT_PITCH_VEL * strength * 0.6
		pitchStiffness = STIFFNESS_SOFT
	elseif name == "Snap" then
		-- Hinge snap-shut: quick muzzle-up kick, fast snappy decay.
		pitchVel += SNAP_PITCH_VEL * strength
		pitchStiffness = STIFFNESS_HARD
	elseif name == "Shake" then
		-- Coach-gun snap-shut: feeds a decaying camera shake.
		shakeAmplitude = math.max(shakeAmplitude, strength)
	end
end

-- Piecewise smoothstep between neighboring keyframes (sorted by t), holding
-- the first pose before it and the last pose after it.
local function samplePoses(poses: { ReloadPose }, alpha: number): (number, number, number, number)
	local count = #poses
	if count == 0 then
		return 0, 0, 0, 0
	end
	local first = poses[1]
	if count == 1 or alpha <= first.t then
		return first.Pitch, first.Yaw, first.Roll, first.Drop
	end
	local last = poses[count]
	if alpha >= last.t then
		return last.Pitch, last.Yaw, last.Roll, last.Drop
	end
	for i = 1, count - 1 do
		local a = poses[i]
		local b = poses[i + 1]
		if alpha >= a.t and alpha <= b.t then
			local u = (alpha - a.t) / math.max(b.t - a.t, 1e-6)
			u = u * u * (3 - 2 * u)
			return a.Pitch + (b.Pitch - a.Pitch) * u,
				a.Yaw + (b.Yaw - a.Yaw) * u,
				a.Roll + (b.Roll - a.Roll) * u,
				a.Drop + (b.Drop - a.Drop) * u
		end
	end
	return last.Pitch, last.Yaw, last.Roll, last.Drop
end

local ReloadAnimator = {}

-- Starts a reload: stores the profile, resets the event index and springs.
function ReloadAnimator.Begin(profile: ReloadProfile, duration: number)
	activeProfile = profile
	activeDuration = math.max(duration, 0.01)
	eventIndex = 0
	dropPos, dropVel = 0, 0
	backPos, backVel = 0, 0
	pitchPos, pitchVel = 0, 0
	shakeAmplitude = 0
	lastOffset = CFrame.identity
end

-- Called every frame while reloading. elapsedNow = seconds since reload
-- start. Fires each profile event exactly once as the clock crosses its t,
-- samples the pose track at the normalized alpha, integrates the springs
-- toward zero, and returns the palm-space offset CFrame.
function ReloadAnimator.Update(elapsedNow: number, dt: number): CFrame
	local profile = activeProfile
	-- Springs always decay toward rest, even after a Cancel, so leftover
	-- impulse motion settles out instead of freezing mid-jolt.
	dropPos, dropVel = stepSpring(dropPos, dropVel, dropStiffness, dt)
	backPos, backVel = stepSpring(backPos, backVel, STIFFNESS_SOFT, dt)
	pitchPos, pitchVel = stepSpring(pitchPos, pitchVel, pitchStiffness, dt)
	shakeAmplitude = math.max(0, shakeAmplitude - dt / SHAKE_DECAY)
	if not profile then
		lastOffset = CFrame.identity
		return CFrame.identity
	end
	local alpha = math.clamp(elapsedNow / activeDuration, 0, 1)
	local events = profile.Events
	if events then
		-- Walk the (t-sorted) event list forward; each fires exactly once.
		while eventIndex < #events do
			local nextEvent = events[eventIndex + 1]
			if alpha >= nextEvent.t then
				eventIndex += 1
				fireEvent(nextEvent)
			else
				break
			end
		end
	end
	local pitch, yaw, roll, drop = samplePoses(profile.Poses, alpha)
	lastOffset = CFrame.Angles(math.rad(pitch), math.rad(yaw), math.rad(roll))
		* CFrame.new(0, -drop + dropPos, backPos)
	return lastOffset
end

-- Clears active state; the springs decay out on subsequent Update calls.
function ReloadAnimator.Cancel()
	activeProfile = nil
	eventIndex = 0
	lastOffset = CFrame.identity
end

-- Returns the last Update result (identity when none) — used for third-person.
function ReloadAnimator.CurrentOffset(): CFrame
	return lastOffset
end

-- Additive camera FieldOfView delta from Shake events that decays to 0.
function ReloadAnimator.GetShake(): number
	if shakeAmplitude <= 0 then
		return 0
	end
	return (math.random() * 2 - 1) * SHAKE_MAX_DEG * shakeAmplitude
end

return ReloadAnimator
