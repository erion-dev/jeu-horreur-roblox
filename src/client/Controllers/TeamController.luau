--[[
	Équipe, en haut à droite (vue Ui/TeamView ; la liste des joueurs de Roblox est
	désactivée par HudController) : chaque coéquipier, ce qu'il porte et son état, tirés des
	attributs du Player (Etat, Cache, Cle, Nourriture). « SUR SON ÉPAULE » pulse en rouge.
	Notes en bas quand Moui emporte un coéquipier ou quand il est libéré.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Ui = script.Parent.Parent:WaitForChild("Ui")
local Kit = require(Ui.Kit)
local Scale = require(Ui.Scale)
local TeamView = require(Ui.TeamView)
local MessageController = require(script.Parent.MessageController)

local TeamController = {}

local player = Players.LocalPlayer
local C = Kit.Colors

local STATES = {
	Libre = { "LIBRE", C.OsPale },
	Cache = { "EN CACHETTE", C.Souffle },
	Emporte = { "SUR SON ÉPAULE", C.Sang },
	Prisonnier = { "EN CAGE", C.Sang },
	Sorti = { "DEHORS", C.Laiton },
	Attente = { "AU PARLOIR", C.OsPale },
}

local view: any
local order: { [Player]: number } = {}
local lastEtat: { [Player]: any } = {}
local joined = 0

local function stateOf(p: Player): string
	local etat = p:GetAttribute("Etat")
	if etat == "Emporte" or etat == "Prisonnier" or etat == "Sorti" or etat == "Attente" then
		return etat
	elseif p:GetAttribute("Cache") ~= nil then
		return "Cache"
	end
	return "Libre"
end

local function itemsOf(p: Player): string
	local items = {}
	if p:GetAttribute("Cle") then
		table.insert(items, "CLÉ")
	end
	if p:GetAttribute("Nourriture") then
		table.insert(items, "NOURRITURE")
	end
	if p:GetAttribute("ReveilEnMain") then
		table.insert(items, "RÉVEIL")
	end
	if p:GetAttribute("ExtincteurEnMain") then
		table.insert(items, "EXTINCTEUR")
	end
	return table.concat(items, " · ")
end

local function refresh(p: Player)
	if p == player or not order[p] then
		return
	end
	local s = STATES[stateOf(p)]
	TeamView.setRow(Kit, view, tostring(p.UserId), order[p], p.DisplayName, s[1], s[2], itemsOf(p))
end

local function onEtat(p: Player)
	local before, now = lastEtat[p], p:GetAttribute("Etat")
	lastEtat[p] = now
	-- (pas de note pendant l'écran de fin : tout le monde sort des cages à la fois)
	if p ~= player and not MessageController.EndShown() then
		if now == "Emporte" then
			MessageController.Note(`Moui emporte {p.DisplayName} !`, C.SangVif)
		elseif before == "Prisonnier" and now == nil then
			MessageController.Note(`{p.DisplayName} est libre.`)
		end
	end
	refresh(p)
end

local function add(p: Player)
	if order[p] then
		return
	end
	joined += 1
	order[p] = joined
	lastEtat[p] = p:GetAttribute("Etat")
	p:GetAttributeChangedSignal("Etat"):Connect(function()
		onEtat(p)
	end)
	for _, name in { "Cache", "Cle", "Nourriture", "ReveilEnMain", "ExtincteurEnMain" } do
		p:GetAttributeChangedSignal(name):Connect(function()
			refresh(p)
		end)
	end
	refresh(p)
end

local function remove(p: Player)
	order[p] = nil
	lastEtat[p] = nil
	TeamView.removeRow(view, tostring(p.UserId))
end

-- « SUR SON ÉPAULE » : le contour de l'étiquette bat comme un cœur.
local function pulse()
	local beat = 0.5 + 0.5 * math.sin(os.clock() * 7)
	for _, row in view.Rows do
		if row.State == "SUR SON ÉPAULE" then
			row.Beating = true
			row.Stroke.Transparency = 0.1 + 0.6 * beat
			row.Chip.BackgroundTransparency = 0.94 - 0.14 * (1 - beat)
		elseif row.Beating ~= false then
			row.Beating = false
			row.Stroke.Transparency = 0.2
			row.Chip.BackgroundTransparency = 0.92
		end
	end
end

function TeamController.Start()
	view = TeamView.build(Kit, player:WaitForChild("PlayerGui"))
	Scale.attach(view.Gui)
	Players.PlayerAdded:Connect(add)
	Players.PlayerRemoving:Connect(remove)
	for _, p in Players:GetPlayers() do
		add(p)
	end
	RunService.RenderStepped:Connect(pulse)
	-- Au parloir, le registre montre déjà tout le monde (LobbyController).
	local function lobby()
		view.Gui.Enabled = player:GetAttribute("Etat") ~= "Attente"
	end
	player:GetAttributeChangedSignal("Etat"):Connect(lobby)
	lobby()
end

return TeamController
