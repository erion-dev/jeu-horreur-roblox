--[[
	Pièges à grelots (Config.Piege) : pendant sa ronde, Moui tend un fil garni de grelots
	en travers d'un couloir, sur une des places « PlacePiege » (Plan.Pieges).

	  MouiService demande SpotToLay(position) : une place libre à moins de Approche studs, si
	  assez de temps a passé depuis son réveil (Premier) et depuis le dernier piège
	  (Intervalle), et s'il y en a moins de Max tendus. Il s'arrête Pose secondes, puis Lay.
	  Un joueur libre dont les pieds passent sur le fil (sans sauter par-dessus) le décroche
	  avec fracas : bruit de Bruit studs (NoiseService), les grelots s'agitent, puis le fil
	  tombe. Maintenir E (invite « Décrocher », étiquette « PiegeInvite ») le retire en
	  silence. Moui ne déclenche pas ses propres pièges.

	Modèles dans workspace.Pieges, attributs : Declenche (UserId de celui qui l'a accroché).
	Son 3D « Grelots » (Assets.Sons) quand il sonne.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Difficulte = require(ReplicatedStorage.Shared.Difficulte)
local Son = require(ReplicatedStorage.Shared.Son)
local CageService = require(script.Parent:WaitForChild("CageService"))
local NoiseService = require(script.Parent:WaitForChild("NoiseService"))

local T = Config.Piege

export type Spot = {
	Part: BasePart,
	Center: Vector3, -- milieu du fil
	A: Vector3, -- bouts du fil
	B: Vector3,
	Floor: number,
	Trap: Model?,
}

local TrapService = {}

local spots: { Spot } = {}
local folder: Folder
local lastLay = -math.huge
local awakeSince: number? = nil

local GOLD = Color3.fromRGB(184, 150, 70)

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function active(): number
	local n = 0
	for _, spot in spots do
		if spot.Trap then
			n += 1
		end
	end
	return n
end

-- Distance à plat d'un point au segment du fil.
local function toWire(spot: Spot, p: Vector3): number
	local a, b = flat(spot.A), flat(spot.B)
	local ab = b - a
	local t = math.clamp(flat(p - a):Dot(ab) / ab:Dot(ab), 0, 1)
	return (flat(p) - (a + ab * t)).Magnitude
end

local function remove(spot: Spot)
	local trap = spot.Trap
	spot.Trap = nil
	if trap then
		trap:Destroy()
	end
end

local function playBells(parent: BasePart)
	Son.play("Grelots", parent, Config.Sons.Grelots, Config.Sons.GrelotsDistance)
end

-- Le fil cède : vacarme, les grelots s'agitent, puis tout tombe.
local function trigger(spot: Spot, player: Player)
	local trap = spot.Trap
	if not trap or trap:GetAttribute("Declenche") then
		return
	end
	trap:SetAttribute("Declenche", player.UserId)
	local prompt = trap:FindFirstChildWhichIsA("ProximityPrompt", true)
	if prompt then
		prompt.Enabled = false
	end
	NoiseService.Emit(spot.Center + Vector3.new(0, 2, 0), T.Bruit, 2.5)
	local wire = trap:FindFirstChild("Fil")
	if wire and wire:IsA("BasePart") then
		playBells(wire)
	end
	local bells = {}
	for _, part in trap:GetChildren() do
		if part:IsA("BasePart") and part.Name == "Grelot" then
			bells[part] = part.CFrame
		end
	end
	task.spawn(function()
		local rng = Random.new()
		local t0 = os.clock()
		while os.clock() - t0 < 1.6 and trap.Parent do
			for part, cf in bells do
				part.CFrame = cf * CFrame.new(rng:NextNumber(-0.12, 0.12), rng:NextNumber(-0.08, 0.08), 0)
			end
			task.wait(0.05)
		end
		task.wait(0.9)
		if spot.Trap == trap then
			remove(spot)
		end
	end)
end

local function build(spot: Spot): Model
	local m = Instance.new("Model")
	m.Name = "PiegeGrelots"
	local function part(
		name: string,
		size: Vector3,
		cf: CFrame,
		material: Enum.Material,
		color: Color3,
		shape: Enum.PartType?
	)
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.CFrame = cf
		p.Material = material
		p.Color = color
		p.Anchored = true
		p.CanCollide = false
		p.CanTouch = false
		p.CanQuery = false
		p.CastShadow = false
		if shape then
			p.Shape = shape
		end
		p.Parent = m
		return p
	end
	local dir = (spot.B - spot.A).Unit
	local length = (spot.B - spot.A).Magnitude
	local frame = CFrame.lookAt(spot.Center, spot.Center + dir)
	local wire = part("Fil", Vector3.new(0.05, 0.05, length), frame, Enum.Material.Metal, Color3.fromRGB(120, 116, 104))
	wire.Reflectance = 0.2
	for _, p in { spot.A, spot.B } do
		part(
			"Piton",
			Vector3.new(0.18, 0.18, 0.5),
			CFrame.lookAt(p, p + dir),
			Enum.Material.Metal,
			Color3.fromRGB(70, 60, 50)
		)
	end
	local count = 7
	for i = 1, count do
		local along = (i - 0.5) / count * length - length / 2
		local hang = frame * CFrame.new(0, -0.18, along)
		part(
			"Ficelle",
			Vector3.new(0.03, 0.18, 0.03),
			frame * CFrame.new(0, -0.09, along),
			Enum.Material.Fabric,
			Color3.fromRGB(90, 30, 26)
		)
		local bell = part("Grelot", Vector3.new(0.3, 0.3, 0.3), hang, Enum.Material.Metal, GOLD, Enum.PartType.Ball)
		bell.Reflectance = 0.35
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "Decrocher"
	prompt.Style = Enum.ProximityPromptStyle.Custom
	prompt.ActionText = "Décrocher"
	prompt.ObjectText = "Grelots"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	prompt.HoldDuration = T.Decrocher
	prompt.MaxActivationDistance = 6
	prompt.RequiresLineOfSight = false
	prompt.Parent = wire
	prompt:AddTag("PiegeInvite")
	prompt.Triggered:Connect(function(player)
		if spot.Trap == m and not m:GetAttribute("Declenche") and player:GetAttribute("Etat") == nil then
			remove(spot) -- décroché en silence
		end
	end)
	m.PrimaryPart = wire
	return m
end

-- Une place libre près de Moui où tendre un piège maintenant, ou nil.
function TrapService.SpotToLay(position: Vector3): Spot?
	local now = os.clock()
	if not awakeSince or now - awakeSince < T.Premier or now - lastLay < T.Intervalle then
		return nil
	end
	-- Plus ou moins de pièges en même temps selon la difficulté (attribut « Difficulte »).
	local level = Difficulte.level(Config.Difficulte, workspace:GetAttribute("Difficulte"))
	if active() >= Difficulte.count(T.Max, level, "Pieges") then
		return nil
	end
	local best, bestDistance = nil, T.Approche
	for _, spot in spots do
		if spot.Trap or math.abs(spot.Floor - position.Y) > 4 then
			continue
		end
		local d = toWire(spot, position)
		if d < bestDistance then
			best, bestDistance = spot, d
		end
	end
	return best
end

function TrapService.Lay(spot: Spot)
	if spot.Trap then
		return
	end
	lastLay = os.clock()
	local trap = build(spot)
	spot.Trap = trap
	trap.Parent = folder
end

-- Nouvelle partie : plus aucun piège, le compte repart au réveil de Moui.
function TrapService.Reset()
	for _, spot in spots do
		remove(spot)
	end
	lastLay = -math.huge
	awakeSince = nil
end

local function check()
	for _, player in Players:GetPlayers() do
		if player:GetAttribute("Etat") ~= nil or player:GetAttribute("Cache") then
			continue
		end
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if not (root and root:IsA("BasePart") and humanoid and humanoid.Health > 0) then
			continue
		end
		local feet = root.Position.Y - humanoid.HipHeight - root.Size.Y / 2
		for _, spot in spots do
			if spot.Trap and not spot.Trap:GetAttribute("Declenche") then
				local above = feet - spot.Floor
				if above > -2 and above < T.Saut and toWire(spot, root.Position) < T.Contact then
					trigger(spot, player)
				end
			end
		end
	end
end

function TrapService.Start()
	folder = Instance.new("Folder")
	folder.Name = "Pieges"
	folder.Parent = workspace
	for _, part in CollectionService:GetTagged("PlacePiege") do
		if part:IsA("BasePart") then
			local half = part.CFrame.RightVector * part.Size.X / 2 + part.CFrame.LookVector * part.Size.Z / 2
			local center = part.Position
			table.insert(spots, {
				Part = part,
				Center = center,
				A = center - half,
				B = center + half,
				Floor = center.Y - 0.6,
				Trap = nil,
			})
		end
	end
	CageService.OnDefeat(TrapService.Reset)
	print(`[TrapService] {#spots} places de pièges.`)

	while true do
		task.wait(0.1)
		-- Le compte du premier piège part du réveil de Moui.
		local moui = CollectionService:GetTagged("Moui")[1]
		local state = moui and moui:GetAttribute("Etat")
		if state == nil or state == "Attente" then
			awakeSince = nil
		elseif not awakeSince then
			awakeSince = os.clock()
		end
		check()
	end
end

return TrapService
