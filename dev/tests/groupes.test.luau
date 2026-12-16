-- Groupes du grand parloir (src/shared/Groupes.luau). Lancer : lune run dev/tests/groupes.test.luau
local Check = require("./lib/check")
local load = require("./lib/load")
local roblox = require("@lune/roblox")

local Config = load("src/shared/Config.luau")
local Groupes = load("src/shared/Groupes.luau")
local Plan = load("src/server/Map/Plan.luau")
local check = Check.check
local A = Config.Attente

check("réglages cohérents", A.Places >= 1 and A.Places <= 4 and A.Arrivee > 0 and A.Essais >= 1)
check("une porte par groupe sur la carte", #Plan.Parloir.Portes.Centers >= 2)

-- Entrer, sortir, changer de porte.
local g = Groupes.new(4, A.Places)
check("porte inconnue", select(2, g:join("ana", 9)) == "Porte")
check("entre à la porte 1", g:join("ana", 1) and g:porteOf("ana") == 1)
check("rejoindre sa porte : rien ne change", g:join("ana", 1) and #g:members(1) == 1)
g:join("bob", 1)
check("ordre d'arrivée", g:members(1)[1] == "ana" and g:members(1)[2] == "bob")
check("change de porte", g:join("ana", 2) and g:porteOf("ana") == 2 and #g:members(1) == 1)
check("sort", g:leave("ana") == 2 and g:porteOf("ana") == nil and #g:members(2) == 0)
check("sortir deux fois", g:leave("ana") == nil)
check(
	"members rend une copie",
	(function()
		table.insert(g:members(1), "intrus")
		return #g:members(1) == 1
	end)()
)

-- Au plus Places joueurs par porte.
g = Groupes.new(4, 4)
for i = 1, 4 do
	g:join(`j{i}`, 3)
end
local ok, why = g:join("j5", 3)
check("cinquième : complet", not ok and why == "Complet" and g:porteOf("j5") == nil)
check("le cinquième peut aller ailleurs", g:join("j5", 4))
ok, why = g:join("j5", 3)
check("toujours complet, et il garde sa porte", not ok and why == "Complet" and g:porteOf("j5") == 4)
g:leave("j2")
check("une place se libère", g:join("j5", 3) and #g:members(3) == 4 and #g:members(4) == 0)

-- Porte fermée : le groupe est parti (ou joue), personne n'entre.
g:setOpen(3, false)
check("porte fermée", not g:isOpen(3))
local gone = g:clear(3)
check("le groupe quitte la porte", #gone == 4 and #g:members(3) == 0 and g:porteOf("j1") == nil)
ok, why = g:join("j9", 3)
check("on n'entre pas dans une porte fermée", not ok and why == "Ferme")
g:setOpen(3, true)
check("rouverte", g:join("j9", 3))

-- Enseigne.
check("enseigne : attente", Groupes.label("Attente", 2, 4) == "2 / 4")
check("enseigne : complet", Groupes.label("Attente", 4, 4) == "COMPLET · 4 / 4")
check("enseigne : départ", Groupes.label("Depart", 3, 4, 2.3) == "DÉPART · 3")
check("enseigne : en route", Groupes.label("Voyage", 3, 4) == "EN ROUTE…")
check("enseigne : en partie", Groupes.label("Partie", 1, 4) == "EN PARTIE")
check("enseigne : occupé", Groupes.label("Occupe", 2, 4) == "OCCUPÉ · 2 / 4")

-- Données de téléportation.
local levels = Config.Difficulte.Niveaux
local j = Groupes.journey({ Porte = 2, Nuit = "Cauchemar", Joueurs = { 11, 12, 12, 13 } }, levels, 4)
check("voyage lu", j and j.Porte == 2 and j.Nuit == "Cauchemar" and #j.Joueurs == 3)
j = Groupes.journey({ Porte = 1, Nuit = "Enfer", Joueurs = { 1, 2, 3, 4, 5, 6 } }, levels, 4)
check("niveau inconnu oublié, ids en trop ignorés", j and j.Nuit == nil and #j.Joueurs == 4)
check("sans téléportation", Groupes.journey(nil, levels, 4) == nil)
check("porte abîmée", Groupes.journey({ Porte = "2" }, levels, 4) == nil)
check("porte décimale", Groupes.journey({ Porte = 1.5 }, levels, 4) == nil)
j = Groupes.journey({ Porte = 4, Joueurs = "x" }, levels, 4)
check("liste abîmée", j and #j.Joueurs == 0)

-- Arrivée sur le serveur du groupe.
check("personne : on attend", not Groupes.arrived({ 1, 2 }, {}, 99, A.Arrivee))
check("il en manque : on attend", not Groupes.arrived({ 1, 2 }, { 1 }, 3, A.Arrivee))
check("tout le monde est là", Groupes.arrived({ 1, 2 }, { 2, 1 }, 0, A.Arrivee))
check("délai passé : on part sans lui", Groupes.arrived({ 1, 2 }, { 1 }, A.Arrivee, A.Arrivee))
check("sans liste : seul au délai", Groupes.arrived({}, { 7 }, 0, A.Arrivee))

-- Arrivée en retard sur le serveur du groupe : seulement les joueurs du voyage.
check("du voyage", Groupes.expected({ Joueurs = { 5, 8 } }, 8))
check("pas du voyage", not Groupes.expected({ Joueurs = { 5, 8 } }, 9))
check("sans données de voyage : accepté", Groupes.expected(nil, 9))

-- Rester dans son groupe malgré un saut ou une bousculade.
local Vector3 = roblox.Vector3
check("réglages de tolérance", A.Marge > 0 and A.Sortie > 0 and A.Rejoindre > 0)
local half = Vector3.new(4, 4.5, 3)
check("au milieu de l'alcôve", Groupes.inside(Vector3.zero, half, 0))
check("sur le bord, dehors sans marge", not Groupes.inside(Vector3.new(0, 0, 3.5), half, 0))
check("sur le bord, dedans avec la marge", Groupes.inside(Vector3.new(0, 0, 3.5), half, A.Marge))
check("en plein saut : dedans avec la marge", Groupes.inside(Vector3.new(0, 4.5 + 6, 0), half, A.Marge))
check("loin dans la salle : dehors", not Groupes.inside(Vector3.new(0, 0, 3 + A.Marge + 1), half, A.Marge))
local stays, since = Groupes.stays(true, 12, 20, A.Sortie)
check("près : il reste, plus de compte", stays and since == nil)
stays, since = Groupes.stays(false, nil, 20, A.Sortie)
check("vient de sortir : il reste, on compte", stays and since == 20)
stays, since = Groupes.stays(false, 20, 20 + A.Sortie / 2, A.Sortie)
check("dehors depuis peu : il reste", stays and since == 20)
stays, since = Groupes.stays(false, 20, 20 + A.Sortie, A.Sortie)
check("dehors trop longtemps : il quitte le groupe", not stays and since == nil)

Check.finish("Groupes du parloir")
