--!strict

-- Client-side gun VFX driven by the server's GunFX RemoteEvent broadcast.
-- Everything is built in code from built-in engine particle textures; no
-- uploaded assets. Each shot spawns short-lived anchored parts with burst
-- emitters that clean themselves up, so there is no shared state between shots.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local GunUIBuilder = require(ReplicatedStorage.Shared.WeaponConfigs["Gun UI"].GunUIBuilder)
local AmmoFX = require(script.Parent.AmmoFX)

local TEXTURE_FIRE = "rbxasset://textures/particles/fire_main.dds"
local TEXTURE_SPARKS = "rbxasset://textures/particles/sparkles_main.dds"
local TEXTURE_SMOKE = "rbxasset://textures/particles/smoke_main.dds"

local COLOR_TRACER = Color3.fromRGB(255, 205, 120)

-- Cleanup delays live just past the longest particle in each effect.
local MUZZLE_CLEANUP_BLACKPOWDER = 2.5
local MUZZLE_CLEANUP_SMOKELESS = 1.0
local TRACER_FADE = 0.08
local TRACER_CLEANUP = 0.1
local HIT_FLASH = 0.15

type EmitterProps = { [string]: any }

-- One invisible anchor for an emitter, beam end or highlight. All VFX parts
-- ignore physics, raycasts and shadows so they never interfere with gameplay.
local function makeVFXPart(name: string, cframe: CFrame): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	part.Size = Vector3.one
	part.CFrame = cframe
	part.Parent = workspace
	return part
end

-- Burst-only emitter: never Enabled, the caller decides the count via Emit().
local function makeEmitter(part: Instance, texture: string, props: EmitterProps): ParticleEmitter
	local emitter = Instance.new("ParticleEmitter")
	emitter.Texture = texture
	emitter.Enabled = false
	local target = emitter :: any
	for key, value in props do
		target[key] = value
	end
	if part:IsA("BasePart") and part.Name == "MuzzleFX" then
		local origin = part:FindFirstChild("MuzzleOrigin")
		if not origin then
			origin = Instance.new("Attachment")
			origin.Name = "MuzzleOrigin"
			origin.Parent = part
		end
		emitter.Parent = origin
	else
		emitter.Parent = part
	end
	return emitter
end

-- Size grows from start to finish over one particle lifetime (smoke billows).
local function growSequence(start: number, finish: number): NumberSequence
	return NumberSequence.new({
		NumberSequenceKeypoint.new(0, start),
		NumberSequenceKeypoint.new(1, finish),
	})
end

-- Constant opacity at birth fading out by death.
local function fadeSequence(opacity: number): NumberSequence
	return NumberSequence.new({
		NumberSequenceKeypoint.new(0, opacity),
		NumberSequenceKeypoint.new(1, 1),
	})
end

-- Destroy after a delay, skipping anything whose parent vanished first.
local function destroyLater(instance: Instance, delay: number)
	task.delay(delay, function()
		if instance.Parent ~= nil then
			instance:Destroy()
		end
	end)
end

-- Warm-gold tracer between two invisible anchors, fading over 0.08 s.
local function drawTracer(from: Vector3, to: Vector3)
	local startPart = makeVFXPart("TracerStart", CFrame.new(from))
	local endPart = makeVFXPart("TracerEnd", CFrame.new(to))
	local startAttachment = Instance.new("Attachment")
	startAttachment.Parent = startPart
	local endAttachment = Instance.new("Attachment")
	endAttachment.Parent = endPart

	local beam = Instance.new("Beam")
	beam.Attachment0 = startAttachment
	beam.Attachment1 = endAttachment
	beam.Color = ColorSequence.new(COLOR_TRACER)
	beam.LightEmission = 1
	beam.Brightness = 2
	beam.FaceCamera = true
	beam.Segments = 1
	beam.Width0 = 0.05
	beam.Width1 = 0.05
	beam.Transparency = fadeSequence(0.15)
	beam.Parent = startPart

	task.delay(TRACER_FADE, function()
		if not beam.Parent then return end
		local fade = Instance.new("NumberValue")
		fade.Value = 0.15
		fade.Parent = startPart
		fade.Changed:Connect(function(value)
			beam.Transparency = fadeSequence(value)
		end)
		local tween = TweenService:Create(fade, TweenInfo.new(TRACER_FADE, Enum.EasingStyle.Linear), { Value = 1 })
		tween:Play()
	end)
	destroyLater(startPart, TRACER_CLEANUP)
	destroyLater(endPart, TRACER_CLEANUP)
