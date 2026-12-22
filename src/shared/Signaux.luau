--[[
	Signaux d'équipe : que montre-t-on, et n'en abuse-t-on pas ? (SignalService)
	Logique pure, sans require, testée par dev/tests/signaux.test.luau.

	  Signaux.pick(config, point, { Moui: Vector3?, Objets: { { Position, Cle } } }) → clé du
	    signal : « Moui » (il est visible et tout près du point), l'objet utile le plus proche du
	    point, sinon « Ici ». Les textes et les couleurs : Config.Signal.Genres.
	  Signaux.allow(config, heures, maintenant) → vrai si on peut encore signaler (et le note) :
	    Delai s entre deux, Rafale au plus par Fenetre s.
]]

local Signaux = {}

export type Thing = { Position: Vector3, Cle: string }

function Signaux.pick(config: any, point: Vector3, seen: { Moui: Vector3?, Objets: { Thing } }): string
	if seen.Moui and (seen.Moui - point).Magnitude <= config.PresMoui then
		return "Moui"
	end
	local best, bestDistance = "Ici", config.PresObjet
	for _, thing in seen.Objets do
		local distance = (thing.Position - point).Magnitude
		if distance <= bestDistance then
			best, bestDistance = thing.Cle, distance
		end
	end
	return best
end

function Signaux.allow(config: any, times: { number }, now: number): boolean
	while times[1] and now - times[1] >= config.Fenetre do
		table.remove(times, 1)
	end
	local last = times[#times]
	if #times >= config.Rafale or (last and now - last < config.Delai) then
		return false
	end
	table.insert(times, now)
	return true
end

return Signaux
