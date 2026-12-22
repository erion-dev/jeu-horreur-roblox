--[[
	Le prisonnier peut agir (Config.Prison) :
	  - taper sur les barreaux de sa cage (invite « BarreauxInvite », T) : un vacarme qui attire
	    Moui, loin des amis encore libres ;
	  - crocheter la serrure (invite « SerrureInvite », E) avec une épingle à cheveux trouvée
	    dans l'internat : l'épreuve d'adresse de Shared/Qte chez lui (RemoteEvent Remotes.Prison :
	    « Ouvrir » + largeur de zone, « Fermer », « Compte » + réussites vers le client ;
	    « Essai » + réussi, « Lacher » vers le serveur, qui vérifie le rythme et compte). Trop
	    de ratés : l'épingle casse. Le rythme se vérifie depuis le début de l'épreuve (`Ready`),
	    pas d'un coup à l'autre : une connexion qui hoquette livre deux coups d'un seul bloc, et
	    refuser le second laissait le joueur devant une serrure « ouverte » qui ne s'ouvrait pas.
	  Tout le monde en cage et une épingle en poche : la défaite attend (CageService.SetHope).

	Épingles : quelques-unes posées à chaque partie sur les places « PlaceEpingle », attribut du
	Player « Epingles » (Config.Prison.Reserve au plus), gardées en cage.
	Attribut de chaque invite : Prisonnier = UserId (PrisonController la montre à lui seul).
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Difficulte = require(ReplicatedStorage.Shared.Difficulte)
local Objets = require(ReplicatedStorage.Shared.Objets)
local Son = require(ReplicatedStorage.Shared.Son)
local BulletinService = require(script.Parent:WaitForChild("BulletinService"))
local CageService = require(script.Parent:WaitForChild("CageService"))
local MouiService = require(script.Parent:WaitForChild("MouiService"))
local NoiseService = require(script.Parent:WaitForChild("NoiseService"))

local P = Config.Prison
local S = Config.Sons

-- Ready : heure (os.clock) avant laquelle le prochain coup est impossible sans tricher.
type Attempt = { Cage: CageService.Cage, Hits: number, Misses: number, Ready: number }

local PrisonService = {}

local folder: Folder
local remote: RemoteEvent
local attempts: { [Player]: Attempt } = {}
local lastBang: { [Player]: number } = {}
local rng = Random.new()

local function night(): Difficulte.Level
	return Difficulte.level(Config.Difficulte, workspace:GetAttribute("Difficulte"))
end

local function pins(player: Player): number
	local value = player:GetAttribute("Epingles")
	return if typeof(value) == "number" then value else 0
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function newPrompt(name: string, tag: string, action: string, object: string): ProximityPrompt
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = name
	prompt.ActionText = action
	prompt.ObjectText = object
	prompt.Style = Enum.ProximityPromptStyle.Custom -- dessinée par PromptController
	prompt.Exclusivity = Enum.ProximityPromptExclusivity.AlwaysShow
	prompt.RequiresLineOfSight = false
	prompt:AddTag(tag)
	return prompt
end

---------------------------------------------------------------------------------------
-- Barreaux

local function bang(cage: CageService.Cage, player: Player, at: Vector3)
	local now = os.clock()
	if cage.Prisoner ~= player or now - (lastBang[player] or -math.huge) < P.Barreaux.Delai then
		return
	end
	lastBang[player] = now
	player:SetAttribute("BarreauxFin", workspace:GetServerTimeNow() + P.Barreaux.Delai)
	Son.play("Barreaux", cage.Prompt.Parent :: Instance, S.Barreaux, S.CageDistance * 1.3)
	NoiseService.Emit(at, P.Barreaux.Bruit, 1.2)
	BulletinService.Count(player, "Barreaux")
end

---------------------------------------------------------------------------------------
-- Serrure

local function stopAttempt(player: Player, tell: boolean)
	if attempts[player] then
		attempts[player] = nil
		if tell and player.Parent then
			remote:FireClient(player, "Fermer")
		end
	end
end

local function begin(cage: CageService.Cage, player: Player)
	if cage.Prisoner ~= player or pins(player) <= 0 or attempts[player] then
		return
	end
	attempts[player] = { Cage = cage, Hits = 0, Misses = 0, Ready = os.clock() }
	remote:FireClient(player, "Ouvrir", night().Qte)
end

local function try(player: Player, hit: boolean)
	local a = attempts[player]
	if not a then
		return
	end
	if a.Cage.Prisoner ~= player then
		stopAttempt(player, true)
		return
	end
	if os.clock() < a.Ready then
		remote:FireClient(player, "Compte", a.Hits) -- trop vite : son épreuve se recale
		return
	end
	a.Ready += if hit then P.Intervalle else P.Crochet.Pause * 0.8
	local at = a.Cage.Prompt.Parent :: Attachment
	if hit then
		a.Hits += 1
		Son.play("CrochetClic", at, S.CrochetClic, 40, 0.9 + 0.1 * a.Hits)
		if a.Hits >= P.Crochet.Tirages then
			stopAttempt(player, true)
			CageService.Escape(player) -- d'abord la porte : rien de ce qui suit ne peut la retenir
			MouiService.Spare(player, P.Fuite)
			Son.play("CageDebloque", at, S.CageDebloque, S.CageDistance)
			-- (après : encore prisonnier, son client croirait qu'elle a cassé)
			player:SetAttribute("Epingles", pins(player) - 1) -- elle reste dans la serrure
			BulletinService.Count(player, "Evade")
		end
		return
	end
	a.Hits = 0
	a.Misses += 1
	NoiseService.Emit(at.WorldPosition, P.BruitRate, 0.6)
	if a.Misses >= P.Essais then
		Son.play("CrochetCasse", at, S.CrochetCasse, 60)
		player:SetAttribute("Epingles", pins(player) - 1)
		stopAttempt(player, true)
		CageService.CheckEnd() -- c'était peut-être le dernier espoir
	else
		Son.play("CrochetRate", at, S.CrochetRate, 60)
	end
end

local function setupCage(cage: CageService.Cage)
	local socle = cage.Model:FindFirstChild("Socle")
	if not (socle and socle:IsA("BasePart")) then
		return
	end
	local function spot(name: string, x: number, y: number, z: number): Attachment
		local a = Instance.new("Attachment")
		a.Name = name
		a.Position = Vector3.new(x, y, z)
		a.Parent = socle
		return a
	end
	-- La serrure, à droite de la porte ; les barreaux, sur le côté gauche.
	local lock = spot("Serrure", 2.3, 3.6, -2.9)
	local bars = spot("Barreaux", -2.7, 3.9, -1)
	local pick = newPrompt("Crocheter", "SerrureInvite", "Crocheter", "Serrure")
	pick.KeyboardKeyCode = Enum.KeyCode.E
	pick.GamepadKeyCode = Enum.KeyCode.ButtonX
	pick.HoldDuration = 0.3
	pick.MaxActivationDistance = 9
	pick.Triggered:Connect(function(player)
		begin(cage, player)
	end)
	pick.Parent = lock
	local knock = newPrompt("Taper", "BarreauxInvite", "Taper sur les barreaux", "Attirer Moui")
	knock.KeyboardKeyCode = Enum.KeyCode.T
	knock.GamepadKeyCode = Enum.KeyCode.DPadDown
	knock.HoldDuration = 0.25
	knock.MaxActivationDistance = 9
	knock.Triggered:Connect(function(player)
		bang(cage, player, bars.WorldPosition)
	end)
	knock.Parent = bars
	local function refresh()
		local id = cage.Model:GetAttribute("Prisonnier")
		pick:SetAttribute("Prisonnier", id)
		knock:SetAttribute("Prisonnier", id)
	end
	cage.Model:GetAttributeChangedSignal("Prisonnier"):Connect(refresh)
	refresh()
end

---------------------------------------------------------------------------------------
-- Épingles

local function pickUp(model: Model, prompt: ProximityPrompt, player: Player)
	local root = rootOf(player)
	local body = model.PrimaryPart
	if model.Parent ~= folder or not root or not body then
		return
	end
	if player:GetAttribute("Etat") ~= nil or player:GetAttribute("Cache") or pins(player) >= P.Reserve then
		return
	end
	if (root.Position - body.Position).Magnitude > prompt.MaxActivationDistance + 6 then
		return
	end
	model:Destroy()
	player:SetAttribute("Epingles", pins(player) + 1)
end

-- AdminService : une épingle dans la poche (en cage aussi).
function PrisonService.Give(player: Player): boolean
	local state = player:GetAttribute("Etat")
	if (state ~= nil and state ~= "Prisonnier") or pins(player) >= P.Reserve then
		return false
	end
	player:SetAttribute("Epingles", pins(player) + 1)
	return true
end

-- Nouvelle partie : poches vides, nouvelles épingles.
function PrisonService.Reset()
	for _, player in Players:GetPlayers() do
		stopAttempt(player, true)
		player:SetAttribute("Epingles", 0)
	end
	table.clear(lastBang)
	folder:ClearAllChildren()
	local spots = CollectionService:GetTagged("PlaceEpingle")
	rng:Shuffle(spots)
	for i = 1, math.min(Difficulte.count(P.Epingles, night(), "Epingles"), #spots) do
		local spot = spots[i]
		if spot:IsA("BasePart") then
			local at = CFrame.new(spot.Position - Vector3.new(0, spot.Size.Y / 2, 0))
			local model = Objets.build("Epingle", at * CFrame.Angles(0, rng:NextNumber(0, 2 * math.pi), 0))
			local prompt = newPrompt("PrendreEpingle", "EpingleInvite", "Ramasser", Objets.Names.Epingle)
			prompt.Exclusivity = Enum.ProximityPromptExclusivity.OnePerButton
			prompt.KeyboardKeyCode = Enum.KeyCode.E
			prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
			prompt.HoldDuration = 0.2
			prompt.MaxActivationDistance = 7
			prompt.Parent = model.PrimaryPart
			prompt.Triggered:Connect(function(player)
				pickUp(model, prompt, player)
			end)
			model.Parent = folder
		end
	end
end

function PrisonService.Init()
	remote = Instance.new("RemoteEvent")
	remote.Name = "Prison"
	remote.Parent = ReplicatedStorage:WaitForChild("Remotes")
	folder = Instance.new("Folder")
	folder.Name = "Epingles"
	folder.Parent = workspace
end

function PrisonService.Start()
	if not P.Actif then
		return
	end
	-- Les cages sont prêtes dès que CageService a démarré.
	while #CageService.GetCages() == 0 do
		task.wait(0.1)
	end
	for _, cage in CageService.GetCages() do
		setupCage(cage)
	end
	CageService.SetHope(function(players: { Player }): number?
		for _, player in players do
			if player:GetAttribute("Etat") == "Prisonnier" and pins(player) > 0 then
				return P.Espoir
			end
		end
		return nil
	end)
	remote.OnServerEvent:Connect(function(player: Player, action: unknown, hit: unknown)
		if action == "Essai" then
			try(player, hit == true)
		elseif action == "Lacher" then
			stopAttempt(player, false)
		end
	end)
	local function onPlayer(player: Player)
		if player:GetAttribute("Epingles") == nil then
			player:SetAttribute("Epingles", 0)
		end
		player:GetAttributeChangedSignal("Etat"):Connect(function()
			if player:GetAttribute("Etat") ~= "Prisonnier" then
				stopAttempt(player, true) -- libéré par un ami pendant l'épreuve
			end
		end)
	end
	Players.PlayerAdded:Connect(onPlayer)
	for _, player in Players:GetPlayers() do
		onPlayer(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		attempts[player] = nil
		lastBang[player] = nil
	end)
	PrisonService.Reset()
	CageService.OnDefeat(PrisonService.Reset)
	workspace:GetAttributeChangedSignal("Difficulte"):Connect(PrisonService.Reset)
end

return PrisonService
