--[[
	Menaces de Moui, côté joueur : sa colère (attribut « Colere » du modèle de Moui, 1 à 3,
	MouiService) : une alerte quand il monte d'un niveau.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")

local Kit = require(script.Parent.Parent:WaitForChild("Ui"):WaitForChild("Kit"))
local MessageController = require(script.Parent.MessageController)

local MenaceController = {}

local player = Players.LocalPlayer
local lastAnger = 1

local ANGER = {
	[2] = { "MOUI S’ÉNERVE", "Il marche plus vite, voit et entend de plus loin." },
	[3] = { "MOUI EST FOU DE RAGE", "Il est encore plus rapide. Dépêchez-vous de sortir !" },
}

local function watchMoui(moui: Instance)
	moui:GetAttributeChangedSignal("Colere"):Connect(function()
		local level = moui:GetAttribute("Colere")
		if typeof(level) ~= "number" then
			return
		end
		local text = ANGER[level]
		if level > lastAnger and text and player:GetAttribute("Etat") == nil then
			MessageController.Alert(text[1], text[2], Kit.Colors.SangVif, 4)
		end
		lastAnger = level
	end)
end

function MenaceController.Start()
	CollectionService:GetInstanceAddedSignal("Moui"):Connect(watchMoui)
	for _, moui in CollectionService:GetTagged("Moui") do
		watchMoui(moui)
	end
end

return MenaceController
