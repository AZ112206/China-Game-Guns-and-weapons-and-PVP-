--!strict

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Style = require(ReplicatedStorage.Shared.WeaponConfigs["Gun UI"].GunUIStyle)

local PickupPrompt = {}

local function frame(name: string, parent: Instance, position: UDim2, size: UDim2): Frame
	local result = Instance.new("Frame")
	result.Name = name
	result.BackgroundTransparency = 1
	result.BorderSizePixel = 0
	result.Position = position
	result.Size = size
	result.Parent = parent
	return result
end

local function text(name: string, parent: Instance, position: UDim2, size: UDim2, font: Enum.Font, textSize: number): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.BackgroundTransparency = 1
	label.BorderSizePixel = 0
	label.Position = position
	label.Size = size
	label.Font = font
	label.TextSize = textSize
	label.TextColor3 = Style.Colors.Parchment
	label.Text = ""
	label.Parent = parent
	return label
end

local function outline(parent: Instance, color: Color3, transparency: number)
	local stroke = Instance.new("UIStroke")
	stroke.Color = color
	stroke.Transparency = transparency
	stroke.Parent = parent
end

local function keyLabel(prompt: ProximityPrompt, inputType: Enum.ProximityPromptInputType): string
	if inputType == Enum.ProximityPromptInputType.Keyboard then
		return "[" .. UserInputService:GetStringForKeyCode(prompt.KeyboardKeyCode) .. "]"
	elseif inputType == Enum.ProximityPromptInputType.Gamepad then
		return "[" .. UserInputService:GetStringForKeyCode(prompt.GamepadKeyCode) .. "]"
	end
	return "[TAP]"
end

local function build(prompt: ProximityPrompt, inputType: Enum.ProximityPromptInputType, adornee: Instance)
	local gunName = tostring(prompt:GetAttribute("GunName"))
	local classStyle = Style.Classes[prompt:GetAttribute("GunClass") :: Style.WeaponClass] or Style.Classes.Pistol

	local gui = Instance.new("BillboardGui")
	gui.Name = "QingPickupPrompt"
	gui.Adornee = adornee
	gui.AlwaysOnTop = true
	gui.Size = UDim2.fromOffset(264, 82)
	gui.StudsOffset = Vector3.new(0, 1.7, 0)
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	local card = frame("Card", gui, UDim2.fromScale(0, 0), UDim2.fromScale(1, 1))
	card.BackgroundColor3 = Style.Colors.Lacquer
	card.BackgroundTransparency = Style.Layout.CardTransparency
	outline(card, Style.Colors.Brass, 0.05)
	local inner = frame("InnerBorder", card, UDim2.fromOffset(4, 4), UDim2.new(1, -8, 1, -8))
	outline(inner, Style.Colors.Brass, 0.5)

	local title = text("Title", card, UDim2.fromOffset(14, 9), UDim2.new(1, -68, 0, 26), Style.Fonts.Serif, 20)
	title.Text = string.upper(gunName)
	title.TextXAlignment = Enum.TextXAlignment.Left
	-- Long gun names wrap to two lines and shrink to fit instead of truncating.
	title.TextWrapped = true
	title.TextScaled = true
	local titleLimit = Instance.new("UITextSizeConstraint")
	titleLimit.MaxTextSize = 20
	titleLimit.MinTextSize = 9
	titleLimit.Parent = title

	local seal = frame("Seal", card, UDim2.new(1, -14, 0, 9), UDim2.fromOffset(30, 30))
	seal.AnchorPoint = Vector2.new(1, 0)
	seal.BackgroundColor3 = classStyle.SealColor or Style.Colors.Cinnabar
	seal.BackgroundTransparency = 0
	outline(seal, Style.Colors.Brass, 0.2)
	local chinese = text("SealChinese", seal, UDim2.fromOffset(1, 1), UDim2.new(1, -2, 1, -2), Style.Fonts.Serif, 14)
	chinese.TextScaled = true
	chinese.Text = classStyle.Chinese

	local divider = frame("Divider", card, UDim2.fromOffset(14, 40), UDim2.new(1, -28, 0, 1))
	divider.BackgroundColor3 = Style.Colors.Brass
	divider.BackgroundTransparency = 0.25

	local badge = frame("KeyBadge", card, UDim2.fromOffset(14, 47), UDim2.fromOffset(46, 20))
	badge.BackgroundColor3 = Style.Colors.Brass
	badge.BackgroundTransparency = 0.85
	outline(badge, Style.Colors.Brass, 0.15)
	local key = text("Key", badge, UDim2.fromOffset(0, 0), UDim2.fromScale(1, 1), Style.Fonts.SansBold, 13)
	key.Text = keyLabel(prompt, inputType)
	local action = text("Action", card, UDim2.fromOffset(68, 47), UDim2.new(1, -82, 0, 20), Style.Fonts.SansBold, 13)
	action.Text = "HOLD TO " .. string.upper(prompt.ActionText)
	action.TextXAlignment = Enum.TextXAlignment.Left

	local track = frame("HoldTrack", card, UDim2.new(0, 14, 1, -10), UDim2.new(1, -28, 0, 3))
	track.BackgroundColor3 = Style.Colors.Lacquer
	track.BackgroundTransparency = 0.1
	outline(track, Style.Colors.Brass, 0.55)
	local fill = frame("HoldFill", track, UDim2.fromOffset(0, 0), UDim2.new(0, 0, 1, 0))
	fill.BackgroundColor3 = Style.Colors.Brass
	fill.BackgroundTransparency = 0

	local holdTween: Tween? = nil
	local connections: { RBXScriptConnection } = {}
	local function stopHold()
		if holdTween then
			holdTween:Cancel()
			holdTween = nil
		end
		fill.Size = UDim2.new(0, 0, 1, 0)
		badge.BackgroundColor3 = Style.Colors.Brass
		badge.BackgroundTransparency = 0.85
	end

	table.insert(connections, prompt.PromptButtonHoldBegan:Connect(function()
		stopHold()
		badge.BackgroundColor3 = Style.Colors.Cinnabar
		badge.BackgroundTransparency = 0.15
		local tween = TweenService:Create(fill, TweenInfo.new(prompt.HoldDuration, Enum.EasingStyle.Linear), { Size = UDim2.fromScale(1, 1) })
		holdTween = tween
		tween:Play()
	end))
	table.insert(connections, prompt.PromptButtonHoldEnded:Connect(stopHold))
	table.insert(connections, prompt.PromptHidden:Connect(function()
		for _, connection in connections do
			connection:Disconnect()
		end
		stopHold()
		gui:Destroy()
	end))

	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
