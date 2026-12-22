--[[
	Consignes de la nuit (src/shared/Consignes.luau) : tirage et valeurs par défaut.
	  lune run dev/tests/consignes.test.luau
]]

local Check = require("./lib/check")
local load = require("./lib/load")
local check = Check.check

local Consignes = load("src/shared/Consignes.luau")
local Config = load("src/shared/Config.luau")
local C = Config.Consignes

local function dice(...: number): () -> number
	local values, i = { ... }, 0
	return function()
		i += 1
		return values[(i - 1) % #values + 1]
	end
end

check("première partie ordinaire", Consignes.pick(C, 0, nil, dice(0)) == nil)
check("nombre de parties inconnu : ordinaire", Consignes.pick(C, nil, nil, dice(0)) == nil)
check("ensuite une règle", Consignes.pick(C, C.Apres, nil, dice(0)) == C.Liste[1].Cle)
check("parfois ordinaire", Consignes.pick(C, 9, nil, dice(0.99)) == nil)
local seen = {}
for i = 0, 999 do
	local last = C.Liste[i % #C.Liste + 1].Cle
	local key = Consignes.pick(C, 9, last, dice(0, i / 1000))
	check("jamais deux fois de suite", key ~= last and key ~= nil, last)
	seen[key] = true
end
for _, rule in C.Liste do
	check(`« {rule.Nom} » sort parfois`, seen[rule.Cle] == true)
	check(`« {rule.Nom} » a un texte court`, #rule.Texte > 10 and #rule.Texte < 110, tostring(#rule.Texte))
	local r = Consignes.get(C, rule.Cle)
	check(
		`« {rule.Nom} » : valeurs raisonnables`,
		r.Vue >= 0.4 and r.Vue <= 1.3 and r.Ouie >= 0.7 and r.Ouie <= 1.6 and r.Vitesse >= 0.8 and r.Vitesse <= 1.15
	)
end
local plain = Consignes.get(C, nil)
check("nuit ordinaire : rien ne change", plain.Vue == 1 and plain.Ouie == 1 and plain.Vitesse == 1 and plain.Nom == nil)
check("clé inconnue : ordinaire", Consignes.get(C, "Rien").Vue == 1)
local off = table.clone(C)
off.Actif = false
check("désactivé", Consignes.pick(off, 9, nil, dice(0)) == nil and Consignes.get(off, "Panne").Nom == nil)

Check.finish("Consignes de la nuit")
