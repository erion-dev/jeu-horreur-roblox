--[[
	Modèles 3D du décor (tools/gen_meubles.py, tools/gen_decor_models.py) : remplace les ébauches
	de la carte étiquetées ModeleDecor (Builder:meshSpot) par les modèles chargés par ModelService,
	un par pièce invisible « Pose » (attributs Modele = clé, Taille = taille voulue en studs ou Echelle,
	Teinte = couleur multipliée). Un modèle ne touche rien (pas de collision ni de requête) ;
	l'ébauche devient invisible si son attribut Cacher est vrai et garde ses collisions ; ses
	pièces qui ont l'attribut Garder restent visibles (flamme, vitre, ardoise écrite à la craie).
	Une ébauche rangée dans une autre (porte d'une cage) s'occupe d'elle-même. S'il manque un seul
	modèle à une ébauche (pas encore envoyé, chargement raté), elle reste telle quelle.

	Les modèles sont posés peu à peu (PER_FRAME par image), et les pièces d'une ébauche qui ne
	servent plus à rien (Map/Ebauche) sont retirées.

	Pose mobile (battant de porte) : l'attribut Ferme de la pose (CFrame porte fermée) est reporté
	sur les pièces du modèle, que DoorService fait tourner avec le reste. L'attribut Piece (porte
	de sortie : Battant, Planche, Chaine) l'est aussi, pour ObjectiveService.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Ebauche = require(script.Parent.Parent.Map.Ebauche)
local Modeles = require(script.Parent.Parent.Map.Modeles)
local ModelService = require(script.Parent:WaitForChild("ModelService"))
local Pose3D = require(ReplicatedStorage.Shared.Pose3D)

local DecorService = {}

local TAG = "ModeleDecor"
local PER_FRAME = 6 -- modèles posés par image
local SMALL = 1.4 -- diagonale (studs) en dessous de laquelle un modèle ne fait pas d'ombre

-- Pièces de l'ébauche `holder`, sans celles des ébauches rangées dedans.
local function own(holder: Instance, visit: (Instance) -> ())
	for _, child in holder:GetChildren() do
		if not child:HasTag(TAG) then
			visit(child)
			own(child, visit)
		end
	end
end

local function dress(pose: BasePart, mesh: Model)
	local key = pose:GetAttribute("Modele") :: string
	local sheet = Modeles[key]
	local k = if sheet then Pose3D.factor(sheet.Taille, pose:GetAttribute("Taille") :: any) else Vector3.one
	local scale = pose:GetAttribute("Echelle")
	if typeof(scale) == "number" then
		k *= scale
	end
	local tint = pose:GetAttribute("Teinte")
	local closed = pose:GetAttribute("Ferme")
	local role = pose:GetAttribute("Piece")
	for _, part in mesh:GetDescendants() do
		if part:IsA("BasePart") then
			local piece = Pose3D.stretch({ CFrame = part.CFrame, Size = part.Size }, k)
			part.Size = piece.Size
			part.CFrame = pose.CFrame * piece.CFrame
			if typeof(closed) == "CFrame" then
				part:SetAttribute("Ferme", closed * piece.CFrame)
			end
			if role then
				part:SetAttribute("Piece", role)
			end
			if typeof(tint) == "Color3" then
				local surface = part:FindFirstChildOfClass("SurfaceAppearance")
				if surface then
					surface.Color = tint
				else
					part.Color = tint
				end
			end
			-- Les bibelots n'ont pas d'ombre : elle ne se verrait pas et coûte cher.
			if pose:GetAttribute("SansOmbre") or part.Size.Magnitude < SMALL then
				part.CastShadow = false
			end
		end
	end
end

-- Cache une pièce de l'ébauche. Celle qui ne sert plus à rien (ni collision, ni rayon, ni script)
-- est retirée : des milliers de pièces invisibles pèsent quand même.
local function hide(d: Instance)
	if d:GetAttribute("Garder") then
		return
	elseif d:IsA("BasePart") then
		if Ebauche.useless(d) then
			d:Destroy()
			return
		end
		d.Transparency = 1
		d.CastShadow = false
	elseif d:IsA("Decal") then
		d.Transparency = 1
	elseif d:IsA("SurfaceGui") and not (d.Parent and d.Parent:GetAttribute("Garder")) then
		d.Enabled = false
	end
end

-- Les pivots ne doivent pas bouger quand des pièces partent ou arrivent (porte d'une cage qui
-- tourne) : on les fixe avant, ceux de l'ébauche, de ce qui la contient et de ce qu'elle contient.
local function pinPivots(holder: Instance)
	local up: Instance? = holder
	while up and up ~= workspace do
		if up:IsA("Model") then
			up.WorldPivot = up:GetPivot()
		end
		up = up.Parent
	end
	own(holder, function(d)
		if d:IsA("Model") then
			d.WorldPivot = d:GetPivot()
		end
	end)
end

type Job = { Holder: Instance, Poses: { BasePart } }

-- Habille une ébauche dont tous les modèles sont chargés ; renvoie le nombre de modèles posés.
local function place(job: Job): number
	local holder = job.Holder
	if not holder.Parent then
		return 0
	end
	local meshes: { Model } = {}
	for i, pose in job.Poses do
		local mesh = ModelService.Get(pose:GetAttribute("Modele") :: string)
		if not mesh then
			return 0
		end
		meshes[i] = mesh
	end
	pinPivots(holder)
	if holder:GetAttribute("Cacher") then
		local list = {}
		own(holder, function(d)
			table.insert(list, d)
		end)
		for _, d in list do
			hide(d)
		end
	end
	for i, pose in job.Poses do
		local mesh = meshes[i]
		dress(pose, mesh)
		mesh.Name = "Modele"
		mesh.Parent = holder
	end
	holder:SetAttribute("Habille", true)
	return #meshes
end

-- File d'attente : quelques modèles par image. Les cent vingt casiers arrivent dès que leur modèle
-- est chargé ; les poser d'un coup figerait le serveur, puis l'image de chaque joueur.
local queue: { Job } = {}
local head = 1
local running = false

local function run()
	while head <= #queue do
		local placed = 0
		while head <= #queue and placed < PER_FRAME do
			local job = queue[head]
			head += 1
			local ok, result = pcall(place, job)
			if ok then
				placed += math.max(result, 1)
			else
				warn(`[DecorService] {job.Holder:GetFullName()} : {result}`)
			end
		end
		RunService.Heartbeat:Wait()
	end
	table.clear(queue)
	head = 1
	running = false
end

-- Attend les modèles d'une ébauche, puis la met dans la file.
local function prepare(holder: Instance)
	local poses: { BasePart } = {}
	own(holder, function(d)
		if d.Name == "Pose" and d:IsA("BasePart") and typeof(d:GetAttribute("Modele")) == "string" then
			table.insert(poses, d)
		end
	end)
	if #poses == 0 then
		return
	end
	for _, pose in poses do
		if not ModelService.Ready(pose:GetAttribute("Modele") :: string) then
			return
		end
	end
	table.insert(queue, { Holder = holder, Poses = poses })
	if not running then
		running = true
		task.defer(run)
	end
end

function DecorService.Start()
	for _, holder in CollectionService:GetTagged(TAG) do
		task.spawn(prepare, holder)
	end
end

return DecorService
