--[[
	Modèles 3D du décor (tools/gen_decor_models.py : crâne, canapé, fauteuil...) : remplace
	les ébauches de la carte étiquetées ModeleDecor (Builder:meshSpot) par le modèle que
	ModelService a chargé, posé sur leur pièce invisible « Pose » (milieu du dessous, devant
	vers -Z). Le modèle ne touche rien (pas de collision ni de requête) ; l'ébauche devient
	invisible si son attribut Cacher est vrai et garde ses collisions ; ses pièces qui ont
	l'attribut Garder restent visibles (bougie d'une table de chevet, socle d'un buste). Sans
	modèle (pas encore envoyé, chargement raté), l'ébauche reste.
]]

local CollectionService = game:GetService("CollectionService")

local ModelService = require(script.Parent:WaitForChild("ModelService"))

local DecorService = {}

local function place(holder: Instance)
	local key = holder:GetAttribute("Modele")
	local pose = holder:FindFirstChild("Pose")
	if typeof(key) ~= "string" or not (pose and pose:IsA("BasePart")) then
		return
	end
	local mesh = ModelService.Get(key)
	if not mesh then
		return
	end
	for _, d in mesh:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
		end
	end
	-- Milieu du dessous du modèle (axes du monde, comme à l'import) sur la pose.
	mesh.PrimaryPart = nil
	mesh.WorldPivot = CFrame.new(mesh.WorldPivot.Position)
	local box, size = mesh:GetBoundingBox()
	local bottom = CFrame.new(box.Position - Vector3.new(0, size.Y / 2, 0))
	mesh:PivotTo(pose.CFrame * bottom:ToObjectSpace(mesh:GetPivot()))
	if holder:GetAttribute("Cacher") then
		for _, d in holder:GetDescendants() do
			if d:GetAttribute("Garder") then
				continue
			elseif d:IsA("BasePart") then
				d.Transparency = 1
				d.CastShadow = false
			elseif d:IsA("Decal") then
				d.Transparency = 1
			elseif d:IsA("SurfaceGui") then
				d.Enabled = false
			end
		end
	end
	mesh.Name = "Modele"
	mesh.Parent = holder
end

function DecorService.Start()
	for _, holder in CollectionService:GetTagged("ModeleDecor") do
		task.spawn(place, holder)
	end
end

return DecorService
