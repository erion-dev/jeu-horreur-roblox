-- QTE du groupe électrogène (src/shared/Qte.luau). Lancer : lune run dev/tests/qte.test.luau
local Check = require("./lib/check")
local load = require("./lib/load")

local Config = load("src/shared/Config.luau")
local Qte = load("src/shared/Qte.luau")
local check, near = Check.check, Check.near
local G = Config.Generateur

check("réglages : un tirage au moins", G.Tirages >= 1)
check("réglages : une zone par tirage", #G.Zones >= G.Tirages and #G.Vitesses >= G.Tirages)
for i = 2, #G.Zones do
	check(`zone {i} plus étroite`, G.Zones[i] < G.Zones[i - 1])
	check(`aiguille {i} plus rapide`, G.Vitesses[i] > G.Vitesses[i - 1])
end
-- Jouable : l'aiguille reste au moins 0,1 s dans la zone la plus étroite (en Cauchemar).
local hard = Config.Difficulte.Niveaux.Cauchemar.Qte
local narrow, fast = G.Zones[G.Tirages] * hard, G.Vitesses[G.Tirages]
check("zone la plus étroite : au moins 0,1 s", narrow / fast >= 0.1, `{narrow / fast} s`)

-- L'aiguille fait des allers-retours entre 0 et 1.
local s = Qte.new(G, 1, 7)
local lo, hi, turns, last = 1, 0, 0, s.Dir
for _ = 1, 600 do
	Qte.step(s, 1 / 60)
	lo, hi = math.min(lo, s.Needle), math.max(hi, s.Needle)
	if s.Dir ~= last then
		turns += 1
		last = s.Dir
	end
end
check("aiguille entre 0 et 1", lo >= 0 and hi <= 1)
check("aiguille d'un bout à l'autre", lo < 0.05 and hi > 0.95)
check("aiguille qui rebondit", turns >= 5, tostring(turns))
Qte.step(s, 3.37) -- grand pas : rebondit quand même
check("grand pas : reste dans la jauge", s.Needle >= 0 and s.Needle <= 1)

-- Zone dans la jauge, loin de l'aiguille.
for seed = 1, 200 do
	local q = Qte.new(G, 1, seed)
	local inside = q.Zone - q.Width / 2 >= 0 and q.Zone + q.Width / 2 <= 1
	check(`zone {seed} dans la jauge`, inside)
	check(`zone {seed} loin de l'aiguille`, math.abs(q.Zone - q.Needle) >= 0.3)
	check(`zone {seed} : le temps de la voir`, Qte.travel(q, q.Zone) >= Qte.MinTravel)
end

-- Tirer au bon moment, G.Tirages fois : « Fini ».
local function aim(q)
	q.Needle = q.Zone
end
local q = Qte.new(G, 1, 42)
local results = {}
for _ = 1, G.Tirages do
	aim(q)
	table.insert(results, Qte.press(q))
end
check("tirages réussis", results[1] == "Touche" and results[G.Tirages] == "Fini", table.concat(results, ","))
check("après Fini : plus de tirage", Qte.press(q) == "Pause")

-- La zone rétrécit à chaque tirage réussi.
q = Qte.new(G, 1, 5)
local w1 = q.Width
aim(q)
Qte.press(q)
check("zone plus étroite après un tirage", q.Width < w1)
check("aiguille plus rapide après un tirage", q.Speed > G.Vitesses[1] - 1e-9)

-- Un raté : compte remis à zéro, pause, aiguille repartie de la gauche.
q = Qte.new(G, 1, 9)
aim(q)
Qte.press(q)
q.Needle = if q.Zone > 0.5 then q.Zone - q.Width else q.Zone + q.Width
check("à côté de la zone", not Qte.inZone(q))
check("raté", Qte.press(q) == "Rate")
check("raté : compte à zéro", q.Hits == 0)
near("raté : pause", q.Pause, G.Pause)
check("raté : on ne peut pas tirer", Qte.press(q) == "Pause")
local before = q.Needle
Qte.step(q, G.Pause / 2)
check("pause : l'aiguille attend", q.Needle == before)
Qte.step(q, G.Pause)
check("après la pause : on peut retirer", q.Pause == 0)

-- Difficulté : zone plus large en Facile, plus étroite en Cauchemar.
local easy = Qte.new(G, Config.Difficulte.Niveaux.Facile.Qte, 3)
local nightmare = Qte.new(G, hard, 3)
check("Facile : zone plus large", easy.Width > nightmare.Width)

-- Même graine, mêmes zones.
local a, b = Qte.new(G, 1, 77), Qte.new(G, 1, 77)
check("graine : mêmes zones", a.Zone == b.Zone)

Check.finish("QTE")