end

-- Flash plus smoke on one part facing down the shot direction.
local function drawMuzzleFX(muzzleCFrame: CFrame, blackPowder: boolean)
	local part = makeVFXPart("MuzzleFX", muzzleCFrame)
	if blackPowder then
		-- Big warm orange-amber burst with scattered glowing sparks.
		local flash = makeEmitter(part, TEXTURE_FIRE, {
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 180, 85)),
				ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 120, 40)),
			}),
			LightEmission = 1,
			LightInfluence = 0,
			Size = growSequence(0.8, 2.4),
			Transparency = fadeSequence(0.1),
			Lifetime = NumberRange.new(0.09, 0.14),
			Speed = NumberRange.new(8, 16),
			SpreadAngle = Vector2.new(22, 22),
			Drag = 4,
		})
		flash:Emit(16)
		makeEmitter(part, TEXTURE_SPARKS, {
			Color = ColorSequence.new(Color3.fromRGB(255, 200, 110)),
			LightEmission = 1,
			LightInfluence = 0,
			Size = growSequence(0.08, 0.16),
			Transparency = fadeSequence(0.2),
			Lifetime = NumberRange.new(0.15, 0.3),
			Speed = NumberRange.new(20, 40),
			SpreadAngle = Vector2.new(40, 40),
			Acceleration = Vector3.new(0, -15, 0),
			Drag = 3,
		}):Emit(12)
		-- Thick billowing gray-white cloud drifting slowly upward.
		makeEmitter(part, TEXTURE_SMOKE, {
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromRGB(215, 212, 205)),
				ColorSequenceKeypoint.new(1, Color3.fromRGB(198, 196, 190)),
			}),
			LightInfluence = 1,
			Size = growSequence(1.5, 4),
			Transparency = fadeSequence(0.35),
			Lifetime = NumberRange.new(1.5, 2.2),
			Speed = NumberRange.new(1, 2.5),
			Acceleration = Vector3.new(0, 2.5, 0),
			SpreadAngle = Vector2.new(30, 30),
			Rotation = NumberRange.new(0, 360),
			RotSpeed = NumberRange.new(-45, 45),
			Drag = 1,
		}):Emit(24)
		destroyLater(part, MUZZLE_CLEANUP_BLACKPOWDER)
	else
		-- Crisp pale-yellow star flash, no sparks worth showing.
		local flash = makeEmitter(part, TEXTURE_FIRE, {
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 235, 160)),
				ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 200, 120)),
			}),
			LightEmission = 1,
			LightInfluence = 0,
			Size = growSequence(0.35, 0.9),
			Transparency = fadeSequence(0.15),
			Lifetime = NumberRange.new(0.06, 0.09),
			Speed = NumberRange.new(10, 16),
			SpreadAngle = Vector2.new(12, 12),
			Drag = 5,
		})
		flash:Emit(5)
		-- One thin subtle wisp that clears almost immediately.
		makeEmitter(part, TEXTURE_SMOKE, {
			Color = ColorSequence.new(Color3.fromRGB(210, 208, 203)),
			LightInfluence = 1,
			Size = growSequence(0.3, 0.6),
			Transparency = fadeSequence(0.55),
			Lifetime = NumberRange.new(0.4, 0.6),
			Speed = NumberRange.new(1.5, 3),
			Acceleration = Vector3.new(0, 1.5, 0),
			SpreadAngle = Vector2.new(15, 15),
		}):Emit(3)
		destroyLater(part, MUZZLE_CLEANUP_SMOKELESS)
	end
