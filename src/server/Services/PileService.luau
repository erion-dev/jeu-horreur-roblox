--[[
	Piles de la lampe torche (Config.Lampe) et réserve de piles de l'inventaire.

	  Attribut « Pile » du Player : charge de sa lampe (0 à Config.Lampe.Max), pleine au début
	  de chaque partie. Allumée, la lampe se vide en Config.Lampe.Duree secondes ; vide, elle
	  s'éteint et PlayerService refuse de la rallumer.
	  Paquets de piles : Config.Lampe.Paquets posés à chaque partie sur des places
	  « PlacePile » tirées au hasard (Plan.Piles), dans workspace.Piles (modèle Shared/Objets
	  « Piles »). Invite « Ramasser » (E, étiquette « PilesInvite », style Custom) : le paquet
	  va dans le sac (attribut « Piles » du Player, Config.Lampe.Reserve au plus ; le client
	  cache l'invite quand le sac est plein, FlashlightController).
	  Changer les piles : RemoteEvent Remotes.Inventaire « Piles » (R, InventoryController).
	  Pendant Config.Lampe.Change s (attribut « ChangePiles »), la lampe est éteinte, puis la
	  charge est pleine, un paquet en moins ; la lampe se rallume si elle l'était.
	  Nouvelle partie : lampe pleine, sac de piles vide.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Difficulte = require(ReplicatedStorage.Shared.Difficulte)
local Objets = require(ReplicatedStorage.Shared.Objets)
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

local function spares(player: Player): number
	local value = player:GetAttribute("Piles")
	return if typeof(value) == "number" then value else 0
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
	local spare = spares(player)
	if spare >= L.Reserve then
		return -- sac de piles plein : on laisse le paquet aux autres
	end
	pack:Destroy()
	player:SetAttribute("Piles", spare + 1)
end

-- Changer les piles : la lampe s'éteint le temps de les changer, puis repart pleine.
local function change(player: Player)
	if player:GetAttribute("ChangePiles") or spares(player) <= 0 then
		return
	end
	local state = player:GetAttribute("Etat")
	if state ~= nil or charge(player) >= L.Max * L.Pleine then
		return
	end
	local light = lightOf(player)
	local wasOn = light ~= nil and light.Enabled
	if light then
		light.Enabled = false
	end
	player:SetAttribute("ChangePiles", true)
	task.delay(L.Change, function()
		player:SetAttribute("ChangePiles", nil)
		if not player.Parent or player:GetAttribute("Etat") ~= nil then
			return -- emporté pendant le changement : les piles ne sont pas changées
		end
		player:SetAttribute("Piles", math.max(0, spares(player) - 1))
		setCharge(player, L.Max)
		local again = lightOf(player)
		if wasOn and again and player:GetAttribute("Cache") == nil then
			again.Enabled = true
		end
	end)
end

-- Boutique (« Piles neuves ») : la lampe repart pleine, et un paquet de plus dans le sac
-- s'il y a de la place. Vrai si le joueur est libre dans l'internat.
function PileService.Refill(player: Player): boolean
	if player:GetAttribute("Etat") ~= nil or player:GetAttribute("Cache") then
		return false
	end
	setCharge(player, L.Max)
	local spare = spares(player)
	if spare < L.Reserve then
		player:SetAttribute("Piles", spare + 1)
	end
	return true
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
		local pack = Objets.build(
			"Piles",
			CFrame.new(p.X, p.Y - 0.05, p.Z) * CFrame.Angles(0, rng:NextNumber(0, 2 * math.pi), 0)
		)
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

-- Nouvelle partie : lampes pleines, sacs de piles vides, nouveaux paquets.
function PileService.Reset()
	for _, player in Players:GetPlayers() do
		setCharge(player, L.Max)
		player:SetAttribute("Piles", 0)
		player:SetAttribute("ChangePiles", nil)
	end
	spawnPacks()
end

function PileService.Start()
	folder = Instance.new("Folder")
	folder.Name = "Piles"
	folder.Parent = workspace
	Players.PlayerAdded:Connect(function(player)
		setCharge(player, L.Max)
		player:SetAttribute("Piles", 0)
	end)
	local remote = Instance.new("RemoteEvent")
	remote.Name = "Inventaire"
	remote.Parent = ReplicatedStorage:WaitForChild("Remotes")
	remote.OnServerEvent:Connect(function(player, action)
		if action == "Piles" then
			change(player)
		end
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
