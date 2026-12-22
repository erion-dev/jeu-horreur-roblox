--[[
	Messages à l'écran (vue Ui/MessagesView, maquettes Figma « UI v2 — Registre ») :
	  Alert(titre, détail, couleur, durée, grand) : grand titre au tiers haut (« COURS ! »
	    surgit et tremble) ;
	  Band(titre, détail, couleur) / ClearBand() : bandeau d'état en haut, tant qu'il dure ;
	  Note(texte, couleur?) : petite note en bas, 4 s (3 au plus à la fois) ;
	  ShowEnd(victoire, phrase, détail, secondes) / HideEnd() : écran de fin ;
	  Intro() : carte « MOUI BARLEY » au début de chaque partie (avec la difficulté votée,
	    attribut « Difficulte » de workspace).
	Les autres contrôleurs l'appellent ; l'écran est construit au premier appel.
	Badge gagné (BadgesService, Remotes.Badges « Badge », nom) : une note en laiton.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)
local Consignes = require(ReplicatedStorage.Shared.Consignes)
local Difficulte = require(ReplicatedStorage.Shared.Difficulte)
local Ui = script.Parent.Parent:WaitForChild("Ui")
local Fade = require(Ui.Fade)
local Kit = require(Ui.Kit)
local MessagesView = require(Ui.MessagesView)
local Scale = require(Ui.Scale)

local MessageController = {}

local player = Players.LocalPlayer
local MAX_NOTES = 3
local NOTE_TIME = 4
local INTRO_TIME = 4.5
local RULE_TIME = 3 -- secondes de plus quand la nuit a une consigne à lire

local view: any = nil
local groups: { [string]: Fade.Group } = {}
local alertToken, endToken, introToken = 0, 0, 0
local shakeUntil = 0
local endShown = false
local lastNote, lastNoteAt = "", 0

local function shake()
	if os.clock() < shakeUntil then
		local k = (shakeUntil - os.clock()) / 0.6
		view.Alert.Position = UDim2.new(0.5, (math.random() - 0.5) * 14 * k, 0.3, (math.random() - 0.5) * 8 * k)
	else
		view.Alert.Position = UDim2.fromScale(0.5, 0.3)
	end
end

local function ensure()
	if not view then
		view = MessagesView.build(Kit, player:WaitForChild("PlayerGui"))
		Scale.attach(view.Gui)
		Scale.attach(view.BandGui)
		groups.Alert = Fade.group(view.AlertParts, 0)
		groups.Band = Fade.group(view.BandParts, 0)
		groups.End = Fade.group(view.EndParts, 0)
		groups.Intro = Fade.group(view.IntroParts, 0)
		RunService.RenderStepped:Connect(shake)
	end
	return view
end

function MessageController.Alert(title: string, detail: string, color: Color3, duration: number, big: boolean?)
	local v = ensure()
	alertToken += 1
	local token = alertToken
	MessagesView.setAlert(Kit, v, title, detail, color, big == true)
	v.Alert.Visible = true
	Fade.set(groups.Alert, 0)
	if big then
		v.AlertPop.Scale = 1.35
		TweenService
			:Create(v.AlertPop, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 })
			:Play()
		shakeUntil = os.clock() + 0.6
		Fade.to(groups.Alert, 1, 0.08)
	else
		v.AlertPop.Scale = 1
		Fade.to(groups.Alert, 1, 0.3)
	end
	task.delay(duration, function()
		if token == alertToken then
			Fade.to(groups.Alert, 0, 0.8, function()
				if token == alertToken then
					v.Alert.Visible = false
				end
			end)
		end
	end)
end

function MessageController.HideAlert()
	if view then
		alertToken += 1
		local token = alertToken
		Fade.to(groups.Alert, 0, 0.4, function()
			if token == alertToken then
				view.Alert.Visible = false
			end
		end)
	end
end

function MessageController.Band(title: string, detail: string, color: Color3)
	local v = ensure()
	MessagesView.setBand(Kit, v, title, detail, color)
	v.Band.Visible = true
	Fade.to(groups.Band, 1, 0.4)
end

function MessageController.ClearBand()
	if view then
		Fade.to(groups.Band, 0, 0.5, function()
			view.Band.Visible = false
		end)
	end
