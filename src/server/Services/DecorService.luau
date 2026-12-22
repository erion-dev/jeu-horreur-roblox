--[[
	Modèles 3D du décor (tools/gen_meubles.py, tools/gen_decor_models.py) : remplace les ébauches
	de la carte étiquetées ModeleDecor (Builder:meshSpot) par les modèles chargés par ModelService,
	un par pièce invisible « Pose » (attributs Modele = clé, Taille = taille voulue en studs ou Echelle,
	Teinte = couleur multipliée). Un modèle ne touche rien (pas de collision ni de requête) ;
	l'ébauche devient invisible si son attribut Cacher est vrai et garde ses collisions ; ses
	pièces qui ont l'attribut Garder restent visibles (flamme, vitre, ardoise écrite à la craie).
	Une ébauche rangée dans une autre (porte d'une cage) s'occupe d'elle-même. S'il manque un seul
	modèle à une ébauche (pas encore envoyé, chargement raté), elle reste telle quelle.

	Pose mobile (battant de porte) : l'attribut Ferme de la pose (CFrame porte fermée) est reporté
	sur les pièces du modèle, que DoorService fait tourner avec le reste. L'attribut Piece (porte
	de sortie : Battant, Planche, Chaine) l'est aussi, pour ObjectiveService.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Modeles = require(script.Parent.Parent.Map.Modeles)
local ModelService = require(script.Parent:WaitForChild("ModelService"))
local Pose3D = require(ReplicatedStorage.Shared.Pose3D)

local DecorService = {}

local TAG = "ModeleDecor"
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

local function hide(d: Instance)
	if d:GetAttribute("Garder") then
		return
	elseif d:IsA("BasePart") then
		d.Transparency = 1
		d.CastShadow = false
	elseif d:IsA("Decal") then
		d.Transparency = 1
	elseif d:IsA("SurfaceGui") and not (d.Parent and d.Parent:GetAttribute("Garder")) then
		d.Enabled = false
	end
end

local function place(holder: Instance)
	local poses: { BasePart } = {}
	own(holder, function(d)
		if d.Name == "Pose" and d:IsA("BasePart") and typeof(d:GetAttribute("Modele")) == "string" then
			table.insert(poses, d)
		end
	end)
	local meshes: { Model } = {}
	for i, pose in poses do
		local mesh = ModelService.Get(pose:GetAttribute("Modele") :: string)
		if not mesh then
			return
		end
		meshes[i] = mesh
	end
	if #poses == 0 then
		return
	end
	if holder:GetAttribute("Cacher") then
		own(holder, hide)
	end
	if holder:IsA("Model") then
		-- Le pivot ne doit pas bouger quand le modèle arrive (porte d'une cage qui tourne).
		holder.WorldPivot = holder:GetPivot()
	end
	for i, pose in poses do
		local mesh = meshes[i]
		dress(pose, mesh)
		mesh.Name = "Modele"
		mesh.Parent = holder
	end
	holder:SetAttribute("Habille", true)
end

function DecorService.Start()
	for _, holder in CollectionService:GetTagged(TAG) do
		task.spawn(place, holder)
	end
end

return DecorService
