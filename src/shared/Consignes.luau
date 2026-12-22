--[[
	Consignes de la nuit : une règle spéciale par partie (Config.Consignes), annoncée sur la
	carte d'introduction. Module pur, sans require ni service (dev/tests/consignes.test.luau).

	  Consignes.pick(C, parties, derniere, hasard) → clé de la règle, ou nil (nuit ordinaire)
	    parties : le moins de parties jouées parmi les joueurs (nil = inconnu : 0) ; les
	    C.Apres premières nuits sont ordinaires ; hasard() rend un nombre entre 0 et 1.
	    Jamais deux fois de suite la même (derniere = clé de la nuit d'avant).
	  Consignes.get(C, clé) → la règle, avec les valeurs par défaut (Vue, Ouie, Vitesse = 1)
]]

local Consignes = {}

export type Rule = {
	Cle: string?,
	Nom: string?,
	Texte: string?,
	Vue: number, -- distance où Moui voit
	Ouie: number, -- distance où il entend
	Vitesse: number,
	Brume: boolean?,
	Panne: boolean?,
	Cloche: boolean?,
	Cadenas: number?, -- part des cachettes fermées à clé
}

export type Config = {
	Actif: boolean,
	Apres: number,
	Chance: number,
	Liste: { any },
}

local PLAIN: Rule = { Vue = 1, Ouie = 1, Vitesse = 1 }

function Consignes.pick(C: Config, played: number?, last: string?, random: () -> number): string?
	if not C.Actif or (played or 0) < C.Apres or random() >= C.Chance then
		return nil
	end
	local list = {}
	for _, rule in C.Liste do
		if rule.Cle ~= last then
			table.insert(list, rule.Cle)
		end
	end
	return list[math.clamp(math.floor(random() * #list) + 1, 1, math.max(1, #list))]
end

function Consignes.get(C: Config, key: any): Rule
	if typeof(key) == "string" and C.Actif then
		for _, rule in C.Liste do
			if rule.Cle == key then
				return setmetatable(table.clone(rule), { __index = PLAIN }) :: any
			end
		end
	end
	return PLAIN
end

return Consignes
