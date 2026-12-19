--!strict

-- Ammo shop purchase flow. Triggering a shop-box ProximityPrompt opens a
-- Qing-styled confirmation dialog (green Yes / red No with Chinese seals);
-- Yes asks the server to verify the player owns a gun of that class, then
-- grants the reserve ammo on the owned guns.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Style = require(ReplicatedStorage.Shared.WeaponConfigs["Gun UI"].GunUIStyle)
local GunController = require(script.Parent.Parent.Controllers.GunController)

local player = Players.LocalPlayer

local CLASS_CHINESE: { [string]: string } = {
	Pistol = "手銃",
	Rifle = "步槍",
	Shotgun = "散彈",
}

local buyRemote: RemoteEvent? = nil
local screen: ScreenGui? = nil
local dialog: Frame? = nil
local connections: { RBXScriptConnection } = {}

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
	label.Font = Style.Fonts.Serif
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

local function round(parent: Instance, radius: number)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radius)
	corner.Parent = parent
end

local function clearConnections()
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
end

local function close()
	clearConnections()
	UserInputService.ModalEnabled = false
	if dialog then
		dialog:Destroy()
		dialog = nil
	end
end

-- Brief bottom toast for purchase results.
local function showToast(message: string, color: Color3)
	if not screen then
		return
	end
	local toast = makeFrame("Toast", screen, UDim2.new(0.5, 0, 0.82, 0), UDim2.fromOffset(320, 44))
	toast.AnchorPoint = Vector2.new(0.5, 0)
	toast.BackgroundColor3 = Style.Colors.Lacquer
	toast.BackgroundTransparency = 0.12
	round(toast, 5)
	outline(toast, Style.Colors.Brass, 0.15)
	local label = makeText("Label", toast, UDim2.fromScale(0, 0), UDim2.fromScale(1, 1))
	label.Text = message
	label.TextSize = 17
	label.TextColor3 = color
	label.Font = Style.Fonts.SansBold
	task.delay(1.8, function()
		TweenService:Create(toast, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { BackgroundTransparency = 1 }):Play()
		TweenService:Create(label, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { TextTransparency = 1 }):Play()
		task.delay(0.35, function()
			toast:Destroy()
		end)
	end)
end

