--[[
	Charge d'avance, tranquillement et en arrière-plan, ce qui apparaît d'un coup pendant la
	partie : tous les sons, les images des effets (pluie, halos, filtre) et les modèles montrés par
	le client (fillette, matériel de la cinématique). Sans cela, le premier cri ou le premier éclair
	doit attendre son fichier, et l'image accroche.

	Le décor, lui, se charge tout seul en marchant : le demander en entier remplirait la mémoire
	des téléphones.
]]

local ContentProvider = game:GetService("ContentProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Assets = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Assets"))

local PrechargementController = {}

local PAUSE = 0.15 -- secondes entre deux lots
local LOT = 3
local IMAGES = { "Halo", "Goutte", "Grain", "Trame", "Vignette", "Bande" }

local function preload(list: { Instance })
	for i = 1, #list, LOT do
		local lot = table.move(list, i, math.min(i + LOT - 1, #list), 1, {})
		pcall(ContentProvider.PreloadAsync, ContentProvider, lot)
		task.wait(PAUSE)
	end
end

function PrechargementController.Start()
	task.wait(3) -- la carte d'abord
	local list: { Instance } = {}
	for _, name in IMAGES do
		local id = (Assets.Images :: { [string]: number })[name]
		if id and id ~= 0 then
			local image = Instance.new("ImageLabel")
			image.Image = `rbxassetid://{id}`
			table.insert(list, image)
		end
	end
	for _, id in Assets.Sons :: { [string]: number } do
		if id ~= 0 then
			local sound = Instance.new("Sound")
			sound.SoundId = `rbxassetid://{id}`
			table.insert(list, sound)
		end
	end
	preload(list)
	local models = ReplicatedStorage:WaitForChild("ModelesClient", 60)
	if models then
		preload(models:GetChildren())
	end
end

return PrechargementController
