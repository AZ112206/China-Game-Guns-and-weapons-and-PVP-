--!strict

-- Client-only singleton HUD. Call CreateHUD(PlayerGui) before the other methods.
-- CreateHUD returns the same references for the same parent; changing parents
-- replaces only the ScreenGui owned by this module. Nothing is auto-equipped.
local TweenService = game:GetService("TweenService")
-- Rojo's sourcemap identifies GunUIStyle as a sibling ModuleScript.
local folder = script.Parent
assert(folder, "GunUIBuilder must be parented beside GunUIStyle")
local Style = require(folder.GunUIStyle)

export type WeaponClass = "Pistol" | "Rifle" | "Shotgun"
export type HUDReferences = {
	ScreenGui: ScreenGui,
	Card: Frame,
	WeaponTitle: TextLabel,
	Seal: Frame,
	SealChinese: TextLabel,
	SealEnglish: TextLabel,
	AmmoText: TextLabel,
	PipContainer: Frame,
	Pips: { Frame },
	ReloadTrack: Frame,
	ReloadFill: Frame,
	ReloadStatus: TextLabel,
	FireBadge: Frame,
	AimBadge: Frame,
	ReloadBadge: Frame,
	DropBadge: Frame,
	Crosshair: Frame,
	AimDot: Frame,
	Ticks: { Frame },
}

local currentHUD: HUDReferences? = nil
local currentMaxAmmo: number? = nil
local reloadTween: Tween? = nil
local reloadPulse: Tween? = nil
local moving = false
local aiming = false
local firing = false
local lowAmmo = false
local reloading = false
-- Pending restore for the crosshair hit tick (see SetHitTick).
local hitTickTask: thread? = nil

-- Small construction helpers keep the visual hierarchy and layering explicit.
local function makeFrame(name: string, parent: Instance, position: UDim2, size: UDim2): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.Position = position
	frame.Size = size
	frame.Parent = parent
	return frame
end

local function makeText(name: string, parent: Instance, position: UDim2, size: UDim2): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.BackgroundTransparency = 1
	label.BorderSizePixel = 0
	label.Position = position
	label.Size = size
	label.TextColor3 = Style.Colors.Parchment
	label.Font = Style.Fonts.SansBold
	label.Text = ""
	label.Parent = parent
	return label
end

local function outline(parent: Instance, color: Color3, transparency: number)
	local stroke = Instance.new("UIStroke")
	stroke.Color = color
	stroke.Thickness = 1
	stroke.Transparency = transparency
	stroke.Parent = parent
end

local function cancelAnimations()
	if reloadTween then
		reloadTween:Cancel()
		reloadTween = nil
	end
	if reloadPulse then
		reloadPulse:Cancel()
		reloadPulse = nil
	end
end

local function requireHUD(): HUDReferences
	local hud = currentHUD
	assert(hud and hud.ScreenGui.Parent ~= nil, "GunUIBuilder: call CreateHUD(parent) before updating the HUD")
	return hud
end