end

-- One burst emitter at the impact point, tuned per surface material.
-- Returns the particle lifetime so the caller can time the part cleanup.
local function makeImpactEmitter(part: Part, hitType: string): number
	if hitType == "Dust" then
		-- Tan dust puffs that rise and hang a moment.
		makeEmitter(part, TEXTURE_SMOKE, {
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromRGB(190, 170, 130)),
				ColorSequenceKeypoint.new(1, Color3.fromRGB(205, 190, 155)),
			}),
			LightInfluence = 1,
			Size = growSequence(0.4, 1.2),
			Transparency = fadeSequence(0.25),
			Lifetime = NumberRange.new(0.35, 0.6),
			Speed = NumberRange.new(4, 8),
			Acceleration = Vector3.new(0, 3, 0),
			SpreadAngle = Vector2.new(55, 55),
			Rotation = NumberRange.new(0, 360),
			RotSpeed = NumberRange.new(-30, 30),
			Drag = 3,
		}):Emit(10)
		return 0.6
	elseif hitType == "Wood" then
		-- Dark brown splinter chips that are quicker and fall back down.
		makeEmitter(part, TEXTURE_SMOKE, {
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromRGB(110, 75, 40)),
				ColorSequenceKeypoint.new(1, Color3.fromRGB(80, 55, 30)),
			}),
			LightInfluence = 1,
			Size = growSequence(0.25, 0.5),
			Transparency = fadeSequence(0.2),
			Lifetime = NumberRange.new(0.25, 0.45),
			Speed = NumberRange.new(8, 14),
			SpreadAngle = Vector2.new(35, 35),
			Acceleration = Vector3.new(0, -30, 0),
			Drag = 1,
		}):Emit(12)
		return 0.45
	elseif hitType == "Metal" then
		-- Many small, fast white-yellow sparks.
		makeEmitter(part, TEXTURE_SPARKS, {
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 245, 190)),
				ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 190, 90)),
			}),
			LightEmission = 1,
			LightInfluence = 0,
			Size = growSequence(0.12, 0.08),
			Transparency = fadeSequence(0.15),
			Lifetime = NumberRange.new(0.2, 0.4),
			Speed = NumberRange.new(18, 32),
			SpreadAngle = Vector2.new(45, 45),
			Acceleration = Vector3.new(0, -25, 0),
			Drag = 2,
		}):Emit(18)
		return 0.4
	end
	return 0
end

-- Red hit flash on the victim's character, plus the HUD crosshair tick.
local function flashVictim(victimName: string?)
	if type(victimName) ~= "string" then
		return
	end
	local victim = Players:FindFirstChild(victimName)
	if victim ~= nil and victim:IsA("Model") then
		local highlight = Instance.new("Highlight")
		highlight.FillColor = Color3.fromRGB(255, 64, 64)
		highlight.FillTransparency = 0.45
		highlight.OutlineTransparency = 1
		highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
		highlight.Parent = victim
		TweenService:Create(highlight, TweenInfo.new(HIT_FLASH, Enum.EasingStyle.Linear), {
			FillTransparency = 1,
		}):Play()
		destroyLater(highlight, HIT_FLASH + 0.05)
	end
end

-- Impact burst and (or) victim flash at the end of the shot.
local function drawImpactFX(tracerEnd: Vector3, direction: Vector3, hitType: string, victimName: string?)
	if hitType == "Character" then
		flashVictim(victimName)
		-- Remote traffic can arrive before the HUD exists; SetHitTick no-ops then.
		GunUIBuilder.SetHitTick()
		return
	end
	-- The payload has no surface normal, so backface the part opposite the
	-- muzzle direction and emit out of its front, back toward the shooter.
	local part = makeVFXPart("ImpactFX", CFrame.lookAt(tracerEnd, tracerEnd - direction))
	local lifetime = makeImpactEmitter(part, hitType)
	-- Unknown hit types get no emitter; the bare part still cleans up.
	destroyLater(part, if lifetime > 0 then lifetime + 0.1 else 0)
