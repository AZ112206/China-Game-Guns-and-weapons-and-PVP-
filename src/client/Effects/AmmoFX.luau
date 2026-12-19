--!strict

-- Ammo FX: the shot's Live Round flight visual and the Spent Casing ejection,
-- both cloned from the shared ammunition templates on every client from the
-- GunFX broadcast. Purely visual: the server's raycast still owns all damage,
-- so a lost frame never changes who gets hit.
--
-- Ammo templates live in ReplicatedStorage/WeaponConfigs/Ammunition as
-- Rojo-managed .model.json files (one single-mesh Model per round/casing/box).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Debris = game:GetService("Debris")

local AMMO_ROOT = ReplicatedStorage.Shared.WeaponConfigs.Ammunition

-- Template name candidates per class/kind ("Rifile" is the in-tree spelling
-- for rifle; "Rifle" is accepted in case the templates get renamed).
local TEMPLATE_CANDIDATES = {
	LiveRound = {
		Pistol = { "Pistol Live Round" },
		Rifle = { "Rifile Live Round", "Rifle Live Round" },
		Shotgun = { "Shotgun Live Round" },
	},
	SpentCasing = {
		Pistol = { "Pistol Spent Casing" },
		Rifle = { "Rifile Spent Casing", "Rifle Spent Casing" },
		Shotgun = { "Shotgun Spent Casing" },
	},
}

local FLIGHT_SPEED = 300 -- studs/sec along the shot line
local FLIGHT_MAX_SECONDS = 1.5 -- matches the pasted-spec cap
local CASING_LIFETIME = 4

-- Casualty-free short-lived physics container, recreated on demand.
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

-- Clones the template model with its parts tuned for the visual role. Live
-- rounds are anchored markers; casings are loose props that bounce. Lookups
-- check the root folder first, then recurse, so the templates work whether
-- they sit directly in Ammunition or in their kind's subfolder.
local function cloneTemplate(ammoClass: string, candidates: { string }, anchored: boolean): Model?
	for _, name in candidates do
		local template = AMMO_ROOT:FindFirstChild(name, true)
		if template and template:IsA("Model") then
			local clone = template:Clone()
			clone.PrimaryPart = clone.PrimaryPart or clone:FindFirstChildWhichIsA("BasePart")
			for _, part in clone:GetDescendants() do
				if part:IsA("BasePart") then
					part.Anchored = anchored
					part.CanCollide = not anchored
					part.CastShadow = false
					part.CanQuery = false
					part.CanTouch = false
				end
			end
			clone.Parent = getContainer()
			return clone
		end
	end
	-- The template list is derived from the known class names, so a miss means
	-- the Ammunition folder changed: say exactly what the caller asked for.
	print("[AmmoFX] No template for request in "
		.. AMMO_ROOT:GetFullName()
		.. " (class "
		.. ammoClass
		.. ", looked for: "
		.. table.concat(candidates, ", ")
		.. ")")
	return nil
end

-- Welds every other BasePart to the model's primary part so a multi-part
-- casing stays one rigid piece when physics takes over.
local function weldToPrimary(model: Model)
	local primary = model.PrimaryPart :: BasePart?
	if not primary then
		return
	end
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") and part ~= primary then
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = primary
			weld.Part1 = part
			weld.Parent = primary
		end
	end
end

-- One anchored Live Round that flies along the shot line and vanishes at the
-- impact point (or when its time cap hits).
local LiveRound = {}

function LiveRound.draw(origin: Vector3, direction: Vector3, travelEnd: Vector3, ammoClass: string)
	local model = cloneTemplate(ammoClass, TEMPLATE_CANDIDATES.LiveRound[ammoClass] or {}, true)
	if not model then
		return
	end
	Debris:AddItem(model, FLIGHT_MAX_SECONDS)

	local goal = (origin + (travelEnd - origin).Unit * math.max(0.5, (travelEnd - origin).Magnitude))
	local remaining = (goal - origin).Magnitude
	local step = direction.Unit * FLIGHT_SPEED

	local heartbeat: RBXScriptConnection
	heartbeat = RunService.Heartbeat:Connect(function(dt: number)
		if not model.PrimaryPart then
			heartbeat:Disconnect()
			return
		end
		local move = step * dt
		if (model.PrimaryPart.CFrame.Position - origin).Magnitude + move.Magnitude >= remaining then
			-- Touch down at the exact end point, then one frame to be seen.
			model:PivotTo(CFrame.lookAt(goal, goal + direction))
			heartbeat:Disconnect()
			task.delay(0.03, function()
				if model.Parent then
					model:Destroy()
				end
			end)
			return
		end
		local pos = model.PrimaryPart.CFrame.Position + move
		model:PivotTo(CFrame.lookAt(pos, pos + direction))
	end)
end

-- One unanchored Spent Casing with a rightward ejection kick and random spin.
local Casing = {}

function Casing.eject(ejectCFrame: CFrame, ammoClass: string)
	local model = cloneTemplate(ammoClass, TEMPLATE_CANDIDATES.SpentCasing[ammoClass] or {}, false)
	if not model then
		return
	end
	weldToPrimary(model)
	Debris:AddItem(model, CASING_LIFETIME)

	-- Nudge away from the gun body before physics can snag the shell on the mesh.
	local spawn = ejectCFrame * CFrame.new(0.15, 0.05, 0)
	model:PivotTo(spawn)

	local primary = model.PrimaryPart :: BasePart?
	if not primary then
		return
	end
	primary.AssemblyLinearVelocity = ejectCFrame.RightVector * (8 + math.random() * 4)
		+ ejectCFrame.UpVector * (4 + math.random() * 3)
		- ejectCFrame.LookVector * (1 + math.random() * 2)
	primary.AssemblyAngularVelocity = Vector3.new(
		(math.random() - 0.5) * 24,
		(math.random() - 0.5) * 24,
		(math.random() - 0.5) * 24
	)
end

local AmmoFX = {}

-- Draw the flight + casing pair for one shot. Everything is re-validated
-- because the payload crossed a RemoteEvent.
function AmmoFX.ShotFX(payload: {
	MuzzleCFrame: CFrame?, -- world muzzle, oriented along the barrel direction
	EjectCFrame: CFrame?, -- world eject port, oriented right/up/back
	TracerEnd: Vector3, -- world impact/end point
	AmmoClass: string?, -- "Pistol" | "Rifle" | "Shotgun"
})
	local ammoClass = payload.AmmoClass
	if type(ammoClass) ~= "string" or (ammoClass ~= "Pistol" and ammoClass ~= "Rifle" and ammoClass ~= "Shotgun") then
		return
	end

	local tracerEnd = payload.TracerEnd
	if typeof(tracerEnd) ~= "Vector3" then
		return
	end

	local muzzleCFrame = payload.MuzzleCFrame
	if typeof(muzzleCFrame) == "CFrame" then
		local origin = (muzzleCFrame :: CFrame).Position
		local offset = tracerEnd - origin
		if offset.Magnitude >= 0.5 then
			local direction = offset / offset.Magnitude
			LiveRound.draw(origin, direction, tracerEnd, ammoClass)
		end
	else
		print("[AmmoFX] ShotFX received no valid MuzzleCFrame for " .. ammoClass .. " round")
	end

	local ejectCFrame = payload.EjectCFrame
	if typeof(ejectCFrame) == "CFrame" then
		Casing.eject(ejectCFrame :: CFrame, ammoClass)
	else
		print("[AmmoFX] ShotFX received no valid EjectCFrame for " .. ammoClass .. " casing")
	end
end

return AmmoFX
