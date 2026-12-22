--[[
	Construit l'internat (Map/Plan + Map/Builder) dans workspace.Internat au démarrage du
	serveur, avant l'apparition des joueurs (PlayerService les fait apparaître ensuite).

	Pour la suite (IA de Moui, cachettes, cages) :
	  MapService.GetPatrolPoints() → { Vector3 } points de la ronde de Moui (au sol de leur
	    étage)
	  MapService.GetRoomAt(position) → nom de la pièce (Plan.Rooms, à l'étage de position)
	  MapService.GetLevelAt(position) → numéro et nom de l'étage (1 = rez-de-chaussée)
	  MapService.FloorAt(y) → hauteur du sol de l'étage d'une hauteur y
	  MapService.GetBounds() → { x1, z1, x2, z2 } limites du bâtiment
	  MapService.GetNavigation() → étages, trémies et escaliers pour Moui/NavMap
	  Le parloir (salle d'attente, Plan.buildLobby) est construit à part dans workspace.Parloir,
	  si Config.Attente.Actif. Le dehors (Map/Exterieur : terrain, enceinte, arbres morts,
	  cimetière, toit du parloir) dans workspace.Exterieur : on le voit par les fenêtres.
	  Les objets utiles portent des étiquettes CollectionService (voir Map/Builder).
	  L'habillage (Map/Habillage : cadres, affiches, salissures, poussière, sans collision)
	  est posé dans workspace.Internat.Decor une fois la carte construite.

	Le matériel médical de l'infirmerie (Shared/Infirmerie) est posé tel que Moui le laisse
	en se réveillant (fin de la cinématique, Shared/Cinematique) : chaque client le cache et
	joue sa propre copie pendant la cinématique (CinematicController).
]]

local MaterialService = game:GetService("MaterialService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Assets = require(ReplicatedStorage.Shared.Assets)
local Cinematique = require(ReplicatedStorage.Shared.Cinematique)
local Config = require(ReplicatedStorage.Shared.Config)
local Infirmerie = require(ReplicatedStorage.Shared.Infirmerie)
local MouiPose = require(ReplicatedStorage.Shared.MouiPose)

local ModelService = require(script.Parent:WaitForChild("ModelService"))
local Map = script.Parent.Parent:WaitForChild("Map")
local Builder = require(Map:WaitForChild("Builder"))
local Exterieur = require(Map:WaitForChild("Exterieur"))
local Habillage = require(Map:WaitForChild("Habillage"))
local Plan = require(Map:WaitForChild("Plan"))

local MapService = {}

local infirmary: any = nil -- matériel médical (Infirmerie.build)

local function placeInfirmary()
	Infirmerie.apply(infirmary, Cinematique.new(MouiPose, Infirmerie).final())
end

local function build(): (Folder, number)
	local root = Instance.new("Folder")
	root.Name = "Internat"
	Builder.Images = Assets.Images
	local count = Plan.build(Builder, root)
	infirmary = Infirmerie.build(root, Cinematique.Origin, false)
	placeInfirmary()
	-- Habillage (cadres, affiches, salissures, poussière) : décor sans collision, posé
	-- là où la carte construite laisse de la place.
	count += Habillage.build(Builder, Plan, root, Assets.Images)
	return root, count
end

function MapService.GetPatrolPoints(): { Vector3 }
	local points = {}
	for _, p in Plan.Patrol do
		table.insert(points, Vector3.new(p[1], Plan.Levels[p[3] or 1].Y, p[2]))
	end
	return points
end

function MapService.GetBounds(): { number }
	return table.clone(Plan.Bounds)
end

function MapService.GetRoomAt(position: Vector3): string?
	return Plan.roomAt(position.X, position.Z, position.Y)
end

function MapService.GetLevelAt(position: Vector3): (number, string)
	local level = Plan.levelAt(position.Y)
	return level, Plan.Levels[level].Label
end

-- Hauteur du sol d'un étage de Plan.Levels.
function MapService.LevelFloor(level: number): number
	return Plan.Levels[level].Y
end

function MapService.FloorAt(y: number): number
	return Plan.Levels[Plan.levelAt(y)].Y
end

function MapService.GetNavigation(): any
	return Plan.navigation()
end

-- Matériaux scannés (tools/gen_materiaux.py) : les plâtres, le béton et la terre se répètent sans
-- motif visible (« Organic »). Rojo ne connaît pas cette propriété : l'attribut Motif la donne.
local function softenPatterns()
	for _, variant in MaterialService:GetChildren() do
		if variant:IsA("MaterialVariant") and variant:GetAttribute("Motif") == "Organic" then
			variant.MaterialPattern = Enum.MaterialPattern.Organic
		end
	end
end

function MapService.Init()
	softenPatterns()
	for _, name in { "Internat", "Parloir", "Exterieur" } do
		local old = workspace:FindFirstChild(name)
		if old then
			old:Destroy()
		end
	end
	local started = os.clock()
	local root, count = build()
	root.Parent = workspace
	print(`[MapService] Internat construit : {count} éléments en {math.round((os.clock() - started) * 1000)} ms.`)
	if Config.Attente.Actif then
		local lobby = Instance.new("Folder")
		lobby.Name = "Parloir"
		local n = Plan.buildLobby(Builder, lobby)
		local P = Plan.Parloir
		n += Habillage.build(Builder, Plan, lobby, Assets.Images, {
			{ Name = "Parloir", Rect = P.Hall, Y = 0, Height = P.Height },
		})
		lobby.Parent = workspace
		print(`[MapService] Parloir construit : {n} éléments.`)
	end
	local outside = Instance.new("Folder")
	outside.Name = "Exterieur"
	local n = Exterieur.build(Builder, Plan, outside, Config.Attente.Actif)
	outside.Parent = workspace
	print(`[MapService] Dehors construit : {n} éléments.`)
end

function MapService.Start()
	task.spawn(function() -- vrais appareils, dès qu'ils sont chargés
		Infirmerie.dress(infirmary, ModelService.Get)
		placeInfirmary()
	end)
end

return MapService
