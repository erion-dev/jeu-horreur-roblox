--[[
	Groupes du grand parloir : chaque alcôve « PORTE n » forme un groupe d'au plus
	Config.Attente.Places joueurs, qui signe son registre, vote sa nuit et part dans sa propre
	partie. Module pur, sans require ni service : LobbyService (serveur) et LobbyController
	(client) s'en servent, dev/tests/groupes.test.luau le teste avec Lune.

	  local g = Groupes.new(nombreDePortes, places)
	  g:join(joueur, n)   → true, ou false et la raison (« Complet », « Ferme », « Porte »)
	  g:leave(joueur)     → la porte quittée (ou nil)
	  g:porteOf(joueur)   → n ou nil
	  g:members(n)        → joueurs de la porte, dans l'ordre d'arrivée
	  g:setOpen(n, ouvert) : une porte fermée (groupe en route, en partie) n'accepte personne
	  g:clear(n)          → les joueurs de la porte, qui n'en font plus partie

	  Groupes.label(etat, nombre, places, reste?) → texte de l'enseigne au-dessus de la porte
	  Groupes.journey(data, niveaux, places)      → données de téléportation vérifiées, ou nil
	  Groupes.arrived(attendus, presents, depuis, delai) → vrai : la partie peut commencer
	  Groupes.expected(voyage, userId) → ce joueur fait-il partie du groupe attendu ?
	  Groupes.inside(p, demiTaille, marge) → dans l'alcôve (p : dans le repère de la zone)
	  Groupes.stays(près, depuis, maintenant, délai) → reste-t-il dans son groupe ? + nouveau « depuis »
]]

local Groupes = {}
Groupes.__index = Groupes

export type Groupes = typeof(setmetatable(
	{} :: { count: number, places: number, lists: { { any } }, of: { [any]: number }, open: { boolean } },
	Groupes
))

function Groupes.new(count: number, places: number): Groupes
	local lists, open = {}, {}
	for n = 1, count do
		lists[n] = {}
		open[n] = true
	end
	return setmetatable({ count = count, places = places, lists = lists, of = {}, open = open }, Groupes)
end

function Groupes.porteOf(self: Groupes, member: any): number?
	return self.of[member]
end

function Groupes.members(self: Groupes, n: number): { any }
	return table.clone(self.lists[n] or {})
end

function Groupes.leave(self: Groupes, member: any): number?
	local n = self.of[member]
	if not n then
		return nil
	end
	local list = self.lists[n]
	local i = table.find(list, member)
	if i then
		table.remove(list, i)
	end
	self.of[member] = nil
	return n
end

function Groupes.join(self: Groupes, member: any, n: number): (boolean, string?)
	if not self.lists[n] then
		return false, "Porte"
	end
	if self.of[member] == n then
		return true
	end
	if not self.open[n] then
		return false, "Ferme"
	end
	if #self.lists[n] >= self.places then
		return false, "Complet"
	end
	self:leave(member)
	table.insert(self.lists[n], member)
	self.of[member] = n
	return true
end

function Groupes.setOpen(self: Groupes, n: number, open: boolean)
	if self.lists[n] then
		self.open[n] = open
	end
end

function Groupes.isOpen(self: Groupes, n: number): boolean
	return self.open[n] == true
end

function Groupes.clear(self: Groupes, n: number): { any }
	local list = self.lists[n] or {}
	for _, member in list do
		self.of[member] = nil
	end
	self.lists[n] = {}
	return list
end

--[[
	Texte de l'enseigne d'une porte. etat : « Attente », « Depart », « Voyage » (le groupe
	part pour son serveur), « Partie » (en partie dans l'internat de ce serveur) ou « Occupe »
	(l'internat de ce serveur sert déjà à un autre groupe).
]]
function Groupes.label(state: string, count: number, places: number, left: number?): string
	if state == "Depart" then
		return `DÉPART · {math.max(0, math.ceil(left or 0))}`
	elseif state == "Voyage" then
		return "EN ROUTE…"
	elseif state == "Partie" then
		return "EN PARTIE"
	elseif state == "Occupe" then
		return `OCCUPÉ · {count} / {places}`
	elseif count >= places then
		return `COMPLET · {count} / {places}`
	end
	return `{count} / {places}`
end

--[[
	Données de téléportation reçues par le serveur d'un groupe (player:GetJoinData()
	.TeleportData) : { Porte = n, Nuit = "Normal", Joueurs = { userId, ... } }. Rend une copie
	vérifiée, ou nil si elles ne ressemblent à rien (arrivée sans téléportation, données
	abîmées) : un niveau inconnu devient nil, les ids en trop sont ignorés.
]]
function Groupes.journey(data: any, levels: { [string]: any }, places: number): any
	if typeof(data) ~= "table" then
		return nil
	end
	local porte = data.Porte
	if typeof(porte) ~= "number" or porte ~= math.floor(porte) or porte < 1 or porte > 16 then
		return nil
	end
	local ids = {}
	if typeof(data.Joueurs) == "table" then
		for _, id in data.Joueurs do
			if typeof(id) == "number" and id == math.floor(id) and not table.find(ids, id) then
				table.insert(ids, id)
				if #ids >= places then
					break
				end
			end
		end
	end
	local night = data.Nuit
	return {
		Porte = porte,
		Nuit = if typeof(night) == "string" and levels[night] ~= nil then night else nil,
		Joueurs = ids,
	}
end

--[[
	Serveur d'un groupe : la partie commence quand tous les joueurs attendus sont là, ou
	quand il y a quelqu'un et que le délai est passé (un camarade dont la téléportation a
	échoué ne bloque pas les autres). attendus, presents : listes d'ids.
]]
function Groupes.arrived(expected: { number }, present: { number }, since: number, delay: number): boolean
	if #present == 0 then
		return false
	end
	if since >= delay then
		return true
	end
	for _, id in expected do
		if not table.find(present, id) then
			return false
		end
	end
	return true
end

--[[
	Serveur d'un groupe : ce joueur était-il du voyage ? (sans données de voyage : oui, seul
	un groupe téléporté peut entrer dans un serveur réservé)
]]
function Groupes.expected(journey: any, userId: number): boolean
	return journey == nil or table.find(journey.Joueurs, userId) ~= nil
end

--[[
	Position p (dans le repère de la zone de l'alcôve, de demi-taille h) dans la zone élargie de
	margin studs (trois fois plus vers le haut : un saut).
]]
function Groupes.inside(p: Vector3, h: Vector3, margin: number): boolean
	return math.abs(p.X) <= h.X + margin
		and math.abs(p.Z) <= h.Z + margin
		and p.Y >= -h.Y - margin
		and p.Y <= h.Y + margin * 3
end

--[[
	Un membre reste-t-il dans son groupe ? near : près de son alcôve ; since : depuis quand il en
	est sorti (nil : il y était). Rend la réponse et le nouveau « since ». On ne quitte son
	groupe qu'après en être resté loin `delay` secondes (une bousculade ne compte pas).
]]
function Groupes.stays(near: boolean, since: number?, now: number, delay: number): (boolean, number?)
	if near then
		return true, nil
	end
	local from = since or now
	if now - from < delay then
		return true, from
	end
	return false, nil
end

return Groupes
