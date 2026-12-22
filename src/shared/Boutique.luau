--[[
	Boutique de l'internat, « l'économat » (Config.Boutique) : logique pure, sans require ni
	service, partagée par le serveur (ShopService), le client (ShopController) et le test
	dev/tests/boutique.test.luau.

	  Boutique.article(config, clé) → article de Config.Boutique.Articles (ou nil)
	  Boutique.normalize(nom) → nom sans accents, espaces ni ponctuation, en minuscules
	  Boutique.match(articles, produits) → { [clé] = { Id, Prix, Icone } } : les produits de
	    développeur du jeu ({ Name, Id, Prix, Icone }) reconnus par leur nom (ou l'Id de l'article)
	  Boutique.encode(compte) / Boutique.decode(texte) : « PassePartout=2,Trousseau=1 »
	    (attributs « Stock », « BoutiqueUtilises » du Player, « Boutique », « BoutiqueEquipe »
	    de workspace)
	  Boutique.usable(config, clé, ctx) → (vrai, nil) ou (faux, raison à afficher)
  Boutique.shelf(config, rayon) → articles d'un rayon (Config.Boutique.Rayons), dans l'ordre
	Données d'un joueur (DataStore Config.Boutique.Magasin) :
	  Boutique.clean(brut) → { Stock, Recus, Parrain, Filleuls, Annonces } remis en forme
	  Boutique.give(data, clé, n), Boutique.take(data, clé) → vrai si un exemplaire est pris
	  Boutique.receipt(data, achat, clé) → vrai si l'achat est nouveau (ajouté au stock) ;
	    un achat déjà compté (Roblox renvoie le reçu) ne donne rien de plus
	  Boutique.invited(data, parrain, clé, n) → vrai si l'invité reçoit son cadeau (1 fois)
	  Boutique.referred(data, invité, clé, n, max, enLigne) → vrai si le parrain reçoit le
	    sien (1 fois par invité, au plus max invités ; hors ligne : compté dans Annonces)
]]

local Boutique = {}

Boutique.StockMax = 99 -- exemplaires gardés au plus par objet
Boutique.Recus = 64 -- derniers achats retenus (Roblox peut renvoyer un reçu déjà compté)

export type Product = { Id: number, Prix: number?, Icone: number? } -- Icone : image du produit
export type Data = {
	Stock: { [string]: number },
	Recus: { string },
	Parrain: number?,
	Filleuls: { number },
	Annonces: number,
}
export type Context = {
	Phase: string?, -- attribut « Phase » de workspace (nil = sans parloir : toujours en partie)
	Etat: string?, -- attribut « Etat » du Player
	Cache: boolean?,
	Fini: boolean?, -- la partie est jouée (écran de fin)
	Prisonniers: number, -- joueurs en cage dans l'équipe
	Utilises: { [string]: number }, -- par ce joueur, cette partie
	Equipe: { [string]: number }, -- par toute l'équipe, cette partie
	Pile: number?, -- charge de sa lampe
	Piles: number?, -- paquets de piles dans son sac
	LampeMax: number,
	LampePleine: number, -- part de LampeMax au-dessus de laquelle la lampe est « pleine »
	Reserve: number, -- paquets de piles au plus dans le sac
	ReveilEnMain: boolean?,
	ExtincteurEnMain: boolean?,
	Actifs: { [string]: boolean }?, -- effets en cours (Chaussons, Sels, Medaille ; Plan : équipe)
	Courant: boolean?, -- attribut « Courant » de workspace (nil = le courant passe)
	Objectifs: number?, -- choses que le plan montrerait (nil = inconnu)
}

function Boutique.article(config, key: string): any
	for _, a in config.Articles do
		if a.Cle == key then
			return a
		end
	end
	return nil
end

function Boutique.shelf(config, shelf: string): { any }
	local list = {}
	for _, a in config.Articles do
		if a.Rayon == shelf then
			table.insert(list, a)
		end
	end
	return list
end