local function isFinite(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge
end

local function isWeaponClass(value: string): boolean
	return value == "Pistol" or value == "Rifle" or value == "Shotgun"
end

-- Keycaps are visual indicators only; no input is captured by this module.
local function makeControl(parent: Instance, position: UDim2, key: string, action: string, keyWidth: number): Frame
	local group = makeFrame(action .. "Control", parent, position, UDim2.new(1 / 4, 0, 1, 0))
	local badge = makeFrame(action .. "Badge", group, UDim2.fromOffset(0, 0), UDim2.fromOffset(keyWidth, 20))
	badge.BackgroundColor3 = Style.Colors.Brass
	badge.BackgroundTransparency = 0.85
	outline(badge, Style.Colors.Brass, 0.15)
	local keyLabel = makeText("Key", badge, UDim2.fromOffset(2, 0), UDim2.new(1, -4, 1, 0))
	keyLabel.Text = key
	keyLabel.TextSize = 12
	local actionLabel = makeText("Action", group, UDim2.fromOffset(keyWidth + 4, 0), UDim2.new(1, -keyWidth - 5, 0, 20))
	actionLabel.Text = action
	actionLabel.TextSize = 12
	actionLabel.TextXAlignment = Enum.TextXAlignment.Left
	actionLabel.TextTruncate = Enum.TextTruncate.AtEnd
	return badge
end

local function setBadgeActive(badge: Frame, active: boolean)
	badge.BackgroundColor3 = if active then Style.Colors.Cinnabar else Style.Colors.Brass
	badge.BackgroundTransparency = if active then 0.15 else 0.85
end

-- Low ammunition pulses the reload key until reloading or ammunition recovers.
local function updateReloadBadge(hud: HUDReferences)
	if lowAmmo and not reloading then
		if not reloadPulse then
			hud.ReloadBadge.BackgroundColor3 = Style.Colors.Cinnabar
			hud.ReloadBadge.BackgroundTransparency = 0.65
			local tween = TweenService:Create(hud.ReloadBadge, TweenInfo.new(Style.Animation.LowAmmoPulseDuration, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), {
				BackgroundTransparency = 0.15,
			})
			reloadPulse = tween
			tween:Play()
		end
	else
		if reloadPulse then
			reloadPulse:Cancel()
			reloadPulse = nil
		end
		setBadgeActive(hud.ReloadBadge, reloading)
	end
end

local GunUIBuilder = {}

-- Build a single, initially hidden ScreenGui under the supplied PlayerGui.
function GunUIBuilder.CreateHUD(parent: Instance): HUDReferences
	assert(typeof(parent) == "Instance", "GunUIBuilder: parent must be an Instance")
	local existing = currentHUD
	if existing and existing.ScreenGui.Parent == parent then
		return existing
	end
	if existing then
		cancelAnimations()
		existing.ScreenGui:Destroy()
	end
	currentHUD = nil
	currentMaxAmmo = nil
	moving = false
	aiming = false
	firing = false
	lowAmmo = false
	reloading = false

	local screen = Instance.new("ScreenGui")
	screen.Name = "QingGunHUD"
	screen.ResetOnSpawn = false
	screen.Enabled = false
	screen.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	-- Rosewood card with two inset brass rules and small lattice corners.
	local card = makeFrame("MainCard", screen, UDim2.new(1, -Style.Layout.ScreenPadding, 1, -Style.Layout.ScreenPadding), UDim2.new(1, -2 * Style.Layout.ScreenPadding, 0, Style.Layout.CardHeight))
	card.AnchorPoint = Vector2.new(1, 1)
	card.BackgroundColor3 = Style.Colors.Lacquer
	card.BackgroundTransparency = Style.Layout.CardTransparency
	outline(card, Style.Colors.Brass, 0.05)
	local cardLimit = Instance.new("UISizeConstraint")
	cardLimit.MaxSize = Vector2.new(Style.Layout.CardWidth, Style.Layout.CardHeight)
	cardLimit.Parent = card

	local inner = makeFrame("InnerBorder", card, UDim2.fromOffset(5, 5), UDim2.new(1, -10, 1, -10))
	outline(inner, Style.Colors.Brass, 0.45)
	local bronze = makeFrame("BronzeInset", inner, UDim2.fromOffset(3, 3), UDim2.new(1, -6, 1, -6))
	bronze.BackgroundColor3 = Style.Colors.Bronze
	bronze.BackgroundTransparency = 0.38
	for _, corner in { Vector2.new(0, 0), Vector2.new(1, 0), Vector2.new(0, 1), Vector2.new(1, 1) } do
		local horizontal = makeFrame("CornerHorizontal", inner, UDim2.new(corner.X, 0, corner.Y, 0), UDim2.fromOffset(15, 2))
		horizontal.AnchorPoint = corner
		horizontal.BackgroundColor3 = Style.Colors.Brass
		horizontal.BackgroundTransparency = 0.1
		local vertical = makeFrame("CornerVertical", inner, UDim2.new(corner.X, 0, corner.Y, 0), UDim2.fromOffset(2, 15))
		vertical.AnchorPoint = corner
		vertical.BackgroundColor3 = Style.Colors.Brass
		vertical.BackgroundTransparency = 0.1
	end

	-- Top row: serif title and a red Chinese seal with a separate subtitle.
	local title = makeText("WeaponTitle", card, UDim2.fromOffset(19, 17), UDim2.new(1, -100, 0, 33))
	title.Font = Style.Fonts.Serif
	title.Text = "WEAPON"
	title.TextSize = 23
	title.TextXAlignment = Enum.TextXAlignment.Left
	-- Long gun names wrap to two lines and shrink to fit instead of truncating.
	title.TextWrapped = true
	title.TextScaled = true
	local titleLimit = Instance.new("UITextSizeConstraint")
	titleLimit.MaxTextSize = 23
	titleLimit.MinTextSize = 10
	titleLimit.Parent = title

	local seal = makeFrame("Seal", card, UDim2.new(1, -19, 0, 13), UDim2.fromOffset(37, 37))
	seal.AnchorPoint = Vector2.new(1, 0)
	seal.BackgroundColor3 = Style.Colors.Cinnabar
	seal.BackgroundTransparency = 0
	outline(seal, Style.Colors.Brass, 0.15)
	local sealInner = makeFrame("SealInnerBorder", seal, UDim2.fromOffset(3, 3), UDim2.new(1, -6, 1, -6))
	outline(sealInner, Style.Colors.Parchment, 0.55)
	local chinese = makeText("SealChinese", seal, UDim2.fromOffset(2, 2), UDim2.new(1, -4, 1, -4))
	chinese.Font = Style.Fonts.Serif
	chinese.TextSize = 17
	chinese.TextScaled = true
	local english = makeText("SealEnglish", card, UDim2.new(1, -56, 0, 51), UDim2.fromOffset(37, 12))
	english.TextSize = 10
	english.TextScaled = true

	local divider = makeFrame("BrassDivider", card, UDim2.fromOffset(19, 65), UDim2.new(1, -38, 0, 1))
	divider.BackgroundColor3 = Style.Colors.Brass
	divider.BackgroundTransparency = 0.2

	-- Middle row: ammunition is separate from the right-aligned pip region.
	local ammo = makeText("AmmoText", card, UDim2.fromOffset(19, 75), UDim2.new(0.5, -24, 0, 35))
	ammo.Text = "-- / --"
	ammo.TextSize = 32
	ammo.TextScaled = true
	ammo.TextXAlignment = Enum.TextXAlignment.Left
	local ammoLimit = Instance.new("UITextSizeConstraint")
	ammoLimit.MaxTextSize = 32
	ammoLimit.Parent = ammo
	local pipContainer = makeFrame("ChamberPips", card, UDim2.new(0.5, 4, 0, 78), UDim2.new(0.5, -23, 0, 28))

	-- Reload bar and status sit above the compact desktop control strip.
	local track = makeFrame("ReloadTrack", card, UDim2.fromOffset(19, 126), UDim2.new(1, -143, 0, 4))
	track.BackgroundColor3 = Style.Colors.Lacquer
	track.BackgroundTransparency = 0.1
	outline(track, Style.Colors.Brass, 0.55)
	local fill = makeFrame("ReloadFill", track, UDim2.fromOffset(0, 0), UDim2.new(0, 0, 1, 0))
	fill.BackgroundColor3 = Style.Colors.Brass
	fill.BackgroundTransparency = 0
	fill.Visible = false
	local status = makeText("ReloadStatus", card, UDim2.new(1, -116, 0, 119), UDim2.fromOffset(97, 17))
	status.Text = "RELOADING..."
	status.TextSize = 12
	status.TextColor3 = Style.Colors.Brass
	status.TextXAlignment = Enum.TextXAlignment.Right
	status.Visible = false

	local controlDivider = makeFrame("ControlDivider", card, UDim2.fromOffset(19, 148), UDim2.new(1, -38, 0, 1))
	controlDivider.BackgroundColor3 = Style.Colors.Brass
	controlDivider.BackgroundTransparency = 0.5
	local controls = makeFrame("PCControls", card, UDim2.fromOffset(19, 158), UDim2.new(1, -38, 0, 20))
	local fireBadge = makeControl(controls, UDim2.fromScale(0, 0), Style.Keybinds.Fire.Key, Style.Keybinds.Fire.Action, 44)
	local aimBadge = makeControl(controls, UDim2.fromScale(1 / 4, 0), Style.Keybinds.Aim.Key, Style.Keybinds.Aim.Action, 44)
	local reloadBadge = makeControl(controls, UDim2.fromScale(2 / 4, 0), Style.Keybinds.Reload.Key, Style.Keybinds.Reload.Action, 28)
	local dropBadge = makeControl(controls, UDim2.fromScale(3 / 4, 0), Style.Keybinds.Drop.Key, Style.Keybinds.Drop.Action, 26)

	-- Aim dot sits wherever the controller projects the gun's aim point.
	local crosshair = makeFrame("Crosshair", screen, UDim2.fromScale(0.5, 0.5), UDim2.fromOffset(0, 0))
	crosshair.AnchorPoint = Vector2.new(0.5, 0.5)
	local dot = makeFrame("AimDot", crosshair, UDim2.fromScale(0.5, 0.5), UDim2.fromOffset(9, 9))
	dot.AnchorPoint = Vector2.new(0.5, 0.5)
	dot.BackgroundColor3 = Style.Colors.Parchment
	dot.BackgroundTransparency = 0.05
	outline(dot, Style.Colors.Brass, 0.25)
	local dotCorner = Instance.new("UICorner")
	dotCorner.CornerRadius = UDim.new(1, 0)
	dotCorner.Parent = dot

	-- Four ticks around the dot; SetCrosshairState resizes and spreads them.
	local ticks: { Frame } = {}
	for index = 1, 4 do
		local tick = makeFrame("Tick" .. index, crosshair, UDim2.fromOffset(0, 0), UDim2.fromOffset(0, 0))
		tick.BackgroundColor3 = Style.Colors.Parchment
		tick.BackgroundTransparency = 0.05
		local tickCorner = Instance.new("UICorner")
		tickCorner.CornerRadius = UDim.new(1, 0)
		tickCorner.Parent = tick
		table.insert(ticks, tick)
	end

	local hud: HUDReferences = {
		ScreenGui = screen,
		Card = card,
		WeaponTitle = title,
		Seal = seal,
		SealChinese = chinese,
		SealEnglish = english,
		AmmoText = ammo,
		PipContainer = pipContainer,
		Pips = {},
		ReloadTrack = track,
		ReloadFill = fill,
		ReloadStatus = status,
		FireBadge = fireBadge,
		AimBadge = aimBadge,
		ReloadBadge = reloadBadge,
		DropBadge = dropBadge,
		Crosshair = crosshair,
		AimDot = dot,
		Ticks = ticks,
	}
	currentHUD = hud
	screen.Parent = parent
	return hud
end

-- Change class labels and regenerate one appropriately shaped pip per chamber.
function GunUIBuilder.SetWeapon(weaponName: string, weaponClass: WeaponClass, maxAmmo: number)
	local hud = requireHUD()
	assert(type(weaponName) == "string", "GunUIBuilder: weaponName must be a string")
	assert(isWeaponClass(weaponClass), "GunUIBuilder: invalid weapon class")
	assert(type(maxAmmo) == "number" and isFinite(maxAmmo) and maxAmmo >= 1 and maxAmmo % 1 == 0, "GunUIBuilder: maxAmmo must be a positive finite integer")
	local classStyle = Style.Classes[weaponClass]
	-- The class seal carries its own color: jade rifles, porcelain-blue shotguns, cinnabar pistols.
	hud.Seal.BackgroundColor3 = classStyle.SealColor or Style.Colors.Cinnabar

	for _, pip in hud.Pips do
		local slot = pip.Parent
		if slot and slot.Parent == hud.PipContainer then
			slot:Destroy()
		else
			pip:Destroy()
		end
	end
	table.clear(hud.Pips)
	currentMaxAmmo = maxAmmo
	hud.WeaponTitle.Text = weaponName
	hud.SealChinese.Text = classStyle.Chinese
	hud.SealEnglish.Text = classStyle.English
	hud.AmmoText.Text = "-- / --"
	hud.AmmoText.TextColor3 = Style.Colors.Parchment
	lowAmmo = false
	GunUIBuilder.SetReloadProgress(0, false)
	GunUIBuilder.SetCrosshairState(false, false, false)

	-- Scale slots down for larger magazines rather than silently dropping pips.
	local slotFraction = math.min(0.1, 1 / maxAmmo)
	for index = 1, maxAmmo do
		local slot = makeFrame("Chamber" .. index, hud.PipContainer, UDim2.new(1 - (maxAmmo - index + 1) * slotFraction, 0, 0.5, 0), UDim2.new(slotFraction, 0, 1, 0))
		slot.AnchorPoint = Vector2.new(0, 0.5)
		local pip = makeFrame("Pip", slot, UDim2.fromScale(0.5, 0.5), UDim2.new(0.8, 0, 0, Style.Pip.Height))
		pip.AnchorPoint = Vector2.new(0.5, 0.5)
		pip.BackgroundColor3 = Style.Pip.Color
		pip.BackgroundTransparency = 0.75
		local limit = Instance.new("UISizeConstraint")
		limit.MaxSize = Vector2.new(Style.Pip.Width, Style.Pip.Height)
		limit.Parent = pip
		local corner = Instance.new("UICorner")
		corner.CornerRadius = if Style.Pip.Round then UDim.new(1, 0) else UDim.new(0, 2)
		corner.Parent = pip
		table.insert(hud.Pips, pip)
	end
end

-- Clamp ammunition to meaningful display values; full single-shot guns are not low.
function GunUIBuilder.UpdateAmmo(currentAmmo: number, reserveAmmo: number)
	local hud = requireHUD()
	local maxAmmo = currentMaxAmmo
	assert(maxAmmo, "GunUIBuilder: call SetWeapon before UpdateAmmo")
	assert(type(currentAmmo) == "number" and isFinite(currentAmmo), "GunUIBuilder: currentAmmo must be finite")
	assert(type(reserveAmmo) == "number" and isFinite(reserveAmmo), "GunUIBuilder: reserveAmmo must be finite")
	local current = math.clamp(math.floor(currentAmmo), 0, maxAmmo)
	local reserve = math.max(0, math.floor(reserveAmmo))
	hud.AmmoText.Text = tostring(current) .. " / " .. tostring(reserve)
	lowAmmo = current < maxAmmo and current / maxAmmo <= Style.Layout.LowAmmoFraction
	hud.AmmoText.TextColor3 = if lowAmmo then Style.Colors.Cinnabar else Style.Colors.Parchment
	updateReloadBadge(hud)
	for index, pip in hud.Pips do
		pip.BackgroundTransparency = if index <= current then 0 else 0.75
	end
end

-- The caller supplies progress; a new tween replaces any older in-flight tween.
-- Passing false immediately hides and resets the fill, including on interruption.
function GunUIBuilder.SetReloadProgress(alpha: number, isReloading: boolean)
	local hud = requireHUD()
	assert(type(alpha) == "number" and isFinite(alpha), "GunUIBuilder: reload alpha must be finite")
	assert(type(isReloading) == "boolean", "GunUIBuilder: isReloading must be a boolean")
	reloading = isReloading
	hud.ReloadStatus.Visible = isReloading
	updateReloadBadge(hud)
	if reloadTween then
		reloadTween:Cancel()
		reloadTween = nil
	end
	if not isReloading then
		hud.ReloadFill.Visible = false
		hud.ReloadFill.Size = UDim2.new(0, 0, 1, 0)
		return
	end
	hud.ReloadFill.Visible = true
	local tween = TweenService:Create(hud.ReloadFill, TweenInfo.new(Style.Animation.ReloadDuration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = UDim2.new(math.clamp(alpha, 0, 1), 0, 1, 0),
	})
	reloadTween = tween
	tween:Play()
end

-- Ticks sit around the dot; the gap widens with movement and fire and
-- collapses to a tight ring while aiming. The Crosshair frame is a zero-size
-- container centered on the aim point, so offsets are relative to its center.
local function layoutCrosshair(hud: HUDReferences)
	local animation = Style.Animation
	local gap = animation.CrosshairRestGap
	if firing then
		gap += animation.CrosshairFireExpansion
	end
	if moving then
		gap += animation.CrosshairMoveExpansion
	end
	if aiming then
		gap -= animation.CrosshairAimReduction
	end
	local thickness, length = animation.CrosshairTickThickness, animation.CrosshairTickLength
	hud.Ticks[1].Size = UDim2.fromOffset(thickness, length)
	hud.Ticks[1].Position = UDim2.fromOffset(-thickness / 2, -(gap + length))
	hud.Ticks[2].Size = UDim2.fromOffset(thickness, length)
	hud.Ticks[2].Position = UDim2.fromOffset(-thickness / 2, gap)
	hud.Ticks[3].Size = UDim2.fromOffset(length, thickness)
	hud.Ticks[3].Position = UDim2.fromOffset(-(gap + length), -thickness / 2)
	hud.Ticks[4].Size = UDim2.fromOffset(length, thickness)
	hud.Ticks[4].Position = UDim2.fromOffset(gap, -thickness / 2)
end

-- The controller owns input and must set isFiring back to false after a shot.
function GunUIBuilder.SetCrosshairState(isMoving: boolean, isAiming: boolean, isFiring: boolean)
	local hud = requireHUD()
	assert(type(isMoving) == "boolean" and type(isAiming) == "boolean" and type(isFiring) == "boolean", "GunUIBuilder: crosshair states must be booleans")
	moving = isMoving
	aiming = isAiming
	firing = isFiring
	setBadgeActive(hud.AimBadge, aiming)
	setBadgeActive(hud.FireBadge, firing)
	layoutCrosshair(hud)
end

-- Aim changes preserve the movement and firing states supplied by the controller.
function GunUIBuilder.SetAiming(isAiming: boolean)
	assert(type(isAiming) == "boolean", "GunUIBuilder: isAiming must be a boolean")
	GunUIBuilder.SetCrosshairState(moving, isAiming, firing)
end

-- Brief red hit-marker flash on the crosshair ticks. This fires from remote
-- VFX traffic, so it silently no-ops instead of asserting when the HUD (or a
-- prior HUD being replaced) is gone. A re-call mid-flash restarts the flash.
function GunUIBuilder.SetHitTick()
	local hud = currentHUD
	if not (hud and hud.ScreenGui.Parent ~= nil) then
		return
	end
	if hitTickTask ~= nil then
		task.cancel(hitTickTask)
	end
	for _, tick in hud.Ticks do
		tick.BackgroundColor3 = Style.Colors.Cinnabar
	end
	hitTickTask = task.delay(0.12, function()
		hitTickTask = nil
		-- Restore only if CreateHUD has not swapped in a fresh HUD since.
		local latest = currentHUD
		if latest == hud and latest.ScreenGui.Parent ~= nil then
			for _, tick in latest.Ticks do
				tick.BackgroundColor3 = Style.Colors.Parchment
			end
		end
	end)
end

-- Hide or show the card and crosshair together when holstering or equipping.
function GunUIBuilder.SetVisible(isVisible: boolean)
	local hud = requireHUD()
	assert(type(isVisible) == "boolean", "GunUIBuilder: isVisible must be a boolean")
	hud.ScreenGui.Enabled = isVisible
end

-- Move the aim dot to a screen position (viewport pixels, top-left origin).
function GunUIBuilder.SetAimDotPosition(screenPos: Vector2)
	local hud = requireHUD()
	assert(typeof(screenPos) == "Vector2", "GunUIBuilder: screenPos must be a Vector2")
	hud.Crosshair.Position = UDim2.fromOffset(screenPos.X, screenPos.Y)
end

-- Show or hide the aim dot independently of the card.
function GunUIBuilder.SetAimDotVisible(visible: boolean)
	local hud = requireHUD()
	assert(type(visible) == "boolean", "GunUIBuilder: visible must be a boolean")
	hud.Crosshair.Visible = visible
end

return GunUIBuilder