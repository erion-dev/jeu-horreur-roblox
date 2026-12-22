--[[
	Charge les modèles 3D du jeu envoyés sur Roblox (ids dans Shared/Assets, écrits par
	tools/upload_assets.py) et les range dans ServerStorage.Models.
	Les autres services en prennent une copie avec ModelService.Get(nom).

	Un modèle pas encore envoyé (id 0) est ignoré avec un avertissement.
	Modèles du décor (Map/Modeles.luau, écrit par upload_assets.py d'après les fiches de
	assets/models/decor) : chaque pièce est remise dans le repère du meuble, à sa taille en studs,
	et reçoit ses textures (couleur, relief, rugosité, métal : SurfaceAppearance du même nom rangée
	dans ServerStorage.Surfaces, qui vient du fichier du jeu car un script ne peut pas la remplir).
	Les personnages de HEIGHTS sont remis à leur hauteur, et habillés de même (Moui : une par morceau).
	Ceux de CLIENT sont aussi copiés dans ReplicatedStorage.ModelesClient : les contrôleurs
	les montrent chez un seul joueur (la fillette de FrissonController, l'infirmerie de
	CinematicController).
]]

local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Assets = require(ReplicatedStorage.Shared.Assets)
local Config = require(ReplicatedStorage.Shared.Config)
local Infirmerie = require(ReplicatedStorage.Shared.Infirmerie)
local Modeles = require(script.Parent.Parent.Map.Modeles)
local Pose3D = require(ReplicatedStorage.Shared.Pose3D)

local ModelService = {}

local HEIGHTS = {
	MouiBarley = Config.MouiHeight,
	Fillette = Config.Frisson.Silhouette.Hauteur,
}
local CLIENT = { Fillette = true }
for _, name in Infirmerie.Models do
	CLIENT[name] = true
end
local LOADERS = 8 -- modèles demandés en même temps
local TRIES = 3

local folder: Folder

local function parts(model: Instance): { BasePart }
	local list = {}
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			table.insert(list, d)
		end
	end
	return list
end

-- Textures d'un modèle (ServerStorage.Surfaces, écrites par upload_assets.py) sur ses maillages :
-- une seule pour tout le modèle, ou une par morceau (« MouiBarley_Corps » pour « Corps », et
-- « MouiBarley_Attirail » pour « Attirail » et « Attirail_Dents »).
local function dress(list: { BasePart }, name: string)
	local surfaces = ServerStorage:FindFirstChild("Surfaces")
	if not surfaces then
		return
	end
	for _, part in list do
		local surface = surfaces:FindFirstChild(name) or surfaces:FindFirstChild(`{name}_{part.Name:match("^[^_%.]+")}`)
		if surface and part:IsA("MeshPart") then
			local old = part:FindFirstChildOfClass("SurfaceAppearance")
			if old then
				old:Destroy()
			end
			surface:Clone().Parent = part
		end
	end
end

-- Modèle du décor : pièces dans le repère du meuble (à l'origine du monde), inertes, habillées
-- de leurs textures.
local function furnish(model: Model, name: string)
	local sheet = Modeles[name]
	local list = parts(model)
	local pieces = {}
	for i, part in list do
		pieces[i] = { CFrame = part.CFrame, Size = part.Size }
	end
	for i, piece in Pose3D.normalize(pieces, sheet.Taille, sheet.Centre) do
		local part = list[i]
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.Size = piece.Size
		part.CFrame = piece.CFrame
	end
	dress(list, name)
	model.PrimaryPart = nil
	model.WorldPivot = CFrame.identity
end

local function load(name: string, id: number)
	local ok, result
	for try = 1, TRIES do
		ok, result = pcall(InsertService.LoadAsset, InsertService, id)
		if ok then
			break
		end
		task.wait(try * 2)
	end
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
	if Modeles[name] then
		furnish(model, name)
	elseif height then
		local size = model:GetExtentsSize()
		if size.Y > 0 then
			model:ScaleTo(model:GetScale() * height / size.Y)
		end
		dress(parts(model), name)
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

-- Attend qu'un modèle soit chargé (60 s au plus) ; faux s'il ne viendra pas.
function ModelService.Ready(name: string): boolean
	return (Assets.Models[name] or 0) ~= 0 and folder:WaitForChild(name, 60) ~= nil
end

-- Copie d'un modèle chargé (attend jusqu'à 60 s qu'il soit prêt), ou nil.
function ModelService.Get(name: string): Model?
	if not ModelService.Ready(name) then
		return nil
	end
	local model = folder:FindFirstChild(name)
	return if model then model:Clone() :: Model else nil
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
	-- Les personnages d'abord, puis le décor, quelques-uns à la fois.
	local queue = {}
	for name, id in Assets.Models do
		if id == 0 then
			warn(`[ModelService] {name} n'est pas encore envoyé sur Roblox (python3 tools/upload_assets.py).`)
		elseif Modeles[name] then
			table.insert(queue, name)
		else
			task.spawn(load, name, id)
		end
	end
	table.sort(queue)
	for _ = 1, LOADERS do
		task.spawn(function()
			while #queue > 0 do
				local name = table.remove(queue, 1) :: string
				load(name, Assets.Models[name])
			end
		end)
	end
	if Config.MouiPreview then
		task.spawn(showPreview)
	end
end

return ModelService
