--[[
	En cage, côté joueur (serveur : PrisonService) :
	  - les invites « Taper sur les barreaux » (T) et « Crocheter » (E, avec une épingle) de SA
	    cage seulement (attribut Prisonnier de l'invite) ; en rouge pendant le délai des barreaux
	    ou sans épingle (attribut local Bloque) ;
	  - l'épreuve d'adresse de la serrure (src/client/Epreuve) ;
	  - le compte à rebours « Dernière chance » (attribut « Espoir » de workspace) quand tout le
	    monde est pris mais qu'une épingle peut encore sauver la partie ;
	  - la note quand on ramasse une épingle.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Epreuve = require(script.Parent.Parent:WaitForChild("Epreuve"))
local Etiquettes = require(script.Parent.Parent:WaitForChild("Etiquettes"))
local Kit = require(script.Parent.Parent:WaitForChild("Ui").Kit)
local MessageController = require(script.Parent.MessageController)
local SpectateController = require(script.Parent.SpectateController)

local PrisonController = {}

local P = Config.Prison
local C = Kit.Colors
local player = Players.LocalPlayer
local remote: RemoteEvent
local picks: { [ProximityPrompt]: boolean } = {}
local knocks: { [ProximityPrompt]: boolean } = {}
local ground: { [ProximityPrompt]: boolean } = {}
local lastPins = 0
local told = false -- conseils déjà donnés pendant cette partie

local function pins(): number
	local value = player:GetAttribute("Epingles")
	return if typeof(value) == "number" then value else 0
end

local function waiting(): boolean
	local ends = player:GetAttribute("BarreauxFin")
	return typeof(ends) == "number" and workspace:GetServerTimeNow() < ends
end

local function refresh()
	local state = player:GetAttribute("Etat")
	for prompt in picks do
		local mine = state == "Prisonnier" and prompt:GetAttribute("Prisonnier") == player.UserId
		-- (pendant la seconde chance, sans épingle : la touche X revient au trousseau)
		prompt.Enabled = mine and (pins() > 0 or workspace:GetAttribute("Sursis") == nil)
		prompt:SetAttribute("Bloque", pins() <= 0)
		prompt.ActionText = if pins() > 0 then "Crocheter" else "Il faut une épingle"
	end
	local pause = waiting()
	for prompt in knocks do
		prompt.Enabled = state == "Prisonnier" and prompt:GetAttribute("Prisonnier") == player.UserId
		prompt:SetAttribute("Bloque", pause)
		prompt.ActionText = if pause then "Tes mains te font mal" else "Taper sur les barreaux"
	end
	local full = pins() >= P.Reserve
	for prompt in ground do
		prompt.Enabled = state == nil and player:GetAttribute("Cache") == nil
		prompt:SetAttribute("Bloque", full)
		prompt.ActionText = if full then "Tu en as assez" else "Ramasser"
	end
end

local function collect(tag: string, list: { [ProximityPrompt]: boolean })
	Etiquettes.watch(tag, function(instance)
		if instance:IsA("ProximityPrompt") then
			list[instance] = true
			instance:GetAttributeChangedSignal("Prisonnier"):Connect(refresh)
			refresh()
		end
	end, function(instance)
		list[instance :: ProximityPrompt] = nil
	end)
end

-- Tout le monde est pris : combien de temps il reste pour crocheter une serrure.
local function onHope()
	local ends = workspace:GetAttribute("Espoir")
	if typeof(ends) ~= "number" or player:GetAttribute("Etat") ~= "Prisonnier" then
		return
	end
	local mine = pins() > 0
	while workspace:GetAttribute("Espoir") == ends and player:GetAttribute("Etat") == "Prisonnier" do
		local left = math.max(0, math.ceil(ends - workspace:GetServerTimeNow()))
		MessageController.Band(
			"DERNIÈRE CHANCE",
			if mine
				then `Tout le monde est pris. Crochète ta serrure : {left} s.`
				else `Tout le monde est pris. Un ami peut encore crocheter sa serrure : {left} s.`,
			C.SangVif
		)
		task.wait(0.5)
	end
end

local function onState()
	refresh()
	if player:GetAttribute("Etat") == "Prisonnier" then
		task.delay(1.2, function()
			if player:GetAttribute("Etat") ~= "Prisonnier" or told then
				return
			end
			told = true
			MessageController.Note("Tape sur les barreaux : Moui viendra voir, et tes amis auront le champ libre.")
			if pins() > 0 then
				MessageController.Note("Tu as une épingle à cheveux : crochète la serrure.", C.Laiton)
			end
		end)
		task.spawn(onHope)
	end
end

local function onPins()
	local n = pins()
	if n > lastPins then
		MessageController.Note(`Une épingle à cheveux ({n}/{P.Reserve}). En cage, elle ouvre la serrure.`, C.Laiton)
	elseif n < lastPins and player:GetAttribute("Etat") == "Prisonnier" then
		MessageController.Note("L’épingle a cassé dans la serrure.", C.SangVif)
	end
	lastPins = n
	refresh()
end

function PrisonController.Start()
	if not P.Actif then
		return
	end
	remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Prison") :: RemoteEvent
	local qte = Epreuve.new({
		Name = "Serrure",
		Settings = P.Crochet,
		Text = {
			Title = "SERRURE DE LA CAGE",
			Keys = "Pousse chaque goupille quand l’aiguille est dans le vert.",
			Touch = "Touche quand l’aiguille est dans le vert.",
			Action = "Pousser",
			Leave = "Arrêter",
			LeaveButton = "ARRÊTER",
		},
		Lines = { "Une goupille se met en place…", "Encore une…", "La serrure cède !" },
		Miss = "L’épingle dérape et grince…",
		OnPress = function(hit)
			remote:FireServer("Essai", hit)
		end,
		OnLeave = function()
			remote:FireServer("Lacher")
		end,
	})
	remote.OnClientEvent:Connect(function(action: string, value: number?)
		if action == "Ouvrir" then
			SpectateController.Home()
			qte.open(value)
		elseif action == "Compte" and typeof(value) == "number" then
			qte.sync(value)
		elseif action == "Fermer" then
			qte.close()
		end
	end)
	collect("SerrureInvite", picks)
	collect("BarreauxInvite", knocks)
	collect("EpingleInvite", ground)
	lastPins = pins()
	player:GetAttributeChangedSignal("Epingles"):Connect(onPins)
	player:GetAttributeChangedSignal("Etat"):Connect(onState)
	player:GetAttributeChangedSignal("Cache"):Connect(refresh)
	player:GetAttributeChangedSignal("BarreauxFin"):Connect(function()
		refresh()
		task.delay(P.Barreaux.Delai + 0.2, refresh)
	end)
	workspace:GetAttributeChangedSignal("Sursis"):Connect(refresh)
	workspace:GetAttributeChangedSignal("Espoir"):Connect(function()
		task.spawn(onHope)
	end)
	workspace:GetAttributeChangedSignal("Phase"):Connect(function()
		told = false
	end)
	onState()
end

return PrisonController
