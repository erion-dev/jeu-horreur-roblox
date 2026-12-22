--[[
	Panneau d'administration (Config.Admin, boutons dans Shared/Admin) : donner des fournitures de
	l'économat et des objets, déplacer, libérer ou enfermer un joueur, régler Moui et la partie.
	C'est un outil d'essai : le créateur s'en sert pour lui et pour ceux qui jouent avec lui.

	Qui y a droit : le propriétaire du jeu, les comptes de Config.Admin.Invites, et tout le monde
	dans Studio. Attribut du Player « Admin » = vrai : son client montre le panneau. L'attribut
	n'ouvre aucun droit : chaque demande est revérifiée ici.

	RemoteEvent Remotes.Admin :
	  client → « Faire », clé du bouton, « Moi » / « Tous » / UserId ;
	  serveur → « Note », texte, réussi (au panneau) ; « Recu », texte (au joueur qui reçoit).
	Attributs : « Invisible » (Player) : Moui ne le voit ni ne l'entend ; « PartieTest »
	(workspace) : on a triché pendant cette partie, elle ne donne ni bons points ni badges
	(BulletinService, BadgesService).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Admin = require(ReplicatedStorage.Shared.Admin)
local Config = require(ReplicatedStorage.Shared.Config)
local BulletinService = require(script.Parent:WaitForChild("BulletinService"))
local CageService = require(script.Parent:WaitForChild("CageService"))
local CoffreService = require(script.Parent:WaitForChild("CoffreService"))
local ConsigneService = require(script.Parent:WaitForChild("ConsigneService"))
local ExtincteurService = require(script.Parent:WaitForChild("ExtincteurService"))
local HideService = require(script.Parent:WaitForChild("HideService"))
local MapService = require(script.Parent:WaitForChild("MapService"))
local MouiService = require(script.Parent:WaitForChild("MouiService"))
local NoiseService = require(script.Parent:WaitForChild("NoiseService"))
local ObjectiveService = require(script.Parent:WaitForChild("ObjectiveService"))
local PileService = require(script.Parent:WaitForChild("PileService"))
local PowerService = require(script.Parent:WaitForChild("PowerService"))
local PrisonService = require(script.Parent:WaitForChild("PrisonService"))
local ReveilService = require(script.Parent:WaitForChild("ReveilService"))
local ShopService = require(script.Parent:WaitForChild("ShopService"))

local AdminService = {}

local A = Config.Admin
local ACTIONS = Admin.actions(Config.Boutique.Articles)
local NOT_FREE = "pas libre dans l’internat"
local BUSY = "il faut les mains vides, et être libre dans l’internat"

local remote: RemoteEvent
local lastAsk: { [Player]: number } = {}
local pending: { [Player]: { [string]: number } } = {} -- fournitures à écrire dans le DataStore
local writing: { [Player]: boolean } = {}

local function allowed(player: Player): boolean
	local owner = if game.CreatorType == Enum.CreatorType.User then game.CreatorId else nil
	return Admin.allowed(A, player.UserId, owner, RunService:IsStudio())
end

local function inGame(): boolean
	local phase = workspace:GetAttribute("Phase")
	-- (Pendant la seconde chance, on peut encore ouvrir les cages.)
	return (phase == nil or phase == "Partie") and (CageService.InReprieve() or not CageService.IsDefeated())
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

---------------------------------------------------------------------------------------
-- Déplacer un joueur

-- Pose les pieds du joueur sur `ground`. Un joueur emporté ou en cage n'y est pas : il faut
-- d'abord le libérer (le gardien des cages le ramènerait).
local function teleport(player: Player, ground: Vector3): (boolean, string?)
	local character = player.Character
	local root = rootOf(player)
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if player:GetAttribute("Etat") ~= nil or not (character and root and humanoid) then
		return false, NOT_FREE
	end
	HideService.ForceOut(player)
	local up = humanoid.HipHeight + root.Size.Y / 2
	local offset = character:GetPivot():ToObjectSpace(root.CFrame)
	local goal = CFrame.new(ground + Vector3.new(0, up + 0.1, 0)) * root.CFrame.Rotation
	character:PivotTo(goal * offset:Inverse())
	root.AssemblyLinearVelocity = Vector3.zero
	return true
end

local function groundOf(player: Player): Vector3?
	local root = rootOf(player)
	if not root or player:GetAttribute("Etat") ~= nil then
		return nil
	end
	local p = root.Position
	return Vector3.new(p.X, MapService.FloorAt(p.Y), p.Z)
end

---------------------------------------------------------------------------------------
-- Fournitures : les clics s'ajoutent pendant une écriture, puis partent ensemble.

local function grant(player: Player, counts: { [string]: number }): (boolean, string?)
	local mine = pending[player] or {}
	pending[player] = mine
	for key, n in counts do
		mine[key] = (mine[key] or 0) + n
	end
	if writing[player] then
		return true
	end
	writing[player] = true
	local ok = true
	while ok and pending[player] and next(pending[player]) do
		local batch = pending[player]
		pending[player] = {}
		ok = ShopService.Grant(player, batch)
	end
	writing[player] = nil
	if not ok then
		pending[player] = nil
		return false, "le stock n’a pas pu être enregistré, réessaie dans un instant"
	end
	return true
end

---------------------------------------------------------------------------------------
-- Boutons qui visent un joueur : (administrateur, joueur, action, rang) → réussi, pourquoi

type Many = (Player, Player, Admin.Action, number) -> (boolean, string?)
local forPlayer: { [string]: Many } = {}

function forPlayer.Stock(_, player, action)
	return grant(player, { [string.sub(action.Cle, #"Stock:" + 1)] = 1 })
end

function forPlayer.ToutStock(_, player)
	local counts = {}
	for _, article in Config.Boutique.Articles do
		counts[article.Cle] = 5
	end
	return grant(player, counts)
end

function forPlayer.Extincteur(_, player)
	return ExtincteurService.Give(player), BUSY
end

function forPlayer.Reveil(_, player)
	return ReveilService.Give(player), BUSY
end

function forPlayer.Piles(_, player)
	if player:GetAttribute("Etat") ~= nil then
		return false, NOT_FREE
	end
	return PileService.Refill(player), "a déjà toutes ses piles"
end

function forPlayer.Epingle(_, player)
	return PrisonService.Give(player), "a déjà ses épingles, ou n’est pas dans l’internat"
end

function forPlayer.Cle(_, player)
	if player:GetAttribute("Etat") ~= nil then
		return false, NOT_FREE
	end
	return ObjectiveService.Give(player, "Cle"), "quelqu’un a déjà la clé, ou la sortie est ouverte"
end

function forPlayer.Nourriture(_, player)
	if player:GetAttribute("Etat") ~= nil then
		return false, NOT_FREE
	end
	return ObjectiveService.Give(player, "Nourriture"), "toutes les provisions sont déjà prises"
end

function forPlayer.Effet(_, player, action)
	return ShopService.Apply(player, string.sub(action.Cle, #"Effet:" + 1)), NOT_FREE
end

function forPlayer.Liberer(_, player)
	local state = player:GetAttribute("Etat")
	if state == "Prisonnier" then
		local opened = CageService.Escape(player)
		if opened then
			MouiService.Daze(Config.Boutique.Etourdi) -- le temps de s'éloigner
		end
		return opened, "sa cage ne s’ouvre pas"
	elseif state == "Emporte" then
		return (MouiService.Blind(A.Aveugler)), "Moui ne le lâche pas"
	end
	return false, "n’est pas prisonnier"
end

function forPlayer.Cage(_, player)
	local root = rootOf(player)
	if player:GetAttribute("Etat") ~= nil or not root then
		return false, NOT_FREE
	end
	HideService.ForceOut(player)
	local cage = CageService.Reserve(player, groundOf(player) or root.Position, MouiService.Walk)
	if not cage then
		return false, "aucune cage"
	end
	CageService.Imprison(player, cage)
	return true
end

function forPlayer.Venir(admin, player, _, rank)
	if player == admin then
		return false, "choisis un autre joueur"
	end
	local ground = groundOf(admin)
	if not ground then
		return false, "tu n’es pas libre dans l’internat"
	end
	return teleport(player, ground + Vector3.new(0, 0, 1.5 * (rank % 2 * 2 - 1)))
end

function forPlayer.Aller(admin, player)
	if player == admin then
		return false, "choisis un autre joueur"
	end
	-- Même en cage, on peut aller le voir : devant sa grille.
	for _, cage in CageService.GetCages() do
		if cage.Prisoner == player then
			return teleport(admin, cage.Drop)
		end
	end
	local ground = groundOf(player)
	if not ground then
		return false, NOT_FREE
	end
	local done = teleport(admin, ground + Vector3.new(0, 0, 1.5))
	return done, "tu n’es pas libre dans l’internat"
end

function forPlayer.Lieu(_, player, action, rank)
	local point = action.Point :: { number }
	local floor = MapService.LevelFloor(point[3])
	-- À plusieurs : en rond autour du point, sans se rentrer dedans.
	local angle = rank * math.pi / 2
	local spread = if rank > 1 then 1.5 else 0
	return teleport(
		player,
		Vector3.new(point[1] + math.cos(angle) * spread, floor, point[2] + math.sin(angle) * spread)
	)
end

function forPlayer.Grade(_, player)
	return BulletinService.Preview(player) ~= nil, "son dossier n’est pas encore chargé"
end

---------------------------------------------------------------------------------------
-- Boutons qui agissent sur toute la partie : (administrateur) → réussi, texte

type One = (Player) -> (boolean, string?)
local forGame: { [string]: One } = {}

local function asleep(): string?
	if not MouiService.IsAwake() then
		return "Moui dort encore."
	elseif MouiService.IsFrozen() then
		return "Moui est figé : libère-le d’abord."
	end
	return nil
end

function forGame.Limites()
	ShopService.ClearLimits()
	return true, "Toutes les fournitures peuvent resservir dans cette partie."
end

function forGame.Figer()
	local on = not MouiService.IsFrozen()
	MouiService.Freeze(on)
	return true, if on then "Moui est figé." else "Moui bouge de nouveau."
end

function forGame.Etourdir()
	local why = asleep()
	if why then
		return false, why
	end
	MouiService.Calm(A.Etourdir)
	return true, `Moui ignore tout le monde pendant {A.Etourdir} secondes.`
end

function forGame.Aveugler()
	local why = asleep()
	if why then
		return false, why
	end
	MouiService.Blind(A.Aveugler)
	return true, `Moui est aveuglé pendant {A.Aveugler} secondes.`
end

function forGame.Attirer(admin)
	local why = asleep()
	if why then
		return false, why
	end
	local ground = groundOf(admin)
	if not ground then
		return false, "Tu n’es pas libre dans l’internat."
	end
	MouiService.Calm(0) -- étourdi, il n'entendrait rien
	NoiseService.Emit(ground, A.AppelRayon, 1)
	return true, "Moui a entendu quelque chose, là où tu es."
end

function forGame.Colere()
	local why = asleep()
	if why then
		return false, why
	end
	local moui = workspace:FindFirstChild("MouiBarley")
	local level = moui and moui:GetAttribute("Colere")
	local after = (if typeof(level) == "number" then level else 1) % (#Config.Colere.Paliers + 1) + 1
	MouiService.SetAnger(after)
	return true, `Colère de Moui : niveau {after}.`
end

function forGame.Courant()
	if PowerService.IsOn() then
		PowerService.Cut()
		return true, "Le courant est coupé."
	end
	PowerService.Restore(true)
	return true, "La lumière est revenue."
end

function forGame.Consigne()
	local list = Config.Consignes.Liste
	local current = workspace:GetAttribute("Consigne")
	local index = 0
	for i, rule in list do
		if rule.Cle == current then
			index = i
		end
	end
	local rule = list[index + 1] -- après la dernière : une nuit ordinaire
	ConsigneService.Apply(rule and rule.Cle)
	return true, if rule then `Règle de la nuit : {rule.Nom}.` else "Une nuit ordinaire."
end

function forGame.Coffre()
	if not CoffreService.Reveal() then
		return false, "Le coffre est déjà ouvert."
	end
	return true, `Code du coffre : {workspace:GetAttribute("CoffreCode")}.`
end

function forGame.Sortie()
	return ObjectiveService.OpenExit(),
		if workspace:GetAttribute("SortieOuverte")
			then "La grande porte est ouverte."
			else "La grande porte ne s’ouvre pas."
end

function forGame.Plan(admin)
	local done = ShopService.Apply(admin, "Plan")
	return done, if done then "Le plan est déplié." else "Il faut être libre, et qu’il reste des objectifs."
end

local function endGame(kind: string, text: string): (boolean, string?)
	local done = CageService.ForceEnd(kind, "Fin de partie choisie par l’administrateur.")
	return done, if done then text else "La partie se termine déjà."
end

function forGame.Victoire()
	return endGame("Victoire", "Partie gagnée.")
end

function forGame.Defaite()
	return endGame("Defaite", "Partie perdue.")
end

---------------------------------------------------------------------------------------

-- Pendant une partie, tricher en fait une partie de test jusqu'à la fin.
local function markTest()
	if workspace:GetAttribute("PartieTest") or not inGame() then
		return
	end
	workspace:SetAttribute("PartieTest", true)
	print("[AdminService] Partie de test : ni bons points ni badges.")
end

local function handlerKey(action: Admin.Action): string
	return string.match(action.Cle, "^(%a+):") or action.Cle
end

local function nameOf(admin: Player, player: Player): string
	return if player == admin then "toi" else player.DisplayName
end

-- « Invisible » vaut pour tout le groupe visé : allumé s'il manque à quelqu'un.
local function toggleInvisible(targets: { Player }): boolean
	local on = false
	for _, player in targets do
		on = on or player:GetAttribute("Invisible") ~= true
	end
	for _, player in targets do
		player:SetAttribute("Invisible", if on then true else nil)
	end
	return on
end

local function run(admin: Player, action: Admin.Action, value: unknown): (boolean, string?)
	if action.Partie and not inGame() then
		return false, "Il faut une partie en cours dans l’internat."
	end
	if not action.Joueur then
		local handler = forGame[action.Cle]
		if not handler then
			return false, "Bouton inconnu."
		end
		if action.Test then
			markTest() -- avant : une fin de partie forcée doit déjà compter comme un essai
		end
		return handler(admin)
	end

	local targets = Admin.targets(value, admin, Players:GetPlayers())
	if not targets or #targets == 0 then
		return false, "Ce joueur n’est plus là."
	end
	if action.Cle == "Invisible" then
		local on = toggleInvisible(targets)
		markTest()
		local who = if #targets == 1 then nameOf(admin, targets[1]) else "tout le monde"
		return true, if on then `Moui ne voit plus : {who}.` else `Moui voit de nouveau : {who}.`
	end
	if value == "Tous" and (action.Cle == "Venir" or action.Cle == "Cage") then
		local me = table.find(targets, admin)
		if me then
			table.remove(targets, me) -- pas l'administrateur lui-même
		end
		if #targets == 0 then
			return false, "Tu es seul."
		end
	elseif value == "Tous" and action.Cle == "Aller" then
		return false, "Choisis un seul joueur."
	end
	local handler = forPlayer[handlerKey(action)]
	if not handler then
		return false, "Bouton inconnu."
	end

	local done: { Player } = {}
	local reason = nil
	for rank, player in targets do
		if not player.Parent then
			continue
		end
		local ok, why = handler(admin, player, action, rank)
		if ok then
			table.insert(done, player)
			if action.Test and #done == 1 then
				markTest()
			end
			if player ~= admin and (action.Onglet == "Fournitures" or action.Onglet == "Objets") then
				remote:FireClient(player, "Recu", `{admin.DisplayName} te donne : {action.Nom}.`)
			end
		else
			reason = why
		end
	end
	if #done == 0 then
		local who = if #targets == 1 then nameOf(admin, targets[1]) else "personne"
		return false, `{action.Nom}, pour {who} : {reason or "impossible"}.`
	elseif #targets == 1 then
		return true, `Fait pour {nameOf(admin, done[1])} : {action.Nom}.`
	end
	return true, `Fait pour {#done} joueurs sur {#targets} : {action.Nom}.`
end

local function onAsk(player: Player, kind: unknown, key: unknown, value: unknown)
	if kind ~= "Faire" or not allowed(player) then
		return
	end
	local now = os.clock()
	if now - (lastAsk[player] or -math.huge) < A.Delai then
		return
	end
	lastAsk[player] = now
	local action = Admin.find(ACTIONS, key)
	if not action then
		return
	end
	local ok, text = run(player, action, value)
	if player.Parent then
		remote:FireClient(player, "Note", text or action.Nom, ok)
	end
end

function AdminService.Init()
	remote = Instance.new("RemoteEvent")
	remote.Name = "Admin"
	remote.Parent = ReplicatedStorage:WaitForChild("Remotes")
end

function AdminService.Start()
	if not A.Actif then
		return
	end
	remote.OnServerEvent:Connect(onAsk)

	local function onPlayer(player: Player)
		if allowed(player) then
			player:SetAttribute("Admin", true)
		end
	end
	Players.PlayerAdded:Connect(onPlayer)
	for _, player in Players:GetPlayers() do
		onPlayer(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		lastAsk[player] = nil
		pending[player] = nil
	end)

	-- Nouvelle partie : elle compte de nouveau, sauf si quelqu'un y entre invisible.
	local function newGame()
		workspace:SetAttribute("PartieTest", nil)
		for _, player in Players:GetPlayers() do
			if player:GetAttribute("Invisible") then
				markTest()
			end
		end
	end
	CageService.OnDefeat(function()
		task.defer(newGame) -- (une fois la partie d'avant vraiment finie)
	end)
	workspace:GetAttributeChangedSignal("Phase"):Connect(function()
		if workspace:GetAttribute("Phase") == "Partie" then
			newGame()
		end
	end)
end

return AdminService
