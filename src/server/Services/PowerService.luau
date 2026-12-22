--[[
	Courant de l'internat (Config.Courant) et groupe électrogène (Config.Generateur).

	  Moui coupe parfois le courant : une première fois Config.Courant.Premiere secondes
	  après son réveil, puis Config.Courant.Ensuite secondes après chaque retour du courant,
	  seulement s'il ne poursuit ni n'emporte personne. Attribut « Courant » de workspace
	  (true / false) : les clients éteignent néons et ampoules (AmbianceController).
	  Groupe électrogène (modèle étiqueté « Generateur », chaufferie du sous-sol) : il tourne
	  quand le courant passe (attribut « Marche » du modèle, voyant vert), il cale à chaque
	  coupure (voyant rouge). Invite « Démarrer » (E, style Custom, étiquette
	  « GenerateurInvite ») seulement pendant une coupure et si personne ne tire déjà le
	  cordon : elle ouvre le QTE chez ce joueur (attribut « Operateur » du modèle = son nom ;
	  RemoteEvent Remotes.Generateur : « Ouvrir » et « Fermer » vers le client ; « Tirer » +
	  réussi, et « Lacher » vers le serveur).
	  Chaque tirage réussi : le moteur tousse (son, petit bruit pour Moui) ; G.Tirages réussis
	  d'affilée : il démarre et le courant revient. Un raté : le moteur pétarade (gros bruit,
	  attribut « Rates » du modèle +1 pour la flamme chez les clients), le compte repart à
	  zéro et on attend G.Pause secondes. Le serveur vérifie le rythme, la distance et l'état
	  du joueur ; s'éloigner, se faire prendre ou se cacher lâche le cordon.
	  Nouvelle partie : le courant revient (CageService.OnDefeat).
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Difficulte = require(ReplicatedStorage.Shared.Difficulte)
local Son = require(ReplicatedStorage.Shared.Son)
local BulletinService = require(script.Parent:WaitForChild("BulletinService"))
local CageService = require(script.Parent:WaitForChild("CageService"))
local NoiseService = require(script.Parent:WaitForChild("NoiseService"))

local K = Config.Courant
local G = Config.Generateur
local S = Config.Sons

local PowerService = {}

local GREEN = Color3.fromRGB(60, 220, 90)
local RED = Color3.fromRGB(230, 40, 30)
local CALM = { Ronde = true, Fouille = true, Alerte = true }

local on = true
local nextCut: number? = nil
local generator: Model? = nil
local starter: BasePart? = nil -- lanceur à cordon (invite, sons)
local lamp: BasePart? = nil
local prompt: ProximityPrompt? = nil
local remote: RemoteEvent
local rng = Random.new()

-- Joueur qui tire le cordon (un seul à la fois).
local operator: Player? = nil
local hits = 0
-- Heure avant laquelle le prochain tirage est impossible sans tricher : comptée depuis le début du
-- QTE, pas d'un message à l'autre (une connexion qui hoquette en livre deux d'un coup).
local readyAt = 0

local function show()
	workspace:SetAttribute("Courant", on)
	if generator then
		generator:SetAttribute("Marche", on)
		generator:SetAttribute("Operateur", if operator then operator.Name else nil)
	end
	if lamp then
		lamp.Color = if on then GREEN else RED
		local light = lamp:FindFirstChildOfClass("PointLight")
		if light then
			light.Color = lamp.Color
		end
	end
	if prompt then
		prompt.Enabled = not on and operator == nil
	end
end

-- Délai tiré au hasard, plus court en Cauchemar et plus long en Facile (attribut
-- « Difficulte » de workspace).
local function night(): Difficulte.Level
	return Difficulte.level(Config.Difficulte, workspace:GetAttribute("Difficulte"))
end

local function between(range: { number }): number
	return rng:NextNumber(range[1], range[2]) * night().Coupure
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function near(player: Player): boolean
	local root = rootOf(player)
	return root ~= nil and starter ~= nil and (root.Position - starter.Position).Magnitude <= G.Portee
end

local function free(player: Player): boolean
	return player.Parent ~= nil and player:GetAttribute("Etat") == nil and not player:GetAttribute("Cache")
end

-- Fin du QTE (réussi, lâché ou interrompu).
local function release(reason: string)
	local player = operator
	if not player then
		return
	end
	operator = nil
	hits = 0
	show()
	if player.Parent then
		remote:FireClient(player, "Fermer", reason)
	end
end

function PowerService.IsOn(): boolean
	return on
end

function PowerService.Cut()
	if not on then
		return
	end
	on = false
	nextCut = nil
	show()
end

function PowerService.Restore(quiet: boolean?)
	if on then
		return
	end
	on = true
	nextCut = os.clock() + between(K.Ensuite)
	release("Demarre")
	show()
	if not quiet and starter then
		NoiseService.Emit(starter.Position, G.BruitDemarre, 1)
		Son.play("GenerateurDemarre", starter, S.GenerateurDemarre, S.GenerateurDistance)
	end
end

local function begin(player: Player)
	if on or operator or not free(player) or not near(player) then
		return
	end
	operator = player
	hits = 0
	readyAt = os.clock()
	show()
	remote:FireClient(player, "Ouvrir", night().Qte)
end

local function pull(player: Player, hit: boolean)
	if player ~= operator or on or not starter then
		return
	end
	if not free(player) or not near(player) then
		release("Loin")
		return
	end
	if os.clock() < readyAt then
		remote:FireClient(player, "Compte", hits) -- trop vite : son QTE se recale
		return
	end
	readyAt += if hit then G.Intervalle else G.Pause * 0.8
	if hit then
		hits += 1
		Son.play("GenerateurTirage", starter, S.GenerateurTirage, S.GenerateurDistance, 0.9 + 0.08 * hits)
		NoiseService.Emit(starter.Position, G.BruitTirage, 1)
		if hits >= G.Tirages then
			BulletinService.Count(player, "Courant")
			PowerService.Restore()
		end
	else
		hits = 0
		Son.play("GenerateurRate", starter, S.GenerateurRate, S.GenerateurDistance)
		NoiseService.Emit(starter.Position, G.BruitRate, 1)
		if generator then
			local count = generator:GetAttribute("Rates")
			generator:SetAttribute("Rates", (if typeof(count) == "number" then count else 0) + 1)
		end
	end
end

local function mouiState(): string?
	local moui = CollectionService:GetTagged("Moui")[1]
	local state = moui and moui:GetAttribute("Etat")
	return if typeof(state) == "string" then state else nil
end

-- Partie en cours (pas au parloir, pas sur l'écran de fin) et Moui réveillé.
local function running(): boolean
	local phase = workspace:GetAttribute("Phase")
	if (phase ~= nil and phase ~= "Partie") or CageService.IsDefeated() then
		return false
	end
	local state = mouiState()
	return state ~= nil and state ~= "Attente"
end

function PowerService.Reset()
	on = true
	nextCut = nil
	release("Partie")
	show()
end

function PowerService.Init()
	remote = Instance.new("RemoteEvent")
	remote.Name = "Generateur"
	remote.Parent = ReplicatedStorage:WaitForChild("Remotes")
end

function PowerService.Start()
	local model = CollectionService:GetTagged("Generateur")[1]
	if model and model:IsA("Model") then
		generator = model
		local s = model:FindFirstChild("Lanceur", true)
		if s and s:IsA("BasePart") then
			starter = s
		end
		local v = model:FindFirstChild("Voyant", true)
		if v and v:IsA("BasePart") then
			lamp = v
		end
	end
	if starter then
		local p = Instance.new("ProximityPrompt")
		p.Name = "Demarrer"
		p.Style = Enum.ProximityPromptStyle.Custom
		p.ActionText = "Démarrer"
		p.ObjectText = "Groupe électrogène"
		p.KeyboardKeyCode = Enum.KeyCode.E
		p.GamepadKeyCode = Enum.KeyCode.ButtonX
		p.HoldDuration = 0.2
		p.MaxActivationDistance = 7
		p.RequiresLineOfSight = false
		p.Parent = starter
		p:AddTag("GenerateurInvite")
		p.Triggered:Connect(begin)
		prompt = p
	else
		warn("[PowerService] Pas de groupe électrogène sur la carte : le courant ne sera jamais coupé.")
	end
	remote.OnServerEvent:Connect(function(player, action, hit)
		if action == "Tirer" then
			pull(player, hit == true)
		elseif action == "Lacher" and player == operator then
			release("Lache")
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		if player == operator then
			release("Parti")
		end
	end)
	PowerService.Reset()
	CageService.OnDefeat(PowerService.Reset)

	while true do
		task.wait(0.5)
		if not starter then
			continue
		end
		-- Celui qui tire le cordon s'est éloigné, caché ou fait prendre : il le lâche.
		local current = operator
		if current and not (free(current) and near(current)) then
			release("Loin")
		end
		if not running() then
			nextCut = nil -- le compte repart au réveil de Moui
			continue
		end
		local now = os.clock()
		if on and nextCut == nil then
			nextCut = now + between(K.Premiere)
		elseif on and nextCut and now >= nextCut and CALM[mouiState() or ""] then
			PowerService.Cut()
		end
	end
end

return PowerService