end

local MuzzleFX = {}
local shotFrames: { [number]: { GunName: string, Muzzle: CFrame?, Eject: CFrame? } } = {}

function MuzzleFX.SaveShot(shotId: number, gunName: string, muzzle: CFrame?, eject: CFrame?)
	shotFrames[shotId] = { GunName = gunName, Muzzle = muzzle, Eject = eject }
	task.delay(10, function()
		shotFrames[shotId] = nil
	end)
end

-- payload arrives from the server's GunFX RemoteEvent broadcast:
function MuzzleFX.GunFX(payload: {
	GunName: string?,
	ShooterUserId: number?,
	ShotId: number?,
	MuzzlePos: Vector3, -- world muzzle position
	MuzzleCFrame: CFrame?, -- world muzzle CFrame for the Live Round (nil = skipped)
	EjectCFrame: CFrame?, -- world eject port CFrame for the casing (nil = skipped)
	TracerEnd: Vector3, -- world impact/end point
	ImpactPos: Vector3?, -- first impact, which may be a later shotgun pellet
	AmmoClass: string?, -- "Pistol" | "Rifle" | "Shotgun" (nil = no ammo FX)
	HitType: string?, -- "Dust" | "Wood" | "Metal" | "Character" (nil = no surface hit)
	PowderType: string, -- "BlackPowder" | "Smokeless"
	VictimName: string?, -- character name when HitType == "Character"
})
	-- Payloads cross a RemoteEvent, so every field is re-validated here.
	if typeof(payload) ~= "table" then
		return
	end
	local gunName = if type(payload.GunName) == "string" then payload.GunName else "<unknown>"
	local muzzleCFrame = payload.MuzzleCFrame
	local ejectCFrame = payload.EjectCFrame
	if payload.ShooterUserId == Players.LocalPlayer.UserId and type(payload.ShotId) == "number" then
		local snapshot = shotFrames[payload.ShotId]
		shotFrames[payload.ShotId] = nil
		if snapshot and snapshot.GunName == gunName then
			muzzleCFrame, ejectCFrame = snapshot.Muzzle, snapshot.Eject
		end
	end
	local tracerEnd = payload.TracerEnd
	if typeof(muzzleCFrame) ~= "CFrame" then
		warn("[MuzzleFX] Gun " .. gunName .. ": missing MuzzleAttachment WorldCFrame")
		return
	end
	if typeof(tracerEnd) ~= "Vector3" then
		warn("[MuzzleFX] Gun " .. gunName .. ": missing first-pellet TracerEnd")
		return
	end
	local muzzlePos = muzzleCFrame.Position
	local blackPowder = payload.PowderType == "BlackPowder"
	local hitType: string? = payload.HitType
	if type(hitType) ~= "string" then
		hitType = nil
	end
	local victimName: string? = payload.VictimName
	if type(victimName) ~= "string" then
		victimName = nil
	end

	local offset = tracerEnd - muzzlePos
	local distance = offset.Magnitude
	local direction = if distance > 0.001 then offset / distance else muzzleCFrame.LookVector

	drawMuzzleFX(muzzleCFrame, blackPowder)
	if distance >= 1 then
		drawTracer(muzzlePos, tracerEnd)
	end
	if hitType ~= nil then
		local impactPos = if typeof(payload.ImpactPos) == "Vector3" then payload.ImpactPos else tracerEnd
		drawImpactFX(impactPos, direction, hitType, victimName)
	end

	-- The Live Round flight visual and Spent Casing ejection, if this gun
	-- config carries an ammo class and the server found its attachments.
	AmmoFX.ShotFX({
		GunName = gunName,
		MuzzleCFrame = muzzleCFrame,
		EjectCFrame = ejectCFrame,
		TracerEnd = tracerEnd,
		AmmoClass = payload.AmmoClass,
	})
end

return MuzzleFX
