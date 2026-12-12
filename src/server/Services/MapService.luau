--[[
	Construit l'internat (Map/Plan + Map/Builder) dans workspace.Internat au démarrage du
	serveur, avant l'apparition des joueurs (PlayerService les fait apparaître ensuite).

	Pour la suite (IA de Moui, cachettes, cages) :
	  MapService.GetPatrolPoints() → { Vector3 } points de la ronde de Moui
	  MapService.GetRoomAt(position) → nom de la pièce (Plan.Rooms) ou nil
	  MapService.GetBounds() → { x1, z1, x2, z2 } limites du bâtiment
	Les objets utiles portent des étiquettes CollectionService (voir Map/Builder).

	Le matériel médical de l'infirmerie (Shared/Infirmerie) est posé tel que Moui le laisse
	en se réveillant (fin de la cinématique, Shared/Cinematique) : chaque client le cache et
	joue sa propre copie pendant la cinématique (CinematicController).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Cinematique = require(ReplicatedStorage.Shared.Cinematique)
local Infirmerie = require(ReplicatedStorage.Shared.Infirmerie)
local MouiPose = require(ReplicatedStorage.Shared.MouiPose)

local Map = script.Parent.Parent:WaitForChild("Map")
local Builder = require(Map:WaitForChild("Builder"))
local Plan = require(Map:WaitForChild("Plan"))

local MapService = {}

local function build(): (Folder, number)
	local root = Instance.new("Folder")
	root.Name = "Internat"
	local count = Plan.build(Builder, root)
	local set = Infirmerie.build(root, Cinematique.Origin, false)
	Infirmerie.apply(set, Cinematique.new(MouiPose, Infirmerie).final())
	return root, count
end

function MapService.GetPatrolPoints(): { Vector3 }
	local points = {}
	for _, p in Plan.Patrol do
		table.insert(points, Vector3.new(p[1], 0, p[2]))
	end
	return points
end

function MapService.GetBounds(): { number }
	return table.clone(Plan.Bounds)
end

function MapService.GetRoomAt(position: Vector3): string?
	return Plan.roomAt(position.X, position.Z)
end

function MapService.Init()
	local old = workspace:FindFirstChild("Internat")
	if old then
		old:Destroy()
	end
	local started = os.clock()
	local root, count = build()
	root.Parent = workspace
	print(`[MapService] Internat construit : {count} éléments en {math.round((os.clock() - started) * 1000)} ms.`)
end

return MapService
