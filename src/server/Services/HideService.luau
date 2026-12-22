--[[
	Cachettes (étiquette « Cachette » posée par la carte, attribut Type = Placard, Casier ou
	Lit) : entrer, sortir, retenir son souffle.

	  Une invite « Se cacher » (E, étiquette « EntreeCachette », attribut Occupe) sur chaque
	  meuble. Un seul joueur par cachette. Caché, le personnage est ancré dans le meuble,
	  invisible et sans collision ; le client place la caméra au niveau des fentes / de la
	  porte entrouverte / sous le lit (attributs du Player : Cache = type, VueCachette =
	  CFrame de la caméra).
	  RemoteEvent Remotes.Cachette : « Sortir », ou « Souffle » + true / false (Espace
	  maintenu). Le souffle (Shared/Breath) est calculé ici : en respirant, le joueur fait
	  un petit bruit devant la cachette (Config.Cachette.BreathNoise), en haletant un gros
	  bruit ; en retenant son souffle, aucun. Attributs du Player : Souffle (0 à 100) et
	  Respiration (« Respire », « Retient », « Halete »).

	Moui apprend (Config.Cachette.Connue, ConnueGenre) : HideService.Suspects(centre, rayon, n)
	donne les cachettes trop utilisées de cette partie (Forget les oublie) ; attribut du Player
	« Connue » quand il entre dans l'une d'elles.

	MouiService : HideService.Get(player) (cachette, devant, heure d'entrée, dernière
	respiration) pour décider d'ouvrir une cachette, ForceOut(player) pour en tirer le joueur.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Breath = require(ReplicatedStorage.Shared.Breath)
local Config = require(ReplicatedStorage.Shared.Config)
local NoiseService = require(script.Parent:WaitForChild("NoiseService"))

local C = Config.Cachette

export type Spot = {
	Model: Model,
	Kind: string,
	Prompt: ProximityPrompt,
	Part: BasePart, -- caisson ou sommier
	Hide: CFrame, -- où ancrer le personnage
	View: CFrame, -- caméra du joueur caché
	Front: Vector3, -- devant la cachette, au sol (Moui s'y place pour l'ouvrir)
	Exit: CFrame, -- où ressort le joueur
	Occupant: Player?,
	Uses: number, -- entrées pendant cette partie (Moui finit par la connaître)
	Locked: boolean, -- fermée à clé cette nuit (Lock)
}

export type Hidden = {
	Spot: Spot,
	Character: Model,
	Root: BasePart,
	EnteredAt: number,
	LastBreath: number,
	Holding: boolean,
	Breath: any,
	Saved: { [Instance]: { [string]: any } },
}

local HideService = {}

local spots: { Spot } = {}
local hidden: { [Player]: Hidden } = {}
local lastAction: { [Player]: number } = {}
local kinds: { [string]: number } = {} -- entrées par genre de meuble pendant cette partie

local ACTION = { Placard = "Se cacher", Casier = "Se cacher", Lit = "Se glisser dessous" }
local OBJECT = { Placard = "Placard", Casier = "Casier", Lit = "Lit" }

-- Pièce de référence du meuble : le caisson (placard, casier) ou le sommier (lit).
local function basePart(model: Model, kind: string): BasePart?
	local part = model:FindFirstChild(if kind == "Lit" then "Sommier" else "Caisson")
	return if part and part:IsA("BasePart") then part else nil
end

local function setup(model: Model)
	local kind = model:GetAttribute("Type")
	if typeof(kind) ~= "string" then
		return
	end
	local part = basePart(model, kind)
	if not part then
		return
	end
	-- Repère du meuble posé au sol de son étage (attribut Sol), devant vers -Z (comme la
	-- carte le construit).
	local sol = model:GetAttribute("Sol")
	local ground = part.CFrame * CFrame.new(0, -(part.Position.Y - (if typeof(sol) == "number" then sol else 0)), 0)
	local depth = part.Size.Z / 2
	local spot: Spot
	if kind == "Lit" then
		spot = {
			Hide = ground * CFrame.new(0, 0.5, 0),
			View = ground * CFrame.new(0, 0.7, -(depth + 0.2)),
		} :: any
	else
		spot = {
			Hide = ground * CFrame.new(0, 3, 0),
			View = ground * CFrame.new(0, 5.6, -(depth + 0.3)),
		} :: any
	end
	spot.Model = model
	spot.Kind = kind
	spot.Part = part
	spot.Front = (ground * CFrame.new(0, 0, -(depth + 2.5))).Position
	spot.Exit = ground * CFrame.new(0, 3, -(depth + 2.2))

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "SeCacher"
	prompt.ActionText = ACTION[kind] or "Se cacher"
	prompt.ObjectText = OBJECT[kind] or kind
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	prompt.HoldDuration = 0
	prompt.Style = Enum.ProximityPromptStyle.Custom -- dessinée par PromptController
	prompt.MaxActivationDistance = C.PromptDistance
	prompt.RequiresLineOfSight = false
	prompt:SetAttribute("Occupe", false)
	prompt.Parent = part
	prompt:AddTag("EntreeCachette")
	spot.Prompt = prompt
	spot.Occupant = nil
	spot.Uses = 0
	spot.Locked = false
	prompt.Triggered:Connect(function(player)
		HideService.Enter(player, spot)
	end)
	table.insert(spots, spot)
end

-- Rend le personnage invisible et sans collision (et garde de quoi tout remettre).
local function vanish(character: Model): { [Instance]: { [string]: any } }
	local saved = {}
	for _, inst in character:GetDescendants() do
		if inst:IsA("BasePart") then
			saved[inst] = { Transparency = inst.Transparency, CanCollide = inst.CanCollide, CanQuery = inst.CanQuery }
			inst.Transparency = 1
			inst.CanCollide = false
			inst.CanQuery = false
		elseif inst:IsA("Decal") then
			saved[inst] = { Transparency = inst.Transparency }
			inst.Transparency = 1
		end
	end
	return saved
end

local function restore(saved: { [Instance]: { [string]: any } })
	for inst, props in saved do
		if inst.Parent then
			for key, value in props do
				(inst :: any)[key] = value
			end
		end
	end
end

local function lampOff(character: Model)
	local head = character:FindFirstChild("Head")
	local attachment = head and head:FindFirstChild("LampeTorche")
	local light = attachment and attachment:FindFirstChild("Faisceau")
	if light and light:IsA("SpotLight") then
		light.Enabled = false
	end
end

local function clearAttributes(player: Player)
	player:SetAttribute("Cache", nil)
	player:SetAttribute("VueCachette", nil)
	player:SetAttribute("Souffle", nil)
	player:SetAttribute("Respiration", nil)
	player:SetAttribute("Connue", nil)
end

-- Sort le joueur de sa cachette (place = false : le personnage disparaît de toute façon).
local function leave(player: Player, place: boolean)
	local h = hidden[player]
	if not h then
		return
	end
	hidden[player] = nil
	h.Spot.Occupant = nil
	h.Spot.Prompt:SetAttribute("Occupe", false)
	clearAttributes(player)
	if place and h.Character.Parent and h.Root.Parent then
		restore(h.Saved)
		h.Root.CFrame = h.Spot.Exit
		h.Root.AssemblyLinearVelocity = Vector3.zero
		h.Root.Anchored = false
		pcall(h.Root.SetNetworkOwner, h.Root, player) -- il reprend la main sur son personnage
	end
end

-- Moui se méfie-t-il de cette cachette ? Trop utilisée, ou d'un genre trop utilisé.
local function known(spot: Spot): boolean
	return spot.Uses >= C.Connue or (kinds[spot.Kind] or 0) >= C.ConnueGenre
end

-- MouiService : les cachettes dont il se méfie autour de `center` (même étage), les plus
-- utilisées d'abord, `limit` au plus.
function HideService.Suspects(center: Vector3, radius: number, limit: number): { Spot }
	local list = {}
	for _, spot in spots do
		local d = spot.Front - center
		if math.abs(d.Y) < 6 and Vector3.new(d.X, 0, d.Z).Magnitude <= radius and known(spot) then
			table.insert(list, { Spot = spot, Score = spot.Uses * 100 - Vector3.new(d.X, 0, d.Z).Magnitude })
		end
	end
	table.sort(list, function(a, b)
		return a.Score > b.Score
	end)
	local result = {}
	for i = 1, math.min(limit, #list) do
		result[i] = list[i].Spot
	end
	return result
end

-- Consigne « Les cadenas » (ConsigneService) : ferme à clé cette part des cachettes, au hasard
-- (0 : toutes ouvertes). Attribut « Ferme » de l'invite.
function HideService.Lock(share: number)
	local order = table.clone(spots)
	Random.new():Shuffle(order)
	local n = math.floor(#order * math.clamp(share, 0, 0.8) + 0.5)
	for i, spot in order do
		local locked = i <= n and spot.Occupant == nil
		spot.Locked = locked
		spot.Prompt:SetAttribute("Ferme", locked)
	end
end

-- Nouvelle partie : Moui a tout oublié.
function HideService.Forget()
	table.clear(kinds)
	for _, spot in spots do
		spot.Uses = 0
	end
end

function HideService.Enter(player: Player, spot: Spot)
	if hidden[player] or spot.Occupant or spot.Locked or player:GetAttribute("Etat") ~= nil then
		return
	end
	local now = os.clock()
	if now - (lastAction[player] or 0) < C.Cooldown then
		return
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not (character and root and root:IsA("BasePart") and humanoid and humanoid.Health > 0) then
		return
	end
	if (root.Position - spot.Part.Position).Magnitude > C.PromptDistance + 6 then
		return -- trop loin : invite déclenchée de travers
	end
	lastAction[player] = now
	spot.Occupant = player
	spot.Prompt:SetAttribute("Occupe", true)
	spot.Uses += 1
	kinds[spot.Kind] = (kinds[spot.Kind] or 0) + 1
	lampOff(character)
	character:SetAttribute("Accroupi", false)
	local saved = vanish(character)
	root.Anchored = true
	root.AssemblyLinearVelocity = Vector3.zero
	root.CFrame = spot.Hide
	hidden[player] = {
		Spot = spot,
		Character = character,
		Root = root,
		EnteredAt = now,
		LastBreath = 0,
		Holding = false,
		Breath = Breath.new(C),
		Saved = saved,
	}
	player:SetAttribute("VueCachette", spot.View)
	player:SetAttribute("Souffle", C.BreathMax)
	player:SetAttribute("Respiration", "Respire")
	player:SetAttribute("Connue", if known(spot) then true else nil) -- (HideController prévient)
	player:SetAttribute("Cache", spot.Kind)
end

function HideService.Exit(player: Player)
	local h = hidden[player]
	if not h then
		return
	end
	local now = os.clock()
	if now - (lastAction[player] or 0) < C.Cooldown * 0.5 then
		return
	end
	lastAction[player] = now
	leave(player, true)
end

-- Moui tire le joueur de sa cachette : il ressort tout de suite devant le meuble.
function HideService.ForceOut(player: Player): boolean
	if not hidden[player] then
		return false
	end
	leave(player, true)
	return true
end

function HideService.IsHidden(player: Player): boolean
	return hidden[player] ~= nil
end

function HideService.Get(player: Player): Hidden?
	return hidden[player]
end

function HideService.GetHidden(): { [Player]: Hidden }
	return hidden
end

-- Nouvelle partie : tout le monde sort (les personnages sont rechargés).
function HideService.Reset()
	for player in hidden do
		leave(player, false)
	end
end

local function onRemote(player: Player, action: unknown, value: unknown)
	if action == "Sortir" then
		HideService.Exit(player)
	elseif action == "Souffle" and typeof(value) == "boolean" then
		local h = hidden[player]
		if h then
			h.Holding = value
		end
	end
end

local function breathe(dt: number)
	local now = os.clock()
	for player, h in hidden do
		if not (h.Character.Parent and player.Character == h.Character and h.Root.Parent) then
			leave(player, false)
			continue
		end
		local mode = Breath.step(h.Breath, dt, h.Holding)
		if mode == "Respire" then
			NoiseService.Emit(h.Spot.Front + Vector3.new(0, 3, 0), C.BreathNoise, 0.3)
			h.LastBreath = now
		elseif mode == "Halete" then
			NoiseService.Emit(h.Spot.Front + Vector3.new(0, 3, 0), C.GaspNoise, 0.3)
			h.LastBreath = now
		end
		local value = math.round(h.Breath.value)
		if player:GetAttribute("Souffle") ~= value then
			player:SetAttribute("Souffle", value)
		end
		if player:GetAttribute("Respiration") ~= mode then
			player:SetAttribute("Respiration", mode)
		end
	end
end

function HideService.Init()
	local remote = Instance.new("RemoteEvent")
	remote.Name = "Cachette"
	remote.Parent = ReplicatedStorage:WaitForChild("Remotes")
	remote.OnServerEvent:Connect(onRemote)
end

function HideService.Start()
	for _, model in CollectionService:GetTagged("Cachette") do
		if model:IsA("Model") then
			setup(model)
		end
	end
	print(`[HideService] {#spots} cachettes prêtes.`)

	local function onPlayer(player: Player)
		player.CharacterRemoving:Connect(function()
			leave(player, false)
		end)
	end
	Players.PlayerAdded:Connect(onPlayer)
	for _, player in Players:GetPlayers() do
		onPlayer(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		leave(player, false)
		lastAction[player] = nil
	end)

	while true do
		local dt = task.wait(0.1)
		breathe(dt)
	end
end

return HideService