-- Build and show the Yes/No confirmation dialog for a shop box.
local function showConfirm(ammoClass: string, quantity: number, objectText: string, sealColor: Color3)
	close()
	if not screen then
		return
	end
	UserInputService.ModalEnabled = true

	local dim = makeFrame("Dim", screen, UDim2.fromScale(0, 0), UDim2.fromScale(1, 1))
	dim.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	dim.BackgroundTransparency = 0.45
	dialog = dim

	local card = makeFrame("Dialog", dim, UDim2.fromScale(0.5, 0.5), UDim2.fromOffset(380, 210))
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.BackgroundColor3 = Style.Colors.Lacquer
	card.BackgroundTransparency = 0.12
	round(card, 6)
	outline(card, Style.Colors.Brass, 0.05)

	local inner = makeFrame("Inner", card, UDim2.fromOffset(5, 5), UDim2.new(1, -10, 1, -10))
	round(inner, 4)
	outline(inner, Style.Colors.Brass, 0.45)

	local title = makeText("Title", inner, UDim2.fromOffset(20, 18), UDim2.new(1, -80, 0, 30))
	title.Text = "PURCHASE AMMO?"
	title.TextSize = 24
	title.TextXAlignment = Enum.TextXAlignment.Left

	local seal = makeFrame("Seal", inner, UDim2.new(1, -20, 0, 18), UDim2.fromOffset(38, 38))
	seal.AnchorPoint = Vector2.new(1, 0)
	seal.BackgroundColor3 = sealColor
	round(seal, 3)
	outline(seal, Style.Colors.Brass, 0.2)
	local sealChinese = makeText("SealChinese", seal, UDim2.fromOffset(2, 2), UDim2.new(1, -4, 1, -4))
	sealChinese.Text = CLASS_CHINESE[ammoClass] or "彈"
	sealChinese.TextScaled = true

	local divider = makeFrame("Divider", inner, UDim2.fromOffset(20, 62), UDim2.new(1, -40, 0, 1))
	divider.BackgroundColor3 = Style.Colors.Brass
	divider.BackgroundTransparency = 0.25

	local desc = makeText("Description", inner, UDim2.fromOffset(20, 74), UDim2.new(1, -40, 0, 46))
	desc.Text = "Buy " .. objectText .. " for $0?"
	desc.TextSize = 18
	desc.TextWrapped = true
	desc.Font = Style.Fonts.SansBold
	desc.TextXAlignment = Enum.TextXAlignment.Left

	local yes = Instance.new("TextButton")
	yes.Name = "YesButton"
	yes.Position = UDim2.new(1, -140, 0, 138)
	yes.Size = UDim2.fromOffset(130, 46)
	yes.BackgroundColor3 = Style.Colors.Jade
	yes.Text = "YES  是"
	yes.TextColor3 = Color3.fromRGB(255, 255, 255)
	yes.TextSize = 20
	yes.Font = Style.Fonts.SansBold
	yes.Parent = inner
	round(yes, 4)
	outline(yes, Style.Colors.Brass, 0.15)

	local no = Instance.new("TextButton")
	no.Name = "NoButton"
	no.Position = UDim2.fromOffset(10, 138)
	no.Size = UDim2.fromOffset(130, 46)
	no.BackgroundColor3 = Style.Colors.Cinnabar
	no.Text = "NO  否"
	no.TextColor3 = Color3.fromRGB(255, 255, 255)
	no.TextSize = 20
	no.Font = Style.Fonts.SansBold
	no.Parent = inner
	round(no, 4)
	outline(no, Style.Colors.Brass, 0.15)

	table.insert(connections, yes.Activated:Connect(function()
		close()
		if buyRemote then
			buyRemote:FireServer(ammoClass, quantity)
		end
	end))
	table.insert(connections, no.Activated:Connect(close))
	table.insert(connections, UserInputService.InputBegan:Connect(function(input)
		if input.KeyCode == Enum.KeyCode.Escape then
			close()
		end
	end))
end

local AmmoShop = {}

function AmmoShop.Start()
	screen = Instance.new("ScreenGui")
	screen.Name = "QingAmmoShop"
	screen.ResetOnSpawn = false
	screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screen.Parent = player:WaitForChild("PlayerGui")

	buyRemote = ReplicatedStorage:WaitForChild("GunRemotes"):WaitForChild("BuyAmmo") :: RemoteEvent
	buyRemote.OnClientEvent:Connect(function(granted: boolean, ammoClass: string, quantity: number)
		if granted then
			GunController.GrantAmmo(ammoClass, quantity)
			showToast("ADDED +" .. tostring(quantity) .. " " .. string.upper(ammoClass) .. " AMMO", Style.Colors.Jade)
		else
			showToast("NO " .. string.upper(ammoClass) .. " WEAPON OWNED", Style.Colors.Cinnabar)
		end
	end)

	player.CharacterAdded:Connect(close)

	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt)
		local part = prompt.Parent
		local model = part and part.Parent
		if not (model and model:IsA("Model")) then
			return
		end
		local ammoClass = model:GetAttribute("AmmoClass")
		if typeof(ammoClass) ~= "string" then
			return
		end
		local quantity = model:GetAttribute("AmmoQuantity")
		local price = model:GetAttribute("Price")
		if typeof(quantity) ~= "number" or typeof(price) ~= "number" then
			return
		end
		local classStyle = Style.Classes[ammoClass :: Style.WeaponClass] or Style.Classes.Pistol
		showConfirm(ammoClass, quantity, prompt.ObjectText, classStyle.SealColor)
	end)
end

return AmmoShop