local ACCENTS = {
	["à"] = "a",
	["â"] = "a",
	["ä"] = "a",
	["á"] = "a",
	["ã"] = "a",
	["ç"] = "c",
	["é"] = "e",
	["è"] = "e",
	["ê"] = "e",
	["ë"] = "e",
	["î"] = "i",
	["ï"] = "i",
	["í"] = "i",
	["ô"] = "o",
	["ö"] = "o",
	["ó"] = "o",
	["õ"] = "o",
	["ù"] = "u",
	["û"] = "u",
	["ü"] = "u",
	["ú"] = "u",
	["ÿ"] = "y",
	["ñ"] = "n",
	["œ"] = "oe",
	["æ"] = "ae",
	["À"] = "a",
	["Â"] = "a",
	["Ç"] = "c",
	["É"] = "e",
	["È"] = "e",
	["Ê"] = "e",
	["Î"] = "i",
	["Ô"] = "o",
	["Ù"] = "u",
	["Û"] = "u",
	["Œ"] = "oe",
}

function Boutique.normalize(name: string): string
	local out = {}
	for _, code in utf8.codes(name) do
		local ch = utf8.char(code)
		local plain = ACCENTS[ch]
		if plain then
			table.insert(out, plain)
		elseif code < 128 and string.match(ch, "%w") then
			table.insert(out, string.lower(ch))
		end
	end
	return table.concat(out)
end

-- produits : { { Name = "Passe-partout", Id = 123, Prix = 25 } } (liste du jeu).
function Boutique.match(articles, products: { any }): { [string]: Product }
	local found = {}
	for _, a in articles do
		if typeof(a.Id) == "number" and a.Id > 0 then
			found[a.Cle] = { Id = a.Id, Prix = nil, Icone = nil }
			for _, p in products do
				if p.Id == a.Id then
					found[a.Cle].Prix = p.Prix
					found[a.Cle].Icone = if typeof(p.Icone) == "number" and p.Icone > 0 then p.Icone else nil
				end
			end
			continue
		end
		local names = { [Boutique.normalize(a.Nom)] = true, [Boutique.normalize(a.Cle)] = true }
		for _, p in products do
			if typeof(p.Name) == "string" and typeof(p.Id) == "number" and names[Boutique.normalize(p.Name)] then
				found[a.Cle] = {
					Id = p.Id,
					Prix = if typeof(p.Prix) == "number" then p.Prix else nil,
					Icone = if typeof(p.Icone) == "number" and p.Icone > 0 then p.Icone else nil,
				}
				break
			end
		end
	end
	return found
end

function Boutique.encode(counts: { [string]: number }): string
	local keys = {}
	for key, n in counts do
		if typeof(n) == "number" and n > 0 then
			table.insert(keys, key)
		end
	end
	table.sort(keys)
	local parts = {}
	for _, key in keys do
		table.insert(parts, `{key}={math.floor(counts[key])}`)
	end
	return table.concat(parts, ",")
end

function Boutique.decode(text: unknown): { [string]: number }
	local counts = {}
	if typeof(text) ~= "string" then
		return counts
	end
	for key, n in string.gmatch(text, "(%w+)=(%d+)") do
		counts[key] = tonumber(n) :: number
	end
	return counts
end

local function count(t: { [string]: number }?, key: string): number
	local n = t and t[key]
	return if typeof(n) == "number" then n else 0
end

