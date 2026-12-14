-- Mode spectateur (src/shared/Spectateur.luau). Lancer : lune run dev/tests/spectateur.test.luau
local roblox = require("@lune/roblox")
local Check = require("./lib/check")
local load = require("./lib/load")

local Vector3 = roblox.Vector3

local Config = load("src/shared/Config.luau")
local Spectateur = load("src/shared/Spectateur.luau")
local check, near = Check.check, Check.near
local S = Config.Spectateur

check(
	"réglages cohérents",
	S.Delai >= 0 and S.Distance > 2 and S.PitchMin < S.Inclinaison and S.Inclinaison < S.PitchMax
)

-- Choix du coéquipier.
local ids = { 11, 22, 33 }
check("liste vide : personne", Spectateur.cycle({}, nil, 1) == nil)
check("premier par défaut", Spectateur.cycle(ids, nil, 1) == 11)
check("inconnu : le premier", Spectateur.cycle(ids, 99, 1) == 11)
check("suivant", Spectateur.cycle(ids, 11, 1) == 22)
check("suivant, retour au début", Spectateur.cycle(ids, 33, 1) == 11)
check("précédent, retour à la fin", Spectateur.cycle(ids, 11, -1) == 33)
check("précédent", Spectateur.cycle(ids, 33, -1) == 22)
check("un seul : lui", Spectateur.cycle({ 5 }, 5, 1) == 5 and Spectateur.cycle({ 5 }, 5, -1) == 5)

-- Angles et orbite : l'œil est derrière le coéquipier, à la bonne distance.
near("regard vers -Z : 0", Spectateur.yaw(Vector3.new(0, 0, -1)), 0)
near("regard vers -X : +90°", Spectateur.yaw(Vector3.new(-1, 0, 0)), math.pi / 2)
near("regard vers +X : -90°", Spectateur.yaw(Vector3.new(1, 0, 0)), -math.pi / 2)
local focus = Vector3.new(10, 5, 20)
local eye = Spectateur.orbit(focus, 0, 0, 7)
near("à plat, derrière (Z)", eye.Z, 27)
near("à plat, même X", eye.X, 10)
near("à plat, même hauteur", eye.Y, 5)
eye = Spectateur.orbit(focus, math.pi / 2, 0, 7) -- il regarde vers -X : on est à l'est
near("tourné : derrière (X)", eye.X, 17)
eye = Spectateur.orbit(focus, 0, math.rad(S.Inclinaison), S.Distance)
check("incliné : vu d'en haut", eye.Y > focus.Y)
near("distance gardée", (eye - focus).Magnitude, S.Distance)
for _, yaw in { -2.5, -1, 0.3, 1.7, 3 } do
	local e = Spectateur.orbit(focus, yaw, -0.4, 6)
	local look = (focus - e).Unit
	near(`le regard retrouve le yaw {yaw}`, Spectateur.yaw(Vector3.new(look.X, 0, look.Z)), yaw, 1e-4)
end

-- Mur entre l'œil et le coéquipier : on se rapproche, jamais à travers lui.
near("pas de mur", Spectateur.pull(7, nil, 0.5), 7)
near("mur à 4 : 3,5", Spectateur.pull(7, 4, 0.5), 3.5)
near("mur tout près : pas plus près que 0,5", Spectateur.pull(7, 0.2, 0.5), 0.5)
near("mur au-delà : distance normale", Spectateur.pull(7, 9, 0.5), 7)

-- Angles ramenés entre -π et π.
near("wrap 0", Spectateur.wrap(0), 0)
near("wrap 3π/2", Spectateur.wrap(3 * math.pi / 2), -math.pi / 2)
near("wrap -3π/2", Spectateur.wrap(-3 * math.pi / 2), math.pi / 2)

Check.finish("Spectateur")