end

function MessageController.Note(text: string, color: Color3?)
	local v = ensure()
	-- La même note juste avant (touche maintenue sur le cadenas…) : on ne la répète pas.
	if text == lastNote and os.clock() - lastNoteAt < 2 then
		return
	end
	lastNote, lastNoteAt = text, os.clock()
	local frame, parts = MessagesView.note(Kit, v, text, color)
	local notes = {}
	for _, child in v.Notes:GetChildren() do
		if child:IsA("Frame") then
			table.insert(notes, child)
		end
	end
	table.sort(notes, function(a, b)
		return a.LayoutOrder < b.LayoutOrder
	end)
	while #notes > MAX_NOTES do
		local oldest = table.remove(notes, 1)
		if oldest then
			oldest:Destroy()
		end
	end
	local group = Fade.group(parts, 0)
	Fade.to(group, 1, 0.3)
	task.delay(NOTE_TIME, function()
		if frame.Parent then
			Fade.to(group, 0, 1, function()
				frame:Destroy()
			end)
		end
	end)
end

function MessageController.ShowEnd(victory: boolean, sentence: string, detail: string, seconds: number)
	local v = ensure()
	endToken += 1
	local token = endToken
	endShown = true
	MessagesView.setEnd(Kit, v, victory, sentence, detail, seconds)
	MessageController.HideAlert()
	MessageController.ClearBand()
	v.End.Visible = true
	Fade.to(groups.End, 1, 1.2)
	task.spawn(function()
		for s = seconds, 1, -1 do
			if token ~= endToken then
				return
			end
			MessagesView.setCount(Kit, v, s)
			task.wait(1)
		end
		if token == endToken then
			MessagesView.setCount(Kit, v, 0)
		end
	end)
end

function MessageController.HideEnd()
	if view then
		endToken += 1
		local token = endToken
		endShown = false
		Fade.to(groups.End, 0, 0.8, function()
			if token == endToken then
				view.End.Visible = false
			end
		end)
	end
end

function MessageController.EndShown(): boolean
	return endShown
end

function MessageController.Intro()
	local v = ensure()
	introToken += 1
	local token = introToken
	MessagesView.setIntroNight(
		Kit,
		v,
		if Config.Difficulte.Actif
			then Difficulte.name(Config.Difficulte, workspace:GetAttribute("Difficulte"))
			else nil
	)
	local rule = Consignes.get(Config.Consignes, workspace:GetAttribute("Consigne"))
	MessagesView.setIntroRule(Kit, v, rule.Nom, rule.Texte)
	v.Intro.Visible = true
	Fade.set(groups.Intro, 0)
	Fade.to(groups.Intro, 1, 1.2)
	task.delay(INTRO_TIME + (if rule.Nom then RULE_TIME else 0), function()
		if token == introToken then
			Fade.to(groups.Intro, 0, 1.8, function()
				if token == introToken then
					v.Intro.Visible = false
				end
			end)
		end
	end)
end

function MessageController.Start()
	ensure()
	task.spawn(function()
		local badges = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Badges") :: RemoteEvent
		badges.OnClientEvent:Connect(function(kind: string, name: string)
			if kind == "Badge" and typeof(name) == "string" then
				MessageController.Note(`Badge gagné : {name}`, Kit.Colors.Laiton)
			end
		end)
	end)
	-- Carte d'introduction à la première apparition (et à chaque nouvelle partie :
	-- DangerController, « Recommence »). Avec la cinématique du réveil de Moui, c'est
	-- CinematicController qui la montre, à la fin de la cinématique.
	if Config.Cinematique.Actif then
		return
	end
	if Config.Attente.Actif then
		-- Avec la salle d'attente : en quittant le parloir pour l'internat.
		local before = player:GetAttribute("Etat")
		player:GetAttributeChangedSignal("Etat"):Connect(function()
			local now = player:GetAttribute("Etat")
			if before == "Attente" and now ~= "Attente" then
				MessageController.Intro()
			end
			before = now
		end)
		return
	end
	if player.Character then
		MessageController.Intro()
	else
		player.CharacterAdded:Once(MessageController.Intro)
	end
end

return MessageController
