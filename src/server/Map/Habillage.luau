--[[
	Habillage de l'internat : ce qui rend les pièces vivantes sans rien changer au jeu.
	Tout est décor (aucune collision, rien d'interrogeable), rangé dans le dossier « Decor »
	de la carte, une sous-dossier par pièce :

	  - aux murs : cadres (portraits et paysages peints à l'huile, tools/gen_tableaux.py),
	    crucifix, affiches (règlement, calendrier, « Silence »), dessins d'enfants punaisés,
	    inscriptions, patères avec manteaux ou serviettes, appliques éteintes, étagères ;
	  - salissures (Decal sur une pièce invisible) : taches d'humidité, moisissure, fissures,
	    peinture écaillée, suie, griffures, sur les murs et les plafonds ; toiles d'araignée
	    dans les coins ;
	  - au sol : feuilles de papier, crasse, gravats sous les murs abîmés, livres tombés ;
	  - corniche moulurée en haut des murs des pièces propres ;
	  - poussière qui flotte dans chaque pièce (ParticleEmitter, visible dans le faisceau de
	    la lampe torche : elle ne brille pas toute seule).

	Les places ne sont pas écrites à la main : le module sonde la vraie carte (murs, meubles,
	portes, fenêtres, places des objets du jeu, zones de sol bruyant) et ne pose un objet
	que là où sa boîte ne touche rien. Même résultat à chaque partie (graine par pièce).

	Module pur, sans require : MapService l'appelle après Plan.build avec les ids des images
	(Shared/Assets, clés de tools/gen_decals.py) ; les tests Lune l'appellent sans images.
	  Habillage.build(Builder, Plan, root, images?, rooms?) -> nombre de pièces posées
	`rooms` (défaut Plan.Rooms) : pièces { Name, Rect, Level } ou { Name, Rect, Y, Height }
	(le parloir, construit à part).
]]

local Habillage = {}

local M = Enum.Material

-- ------------------------------------------------------------------ réglages

Habillage.Settings = {
	Cell = 8, -- taille des cases de l'index des boîtes (studs)
	Tries = 40, -- essais pour placer un objet
	Corniche = { Height = 0.42, Depth = 0.4 },
	Poussiere = { Density = 1 / 45, Max = 26, Lifetime = { 10, 16 }, Size = { 0.035, 0.08 } },
}

--[[
	Thèmes : ce qu'on pose dans chaque pièce (nombre de chaque chose ; défaut = Base).
	  Cadres, Crucifix, Reglement, Calendrier, Silence, Alphabet, Dessins (groupes de 2 à 4),
	  Inscriptions, Patere (« Manteaux » ou « Serviettes »), Appliques, Etageres,
	  Taches (murs), Plafond (taches du plafond), Toiles (coins), Papiers, Crasse, Livres,
	  Corniche (booléen), Moisi (part de moisissure parmi les salissures, 0 à 1),
	  Horloge (horloge murale arrêtée), Ampoules (ampoules éteintes pendues au plafond),
	  objets au sol : Chaussures, Valises, Jouets (cubes à lettres), Peluches, Poupees,
	  Bouteilles, Seaux, Bougies (bougies allumées : une petite lumière chaude chacune),
	  Cranes (crâne : modèle 3D « Crane » posé par DecorService, ébauche sinon),
	  Tuyaux (conduites sous le plafond, le long des 1 ou 2 plus grands murs ; « Rouille »
	  dans TuyauxCouleur pour les sous-sols), Tapis (long tapis usé au milieu, dans le sens
	  de la longueur : couloirs, galerie), Lieges (panneaux de liège avec des feuilles
	  punaisées), Sonnerie (sonnerie d'école rouge, haut sur le mur).
	Dans les couloirs : plaque émaillée au-dessus de chaque porte, au nom de la pièce.
]]
local Base = {
	Cadres = 0,
	Crucifix = 0,
	Reglement = 0,
	Calendrier = 0,
	Silence = 0,
	Alphabet = 0,
	Dessins = 0,
	Inscriptions = {},
	Patere = nil,
	Appliques = 0,
	Etageres = 0,
	Taches = 5,
	Plafond = 2,
	Toiles = 2,
	Papiers = 2,
	Crasse = 2,
	Livres = 0,
	Corniche = true,
	Moisi = 0.2,
	Griffures = 0,
	Tableaux = { "Portrait1", "Portrait3", "Internat", "Portrait2", "Mer" },
	Horloge = 0,
	Ampoules = 0,
	Chaussures = 0,
	Valises = 0,
	Jouets = 0,
	Peluches = 0,
	Poupees = 0,
	Bouteilles = 0,
	Seaux = 0,
	Bougies = 0,
	Cranes = 0,
	Tuyaux = 0,
	TuyauxCouleur = "Peint",
	Tapis = 0,
	Lieges = 0,
	Sonnerie = 0,
}

Habillage.Themes = {
	DortoirA = {
		Chaussures = 3,
		Valises = 2,
		Jouets = 1,
		Peluches = 1,
		Crucifix = 2,
		Dessins = 2,
		Cadres = 1,
		Reglement = 1,
		Inscriptions = { "Inscription3" },
		Papiers = 3,
	},
	DortoirB = {
		Chaussures = 3,
		Valises = 2,
		Jouets = 2,
		Poupees = 1,
		Crucifix = 2,
		Dessins = 2,
		Cadres = 1,
		Calendrier = 1,
		Papiers = 3,
	},
	DortoirC = {
		Chaussures = 2,
		Valises = 1,
		Peluches = 1,
		Bougies = 1,
		Crucifix = 1,
		Dessins = 3,
		Cadres = 1,
		Inscriptions = { "Inscription1" },
		Papiers = 3,
		Griffures = 1,
	},
	Sanitaires = {
		Seaux = 1,
		Bouteilles = 1,
		Taches = 9,
		Moisi = 0.6,
		Patere = "Serviettes",
		Plafond = 4,
		Corniche = false,
		Papiers = 0,
	},
	Douches = { Seaux = 1, Taches = 9, Moisi = 0.7, Patere = "Serviettes", Plafond = 4, Corniche = false, Papiers = 0 },
	EscalierService = { Taches = 4, Toiles = 3, Corniche = false },
	EscalierService1 = { Taches = 4, Toiles = 3, Corniche = false },
	CouloirNord = {
		Tuyaux = 1,
		Tapis = 1,
		Lieges = 2,
		Sonnerie = 1,
		Horloge = 1,
		Chaussures = 1,
		Cadres = 4,
		Appliques = 6,
		Reglement = 1,
		Griffures = 2,
		Taches = 8,
		Toiles = 3,
	},
	CouloirOuest = { Tuyaux = 1, Cadres = 1, Appliques = 2, Inscriptions = { "Inscription2" }, Taches = 3 },
	CouloirEst = { Tuyaux = 1, Cadres = 1, Appliques = 2, Taches = 3, Griffures = 1 },
	CouloirSud = {
		Tuyaux = 1,
		Tapis = 1,
		Lieges = 1,
		Sonnerie = 1,
		Horloge = 1,
		Valises = 1,
		Cadres = 4,
		Appliques = 6,
		Patere = "Manteaux",
		Taches = 8,
		Toiles = 3,
	},
	CouloirNord1 = {
		Tuyaux = 1,
		Tapis = 1,
		Lieges = 1,
		Sonnerie = 1,
		Horloge = 1,
		Cadres = 4,
		Appliques = 6,
		Taches = 8,
		Griffures = 2,
		Toiles = 3,
	},
	CouloirOuest1 = { Tuyaux = 1, Cadres = 1, Appliques = 2, Taches = 3 },
	CouloirEst1 = { Tuyaux = 1, Cadres = 1, Appliques = 2, Taches = 3, Inscriptions = { "Inscription1" } },
	CouloirSud1 = {
		Tuyaux = 1,
		Tapis = 1,
		Lieges = 1,
		Sonnerie = 1,
		Chaussures = 1,
		Jouets = 1,
		Cadres = 3,
		Appliques = 6,
		Taches = 8,
		Toiles = 3,
	},
	Refectoire = {
		Lieges = 1,
		Sonnerie = 1,
		Horloge = 1,
		Bouteilles = 2,
		Cadres = 3,
		Crucifix = 1,
		Calendrier = 1,
		Reglement = 1,
		Taches = 8,
		Plafond = 4,
		Papiers = 3,
	},
	Retenue = {
		Ampoules = 1,
		Seaux = 1,
		Jouets = 1,
		Inscriptions = { "Inscription3", "Inscription2" },
		Dessins = 1,
		Reglement = 1,
		Griffures = 2,
		Corniche = false,
		Papiers = 4,
	},
	Infirmerie = { Bouteilles = 3, Calendrier = 1, Taches = 3, Toiles = 1 },
	Hall = {
		Horloge = 1,
		Valises = 2,
		Cadres = 4,
		Reglement = 1,
		Patere = "Manteaux",
		Calendrier = 1,
		Tableaux = { "Portrait1", "Portrait3" },
	},
	Bureau = {
		Bouteilles = 1,
		Cadres = 1,
		Calendrier = 1,
		Reglement = 1,
		Etageres = 1,
		Papiers = 4,
		Tableaux = { "Portrait4" },
	},
	Cuisine = {
		Bouteilles = 4,
		Seaux = 1,
		Calendrier = 1,
		Etageres = 2,
		Taches = 6,
		Moisi = 0.4,
		Corniche = false,
		Papiers = 1,
	},
	ChambreFroide = { Seaux = 1, Taches = 7, Moisi = 0.6, Corniche = false, Papiers = 0, Plafond = 3 },
	Classe = {
		Lieges = 1,
		Horloge = 1,
		Jouets = 2,
		Alphabet = 1,
		Dessins = 3,
		Crucifix = 1,
		Cadres = 1,
		Calendrier = 1,
		Papiers = 4,
		Tableaux = { "Internat", "Mer" },
	},
	Bibliotheque = {
		Horloge = 1,
		Bougies = 1,
		Silence = 2,
		Cadres = 3,
		Papiers = 6,
		Livres = 6,
		Toiles = 4,
		Tableaux = { "Portrait3", "Portrait2" },
	},
	Chapelle = { Cranes = 1, Bougies = 2, Crucifix = 2, Cadres = 2, Toiles = 4, Taches = 6, Tableaux = { "Portrait2" } },
	Lingerie = {
		Tuyaux = 1,
		Seaux = 2,
		Chaussures = 2,
		Patere = "Serviettes",
		Taches = 7,
		Moisi = 0.5,
		Corniche = false,
	},
	Galerie = {
		Tapis = 1,
		Bougies = 1,
		Cadres = 14,
		Griffures = 1,
		Toiles = 3,
		Tableaux = { "Portrait1", "Portrait2", "Portrait3", "Portrait4", "Internat" },
	},
	BureauDirecteur = {
		Bouteilles = 2,
		Horloge = 1,
		Cadres = 2,
		Calendrier = 1,
		Reglement = 1,
		Etageres = 1,
		Papiers = 5,
		Tableaux = { "Portrait3" },
	},
	Archives = {
		Cranes = 1,
		Ampoules = 1,
		Bougies = 1,
		Papiers = 12,
		Calendrier = 1,
		Toiles = 5,
		Livres = 4,
		Taches = 6,
		Corniche = false,
	},
	ChambreSurveillant = {
		Lieges = 1,
		Bouteilles = 3,
		Chaussures = 1,
		Crucifix = 1,
		Cadres = 1,
		Calendrier = 1,
		Inscriptions = { "Inscription1" },
		Papiers = 3,
	},
	Grenier = {
		Cranes = 1,
		Valises = 3,
		Poupees = 1,
		Peluches = 1,
		Jouets = 2,
		Bougies = 1,
		Ampoules = 1,
		Toiles = 6,
		Papiers = 4,
		Dessins = 1,
		Taches = 2,
		Plafond = 0,
		Corniche = false,
		Livres = 2,
	},
	Chaufferie = {
		Tuyaux = 2,
		TuyauxCouleur = "Rouille",
		Bouteilles = 2,
		Seaux = 2,
		Ampoules = 1,
		Taches = 7,
		Moisi = 0.5,
		Toiles = 5,
		Griffures = 1,
		Corniche = false,
		Plafond = 3,
	},
	-- Le parloir (salle d'attente) : les valises des nouveaux pensionnaires.
	Parloir = {
		Cadres = 5,
		Crucifix = 1,
		Calendrier = 1,
		Dessins = 2,
		Appliques = 6,
		Taches = 8,
		Toiles = 6,
		Papiers = 2,
		Crasse = 1,
		Moisi = 0.1,
		Valises = 6,
		Bougies = 3,
		Tableaux = { "Internat", "Mer" },
	},
	Cave = {
		Tuyaux = 1,
		TuyauxCouleur = "Rouille",
		Cranes = 1,
		Bouteilles = 4,
		Seaux = 1,
		Ampoules = 2,
		Bougies = 1,
		Taches = 7,
		Moisi = 0.6,
		Toiles = 6,
		Inscriptions = { "Inscription1" },
		Griffures = 2,
		Corniche = false,
	},
}

local function theme(name: string): any
	local t = table.clone(Base)
	for k, v in Habillage.Themes[name] or {} do
		t[k] = v
	end
	return t
end

-- ------------------------------------------------------------------ outils

local DECOR = { CanCollide = false, CanQuery = false, CanTouch = false }
local FLAT = { CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false }
local HIDDEN = { CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false, Transparency = 1 }

local function merge(a: { [string]: any }, b: { [string]: any }?): { [string]: any }
	local out = table.clone(a)
	if b then
		for k, v in b do
			out[k] = v
		end
	end
	return out
end

-- Hasard reproductible propre à une pièce (graine tirée de son nom).
local function newRandom(name: string): (number, number) -> number
	local seed = 7
	for i = 1, #name do
		seed = (seed * 31 + string.byte(name, i)) % 2147483647
	end
	seed = math.max(seed, 1)
	return function(a: number, b: number): number
		seed = (seed * 16807) % 2147483647
		return a + (b - a) * (seed / 2147483647)
	end
end

local function pick<T>(rand: (number, number) -> number, list: { T }): T
	return list[math.clamp(math.floor(rand(1, #list + 1)), 1, #list)]
end

-- ------------------------------------------------------------------ index des boîtes

type Box = { number }
type Entry = { b: Box, axis: string?, name: string }

local function overlaps(a: Box, b: Box): boolean
	return a[1] < b[4] and a[4] > b[1] and a[2] < b[5] and a[5] > b[2] and a[3] < b[6] and a[6] > b[3]
end

local Index = {}
Index.__index = Index

function Index.new(cell: number)
	return setmetatable({ cell = cell, cells = {} :: { [string]: { Entry } } }, Index)
end

function Index:add(e: Entry)
	local c = self.cell
	for i = math.floor(e.b[1] / c), math.floor(e.b[4] / c) do
		for k = math.floor(e.b[3] / c), math.floor(e.b[6] / c) do
			local key = i .. ":" .. k
			local list = self.cells[key]
			if not list then
				list = {}
				self.cells[key] = list
			end
			table.insert(list, e)
		end
	end
end

-- Appelle fn pour chaque entrée dont la case touche la boîte (une entrée peut revenir
-- plusieurs fois) ; s'arrête si fn renvoie true.
function Index:each(b: Box, fn: (Entry) -> boolean?): boolean
	local c = self.cell
	for i = math.floor(b[1] / c), math.floor(b[4] / c) do
		for k = math.floor(b[3] / c), math.floor(b[6] / c) do
			local list = self.cells[i .. ":" .. k]
			if list then
				for _, e in list do
					if fn(e) then
						return true
					end
				end
			end
		end
	end
	return false
end

function Index:free(b: Box): boolean
	return not self:each(b, function(e)
		return overlaps(b, e.b)
	end)
end

-- ------------------------------------------------------------------ construction

function Habillage.build(
	Builder: any,
	Plan: any,
	root: Instance,
	images: { [string]: number }?,
	rooms: { any }?
): number
	local S = Habillage.Settings
	local C = Builder.Colors
	local b = Builder.new(root, { Height = Plan.Height, Wall = Plan.Wall, Band = Plan.Band })
	local folder = b:group("Decor")
	local index = Index.new(S.Cell)
	local imgs = images or {}

	-- Toutes les pièces de la carte (sauf la façade et le dehors) : obstacles. Les murs,
	-- sols et plafonds (enfants directs de Structure) servent aussi de surfaces d'appui :
	-- `axis` = « X » pour un mur qui court le long de X, « Z » le long de Z.
	local structure = root:FindFirstChild("Structure")
	local lintels: { Box } = {}
	for _, d in root:GetDescendants() do
		if d:IsA("BasePart") and not d:FindFirstAncestor("Facade") and not d:FindFirstAncestor("Decor") then
			local box = Builder.aabb(d.CFrame, d.Size)
			local axis = nil
			if d.Parent == structure and d.Name ~= "Sol" and d.Name ~= "Plafond" and d.Name ~= "Chambranle" then
				axis = if box[4] - box[1] >= box[6] - box[3] then "X" else "Z"
			end
			index:add({ b = box, axis = axis, name = d.Name })
			if d.Name == "Linteau" then
				table.insert(lintels, box)
			end
		end
	end

	local function decal(part: BasePart, key: string, face: Enum.NormalId, props: { [string]: any }?)
		local d = Builder.decal(part, key, face, props)
		local id = imgs[key]
		if typeof(id) == "number" and id > 0 then
			d.Texture = "rbxassetid://" .. id
		end
		return d
	end

	local function piece(parent, name, size, cf, mat, color, props)
		return b:part(parent, name, size, cf, mat, color, merge(DECOR, props))
	end

	-- Ajoute à l'index la boîte de tout ce qu'un objet vient de poser.
	local function remember(parent: Instance, from: number)
		local list = parent:GetChildren()
		for i = from + 1, #list do
			local p = list[i]
			if p:IsA("BasePart") then
				index:add({ b = Builder.aabb(p.CFrame, p.Size), name = "Decor" })
			elseif p:IsA("Model") then
				for _, d in p:GetDescendants() do
					if d:IsA("BasePart") and d.Transparency < 1 then
						index:add({ b = Builder.aabb(d.CFrame, d.Size), name = "Decor" })
					end
				end
			end
		end
	end

	-- ---------------------------------------------------------------- murs

	-- Côté d'une pièce : axe du mur, coordonnée de sa ligne, sens vers l'intérieur.
	local function sides(rect: { number }): { any }
		local x1, z1, x2, z2 = rect[1], rect[2], rect[3], rect[4]
		return {
			{ axis = "X", line = z1, sign = 1, a0 = x1, a1 = x2 },
			{ axis = "X", line = z2, sign = -1, a0 = x1, a1 = x2 },
			{ axis = "Z", line = x1, sign = 1, a0 = z1, a1 = z2 },
			{ axis = "Z", line = x2, sign = -1, a0 = z1, a1 = z2 },
		}
	end

	-- Coordonnée de la face intérieure du mur derrière (u le long du mur, y), ou nil s'il
	-- n'y a pas de mur (porte, fenêtre, pièce ouverte sur la voisine).
	local function faceAt(side: any, u: number, y: number): number?
		local px, pz = if side.axis == "X" then u else side.line, if side.axis == "X" then side.line else u
		local probe = { px - 0.01, y - 0.01, pz - 0.01, px + 0.01, y + 0.01, pz + 0.01 }
		local best: number? = nil
		index:each(probe, function(e)
			if e.axis ~= side.axis then
				return
			end
			local bx = e.b
			local alongLo, alongHi, nLo, nHi
			if side.axis == "X" then
				alongLo, alongHi, nLo, nHi = bx[1], bx[4], bx[3], bx[6]
			else
				alongLo, alongHi, nLo, nHi = bx[3], bx[6], bx[1], bx[4]
			end
			if u <= alongLo or u >= alongHi or y <= bx[2] or y >= bx[5] then
				return
			end
			local inner = if side.sign > 0 then nHi else nLo
			local offset = (inner - side.line) * side.sign
			if offset > 0.3 and offset < 0.95 then
				if best == nil or (inner - best :: number) * side.sign > 0 then
					best = inner
				end
			end
			return
		end)
		return best
	end

	-- Repère d'un objet au mur : origine sur la face, X le long du mur, Z vers la pièce.
	local function wallFrame(side: any, u: number, y: number, face: number): CFrame
		local n = if side.axis == "X" then Vector3.new(0, 0, side.sign) else Vector3.new(side.sign, 0, 0)
		local pos = if side.axis == "X" then Vector3.new(u, y, face) else Vector3.new(face, y, u)
		local up = Vector3.yAxis
		return CFrame.fromMatrix(pos, up:Cross(n), up, n)
	end

	-- Boîte (monde) d'un objet au mur de largeur w, hauteur h, épaisseur depth.
	local function wallBox(side: any, u: number, y: number, face: number, w: number, h: number, depth: number): Box
		local n0, n1 = face + side.sign * 0.004, face + side.sign * depth
		local lo, hi = math.min(n0, n1), math.max(n0, n1)
		if side.axis == "X" then
			return { u - w / 2, y - h / 2, lo, u + w / 2, y + h / 2, hi }
		end
		return { lo, y - h / 2, u - w / 2, hi, y + h / 2, u + w / 2 }
	end

	-- Cherche une place libre au mur ; renvoie le repère, ou nil.
	local function findWall(
		rand: (number, number) -> number,
		rect: { number },
		w: number,
		h: number,
		depth: number,
		y0: number,
		y1: number,
		fixed: { any }?,
		hang: { backH: number, standoff: number }?
	): CFrame?
		local list = sides(rect)
		for _ = 1, S.Tries do
			local side, u, y
			if fixed then
				side, u, y = fixed[1], fixed[2], fixed[3]
			else
				side = pick(rand, list)
				local lo, hi = side.a0 + w / 2 + 0.7, side.a1 - w / 2 - 0.7
				if hi <= lo then
					continue
				end
				u, y = rand(lo, hi), rand(y0, math.max(y0, y1))
			end
			-- Mur plat derrière tout l'objet (coins, milieux des bords et centre) ; pour un
			-- objet suspendu (`hang`), seulement derrière sa partie haute de hauteur backH.
			local face: number? = nil
			local ok = true
			local fy, fh = y, h
			if hang then
				fy, fh = y + h / 2 - hang.backH / 2, hang.backH
			end
			for _, s in
				{ { 0, 0 }, { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 }, { 0, 1 }, { 0, -1 }, { -1, 0 }, { 1, 0 } }
			do
				local f = faceAt(side, u + s[1] * (w / 2 - 0.05), fy + s[2] * (fh / 2 - 0.05))
				if f == nil or (face ~= nil and math.abs(f - face) > 0.03) then
					ok = false
					break
				end
				face = if face == nil then f else (if (f - face) * side.sign > 0 then f else face)
			end
			if ok and face and hang then
				local back = wallBox(side, u, fy, face, w + 0.1, fh + 0.1, depth)
				local front =
					wallBox(side, u, y, face + side.sign * hang.standoff, w + 0.1, h + 0.1, depth - hang.standoff)
				if index:free(back) and index:free(front) then
					return wallFrame(side, u, y, face)
				end
			elseif ok and face and index:free(wallBox(side, u, y, face, w + 0.1, h + 0.1, depth)) then
				return wallFrame(side, u, y, face)
			end
			if fixed then
				return nil
			end
		end
		return nil
	end

	-- ---------------------------------------------------------------- objets du mur
	-- Chacun construit dans le repère cf (X le long du mur, Y vers le haut, Z vers la pièce).

	-- Objet dont un modèle 3D prend la place (Builder:meshSpot) : ses pièces dans un Model à part.
	-- Accroché au mur, le modèle regarde vers -Z : BACK le tourne vers la pièce.
	local BACK = CFrame.Angles(0, math.pi, 0)
	local function prop(parent, name: string): Model
		local m = Instance.new("Model")
		m.Name = name
		m.Parent = parent
		return m
	end

	local GILT = Color3.fromRGB(112, 88, 46)

	local function cadre(parent, cf, w, h, key, rand)
		parent = prop(parent, "Tableau")
		local t, d = 0.24, 0.16
		local gold = rand(0, 1) < 0.4
		local mat, col = if gold then M.Metal else M.Wood, if gold then GILT else C.BoisSombre
		local tilt = rand(-0.05, 0.05) + (if rand(0, 1) < 0.15 then rand(-0.2, 0.2) else 0)
		local f = cf * CFrame.Angles(0, 0, tilt)
		piece(parent, "Cadre", Vector3.new(w, t, d), f * CFrame.new(0, h / 2 - t / 2, d / 2), mat, col)
		piece(parent, "Cadre", Vector3.new(w, t, d), f * CFrame.new(0, -h / 2 + t / 2, d / 2), mat, col)
		piece(parent, "Cadre", Vector3.new(t, h - 2 * t, d), f * CFrame.new(-w / 2 + t / 2, 0, d / 2), mat, col)
		piece(parent, "Cadre", Vector3.new(t, h - 2 * t, d), f * CFrame.new(w / 2 - t / 2, 0, d / 2), mat, col)
		local canvas = piece(
			parent,
			"Toile",
			Vector3.new(w - 2 * t + 0.06, h - 2 * t + 0.06, 0.05),
			f * CFrame.new(0, 0, 0.05),
			M.Fabric,
			Color3.fromRGB(40, 32, 24),
			{ CastShadow = false }
		)
		decal(canvas, key, Enum.NormalId.Back)
		canvas:SetAttribute("Garder", true)
		-- Cadre doré : en largeur, le modèle (en hauteur) est couché.
		local turn = if w > h then CFrame.Angles(0, 0, math.pi / 2) else CFrame.identity
		local a, c = math.min(w, h), math.max(w, h)
		b:meshSpot(
			parent,
			"CadrePortrait",
			f * BACK * turn * CFrame.new(0, -c / 2, -0.1),
			true,
			Vector3.new(a, c, 0.24)
		)
	end

	local function crucifix(parent, cf, s)
		parent = prop(parent, "Crucifix")
		local col = Color3.fromRGB(46, 32, 22)
		piece(parent, "Crucifix", Vector3.new(0.22 * s, 2.0 * s, 0.14), cf * CFrame.new(0, 0, 0.07), M.Wood, col)
		piece(parent, "Crucifix", Vector3.new(1.1 * s, 0.22 * s, 0.14), cf * CFrame.new(0, 0.42 * s, 0.07), M.Wood, col)
		b:meshSpot(parent, "Crucifix", cf * BACK, true, s)
	end

	local function affiche(parent, cf, w, h, key, rand)
		local f = cf * CFrame.Angles(0, 0, rand(-0.03, 0.03))
		local paper = piece(
			parent,
			"Affiche",
			Vector3.new(w, h, 0.02),
			f * CFrame.new(0, 0, 0.012),
			M.SmoothPlastic,
			C.Papier,
			FLAT
		)
		decal(paper, key, Enum.NormalId.Back)
		for _, x in { -1, 1 } do
			piece(
				parent,
				"Punaise",
				Vector3.new(0.12, 0.12, 0.12),
				f * CFrame.new(x * (w / 2 - 0.15), h / 2 - 0.15, 0.04),
				M.Metal,
				Color3.fromRGB(150, 40, 36),
				merge(FLAT, { Shape = Enum.PartType.Ball })
			)
		end
	end

	local function dessin(parent, cf, key, rand)
		local f = cf * CFrame.Angles(0, 0, rand(-0.12, 0.12))
		local paper = piece(
			parent,
			"Dessin",
			Vector3.new(1.6, 1.25, 0.02),
			f * CFrame.new(0, 0, 0.012),
			M.SmoothPlastic,
			C.Papier,
			FLAT
		)
		decal(paper, key, Enum.NormalId.Back)
		for _, x in { -1, 1 } do
			piece(
				parent,
				"Scotch",
				Vector3.new(0.4, 0.12, 0.01),
				f * CFrame.new(x * 0.72, 0.58, 0.026) * CFrame.Angles(0, 0, x * -0.6),
				M.SmoothPlastic,
				Color3.fromRGB(214, 200, 160),
				merge(FLAT, { Transparency = 0.35 })
			)
		end
	end

	local function sticker(parent, cf, w, h, key, props)
		local p =
			piece(parent, key, Vector3.new(w, h, 0.02), cf * CFrame.new(0, 0, 0.012), M.SmoothPlastic, C.Papier, HIDDEN)
		decal(p, key, Enum.NormalId.Back, props)
		return p
	end

	local COATS = {
		Color3.fromRGB(42, 40, 44),
		Color3.fromRGB(58, 46, 36),
		Color3.fromRGB(40, 48, 58),
		Color3.fromRGB(70, 30, 28),
	}

	local function patere(parent, cf, len, kind, rand)
		parent = prop(parent, "Patere")
		piece(parent, "Patere", Vector3.new(len, 0.45, 0.12), cf * CFrame.new(0, 0, 0.06), M.Wood, C.BoisSombre)
		local count = math.max(2, math.floor(len / 1.2))
		for i = 1, count do
			local x = -len / 2 + (i - 0.5) * len / count
			piece(parent, "Crochet", Vector3.new(0.08, 0.08, 0.32), cf * CFrame.new(x, 0, 0.26), M.Metal, C.MetalSombre)
			if rand(0, 1) < 0.7 then
				if kind == "Serviettes" then
					local col = Color3.fromRGB(170, 168, 156):Lerp(Color3.fromRGB(120, 128, 120), rand(0, 1))
					piece(
						parent,
						"Serviette",
						Vector3.new(0.85, 1.7, 0.1),
						cf * CFrame.new(x, -0.85, 0.36),
						M.Fabric,
						col
					)
					b:meshSpot(parent, "Serviette", cf * CFrame.new(x, 0, 0.26) * BACK, true, nil, col)
				else
					local col = pick(rand, COATS)
					-- Le tissu du modèle est gris moyen : sa teinte est deux fois plus claire.
					local wool = Color3.new(col.R * 2, col.G * 2, col.B * 2)
					local long = rand(2.0, 2.5)
					local swing = CFrame.Angles(rand(-0.06, 0.02), 0, rand(-0.05, 0.05))
					local top = cf * CFrame.new(x, -0.12, 0.42) * swing
					-- Épaules (cylindre couché), corps qui s'évase, manches pendantes, col.
					piece(
						parent,
						"Manteau",
						Vector3.new(1.0, 0.36, 0.36),
						top * CFrame.new(0, -0.22, 0),
						M.Fabric,
						col,
						{ Shape = Enum.PartType.Cylinder }
					)
					piece(
						parent,
						"Manteau",
						Vector3.new(0.92, long * 0.55, 0.34),
						top * CFrame.new(0, -0.22 - long * 0.27, 0),
						M.Fabric,
						col
					)
					piece(
						parent,
						"Manteau",
						Vector3.new(1.04, long * 0.5, 0.3),
						top * CFrame.new(0, -0.22 - long * 0.75, 0.01),
						M.Fabric,
						col
					)
					for _, sx in { -1, 1 } do
						piece(
							parent,
							"Manche",
							Vector3.new(0.24, long * 0.6, 0.26),
							top * CFrame.new(sx * 0.56, -0.25 - long * 0.3, 0.05) * CFrame.Angles(0, 0, sx * 0.06),
							M.Fabric,
							col:Lerp(Color3.new(0, 0, 0), 0.1)
						)
					end
					piece(
						parent,
						"Col",
						Vector3.new(0.5, 0.28, 0.4),
						top * CFrame.new(0, -0.05, 0.02),
						M.Fabric,
						col:Lerp(Color3.new(0, 0, 0), 0.25)
					)
					b:meshSpot(parent, "Manteau", cf * CFrame.new(x, 0, 0.26) * swing * BACK, true, nil, wool)
				end
			end
		end
		b:modules(parent, "Patere", cf * BACK, len, 1.2)
	end

	local function applique(parent, cf)
		parent = prop(parent, "Applique")
		local brass = Color3.fromRGB(96, 78, 46)
		piece(parent, "Applique", Vector3.new(0.4, 0.62, 0.1), cf * CFrame.new(0, 0, 0.05), M.Metal, brass)
		piece(parent, "Applique", Vector3.new(0.1, 0.1, 0.5), cf * CFrame.new(0, 0.05, 0.3), M.Metal, brass)
		piece(
			parent,
			"Globe",
			Vector3.new(0.55, 0.55, 0.55),
			cf * CFrame.new(0, 0.3, 0.55),
			M.Glass,
			Color3.fromRGB(200, 186, 150),
			{ Shape = Enum.PartType.Ball, Transparency = 0.25, CastShadow = false }
		)
		b:meshSpot(parent, "Applique", cf * BACK, true)
	end

	local JARS = { Color3.fromRGB(70, 90, 70), Color3.fromRGB(110, 80, 50), Color3.fromRGB(90, 90, 100) }
	local BOOKS = {
		Color3.fromRGB(80, 30, 28),
		Color3.fromRGB(36, 48, 70),
		Color3.fromRGB(46, 62, 40),
		Color3.fromRGB(96, 76, 50),
		Color3.fromRGB(40, 36, 34),
	}

	local function etagere(parent, cf, len, rand)
		parent = prop(parent, "Etagere")
		piece(parent, "Etagere", Vector3.new(len, 0.12, 0.7), cf * CFrame.new(0, 0, 0.35), M.Wood, C.Bois)
		for _, x in { -1, 1 } do
			piece(
				parent,
				"Console",
				Vector3.new(0.1, 0.5, 0.55),
				cf * CFrame.new(x * (len / 2 - 0.4), -0.3, 0.29),
				M.Metal,
				C.MetalSombre
			)
		end
		local x = -len / 2 + 0.3
		while x < len / 2 - 0.4 do
			local r = rand(0, 1)
			if r < 0.45 then
				local h = rand(0.7, 0.95)
				local t = rand(0.15, 0.25)
				piece(
					parent,
					"Livre",
					Vector3.new(t, h, 0.55),
					cf * CFrame.new(x + t / 2, 0.06 + h / 2, 0.36),
					M.SmoothPlastic,
					pick(rand, BOOKS)
				)
				x += t + 0.02
			elseif r < 0.75 then
				local h = rand(0.4, 0.65)
				piece(
					parent,
					"Bocal",
					Vector3.new(h, 0.36, 0.36),
					cf * CFrame.new(x + 0.2, 0.06 + h / 2, 0.36) * CFrame.Angles(0, 0, math.pi / 2),
					M.Glass,
					pick(rand, JARS),
					{ Shape = Enum.PartType.Cylinder, Transparency = 0.3, CastShadow = false }
				)
				x += 0.45
			else
				x += rand(0.3, 0.7)
			end
		end
		b:meshSpot(parent, "EtagereMurale", cf * BACK, true, Vector3.new(len, 0, 0))
	end

	-- ---------------------------------------------------------------- objets au sol
	-- Chacun dans le repère cf posé sur le sol (Y vers le haut, devant vers -Z).

	local LEATHER = { Color3.fromRGB(36, 28, 24), Color3.fromRGB(70, 44, 28), Color3.fromRGB(24, 22, 22) }
	local TOYS = {
		Color3.fromRGB(150, 50, 40),
		Color3.fromRGB(50, 80, 130),
		Color3.fromRGB(170, 140, 50),
		Color3.fromRGB(60, 110, 70),
	}
	local GLASS = { Color3.fromRGB(40, 70, 40), Color3.fromRGB(80, 50, 24), Color3.fromRGB(60, 70, 74) }

	local function chaussures(parent, cf, rand)
		parent = prop(parent, "Chaussures")
		local col = pick(rand, LEATHER)
		for _, x in { -0.24, 0.24 } do
			local f = cf * CFrame.new(x, 0, 0) * CFrame.Angles(0, rand(-0.3, 0.3), 0)
			if x > 0 and rand(0, 1) < 0.4 then
				-- L'une est tombée sur le côté.
				f = cf
					* CFrame.new(x + 0.12, 0.17, 0.1)
					* CFrame.Angles(0, rand(-0.6, 0.6), math.rad(80))
					* CFrame.new(0, -0.17, 0)
			end
			piece(
				parent,
				"Chaussure",
				Vector3.new(0.36, 0.07, 0.9),
				f * CFrame.new(0, 0.035, 0),
				M.Rubber,
				Color3.fromRGB(20, 18, 16)
			)
			piece(parent, "Chaussure", Vector3.new(0.32, 0.26, 0.5), f * CFrame.new(0, 0.2, 0.17), M.Leather, col)
			piece(parent, "Chaussure", Vector3.new(0.32, 0.16, 0.4), f * CFrame.new(0, 0.15, -0.25), M.Leather, col)
			piece(
				parent,
				"Lacet",
				Vector3.new(0.2, 0.03, 0.22),
				f * CFrame.new(0, 0.245, -0.05),
				M.Fabric,
				C.Drap,
				FLAT
			)
		end
		b:meshSpot(parent, "Chaussures", cf, true)
	end

	local function valise(parent, cf, rand)
		parent = prop(parent, "Valise")
		local col = pick(rand, { Color3.fromRGB(92, 60, 38), Color3.fromRGB(60, 52, 44), Color3.fromRGB(96, 40, 34) })
		local open = rand(0, 1) < 0.3
		piece(parent, "Valise", Vector3.new(2.0, 0.34, 1.3), cf * CFrame.new(0, 0.17, 0), M.Leather, col)
		local lid = cf * CFrame.new(0, 0.34, 0.65)
		if open then
			lid *= CFrame.Angles(math.rad(-100), 0, 0)
			-- Linge qui dépasse.
			piece(
				parent,
				"Linge",
				Vector3.new(1.7, 0.12, 1.0),
				cf * CFrame.new(0, 0.36, 0),
				M.Fabric,
				pick(rand, { C.Drap, C.Couverture }),
				FLAT
			)
		end
		piece(
			parent,
			"Valise",
			Vector3.new(2.0, 0.3, 1.3),
			lid * CFrame.new(0, 0.15, -0.65),
			M.Leather,
			col:Lerp(Color3.new(0, 0, 0), 0.1)
		)
		for _, x in { -0.55, 0.55 } do
			piece(
				parent,
				"Sangle",
				Vector3.new(0.14, 0.68, 1.34),
				cf * CFrame.new(x, 0.33, 0),
				M.Leather,
				Color3.fromRGB(40, 30, 22),
				FLAT
			)
		end
		piece(
			parent,
			"Poignee",
			Vector3.new(0.6, 0.1, 0.12),
			cf * CFrame.new(0, 0.34, -0.7),
			M.Leather,
			Color3.fromRGB(30, 22, 18),
			FLAT
		)
		for _, x in { -0.95, 0.95 } do
			for _, z in { -0.6, 0.6 } do
				piece(
					parent,
					"Coin",
					Vector3.new(0.14, 0.66, 0.14),
					cf * CFrame.new(x, 0.33, z),
					M.Metal,
					Color3.fromRGB(120, 100, 60),
					FLAT
				)
			end
		end
		if Builder.hash(cf, 1) < 0.4 then
			b:meshSpot(parent, "Valises", cf, true, 0.6)
		else
			b:meshSpot(parent, "Valise", cf, true)
		end
	end

	local LETTERS = { "A", "B", "C", "M", "O", "U", "I", "1", "2", "3" }
	local function jouets(parent, cf, rand)
		local n = math.floor(rand(3, 6))
		for k = 1, n do
			local stacked = k == n and n > 3
			local pos = if stacked then CFrame.new(0, 0.35, 0) else CFrame.new(rand(-0.7, 0.7), 0, rand(-0.7, 0.7))
			local cube = piece(
				parent,
				"Cube",
				Vector3.new(0.35, 0.35, 0.35),
				cf * pos * CFrame.new(0, 0.175, 0) * CFrame.Angles(0, rand(0, 1.5), 0),
				M.Wood,
				pick(rand, TOYS)
			)
			local gui = Instance.new("SurfaceGui")
			gui.Face = pick(rand, { Enum.NormalId.Front, Enum.NormalId.Top, Enum.NormalId.Right })
			gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
			gui.MaxDistance = b.GuiDistance
			gui.PixelsPerStud = 80
			gui.LightInfluence = 1
			local t = Instance.new("TextLabel")
			t.BackgroundTransparency = 1
			t.Size = UDim2.fromScale(1, 1)
			t.Text = pick(rand, LETTERS)
			t.TextColor3 = Color3.fromRGB(230, 220, 190)
			t.TextScaled = true
			t.FontFace = Font.new("rbxasset://fonts/families/SpecialElite.json")
			t.Parent = gui
			gui.Parent = cube
		end
		-- Toupie couchée.
		local top = cf * CFrame.new(rand(-0.6, 0.6), 0.16, rand(-0.6, 0.6)) * CFrame.Angles(0, rand(0, 6), math.rad(70))
		piece(
			parent,
			"Toupie",
			Vector3.new(0.18, 0.4, 0.4),
			top,
			M.Wood,
			pick(rand, TOYS),
			{ Shape = Enum.PartType.Cylinder }
		)
		piece(parent, "Toupie", Vector3.new(0.4, 0.06, 0.06), top, M.Wood, C.BoisSombre, FLAT)
	end

	local function poupee(parent, cf, rand)
		local dress =
			pick(rand, { Color3.fromRGB(110, 40, 44), Color3.fromRGB(70, 80, 110), Color3.fromRGB(150, 140, 120) })
		local porcelain = Color3.fromRGB(214, 196, 178)
		local f = cf * CFrame.Angles(math.rad(-6), 0, 0)
		piece(
			parent,
			"Poupee",
			Vector3.new(0.5, 0.75, 0.5),
			f * CFrame.new(0, 0.42, 0) * CFrame.Angles(0, 0, math.pi / 2),
			M.Fabric,
			dress,
			{ Shape = Enum.PartType.Cylinder }
		)
		piece(parent, "Poupee", Vector3.new(0.7, 0.18, 0.6), f * CFrame.new(0, 0.09, -0.05), M.Fabric, dress, FLAT)
		piece(
			parent,
			"Poupee",
			Vector3.new(0.4, 0.4, 0.4),
			f * CFrame.new(0, 1.0, 0),
			M.SmoothPlastic,
			porcelain,
			{ Shape = Enum.PartType.Ball }
		)
		piece(
			parent,
			"Cheveux",
			Vector3.new(0.44, 0.44, 0.44),
			f * CFrame.new(0, 1.07, 0.05),
			M.Fabric,
			Color3.fromRGB(60, 40, 26),
			{ Shape = Enum.PartType.Ball }
		)
		for _, x in { -0.08, 0.08 } do
			piece(
				parent,
				"Oeil",
				Vector3.new(0.06, 0.06, 0.03),
				f * CFrame.new(x, 1.02, -0.19),
				M.SmoothPlastic,
				Color3.fromRGB(16, 14, 14),
				FLAT
			)
		end
		-- Fêlure sur la joue.
		piece(
			parent,
			"Felure",
			Vector3.new(0.015, 0.14, 0.02),
			f * CFrame.new(0.1, 0.95, -0.185) * CFrame.Angles(0, 0, 0.4),
			M.SmoothPlastic,
			Color3.fromRGB(50, 40, 36),
			FLAT
		)
		for _, x in { -0.3, 0.3 } do
			piece(
				parent,
				"Bras",
				Vector3.new(0.12, 0.45, 0.12),
				f * CFrame.new(x, 0.55, -0.05) * CFrame.Angles(0, 0, x * 0.6),
				M.SmoothPlastic,
				porcelain,
				FLAT
			)
			piece(
				parent,
				"Jambe",
				Vector3.new(0.13, 0.13, 0.5),
				f * CFrame.new(x * 0.4, 0.07, -0.45),
				M.SmoothPlastic,
				porcelain,
				FLAT
			)
		end
	end

	local function bouteilles(parent, cf, rand)
		parent = prop(parent, "Bouteilles")
		for k = 1, math.floor(rand(2, 5)) do
			local col = pick(rand, GLASS)
			local h = rand(0.8, 1.2)
			local lying = rand(0, 1) < 0.35
			-- (couchée, une bouteille dépasse de h / 2 de sa place : la place au sol en tient compte)
			local f = cf * CFrame.new(rand(-0.35, 0.35), 0, rand(-0.35, 0.35)) * CFrame.Angles(0, rand(0, 6.28), 0)
			if lying then
				f = f * CFrame.new(0, 0.16, 0) * CFrame.Angles(math.pi / 2, 0, 0) * CFrame.new(0, -h / 2, 0)
			end
			piece(
				parent,
				"Bouteille",
				Vector3.new(h * 0.7, 0.32, 0.32),
				f * CFrame.new(0, h * 0.35, 0) * CFrame.Angles(0, 0, math.pi / 2),
				M.Glass,
				col,
				{ Shape = Enum.PartType.Cylinder, Transparency = 0.25, CastShadow = false }
			)
			piece(
				parent,
				"Goulot",
				Vector3.new(h * 0.3, 0.12, 0.12),
				f * CFrame.new(0, h * 0.85, 0) * CFrame.Angles(0, 0, math.pi / 2),
				M.Glass,
				col,
				{ Shape = Enum.PartType.Cylinder, Transparency = 0.25, CastShadow = false }
			)
			if k == 1 then
				piece(
					parent,
					"Etiquette",
					Vector3.new(0.33, 0.25, 0.33),
					f * CFrame.new(0, h * 0.35, 0),
					M.SmoothPlastic,
					C.Papier,
					FLAT
				)
			end
		end
		b:meshSpot(parent, "Bouteilles", cf, true)
	end

	-- Mèches du modèle « Bougies » (tools/gen_objets.py) : { x, z, hauteur }.
	local WICKS = {
		{ 0, 0.04, 0.78 },
		{ 0.27, -0.12, 0.5 },
		{ -0.25, -0.16, 0.36 },
		{ -0.12, 0.3, 0.56 },
		{ 0.22, 0.26, 0.24 },
	}

	local function seau(parent, cf, rand)
		parent = prop(parent, "Seau")
		local col = if rand(0, 1) < 0.5 then C.Rouille else C.Inox:Lerp(C.Rouille, 0.3)
		piece(
			parent,
			"Seau",
			Vector3.new(0.9, 0.95, 0.95),
			cf * CFrame.new(0, 0.45, 0) * CFrame.Angles(0, 0, math.pi / 2),
			M.Metal,
			col,
			{ Shape = Enum.PartType.Cylinder }
		)
		piece(
			parent,
			"Bord",
			Vector3.new(0.08, 1.02, 1.02),
			cf * CFrame.new(0, 0.9, 0) * CFrame.Angles(0, 0, math.pi / 2),
			M.Metal,
			col:Lerp(Color3.new(0, 0, 0), 0.2),
			{ Shape = Enum.PartType.Cylinder }
		)
		piece(
			parent,
			"Eau",
			Vector3.new(0.03, 0.88, 0.88),
			cf * CFrame.new(0, 0.86, 0) * CFrame.Angles(0, 0, math.pi / 2),
			M.Glass,
			C.Eau,
			{ Shape = Enum.PartType.Cylinder, Transparency = 0.15 }
		)
		piece(
			parent,
			"Anse",
			Vector3.new(1.0, 0.05, 0.05),
			cf * CFrame.new(0, 0.92, 0) * CFrame.Angles(0, 0, rand(-0.5, 0.5)),
			M.Metal,
			C.Fonte,
			FLAT
		)
		local kind = Builder.hash(cf, 1)
		b:meshSpot(parent, if kind < 0.5 then "SeauFer" elseif kind < 0.8 then "SeauBois" else "Baquet", cf, true)
	end

	local function bougies(parent, cf, rand)
		parent = prop(parent, "Bougies")
		piece(
			parent,
			"Cire",
			Vector3.new(0.04, 1.3, 1.3),
			cf * CFrame.new(0, 0.02, 0) * CFrame.Angles(0, 0, math.pi / 2),
			M.SmoothPlastic,
			Color3.fromRGB(200, 190, 160),
			{ Shape = Enum.PartType.Cylinder, CastShadow = false }
		)
		local tallest, best = nil :: BasePart?, 0
		for i = 1, math.floor(rand(3, 6)) do
			local h = rand(0.2, 0.8)
			local x, z = rand(-0.4, 0.4), rand(-0.4, 0.4)
			local wick = WICKS[i]
			if wick then
				x, z, h = wick[1], wick[2], wick[3]
			end
			piece(
				parent,
				"Bougie",
				Vector3.new(h, 0.16, 0.16),
				cf * CFrame.new(x, h / 2, z) * CFrame.Angles(0, 0, math.pi / 2),
				M.SmoothPlastic,
				C.Papier,
				{ Shape = Enum.PartType.Cylinder }
			)
			local flame = piece(
				parent,
				"Flamme",
				Vector3.new(0.07, 0.16, 0.07),
				cf * CFrame.new(x, h + 0.1, z),
				M.Neon,
				Color3.fromRGB(255, 176, 90),
				FLAT
			)
			flame:SetAttribute("Garder", true)
			if h > best then
				tallest, best = flame, h
			end
		end
		if tallest then
			local light = Instance.new("PointLight")
			light.Name = "Bougies"
			light.Color = Color3.fromRGB(255, 160, 80)
			light.Range = 10
			light.Brightness = 0.7
			light.Shadows = false
			light.Parent = tallest
			tallest:AddTag("Lueur")
		end
		b:meshSpot(parent, "Bougies", cf, true)
	end

	-- Crâne jauni (ébauche) ; DecorService le remplace par le modèle « Crane ».
	local function crane(parent, cf, rand)
		local m = Instance.new("Model")
		m.Name = "Crane"
		m.Parent = parent
		local bone, hole = Color3.fromRGB(196, 182, 150), Color3.fromRGB(28, 22, 18)
		cf = cf * CFrame.Angles(0, rand(-0.4, 0.4), 0)
		piece(m, "Os", Vector3.new(0.5, 0.48, 0.6), cf * CFrame.new(0, 0.34, 0.04), M.SmoothPlastic, bone, {
			Shape = Enum.PartType.Ball,
		})
		piece(m, "Os", Vector3.new(0.36, 0.22, 0.2), cf * CFrame.new(0, 0.16, -0.2), M.SmoothPlastic, bone, FLAT)
		for _, x in { -0.1, 0.1 } do
			piece(
				m,
				"Orbite",
				Vector3.new(0.13, 0.12, 0.05),
				cf * CFrame.new(x, 0.3, -0.27),
				M.SmoothPlastic,
				hole,
				FLAT
			)
		end
		piece(m, "Nez", Vector3.new(0.06, 0.08, 0.04), cf * CFrame.new(0, 0.2, -0.3), M.SmoothPlastic, hole, FLAT)
		b:meshSpot(m, "Crane", cf, true)
	end

	-- ---------------------------------------------------------------- sol et plafond

	local function floorAt(x: number, z: number, y0: number): number?
		local probe = { x - 0.01, y0 - 1, z - 0.01, x + 0.01, y0 + 0.6, z + 0.01 }
		local top: number? = nil
		index:each(probe, function(e)
			if e.name == "Sol" and x > e.b[1] and x < e.b[4] and z > e.b[3] and z < e.b[6] then
				if math.abs(e.b[5] - y0) < 0.3 then
					top = e.b[5]
				end
			end
			return
		end)
		return top
	end

	local function ceilingAt(x: number, z: number, y1: number): number?
		local probe = { x - 0.01, y1 - 0.6, z - 0.01, x + 0.01, y1 + 1, z + 0.01 }
		local bottom: number? = nil
		index:each(probe, function(e)
			if e.name == "Plafond" and x > e.b[1] and x < e.b[4] and z > e.b[3] and z < e.b[6] then
				if math.abs(e.b[2] - y1) < 0.3 then
					bottom = e.b[2]
				end
			end
			return
		end)
		return bottom
	end

	-- Place libre au sol (carré de côté s, hauteur h), sol présent sous les 4 coins.
	local function findFloor(rand, rect, s, h, y0, nearWall: boolean?): (number?, number?, number?)
		local x1, z1, x2, z2 =
			rect[1] + 0.6 + s / 2, rect[2] + 0.6 + s / 2, rect[3] - 0.6 - s / 2, rect[4] - 0.6 - s / 2
		if x2 <= x1 or z2 <= z1 then
			return nil
		end
		for _ = 1, S.Tries do
			local x, z = rand(x1, x2), rand(z1, z2)
			if nearWall then
				local side = math.floor(rand(0, 4))
				if side == 0 then
					x = x1
				elseif side == 1 then
					x = x2
				elseif side == 2 then
					z = z1
				else
					z = z2
				end
			end
			local top = floorAt(x, z, y0)
			if top then
				local half = s / 2
				local okCorners = floorAt(x - half, z - half, y0)
					and floorAt(x + half, z - half, y0)
					and floorAt(x - half, z + half, y0)
					and floorAt(x + half, z + half, y0)
				if okCorners and index:free({ x - half, top + 0.003, z - half, x + half, top + h, z + half }) then
					return x, top, z
				end
			end
		end
		return nil
	end

	local function findCeiling(rand, rect, s, y1): (number?, number?, number?)
		local x1, z1, x2, z2 =
			rect[1] + 0.8 + s / 2, rect[2] + 0.8 + s / 2, rect[3] - 0.8 - s / 2, rect[4] - 0.8 - s / 2
		if x2 <= x1 or z2 <= z1 then
			return nil
		end
		for _ = 1, S.Tries do
			local x, z = rand(x1, x2), rand(z1, z2)
			local bottom = ceilingAt(x, z, y1)
			local half = s / 2
			if
				bottom
				and ceilingAt(x - half, z - half, y1)
				and ceilingAt(x + half, z - half, y1)
				and ceilingAt(x - half, z + half, y1)
				and ceilingAt(x + half, z + half, y1)
				and index:free({ x - half, bottom - 0.4, z - half, x + half, bottom - 0.003, z + half })
			then
				return x, bottom, z
			end
		end
		return nil
	end

	-- ---------------------------------------------------------------- corniche

	local function corniche(parent, rect, height)
		local K = S.Corniche
		local y = height - K.Height / 2
		for _, side in sides(rect) do
			-- Pas de 0,25 le long du mur : morceaux où le mur est présent et rien ne gêne.
			local runs = {}
			local cur: any = nil
			local u = side.a0
			while u <= side.a1 do
				local face = faceAt(side, u + 0.01, y) -- (décalé : voir tuyaux)
				local ok = face ~= nil
					and index:free(wallBox(side, u, y, face :: number, 0.25, K.Height - 0.01, K.Depth))
				if ok and cur and math.abs(face :: number - cur.face) < 0.02 then
					cur.u1 = u
				elseif ok then
					cur = { u0 = u, u1 = u, face = face }
					table.insert(runs, cur)
				else
					cur = nil
				end
				u += 0.25
			end
			for _, r in runs do
				local u0, u1 = r.u0 - 0.12, r.u1 + 0.12
				if u1 - u0 >= 1 then
					local cf = wallFrame(side, (u0 + u1) / 2, y, r.face)
					local len = u1 - u0
					piece(
						parent,
						"Corniche",
						Vector3.new(len, K.Height * 0.55, K.Depth * 0.45),
						cf * CFrame.new(0, K.Height * 0.225, K.Depth * 0.225),
						M.Plaster,
						C.Plafond
					)
					piece(
						parent,
						"Corniche",
						Vector3.new(len, K.Height * 0.3, K.Depth),
						cf * CFrame.new(0, K.Height * 0.35, K.Depth / 2),
						M.Plaster,
						C.Plafond
					)
					piece(
						parent,
						"Corniche",
						Vector3.new(len, 0.08, K.Depth * 0.75),
						cf * CFrame.new(0, -K.Height * 0.08, K.Depth * 0.375),
						M.Wood,
						C.BoisSombre
					)
					local from = #parent:GetChildren() - 3
					remember(parent, from)
				end
			end
		end
	end

	-- ---------------------------------------------------------------- tuyaux

	-- Deux conduites parallèles sous le plafond, le long des `n` plus longs murs de la pièce
	-- (le plus long, puis celui d'en face), coupées là où le mur s'arrête ou que quelque
	-- chose gêne ; elles rentrent dans le mur à chaque bout. Colliers tous les ~7 studs.
	local function tuyaux(parent, rect, top, n, rusty: boolean)
		local y = top - 1.15
		local big, small = 0.34, 0.2
		local zb, zs = 0.3, 0.68 -- distance au mur de l'axe de chaque conduite
		local paint = if rusty then C.Rouille else Color3.fromRGB(122, 124, 112)
		local list = sides(rect)
		table.sort(list, function(a, c)
			return (a.a1 - a.a0) > (c.a1 - c.a0)
		end)
		local chosen = { list[1] }
		if n >= 2 then
			for _, sd in list do
				if sd.axis == list[1].axis and sd ~= list[1] then
					table.insert(chosen, sd)
				end
			end
		end
		for _, side in chosen do
			local runs = {}
			local cur: any = nil
			local u = side.a0
			while u <= side.a1 do
				-- (décalé : un pas pile sur la jointure d'un mur et d'un linteau ne trouve aucun des deux)
				local face = faceAt(side, u + 0.01, y)
				-- (boîte décollée du mur : un mur qui le croise par derrière ne gêne pas)
				local ok = face ~= nil
					and index:free(wallBox(side, u, y, face :: number + side.sign * 0.05, 0.25, 0.5, zs + small - 0.05))
				if ok and cur and math.abs(face :: number - cur.face) < 0.3 then
					-- (mur et linteau, morceaux d'un mur percé : on suit la face la plus avancée)
					cur.u1 = u
					if (face :: number - cur.face) * side.sign > 0 then
						cur.face = face
					end
				elseif ok then
					cur = { u0 = u, u1 = u, face = face }
					table.insert(runs, cur)
				else
					cur = nil
				end
				u += 0.25
			end
			for _, r in runs do
				local u0, u1 = r.u0 - 0.1, r.u1 + 0.1
				local len = u1 - u0
				if len >= 4 then
					local from = #parent:GetChildren()
					local cf = wallFrame(side, (u0 + u1) / 2, y, r.face)
					local cyl = { Shape = Enum.PartType.Cylinder }
					piece(parent, "Tuyau", Vector3.new(len, big, big), cf * CFrame.new(0, 0, zb), M.Metal, paint, cyl)
					piece(
						parent,
						"Tuyau",
						Vector3.new(len, small, small),
						cf * CFrame.new(0, 0.04, zs),
						M.Metal,
						paint:Lerp(Color3.new(0, 0, 0), 0.25),
						cyl
					)
					-- Bouts : coude qui rentre dans le mur, bride.
					for _, x in { -len / 2 + 0.2, len / 2 - 0.2 } do
						for _, k in { { big, zb, 0 }, { small, zs, 0.04 } } do
							local d, z, dy = k[1], k[2], k[3]
							piece(
								parent,
								"Coude",
								Vector3.new(z + 0.02, d, d),
								cf * CFrame.new(x, dy, z / 2) * CFrame.Angles(0, math.pi / 2, 0),
								M.Metal,
								paint,
								cyl
							)
							piece(
								parent,
								"Bride",
								Vector3.new(0.08, d * 1.45, d * 1.45),
								cf * CFrame.new(x + (if x < 0 then -1 else 1) * (d / 2 - 0.1), dy, z),
								M.Metal,
								C.Fonte,
								merge(cyl, FLAT)
							)
						end
					end
					-- Colliers fixés au mur.
					local count = math.max(1, math.floor(len / 7))
					for i = 1, count do
						local x = -len / 2 + len * (i - 0.5) / count
						piece(
							parent,
							"Collier",
							Vector3.new(0.12, 0.08, zs + 0.12),
							cf * CFrame.new(x, -0.2, (zs + 0.12) / 2),
							M.Metal,
							C.Fonte,
							FLAT
						)
						for _, k in { { big, zb, 0 }, { small, zs, 0.04 } } do
							piece(
								parent,
								"Collier",
								Vector3.new(0.1, k[1] * 1.25, k[1] * 1.25),
								cf * CFrame.new(x, k[3], k[2]),
								M.Metal,
								C.Fonte,
								merge(cyl, FLAT)
							)
						end
					end
					remember(parent, from)
				end
			end
		end
	end

	-- ---------------------------------------------------------------- tapis

	-- Long tapis usé au milieu de la pièce, dans le sens de la longueur, en morceaux là où
	-- le sol est libre (rien sur les sols bruyants, les trémies, les places du jeu).
	local function tapis(parent, rect, y0, rand)
		local x1, z1, x2, z2 = rect[1], rect[2], rect[3], rect[4]
		local alongX = (x2 - x1) >= (z2 - z1)
		local a0, a1 = if alongX then x1 else z1, if alongX then x2 else z2
		local mid = if alongX then (z1 + z2) / 2 else (x1 + x2) / 2
		local w = math.min(3.6, (if alongX then z2 - z1 else x2 - x1) - 4)
		if w < 2 then
			return
		end
		local h = 0.05
		local function at(a: number, c: number): (number, number)
			if alongX then
				return a, mid + c
			end
			return mid + c, a
		end
		local function ok(a: number): boolean
			for _, c in { -w / 2, 0, w / 2 } do
				local x, z = at(a, c)
				if not floorAt(x, z, y0) then
					return false
				end
			end
			local xa, za = at(a - 0.5, -w / 2 - 0.05)
			local xb, zb = at(a + 0.5, w / 2 + 0.05)
			return index:free({
				math.min(xa, xb),
				y0 + 0.003,
				math.min(za, zb),
				math.max(xa, xb),
				y0 + h + 0.02,
				math.max(za, zb),
			})
		end
		local runs, cur = {}, nil :: any
		local a = a0 + 0.5
		while a <= a1 - 0.5 do
			if ok(a) then
				if cur then
					cur.b = a
				else
					cur = { a = a, b = a }
					table.insert(runs, cur)
				end
			else
				cur = nil
			end
			a += 1
		end
		local red = Color3.fromRGB(86, 30, 28)
		local gold = Color3.fromRGB(150, 116, 60)
		for _, r in runs do
			local s0, s1 = r.a - 0.45, r.b + 0.45
			local len = s1 - s0
			if len >= 4 then
				local from = #parent:GetChildren()
				local cx, cz = at((s0 + s1) / 2, 0)
				local cf = CFrame.new(cx, y0, cz)
					* (if alongX then CFrame.identity else CFrame.Angles(0, math.pi / 2, 0))
				local tone = red:Lerp(Color3.fromRGB(70, 52, 44), rand(0, 0.35))
				piece(parent, "Tapis", Vector3.new(len, h, w), cf * CFrame.new(0, h / 2, 0), M.Fabric, tone, FLAT)
				for _, c in { -1, 1 } do
					piece(
						parent,
						"Bordure",
						Vector3.new(len - 0.3, 0.012, 0.14),
						cf * CFrame.new(0, h + 0.006, c * (w / 2 - 0.3)),
						M.Fabric,
						gold,
						FLAT
					)
				end
				-- Franges aux deux bouts, losange usé au milieu des longs morceaux.
				for _, c in { -1, 1 } do
					piece(
						parent,
						"Frange",
						Vector3.new(0.22, 0.02, w - 0.1),
						cf * CFrame.new(c * (len / 2 + 0.1), 0.01, 0),
						M.Fabric,
						Color3.fromRGB(176, 160, 128),
						FLAT
					)
				end
				local motifs = math.floor(len / 9)
				for i = 1, motifs do
					local x = -len / 2 + len * (i - 0.5) / motifs
					piece(
						parent,
						"Motif",
						Vector3.new(1.0, 0.012, 1.0),
						cf * CFrame.new(x, h + 0.006, 0) * CFrame.Angles(0, math.pi / 4, 0),
						M.Fabric,
						gold:Lerp(red, 0.45),
						FLAT
					)
				end
				remember(parent, from)
			end
		end
	end

	-- ---------------------------------------------------------------- plaques des portes

	local labels = {}
	for _, r in Plan.Rooms do
		labels[r.Name] = r.Label
	end
	local ACCENTS =
		{ ["é"] = "É", ["è"] = "È", ["ê"] = "Ê", ["à"] = "À", ["â"] = "Â", ["ô"] = "Ô", ["ç"] = "Ç" }
	local function upper(text: string): string
		local out = string.upper(text)
		for a, c in ACCENTS do
			out = string.gsub(out, a, c)
		end
		return out
	end

	-- Plaque émaillée bleue (bord et lettres blancs) sur le linteau de chaque porte du
	-- couloir, au nom de la pièce de l'autre côté.
	local function plaques(parent, rect, y0, height)
		for _, side in sides(rect) do
			for _, lb in lintels do
				local nLo, nHi, aLo, aHi
				if side.axis == "X" then
					nLo, nHi, aLo, aHi = lb[3], lb[6], lb[1], lb[4]
				else
					nLo, nHi, aLo, aHi = lb[1], lb[4], lb[3], lb[6]
				end
				local onSide = side.line > nLo and side.line < nHi and aLo >= side.a0 - 0.6 and aHi <= side.a1 + 0.6
				if onSide and lb[2] > y0 + 1 and lb[2] < y0 + height then
					local u = (aLo + aHi) / 2
					local face = if side.sign > 0 then nHi else nLo
					local beyond = side.line - side.sign * 1.5
					local other = Plan.roomAt(
						if side.axis == "X" then u else beyond,
						if side.axis == "X" then beyond else u,
						y0 + 1
					)
					local label = other and labels[other]
					if label and not string.find(other, "^Couloir") and not string.find(other, "^Escalier") then
						local text = upper(label)
						local w = math.min(math.max(0.24 * (utf8.len(text) or #text) + 0.9, 2.4), aHi - aLo - 1.2)
						local yc = lb[2] + 0.3
						if w >= 1.5 and index:free(wallBox(side, u, yc, face, w + 0.1, 0.5, 0.1)) then
							local from = #parent:GetChildren()
							local cf = wallFrame(side, u, yc, face)
							local plate = piece(
								parent,
								"Plaque",
								Vector3.new(w, 0.46, 0.05),
								cf * CFrame.new(0, 0, 0.03),
								M.SmoothPlastic,
								Color3.fromRGB(28, 50, 102),
								FLAT
							)
							local gui = Instance.new("SurfaceGui")
							gui.Name = "Nom"
							gui.Face = Enum.NormalId.Back
							gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
							gui.MaxDistance = b.GuiDistance
							gui.PixelsPerStud = 100
							gui.LightInfluence = 1
							local frame = Instance.new("Frame")
							frame.BackgroundTransparency = 1
							frame.Position = UDim2.new(0, 4, 0, 4)
							frame.Size = UDim2.new(1, -8, 1, -8)
							local stroke = Instance.new("UIStroke")
							stroke.Color = Color3.fromRGB(226, 222, 206)
							stroke.Thickness = 2
							stroke.Parent = frame
							local t = Instance.new("TextLabel")
							t.BackgroundTransparency = 1
							t.Position = UDim2.new(0, 6, 0, 3)
							t.Size = UDim2.new(1, -12, 1, -6)
							t.Text = text
							t.TextColor3 = Color3.fromRGB(226, 222, 206)
							t.TextScaled = true
							t.FontFace =
								Font.new("rbxasset://fonts/families/RobotoCondensed.json", Enum.FontWeight.Bold)
							t.Parent = frame
							frame.Parent = gui
							gui.Parent = plate
							for _, x in { -1, 1 } do
								piece(
									parent,
									"Vis",
									Vector3.new(0.02, 0.07, 0.07),
									cf * CFrame.new(x * (w / 2 - 0.09), 0, 0.065) * CFrame.Angles(0, math.pi / 2, 0),
									M.Metal,
									C.Metal,
									merge(FLAT, { Shape = Enum.PartType.Cylinder })
								)
							end
							remember(parent, from)
						end
					end
				end
			end
		end
	end

	-- Panneau de liège encadré, quelques feuilles punaisées de travers.
	local function liege(parent, cf, w, h, rand)
		parent = prop(parent, "Liege")
		piece(parent, "Cadre", Vector3.new(w, h, 0.08), cf * CFrame.new(0, 0, 0.044), M.Wood, C.BoisSombre)
		piece(
			parent,
			"Liege",
			Vector3.new(w - 0.24, h - 0.24, 0.03),
			cf * CFrame.new(0, 0, 0.1),
			M.Fabric,
			C.Lieges,
			FLAT
		)
		local n = math.floor(rand(3, 6))
		for i = 1, n do
			local pw, ph = rand(0.55, 0.85), rand(0.7, 1.0)
			local px = -(w - 0.4) / 2 + (w - 0.4) * (i - 0.5) / n + rand(-0.15, 0.15)
			local py = rand(-(h - 0.4 - ph) / 2, (h - 0.4 - ph) / 2)
			local f = cf * CFrame.new(px, py, 0.118 + i * 0.004) * CFrame.Angles(0, 0, rand(-0.14, 0.14))
			local sheet = piece(
				parent,
				"Feuille",
				Vector3.new(pw, ph, 0.004),
				f,
				M.SmoothPlastic,
				C.Papier:Lerp(Color3.fromRGB(190, 170, 110), rand(0, 0.6)),
				FLAT
			)
			if rand(0, 1) < 0.6 then
				decal(sheet, "Papier", Enum.NormalId.Back)
			end
			local pin = if rand(0, 1) < 0.5 then Color3.fromRGB(150, 40, 36) else Color3.fromRGB(40, 70, 130)
			piece(
				parent,
				"Punaise",
				Vector3.new(0.09, 0.09, 0.09),
				f * CFrame.new(0, ph / 2 - 0.1, 0.03),
				M.Metal,
				pin,
				merge(FLAT, { Shape = Enum.PartType.Ball })
			)
		end
		for _, p in parent:GetChildren() do
			Builder.keep(p)
		end
		b:meshSpot(parent, "CadreSimple", cf * BACK, true, Vector3.new(w + 0.1, h + 0.1, 0))
	end

	-- Sonnerie d'école : timbre rouge sur une platine, marteau dessous.
	local function sonnerie(parent, cf)
		parent = prop(parent, "Sonnerie")
		local red = Color3.fromRGB(140, 34, 28)
		piece(parent, "Platine", Vector3.new(0.5, 0.75, 0.06), cf * CFrame.new(0, -0.1, 0.034), M.Metal, C.Fonte)
		piece(
			parent,
			"Timbre",
			Vector3.new(0.22, 0.72, 0.72),
			cf * CFrame.new(0, 0.05, 0.18) * CFrame.Angles(0, math.pi / 2, 0),
			M.Metal,
			red,
			{ Shape = Enum.PartType.Cylinder }
		)
		piece(
			parent,
			"Timbre",
			Vector3.new(0.08, 0.56, 0.56),
			cf * CFrame.new(0, 0.05, 0.33) * CFrame.Angles(0, math.pi / 2, 0),
			M.Metal,
			red:Lerp(Color3.new(0, 0, 0), 0.2),
			merge(FLAT, { Shape = Enum.PartType.Cylinder })
		)
		piece(
			parent,
			"Ecrou",
			Vector3.new(0.12, 0.12, 0.12),
			cf * CFrame.new(0, 0.05, 0.4),
			M.Metal,
			C.Metal,
			merge(FLAT, {
				Shape = Enum.PartType.Ball,
			})
		)
		piece(parent, "Marteau", Vector3.new(0.05, 0.3, 0.05), cf * CFrame.new(0, -0.42, 0.2), M.Metal, C.Fonte, FLAT)
		piece(
			parent,
			"Marteau",
			Vector3.new(0.13, 0.13, 0.13),
			cf * CFrame.new(0, -0.3, 0.2),
			M.Metal,
			C.Metal,
			merge(FLAT, {
				Shape = Enum.PartType.Ball,
			})
		)
		piece(parent, "Gaine", Vector3.new(0.06, 1.6, 0.06), cf * CFrame.new(0.18, 1.1, 0.06), M.Metal, C.Fonte, FLAT)
		b:meshSpot(parent, "Sonnerie", cf * BACK, true)
	end

	-- ---------------------------------------------------------------- poussière

	local function poussiere(parent, rect, y0, height)
		local P = S.Poussiere
		local w, d = rect[3] - rect[1] - 1.2, rect[4] - rect[2] - 1.2
		if w <= 2 or d <= 2 then
			return
		end
		local p = b:part(
			parent,
			"Poussiere",
			Vector3.new(w, height - 1.5, d),
			CFrame.new((rect[1] + rect[3]) / 2, y0 + 0.5 + (height - 1.5) / 2, (rect[2] + rect[4]) / 2),
			M.SmoothPlastic,
			Color3.new(1, 1, 1),
			HIDDEN
		)
		local e = Instance.new("ParticleEmitter")
		e.Name = "Poussiere"
		local id = imgs.Poussiere
		if typeof(id) == "number" and id > 0 then
			e.Texture = "rbxassetid://" .. id
		end
		-- Pas dans toutes les versions du format (les tests Lune) : sans danger si absent.
		pcall(function()
			e.Shape = Enum.ParticleEmitterShape.Box
			e.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
		end)
		e.Rate = math.min(P.Max, w * d * P.Density)
		e.Lifetime = NumberRange.new(P.Lifetime[1], P.Lifetime[2])
		e.Speed = NumberRange.new(0.03, 0.15)
		e.SpreadAngle = Vector2.new(180, 180)
		e.Acceleration = Vector3.new(0, -0.01, 0)
		e.Drag = 0.3
		e.RotSpeed = NumberRange.new(-20, 20)
		e.Size = NumberSequence.new(P.Size[1], P.Size[2])
		e.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.2, 0.45),
			NumberSequenceKeypoint.new(0.8, 0.45),
			NumberSequenceKeypoint.new(1, 1),
		})
		e.Color = ColorSequence.new(Color3.fromRGB(220, 214, 200))
		e.LightInfluence = 1
		e.LightEmission = 0
		e.Parent = p
	end

	-- Quart de tour au hasard, à peine décalé : une tache carrée tournée ainsi reste dans
	-- la place cherchée (côté × 1,1), alors qu'un angle quelconque la ferait déborder.
	local function quarter(rand: (number, number) -> number): number
		return math.floor(rand(0, 4)) * math.pi / 2 + rand(-0.06, 0.06)
	end

	-- ---------------------------------------------------------------- pièces

	local MESS = { "Tache1", "Tache2", "Fissure1", "Fissure2", "Ecaille", "Suie" }

	for _, room in rooms or Plan.Rooms do
		local level = if room.Level then Plan.Levels[room.Level] else { Y = room.Y or 0, Height = room.Height }
		local y0 = level.Y
		local height = level.Height or Plan.Height
		local rect = room.Rect
		local t = theme(room.Name)
		local rand = newRandom(room.Name)
		local parent = Instance.new("Folder")
		parent.Name = room.Name
		parent.Parent = folder

		local function wall(w, h, depth, ya, yb, build, hang)
			local cf = findWall(rand, rect, w, h, depth, y0 + ya, y0 + yb, nil, hang)
			if cf then
				local from = #parent:GetChildren()
				build(cf)
				remember(parent, from)
			end
			return cf
		end

		if t.Corniche and not level.Planks and not level.Roof then
			corniche(parent, rect, y0 + height)
		end
		if string.find(room.Name, "^Couloir") then
			plaques(parent, rect, y0, height)
		end
		if t.Tuyaux > 0 then
			tuyaux(parent, rect, y0 + height, t.Tuyaux, t.TuyauxCouleur == "Rouille")
		end
		if t.Tapis > 0 then
			tapis(parent, rect, y0, rand)
		end
		-- Grands objets d'abord (ils ont besoin de place), salissures ensuite.
		if t.Patere then
			local len = rand(4, 6)
			-- Planche collée au mur au-dessus de la cimaise, vêtements devant elle.
			wall(len, 3.1, 0.75, 4.2, 4.4, function(cf)
				patere(parent, cf * CFrame.new(0, 1.3, 0), len, t.Patere, rand)
			end, { backH = 0.6, standoff = 0.2 })
		end
		for _ = 1, t.Alphabet do
			wall(7, 1.6, 0.05, 9.3, 9.8, function(cf)
				affiche(parent, cf, 7, 1.6, "Alphabet", rand)
			end)
		end
		for i = 1, t.Cadres do
			local key = t.Tableaux[(i - 1) % #t.Tableaux + 1]
			local portrait = string.sub(key, 1, 8) == "Portrait"
			local s = rand(0.9, 1.25)
			local w, h = if portrait then 2.5 * s else 3.6 * s, if portrait then 3.1 * s else 2.7 * s
			wall(w + 0.6, h + 0.6, 0.3, 6.2, 8.2, function(cf)
				cadre(parent, cf, w, h, key, rand)
			end)
		end
		for _ = 1, t.Lieges do
			local w, h = rand(3.2, 4.4), rand(2.2, 2.8)
			wall(w + 0.1, h + 0.1, 0.2, 5.6, 6.4, function(cf)
				liege(parent, cf, w, h, rand)
			end)
		end
		for _ = 1, t.Sonnerie do
			wall(0.9, 2.6, 0.5, 9.2, 9.6, function(cf)
				sonnerie(parent, cf)
			end)
		end
		for _ = 1, t.Crucifix do
			local s = rand(0.9, 1.3)
			wall(1.3 * s, 2.2 * s, 0.2, 6.8, 8.4, function(cf)
				crucifix(parent, cf, s)
			end)
		end
		for _ = 1, t.Reglement do
			wall(2.2, 3.1, 0.08, 5.9, 6.8, function(cf)
				affiche(parent, cf, 2, 2.8, "Reglement", rand)
			end)
		end
		for _ = 1, t.Calendrier do
			wall(1.8, 2.3, 0.08, 5.8, 6.8, function(cf)
				affiche(parent, cf, 1.6, 2.0, "Calendrier", rand)
			end)
		end
		for _ = 1, t.Silence do
			wall(3.4, 1.3, 0.08, 7.6, 8.8, function(cf)
				affiche(parent, cf, 3.2, 1.06, "Silence", rand)
			end)
		end
		for _ = 1, t.Dessins do
			local n = math.floor(rand(2, 5))
			local w = n * 1.8
			wall(w, 1.5, 0.06, 5.2, 6.6, function(cf)
				for k = 1, n do
					local key = pick(rand, { "Dessin1", "Dessin2", "Dessin3" })
					dessin(parent, cf * CFrame.new(-w / 2 + (k - 0.5) * 1.8, rand(-0.1, 0.1), 0), key, rand)
				end
			end)
		end
		for _ = 1, t.Appliques do
			wall(0.8, 1.2, 0.9, 7.2, 7.4, function(cf)
				applique(parent, cf)
			end)
		end
		for _ = 1, t.Etageres do
			local len = rand(3, 4.5)
			wall(len, 1.5, 0.8, 6.2, 7, function(cf)
				etagere(parent, cf * CFrame.new(0, -0.2, 0), len, rand)
			end)
		end
		for _, key in t.Inscriptions do
			local w, h = if key == "Inscription3" then 3.6 else 5, if key == "Inscription3" then 1.35 else 1.9
			wall(w, h, 0.03, 4.8, 7.2, function(cf)
				sticker(parent, cf * CFrame.Angles(0, 0, rand(-0.06, 0.06)), w, h, key, { Transparency = 0.12 })
			end)
		end
		for _ = 1, t.Griffures do
			wall(1.8, 2.6, 0.03, 4.6, 7.4, function(cf)
				sticker(
					parent,
					cf * CFrame.Angles(0, 0, rand(-0.3, 0.3)),
					1.6,
					2.4,
					"Griffures",
					{ Transparency = 0.1 }
				)
			end)
		end
		-- Salissures des murs ; un peu de gravats au pied des murs abîmés.
		for _ = 1, t.Taches do
			local moldy = rand(0, 1) < t.Moisi
			local key = if moldy then "Moisissure" else pick(rand, MESS)
			local low = moldy and rand(0, 1) < 0.5
			-- Sous la cimaise (moisissure qui remonte du sol) ou au-dessus, sous la corniche.
			local s = if low then rand(1.2, 2.6) else rand(2, 4.2)
			local span = s * 1.1
			local ya, yb =
				if low then 0.75 + span / 2 else 4.35 + span / 2,
				if low then 3.8 - span / 2 else height - 0.55 - span / 2
			if key == "Suie" then
				ya, yb = height - 0.6 - span / 2, height - 0.5 - span / 2
			end
			local cf = wall(span, span, 0.02, ya, yb, function(cf)
				sticker(parent, cf * CFrame.Angles(0, 0, if key == "Suie" then 0 else quarter(rand)), s, s, key, {
					Transparency = rand(0.05, 0.3),
				})
			end)
			if cf and (key == "Ecaille" or key == "Fissure1" or key == "Fissure2") then
				local foot = cf.Position + cf.LookVector * -0.5
				local fy = floorAt(foot.X, foot.Z, y0)
				if fy then
					for _ = 1, math.floor(rand(3, 7)) do
						local s2 = rand(0.12, 0.4)
						local p = Vector3.new(foot.X + rand(-1, 1), fy + s2 / 2, foot.Z + rand(-1, 1))
						local box = { p.X - s2, fy + 0.003, p.Z - s2, p.X + s2, fy + s2, p.Z + s2 }
						if floorAt(p.X, p.Z, y0) and index:free(box) then
							piece(
								parent,
								"Gravats",
								Vector3.new(s2, s2 * 0.6, s2 * rand(0.7, 1.2)),
								CFrame.new(p.X, fy + s2 * 0.3, p.Z)
									* CFrame.Angles(rand(-0.4, 0.4), rand(0, 6.28), rand(-0.4, 0.4)),
								M.Plaster,
								C.Platre:Lerp(Color3.new(1, 1, 1), 0.2),
								FLAT
							)
							index:add({ b = box, name = "Decor" })
						end
					end
				end
			end
		end
		-- Toiles d'araignée dans les coins hauts (contre les deux murs et le plafond).
		if t.Toiles > 0 then
			local corners = {}
			for _, side in sides(rect) do
				table.insert(corners, { side, side.a0, false })
				table.insert(corners, { side, side.a1, true })
			end
			local placed = 0
			for _ = 1, #corners do
				if placed >= t.Toiles then
					break
				end
				local c = table.remove(corners, math.clamp(math.floor(rand(1, #corners + 1)), 1, #corners))
				local s = rand(2.2, 3.6)
				local top = if level.Roof or level.Planks then height - 1 else height - 0.06
				if t.Corniche and not level.Planks and not level.Roof then
					top = height - S.Corniche.Height - 0.08
				end
				for _, inset in { 0.52, 0.68, 0.9 } do
					local u = if c[3] then c[2] - inset - s / 2 else c[2] + inset + s / 2
					local cf = findWall(rand, rect, s, s, 0.02, 0, 0, { c[1], u, y0 + top - 0.06 - s / 2 })
					if cf then
						local turn = if c[3] then CFrame.Angles(0, 0, -math.pi / 2) else CFrame.identity
						local from = #parent:GetChildren()
						sticker(parent, cf * turn, s, s, "Toile", { Transparency = 0.15 })
						remember(parent, from)
						placed += 1
						break
					end
				end
			end
		end
		-- Plafond.
		if not level.Roof then
			for _ = 1, t.Plafond do
				local s = rand(3, 6.5)
				local x, bottom, z = findCeiling(rand, rect, s * 1.1, y0 + height)
				if x then
					local key = if rand(0, 1) < t.Moisi
						then "Moisissure"
						else pick(rand, { "Tache1", "Tache2", "Fissure1" })
					local p = piece(
						parent,
						key,
						Vector3.new(s, 0.02, s),
						CFrame.new(x, (bottom :: number) - 0.012, z :: number) * CFrame.Angles(0, quarter(rand), 0),
						M.SmoothPlastic,
						C.Plafond,
						HIDDEN
					)
					decal(p, key, Enum.NormalId.Bottom, { Transparency = rand(0.05, 0.3) })
					index:add({ b = Builder.aabb(p.CFrame, p.Size), name = "Decor" })
				end
			end
		end
		-- Sol : crasse, papiers, livres tombés.
		for _ = 1, t.Crasse do
			local s = rand(3, 5.5)
			local x, top, z = findFloor(rand, rect, s * 1.1, 0.04, y0, rand(0, 1) < 0.6)
			if x then
				local p = piece(
					parent,
					"Crasse",
					Vector3.new(s, 0.02, s),
					CFrame.new(x, (top :: number) + 0.012, z :: number) * CFrame.Angles(0, quarter(rand), 0),
					M.SmoothPlastic,
					C.Plafond,
					HIDDEN
				)
				decal(p, "Crasse", Enum.NormalId.Top, { Transparency = rand(0.1, 0.35) })
				index:add({ b = Builder.aabb(p.CFrame, p.Size), name = "Decor" })
			end
		end
		for _ = 1, t.Papiers do
			local x, top, z = findFloor(rand, rect, 2, 0.1, y0)
			if x then
				local count = math.floor(rand(1, 4))
				for k = 1, count do
					local p = piece(
						parent,
						"Papier",
						Vector3.new(1.0, 0.02, 1.25),
						CFrame.new(
							x :: number + rand(-0.15, 0.15),
							(top :: number) + 0.012 + k * 0.012,
							z :: number + rand(-0.15, 0.15)
						) * CFrame.Angles(0, rand(0, 6.28), 0),
						M.SmoothPlastic,
						C.Papier,
						FLAT
					)
					decal(p, "Papier", Enum.NormalId.Top)
				end
				index:add({ b = { x - 1, top, z - 1, x + 1, top + 0.1, z + 1 }, name = "Decor" })
			end
		end
		for _ = 1, t.Livres do
			local x, top, z = findFloor(rand, rect, 1.6, 0.6, y0, true)
			if x then
				local from = #parent:GetChildren()
				local pile = prop(parent, "Livres")
				for k = 1, math.floor(rand(1, 4)) do
					piece(
						pile,
						"Livre",
						Vector3.new(0.75, 0.18, 0.95),
						CFrame.new(
							x :: number + rand(-0.15, 0.15),
							(top :: number) + 0.09 + (k - 1) * 0.18,
							z :: number + rand(-0.15, 0.15)
						) * CFrame.Angles(0, rand(0, 6.28), 0),
						M.SmoothPlastic,
						pick(rand, BOOKS)
					)
				end
				local at = CFrame.new(x :: number, top :: number, z :: number)
				b:meshSpot(pile, "PileLivres", at * CFrame.Angles(0, Builder.hash(at, 1) * 6.28, 0), true)
				remember(parent, from)
			end
		end
		-- Horloge murale arrêtée, haut sur le mur.
		for _ = 1, t.Horloge do
			wall(1.8, 1.8, 0.32, 8.4, 9.2, function(cf)
				local parent = prop(parent, "Horloge")
				piece(
					parent,
					"Horloge",
					Vector3.new(0.22, 1.7, 1.7),
					cf * CFrame.new(0, 0, 0.11) * CFrame.Angles(0, math.pi / 2, 0),
					M.Wood,
					C.BoisSombre,
					{ Shape = Enum.PartType.Cylinder }
				)
				sticker(parent, cf * CFrame.new(0, 0, 0.21), 1.4, 1.4, "Cadran")
				local hand = piece(
					parent,
					"Aiguille",
					Vector3.new(0.07, 0.5, 0.02),
					cf * CFrame.new(0, 0, 0.24) * CFrame.Angles(0, 0, rand(0, 6.28)) * CFrame.new(0, 0.22, 0),
					M.Metal,
					C.Fonte,
					FLAT
				)
				piece(
					parent,
					"Aiguille",
					Vector3.new(0.06, 0.36, 0.02),
					hand.CFrame
						* CFrame.new(0, -0.22, 0)
						* CFrame.Angles(0, 0, rand(0, 6.28))
						* CFrame.new(0, 0.16, 0.01),
					M.Metal,
					C.Fonte,
					FLAT
				)
				b:meshSpot(parent, "HorlogeMurale", cf * BACK, true)
			end)
		end
		-- Ampoules éteintes au bout de leur fil.
		if not level.Roof then
			for _ = 1, t.Ampoules do
				local x, bottom, z = findCeiling(rand, rect, 0.8, y0 + height)
				if x then
					local len = rand(1.6, 3)
					local top = bottom :: number
					piece(
						parent,
						"Fil",
						Vector3.new(0.04, len, 0.04),
						CFrame.new(x, top - len / 2, z :: number),
						M.Fabric,
						C.Fonte,
						FLAT
					)
					piece(
						parent,
						"Douille",
						Vector3.new(0.3, 0.2, 0.2),
						CFrame.new(x, top - len - 0.1, z :: number) * CFrame.Angles(0, 0, math.pi / 2),
						M.Metal,
						C.Fonte,
						{ Shape = Enum.PartType.Cylinder }
					)
					piece(
						parent,
						"Ampoule",
						Vector3.new(0.34, 0.34, 0.34),
						CFrame.new(x, top - len - 0.36, z :: number),
						M.Glass,
						C.Eteint,
						{ Shape = Enum.PartType.Ball, Transparency = 0.3 }
					)
					index:add({ b = { x - 0.4, top - len - 0.6, z - 0.4, x + 0.4, top, z + 0.4 }, name = "Decor" })
				end
			end
		end
		-- Objets au sol : (clé du thème, côté de la place, hauteur, contre un mur, constructeur).
		local center = Vector3.new((rect[1] + rect[3]) / 2, 0, (rect[2] + rect[4]) / 2)
		for _, o in
			{
				{ "Chaussures", 1.3, 0.4, true, chaussures },
				{ "Valises", 2.4, 0.8, true, valise },
				{ "Jouets", 2.0, 0.8, false, jouets },
				{ "Peluches", 1.2, 1.1, true, nil },
				{ "Poupees", 1.3, 1.3, true, poupee },
				{ "Bouteilles", 2.2, 0.6, true, bouteilles },
				{ "Seaux", 1.3, 1.1, true, seau },
				{ "Bougies", 1.5, 1.0, false, bougies },
				{ "Cranes", 1.0, 0.9, true, crane },
			}
		do
			for _ = 1, t[o[1]] do
				local x, top, z = findFloor(rand, rect, o[2] * 1.1, o[3], y0, o[4])
				if x then
					local pos = Vector3.new(x :: number, top :: number, z :: number)
					-- Tourné vers le milieu de la pièce (à un quart de tour près).
					local d = Vector3.new(center.X - pos.X, 0, center.Z - pos.Z)
					local yaw = math.atan2(-d.X, -d.Z)
					yaw = math.round(yaw / (math.pi / 2)) * (math.pi / 2) + rand(-0.15, 0.15)
					local cf = CFrame.new(pos) * CFrame.Angles(0, yaw, 0)
					local from = #parent:GetChildren()
					if o[5] then
						o[5](parent, cf, rand)
					else
						b:teddy(parent, cf * CFrame.new(0, 0, 0.1) * CFrame.Angles(math.rad(-8), 0, 0))
					end
					remember(parent, from)
				end
			end
		end
		poussiere(parent, rect, y0, height)
	end
	return b.count
end

return Habillage
