--[[
	Le metteur en scène des frissons qu'on vit seul (FrissonController) : un à la fois, assez
	espacés, chacun un nombre limité de fois par partie. Module pur, sans require ni service :
	dev/tests/frissons.test.luau le teste avec Lune.

	  local d = Frissons.new(Config.Frisson)
	  d:reset()                          : nouvelle partie
	  d:ready(temps)                     → peut-on en lancer un ? (temps = secondes de partie)
	  d:allowed(temps)                   → les frissons encore possibles, dans l'ordre de Kinds
	  d:choose(temps, possibles, tirage) → le frisson choisi parmi ceux qui sont possibles
	                                       maintenant (table nom → vrai), d'après leur Poids
	                                       (tirage dans [0, 1[), ou nil
	  d:done(nom, temps)                 : il a eu lieu (compte, écart avec le suivant)

	Réglages (Config.Frisson) : Debut, Seul.Ecart, et pour chaque frisson de Kinds : Max,
	Poids, Apres.
]]

local Frissons = {}
Frissons.__index = Frissons

-- Les frissons qu'on vit seul, dans l'ordre où on les essaie.
Frissons.Kinds = { "Silhouette", "Lampes", "Armoire", "Balle", "Souffle" }

export type Director = typeof(setmetatable({} :: { config: any, last: number, counts: { [string]: number } }, Frissons))

function Frissons.new(config: any): Director
	return setmetatable({ config = config, last = -math.huge, counts = {} }, Frissons)
end

function Frissons.reset(self: Director)
	self.last = -math.huge
	table.clear(self.counts)
end

function Frissons.ready(self: Director, now: number): boolean
	return now >= self.config.Debut and now - self.last >= self.config.Seul.Ecart
end

function Frissons.allowed(self: Director, now: number): { string }
	local list = {}
	for _, kind in Frissons.Kinds do
		local c = self.config[kind]
		if c and (self.counts[kind] or 0) < (c.Max or 1) and now >= (c.Apres or 0) then
			table.insert(list, kind)
		end
	end
	return list
end

function Frissons.choose(self: Director, now: number, possible: { [string]: boolean }, roll: number): string?
	local total = 0
	local list = {}
	for _, kind in self:allowed(now) do
		local weight = self.config[kind].Poids or 1
		if possible[kind] and weight > 0 then
			total += weight
			table.insert(list, { kind, weight })
		end
	end
	if total <= 0 then
		return nil
	end
	local target = math.clamp(roll, 0, 0.999999) * total
	for _, entry in list do
		target -= entry[2]
		if target < 0 then
			return entry[1]
		end
	end
	return list[#list][1]
end

function Frissons.done(self: Director, kind: string, now: number)
	self.counts[kind] = (self.counts[kind] or 0) + 1
	self.last = now
end

return Frissons
