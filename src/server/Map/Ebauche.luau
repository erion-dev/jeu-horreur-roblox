--[[
	Que garder d'une ébauche (meuble en pièces simples de Map/Builder) une fois son modèle 3D posé ?
	Logique pure, sans require : DecorService en jeu, dev/tests/fluidite.test.luau avec Lune.

	  Ebauche.useless(pièce) → vrai si on peut la retirer : elle ne bloque rien, ne touche rien aux
	    rayons, ne porte rien (enfant, attribut, étiquette) et aucun script ne la cherche par son nom.
]]

local Ebauche = {}

-- Pièces que les scripts cherchent par leur nom (services et contrôleurs).
Ebauche.Names = {
	Pose = true,
	-- cachettes, cages, portes
	Porte = true,
	Battant = true,
	Socle = true,
	Depot = true,
	Cadenas = true,
	Planche = true,
	Chaine = true,
	Poignee = true,
	-- groupe électrogène
	Lanceur = true,
	Voyant = true,
	Silencieux = true,
	Bloc = true,
	-- horloge comtoise, téléphone, caisse, page, portemanteau, réveil
	Cadran = true,
	Tige = true,
	Balancier = true,
	Combine = true,
	Caisse = true,
	Feuille = true,
	Pied = true,
	Corps = true,
	Tete = true,
}

function Ebauche.useless(part: BasePart): boolean
	if part.CanCollide or part.CanQuery or Ebauche.Names[part.Name] then
		return false
	end
	if #part:GetChildren() > 0 or #part:GetTags() > 0 or next(part:GetAttributes()) ~= nil then
		return false
	end
	local parent = part.Parent
	return not (parent and parent:IsA("Model") and parent.PrimaryPart == part)
end

return Ebauche
