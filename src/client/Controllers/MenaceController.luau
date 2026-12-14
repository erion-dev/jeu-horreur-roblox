--[[
	Menaces de Moui, côté joueur :
	  - sa colère (attribut « Colere » du modèle de Moui, 1 à 3, MouiService) : une alerte
	    quand il monte d'un niveau ;
	  - les pièges à grelots (workspace.Pieges, TrapService) : une alerte quand c'est toi qui
	    en accroches un (attribut « Declenche » = ton UserId), une note quand tu en décroches
	    un sans bruit (invite étiquetée « PiegeInvite »).
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")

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

local function watchTrap(trap: Instance)
	trap:GetAttributeChangedSignal("Declenche"):Connect(function()
		if trap:GetAttribute("Declenche") == player.UserId then
			MessageController.Alert(
				"DES GRELOTS !",
				"Tu as accroché un piège. Il a entendu…",
				Kit.Colors.SangVif,
				3
			)
		end
	end)
end

function MenaceController.Start()
	CollectionService:GetInstanceAddedSignal("Moui"):Connect(watchMoui)
	for _, moui in CollectionService:GetTagged("Moui") do
		watchMoui(moui)
	end
	task.spawn(function()
		local folder = workspace:WaitForChild("Pieges")
		folder.ChildAdded:Connect(watchTrap)
		for _, trap in folder:GetChildren() do
			watchTrap(trap)
		end
	end)
	ProximityPromptService.PromptTriggered:Connect(function(prompt, who)
		if who == player and prompt:HasTag("PiegeInvite") then
			MessageController.Note("Grelots décrochés sans bruit.")
		end
	end)
end

return MenaceController
