-- Metteur en scène des frissons (src/shared/Frissons.luau). Lancer : lune run dev/tests/frissons.test.luau
local Check = require("./lib/check")
local load = require("./lib/load")

local Config = load("src/shared/Config.luau")
local Frissons = load("src/shared/Frissons.luau")
local check = Check.check
local F = Config.Frisson

check("réglages : écart", F.Seul.Ecart > 0 and F.Seul.Chance > 0 and F.Seul.Chance < 1 and F.Seul.Calme > 0)
for _, kind in Frissons.Kinds do
	local c = F[kind]
	check(`réglages : {kind}`, c ~= nil and c.Max >= 1 and (c.Poids or 1) > 0)
end
check("lampes : au moins Min, au plus Nombre", F.Lampes.Min >= 2 and F.Lampes.Nombre >= F.Lampes.Min)
check("armoire : on s'approche plus près que les coups", F.Armoire.Approche < F.Armoire.Distance[1])
check("balle : devant soi", F.Balle.Distance[1] < F.Balle.Distance[2] and F.Balle.Course > 2)
check("souffle : se retourner", F.Souffle.Tourne > 45 and F.Souffle.Tourne < 180)
local H = F.Horloge
check("horloge : treize coups", H.Coups == 13 and H.Hasard[1] < H.Hasard[2] and H.Bruit > 0)
check("horloge : finit avant la fin du son (24 s)", H.Debut + (H.Coups - 1) * H.Ecart < 24)

local d = Frissons.new(F)
local all = {}
for _, kind in Frissons.Kinds do
	all[kind] = true
end

check("rien avant le début", not d:ready(F.Debut - 1))
check("prêt après le début", d:ready(F.Debut))
check("aucun possible : rien", d:choose(F.Debut, {}, 0.5) == nil)
check("Apres : les lampes pas trop tôt", not table.find(d:allowed(F.Debut), "Lampes"))
check("Apres : le souffle pas trop tôt", not table.find(d:allowed(F.Debut), "Souffle"))
check("un seul possible : c'est lui", d:choose(F.Debut, { Armoire = true }, 0.99) == "Armoire")

-- Le tirage suit les poids : à 0, le premier possible ; tout au bout, le dernier.
local t = 200
check("tirage 0 : le premier", d:choose(t, all, 0) == "Silhouette")
check("tirage 1 : le dernier", d:choose(t, all, 1) == "Souffle")
local seen = {}
for k = 0, 99 do
	local kind = d:choose(t, all, k / 100)
	seen[kind :: string] = (seen[kind :: string] or 0) + 1
end
for _, kind in Frissons.Kinds do
	check(`chacun peut être choisi : {kind}`, (seen[kind] or 0) > 0)
end
check("les lampes plus souvent que le souffle", seen.Lampes > seen.Souffle)

-- Écart entre deux frissons, nombre par partie.
d:done("Armoire", t)
check("écart : pas tout de suite", not d:ready(t + F.Seul.Ecart - 1))
check("écart : ensuite oui", d:ready(t + F.Seul.Ecart))
check("armoire : encore une fois", table.find(d:allowed(t), "Armoire") ~= nil)
d:done("Armoire", t + 50)
check("armoire : Max atteint", table.find(d:allowed(t + 100), "Armoire") == nil)
check("Max atteint : jamais choisie", d:choose(t + 100, { Armoire = true }, 0.5) == nil)
for _, kind in Frissons.Kinds do
	for _ = 1, F[kind].Max do
		d:done(kind, t + 200)
	end
end
check("tout a eu lieu : plus rien", #d:allowed(t + 500) == 0)
d:reset()
check("nouvelle partie : tout recommence", #d:allowed(t) == #Frissons.Kinds and d:ready(t))

Check.finish("Frissons")
