--[[
	Piles de la lampe torche (Config.Lampe).

	  Attribut « Pile » du Player : charge de sa lampe (0 à Config.Lampe.Max), pleine au début
	  de chaque partie. Allumée, la lampe se vide en Config.Lampe.Duree secondes ; vide, elle
	  s'éteint et PlayerService refuse de la rallumer.
	  Paquets de piles : Config.Lampe.Paquets posés à chaque partie sur des places
	  « PlacePile » tirées au hasard (Plan.Piles), dans workspace.Piles. Invite « Ramasser »
	  (E, étiquette « PilesInvite », style Custom) : le paquet rend Config.Lampe.Recharge.
	  Le client cache l'invite quand sa lampe est déjà pleine (FlashlightController).
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Difficulte = require(ReplicatedStorage.Shared.Difficulte)
local CageService = require(script.Parent:WaitForChild("CageService"))

local L = Config.Lampe

local PileService = {}

local folder: Folder
local rng = Random.new()

-- Difficulté de la partie (attribut « Difficulte » de workspace) : plus ou moins de paquets,
-- une lampe qui dure plus ou moins longtemps.
local function night(): Difficulte.Level
	return Difficulte.level(Config.Difficulte, workspace:GetAttribute("Difficulte"))
end

local function lightOf(player: Player): SpotLight?
	local character = player.Character
	local head = character and character:FindFirstChild("Head")
	local attachment = head and head:FindFirstChild("LampeTorche")
	local light = attachment and attachment:FindFirstChild("Faisceau")
	return if light and light:IsA("SpotLight") then light else nil
end

local function charge(player: Player): number
	local value = player:GetAttribute("Pile")
	return if typeof(value) == "number" then value else L.Max
end

local function setCharge(player: Player, value: number)
	local v = math.clamp(math.round(value * 10) / 10, 0, L.Max)
	if player:GetAttribute("Pile") ~= v then
		player:SetAttribute("Pile", v)
	end
end

-- Paquet de piles : deux piles couchées, bornes en laiton, bande de papier. Une petite lueur
-- pour le repérer à la lampe.
local function buildPack(cf: CFrame): Model
	local m = Instance.new("Model")
	m.Name = "Piles"
	local function part(name: string, size: Vector3, offset: CFrame, material: Enum.Material, color: Color3)
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.CFrame = cf * offset
		p.Material = material
		p.Color = color
		p.Anchored = true
		p.CanCollide = false
		p.CanTouch = false
		p.Shape = Enum.PartType.Cylinder
		p.Parent = m
		return p
	end
	local body
	for i, z in { -0.2, 0.2 } do
		local tilt = CFrame.new(0, 0.2, z) * CFrame.Angles(0, math.rad(8 * i), 0)
		body = part("Pile", Vector3.new(1, 0.38, 0.38), tilt, Enum.Material.SmoothPlastic, Color3.fromRGB(40, 44, 40))
		part("Bande", Vector3.new(0.5, 0.4, 0.4), tilt, Enum.Material.SmoothPlastic, Color3.fromRGB(176, 150, 60))
		part(
			"Borne",
			Vector3.new(0.08, 0.16, 0.16),
			tilt * CFrame.new(0.54, 0, 0),
			Enum.Material.Metal,
			Color3.fromRGB(190, 170, 110)
		)
	end
	local glow = Instance.new("PointLight")
	glow.Color = Color3.fromRGB(200, 230, 160)
	glow.Range = 3.5
	glow.Brightness = 0.5
	glow.Parent = body
	m.PrimaryPart = body
	return m
end

local function take(pack: Model, prompt: ProximityPrompt, player: Player)
	if not pack.Parent or player:GetAttribute("Etat") ~= nil or player:GetAttribute("Cache") then
		return
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local part = prompt.Parent
	if not (root and root:IsA("BasePart") and part and part:IsA("BasePart")) then
		return
	end
	if (root.Position - part.Position).Magnitude > prompt.MaxActivationDistance + 6 then
		return
	end
	if charge(player) >= L.Max - 1 then
		return -- lampe déjà pleine : on laisse le paquet aux autres
	end
	pack:Destroy()
	setCharge(player, charge(player) + L.Recharge)
end

local function spawnPacks()
	folder:ClearAllChildren()
	local spots = CollectionService:GetTagged("PlacePile")
	-- Tirage sans remise.
	for i = #spots, 2, -1 do
		local j = rng:NextInteger(1, i)
		spots[i], spots[j] = spots[j], spots[i]
	end
	for i = 1, math.min(Difficulte.count(L.Paquets, night(), "Piles"), #spots) do
		local spot = spots[i]
		if not spot:IsA("BasePart") then
			continue
		end
		local p = spot.Position
		local pack = buildPack(CFrame.new(p.X, p.Y - 0.05, p.Z) * CFrame.Angles(0, rng:NextNumber(0, 2 * math.pi), 0))
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "Ramasser"
		prompt.Style = Enum.ProximityPromptStyle.Custom
		prompt.ActionText = "Ramasser"
		prompt.ObjectText = "Piles"
		prompt.KeyboardKeyCode = Enum.KeyCode.E
		prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
		prompt.HoldDuration = 0.2
		prompt.MaxActivationDistance = 7
		prompt.RequiresLineOfSight = false
		prompt.Parent = pack.PrimaryPart
		prompt:AddTag("PilesInvite")
		prompt.Triggered:Connect(function(player)
			take(pack, prompt, player)
		end)
		pack.Parent = folder
	end
end

-- Nouvelle partie : lampes pleines, nouveaux paquets.
function PileService.Reset()
	for _, player in Players:GetPlayers() do
		setCharge(player, L.Max)
	end
	spawnPacks()
end

function PileService.Start()
	folder = Instance.new("Folder")
	folder.Name = "Piles"
	folder.Parent = workspace
	Players.PlayerAdded:Connect(function(player)
		setCharge(player, L.Max)
	end)
	PileService.Reset()
	CageService.OnDefeat(PileService.Reset)
	-- La difficulté est choisie au départ de la partie (LobbyService) : paquets remis.
	workspace:GetAttributeChangedSignal("Difficulte"):Connect(PileService.Reset)

	while true do
		local dt = task.wait(0.25)
		local drain = L.Max / (L.Duree * night().Lampe)
		for _, player in Players:GetPlayers() do
			local light = lightOf(player)
			if light and light.Enabled then
				local value = charge(player) - drain * dt
				setCharge(player, value)
				if value <= 0 then
					light.Enabled = false -- plus de piles
				end
			end
		end
	end
end

return PileService