-- Peut-on utiliser cet objet maintenant ? (raison courte quand ce n'est pas possible)
function Boutique.usable(config, key: string, ctx: Context): (boolean, string?)
	local a = Boutique.article(config, key)
	if not a then
		return false, "Objet inconnu."
	end
	if (ctx.Phase ~= nil and ctx.Phase ~= "Partie") or ctx.Etat == "Attente" then
		return false, "Seulement pendant une partie."
	end
	if ctx.Fini then
		return false, "La partie est finie."
	end
	if a.Max and count(ctx.Utilises, key) >= a.Max then
		return false, if a.Max == 1 then "Déjà utilisé cette partie." else `Déjà {a.Max} fois cette partie.`
	end
	if a.MaxEquipe and count(ctx.Equipe, key) >= a.MaxEquipe then
		return false, "L'équipe l'a déjà utilisé cette partie."
	end
	if key == "PassePartout" then
		if ctx.Etat ~= "Prisonnier" then
			return false, "Seulement dans une cage."
		end
	elseif key == "Trousseau" then
		if ctx.Prisonniers <= 0 then
			return false, "Personne n'est en cage."
		end
	elseif key == "Piles" then
		if ctx.Etat ~= nil or ctx.Cache then
			return false, "Seulement libre dans l'internat."
		end
		local full = (ctx.Pile or ctx.LampeMax) >= ctx.LampeMax * ctx.LampePleine
		if full and (ctx.Piles or 0) >= ctx.Reserve then
			return false, "Ta lampe et ton sac de piles sont pleins."
		end
	elseif key == "Reveil" then
		if ctx.Etat ~= nil or ctx.Cache then
			return false, "Seulement libre dans l'internat."
		end
		if ctx.ReveilEnMain then
			return false, "Tu as déjà un réveil en main."
		end
		if ctx.ExtincteurEnMain then
			return false, "Tu as déjà un extincteur en main."
		end
	elseif key == "Chaussons" then
		if ctx.Etat ~= nil then
			return false, "Seulement libre dans l'internat."
		end
		if ctx.Actifs and ctx.Actifs.Chaussons then
			return false, "Tu les as déjà aux pieds."
		end
	elseif key == "Sels" then
		if ctx.Etat ~= nil or ctx.Cache then
			return false, "Seulement libre dans l'internat."
		end
		if ctx.Actifs and ctx.Actifs.Sels then
			return false, "Ils font encore effet."
		end
	elseif key == "Medaille" then
		if ctx.Etat ~= nil then
			return false, "Seulement libre dans l'internat."
		end
		if ctx.Actifs and ctx.Actifs.Medaille then
			return false, "Tu la portes déjà."
		end
	elseif key == "Plan" then
		if ctx.Actifs and ctx.Actifs.Plan then
			return false, "Le plan est déjà déplié."
		end
		if ctx.Objectifs ~= nil and ctx.Objectifs <= 0 then
			return false, "Il n'y a plus rien à trouver."
		end
	elseif key == "Fusible" then
		if ctx.Courant ~= false then
			return false, "Le courant passe encore."
		end
	end
	return true, nil
end

---------------------------------------------------------------------------------------
-- Données d'un joueur

function Boutique.clean(raw: unknown): Data
	local t = if typeof(raw) == "table" then raw :: any else {}
	local data: Data = { Stock = {}, Recus = {}, Parrain = nil, Filleuls = {}, Annonces = 0 }
	if typeof(t.Stock) == "table" then
		for key, n in t.Stock do
			if typeof(key) == "string" and typeof(n) == "number" and n >= 1 then
				data.Stock[key] = math.min(Boutique.StockMax, math.floor(n))
			end
		end
	end
	if typeof(t.Recus) == "table" then
		for _, id in t.Recus do
			if typeof(id) == "string" then
				table.insert(data.Recus, id)
			end
		end
	end
	if typeof(t.Parrain) == "number" and t.Parrain > 0 then
		data.Parrain = t.Parrain
	end
	if typeof(t.Filleuls) == "table" then
		for _, id in t.Filleuls do
			if typeof(id) == "number" then
				table.insert(data.Filleuls, id)
			end
		end
	end
	if typeof(t.Annonces) == "number" and t.Annonces > 0 then
		data.Annonces = math.floor(t.Annonces)
	end
	return data
end

function Boutique.give(data: Data, key: string, n: number)
	data.Stock[key] = math.clamp(count(data.Stock, key) + n, 0, Boutique.StockMax)
	if data.Stock[key] <= 0 then
		data.Stock[key] = nil
	end
end

function Boutique.take(data: Data, key: string): boolean
	if count(data.Stock, key) < 1 then
		return false
	end
	Boutique.give(data, key, -1)
	return true
end

function Boutique.receipt(data: Data, purchase: string, key: string): boolean
	if table.find(data.Recus, purchase) then
		return false
	end
	table.insert(data.Recus, purchase)
	while #data.Recus > Boutique.Recus do
		table.remove(data.Recus, 1)
	end
	Boutique.give(data, key, 1)
	return true
end

function Boutique.invited(data: Data, inviter: number, key: string, n: number): boolean
	if data.Parrain then
		return false -- déjà invité une fois (par lui ou par un autre)
	end
	data.Parrain = inviter
	Boutique.give(data, key, n)
	return true
end

function Boutique.referred(data: Data, guest: number, key: string, n: number, max: number, online: boolean): boolean
	if table.find(data.Filleuls, guest) or #data.Filleuls >= max then
		return false
	end
	table.insert(data.Filleuls, guest)
	Boutique.give(data, key, n)
	if not online then
		data.Annonces += n -- annoncé à sa prochaine arrivée
	end
	return true
end

return Boutique
