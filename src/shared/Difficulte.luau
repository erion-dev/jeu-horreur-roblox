--[[
	Difficulté de la partie (Facile, Normal, Cauchemar), choisie au vote dans le parloir.
	Module pur, sans require ni service : LobbyService et les autres services s'en servent,
	dev/tests/difficulte.test.luau le teste avec Lune. Réglages : Config.Difficulte.

	  Difficulte.level(D, nom)      → réglages du niveau (inconnu ou nil : le niveau par défaut)
	  Difficulte.name(D, nom)       → nom valide (inconnu ou nil : le défaut)
	  Difficulte.tally(D, votes)    → gagnant, { [nom] = voix } : le niveau qui a le plus de voix ;
	                                  égalité ou aucun vote : le niveau par défaut (Normal)
	  Difficulte.speed(D, vitesse, niveau) → vitesse de Moui multipliée, jamais au-dessus de
	                                  D.VitesseMax (le joueur qui court lui échappe toujours)
	  Difficulte.count(base, niveau, clé)  → nombre d'objets (base + écart du niveau, au moins 0)

	Les services lisent le nom de la partie en cours dans l'attribut « Difficulte » de
	workspace (posé par LobbyService au départ).
]]

local Difficulte = {}

export type Level = {
	Vitesse: number,
	Vue: number,
	Ouie: number,
	Colere: number,
	Lampe: number,
	Coupure: number,
	Qte: number,
	Piles: number,
	Reveils: number,
	Extincteurs: number,
	Epingles: number,
	Verres: number,
}

export type Config = {
	Defaut: string,
	Ordre: { string },
	VitesseMax: number,
	Niveaux: { [string]: Level },
}

function Difficulte.name(D: Config, name: any): string
	if typeof(name) == "string" and D.Niveaux[name] then
		return name
	end
	return D.Defaut
end

function Difficulte.level(D: Config, name: any): Level
	return D.Niveaux[Difficulte.name(D, name)]
end

function Difficulte.tally(D: Config, votes: { any }): (string, { [string]: number })
	local counts = {}
	for _, name in D.Ordre do
		counts[name] = 0
	end
	for _, vote in votes do
		if typeof(vote) == "string" and counts[vote] then
			counts[vote] += 1
		end
	end
	local best, bestCount, tie = D.Defaut, 0, false
	for _, name in D.Ordre do
		local n = counts[name]
		if n > bestCount then
			best, bestCount, tie = name, n, false
		elseif n == bestCount and n > 0 then
			tie = true
		end
	end
	if bestCount == 0 or tie then
		return D.Defaut, counts
	end
	return best, counts
end

function Difficulte.speed(D: Config, speed: number, level: Level): number
	return math.min(speed * level.Vitesse, math.max(speed, D.VitesseMax))
end

function Difficulte.count(base: number, level: Level, key: string): number
	local delta = (level :: any)[key]
	return math.max(0, base + (if typeof(delta) == "number" then delta else 0))
end

return Difficulte