end

-- Draws the buy-ammo prompt in the same HUD theme as gun pickups, but with a
-- tap (no hold) and a "BUY AMMO" action instead of "HOLD TO PICK UP".
local function buildShop(prompt: ProximityPrompt, inputType: Enum.ProximityPromptInputType, adornee: Instance)
	local ammoName = tostring(prompt:GetAttribute("AmmoName"))
	local classStyle = Style.Classes[prompt:GetAttribute("AmmoClass") :: Style.WeaponClass] or Style.Classes.Pistol

	local gui = Instance.new("BillboardGui")
	gui.Name = "QingAmmoPrompt"
	gui.Adornee = adornee
	gui.AlwaysOnTop = true
	gui.Size = UDim2.fromOffset(264, 82)
	gui.StudsOffset = Vector3.new(0, 0.8, 0)
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	local card = frame("Card", gui, UDim2.fromScale(0, 0), UDim2.fromScale(1, 1))
	card.BackgroundColor3 = Style.Colors.Lacquer
	card.BackgroundTransparency = Style.Layout.CardTransparency
	outline(card, Style.Colors.Brass, 0.05)
	local inner = frame("InnerBorder", card, UDim2.fromOffset(4, 4), UDim2.new(1, -8, 1, -8))
	outline(inner, Style.Colors.Brass, 0.5)

	local title = text("Title", card, UDim2.fromOffset(14, 9), UDim2.new(1, -68, 0, 26), Style.Fonts.Serif, 20)
	title.Text = string.upper(ammoName)
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.TextWrapped = true
	title.TextScaled = true
	local titleLimit = Instance.new("UITextSizeConstraint")
	titleLimit.MaxTextSize = 20
	titleLimit.MinTextSize = 9
	titleLimit.Parent = title

	local seal = frame("Seal", card, UDim2.new(1, -14, 0, 9), UDim2.fromOffset(30, 30))
	seal.AnchorPoint = Vector2.new(1, 0)
	seal.BackgroundColor3 = classStyle.SealColor or Style.Colors.Cinnabar
	seal.BackgroundTransparency = 0
	outline(seal, Style.Colors.Brass, 0.2)
	local chinese = text("SealChinese", seal, UDim2.fromOffset(1, 1), UDim2.new(1, -2, 1, -2), Style.Fonts.Serif, 14)
	chinese.TextScaled = true
	chinese.Text = classStyle.Chinese

	local divider = frame("Divider", card, UDim2.fromOffset(14, 40), UDim2.new(1, -28, 0, 1))
	divider.BackgroundColor3 = Style.Colors.Brass
	divider.BackgroundTransparency = 0.25

	local badge = frame("KeyBadge", card, UDim2.fromOffset(14, 47), UDim2.fromOffset(46, 20))
	badge.BackgroundColor3 = Style.Colors.Brass
	badge.BackgroundTransparency = 0.85
	outline(badge, Style.Colors.Brass, 0.15)
	local key = text("Key", badge, UDim2.fromOffset(0, 0), UDim2.fromScale(1, 1), Style.Fonts.SansBold, 13)
	key.Text = keyLabel(prompt, inputType)
	local action = text("Action", card, UDim2.fromOffset(68, 47), UDim2.new(1, -82, 0, 20), Style.Fonts.SansBold, 13)
	action.Text = "BUY AMMO"
	action.TextXAlignment = Enum.TextXAlignment.Left

	prompt.PromptHidden:Connect(function()
		gui:Destroy()
	end)

	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
end

-- Draws every gun pickup prompt in the HUD theme; other prompts keep their own style.
function PickupPrompt.Start()
	ProximityPromptService.PromptShown:Connect(function(prompt, inputType)
		local adornee = prompt.Parent
		if prompt.Style ~= Enum.ProximityPromptStyle.Custom or not adornee then
			return
		end
		if prompt:GetAttribute("GunName") ~= nil then
			build(prompt, inputType, adornee)
		elseif prompt:GetAttribute("AmmoName") ~= nil then
			buildShop(prompt, inputType, adornee)
		end
	end)
end

return PickupPrompt
