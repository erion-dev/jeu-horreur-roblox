--[[
	Charge les modèles 3D du jeu envoyés sur Roblox (ids dans Shared/Assets, écrits par
	tools/upload_assets.py) et les range dans ServerStorage.Models.
	Les autres services en prennent une copie avec ModelService.Get(nom).

	Un modèle pas encore envoyé (id 0) est ignoré avec un avertissement.
	Les modèles qui ont une hauteur dans HEIGHTS sont remis à cette taille au chargement,
	quelle que soit l'unité choisie par l'import de Roblox.
	Ceux de CLIENT sont aussi copiés dans ReplicatedStorage.ModelesClient : les contrôleurs
	les montrent chez un seul joueur (la fillette de FrissonController).
]]

local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Assets = require(ReplicatedStorage.Shared.Assets)
local Config = require(ReplicatedStorage.Shared.Config)

local ModelService = {}

local HEIGHTS = {
	MouiBarley = Config.MouiHeight,
	-- Modèles du décor (DecorService), d'après leur hauteur réelle (tools/gen_decor_models.py).
	Crane = 0.8,
	Canape = 3.1,
	FauteuilDamas = 2.5,
	ChaiseBois = 3.6,
	TableDeChevet = 2.2,
	ChevetSculpte = 2.2,
	FauteuilRoulant = 3.7,
	GrandLit = 5.4,
	Comtoise = 9,
	Buste = 1.9,
	Fillette = Config.Frisson.Silhouette.Hauteur,
}
local CLIENT = { Fillette = true }

local folder: Folder

local function load(name: string, id: number)
	local ok, result = pcall(InsertService.LoadAsset, InsertService, id)
	if not ok then
		warn(`[ModelService] Impossible de charger {name} ({id}) : {result}`)
		return
	end
	-- LoadAsset renvoie un conteneur : on garde le modèle qu'il contient s'il n'y en a qu'un.
	local children = result:GetChildren()
	local model: Model = result
	if #children == 1 and children[1]:IsA("Model") then
		model = children[1]
		model.Parent = nil
		result:Destroy()
	end
	model.Name = name

	local height = HEIGHTS[name]
	if height then
		local size = model:GetExtentsSize()
		if size.Y > 0 then
			model:ScaleTo(model:GetScale() * height / size.Y)
		end
	end
	model.Parent = folder
	if CLIENT[name] then
		local shared = ReplicatedStorage:FindFirstChild("ModelesClient")
		if not shared then
			shared = Instance.new("Folder")
			shared.Name = "ModelesClient"
			shared.Parent = ReplicatedStorage
		end
		model:Clone().Parent = shared
	end
end

-- Copie d'un modèle chargé (attend jusqu'à 30 s qu'il soit prêt), ou nil.
function ModelService.Get(name: string): Model?
	if (Assets.Models[name] or 0) == 0 then
		return nil
	end
	local model = folder:WaitForChild(name, 30)
	return if model then model:Clone() else nil
end

-- Statue temporaire de Moui (allée du réfectoire, voir Config), pour vérifier le modèle en jeu.
local function showPreview()
	local moui = ModelService.Get("MouiBarley")
	if not moui then
		return
	end
	for _, part in moui:GetDescendants() do
		if part:IsA("BasePart") then
			part.Anchored = true
		end
	end
	-- Pieds posés sur le sol, à l'endroit choisi dans Config.
	local cframe, size = moui:GetBoundingBox()
	local bottom = cframe.Position - Vector3.new(0, size.Y / 2, 0)
	moui:PivotTo(moui:GetPivot() + (Config.MouiPreviewPosition - bottom))
	moui.Name = "MouiBarleyApercu"
	moui.Parent = workspace
end

function ModelService.Init()
	folder = Instance.new("Folder")
	folder.Name = "Models"
	folder.Parent = ServerStorage
end

function ModelService.Start()
	for name, id in Assets.Models do
		if id ~= 0 then
			task.spawn(load, name, id)
		else
			warn(`[ModelService] {name} n'est pas encore envoyé sur Roblox (python3 tools/upload_assets.py).`)
		end
	end
	if Config.MouiPreview then
		task.spawn(showPreview)
	end
end

return ModelService
