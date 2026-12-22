--[[
	Bulletin de la nuit (src/shared/Bulletin.luau) : notes, points, grades, défis, sauvegarde.
	  lune run dev/tests/bulletin.test.luau
]]

local Check = require("./lib/check")
local load = require("./lib/load")
local check = Check.check

local Bulletin = load("src/shared/Bulletin.luau")
local B = load("src/shared/Config.luau").Bulletin

-- Notes.
local ghost = Bulletin.marks({ Sorti = 1, Provision = 3, Cle = 1, Sortie = 1 }, true)
check("jamais vu : 20 en discrétion", ghost.Discretion == 20)
check("butin complet : très bien", ghost.Butin >= 18, tostring(ghost.Butin))
local caught = Bulletin.marks({ Repere = 5, Attrape = 4 }, false)
check("toujours attrapé : 0 en discrétion", caught.Discretion == 0)
for _, facts in { {}, { Repere = 99, Attrape = 99 }, { Libere = 99, Aveugle = 99, Provision = 99, Page = 99 } } do
	for _, alone in { true, false } do
		for name, value in Bulletin.marks(facts, alone) do
			check(`{name} entre 0 et 20`, value >= 0 and value <= 20 and value % 1 == 0, tostring(value))
		end
	end
end
check("moyenne", Bulletin.average({ Discretion = 20, Camaraderie = 10, Courage = 5, Butin = 6 }) == 10.3)
check("mentions", Bulletin.mention(B, 17) == B.Mentions[1][2] and Bulletin.mention(B, 0) == "AVERTISSEMENT")
check("sauver un ami passe avant tout", string.find(Bulletin.comment({ Sauve = 1, Attrape = 3 }), "extincteur") ~= nil)
check("toujours une appréciation", #Bulletin.comment({ Attrape = 1 }, true) > 10 and #Bulletin.comment({}) > 10)

-- Points.
local function points(average, facts, seconds, level, rule)
	return Bulletin.points(B, average, facts, seconds, level, rule, 1.25)
end
check("partie trop courte : rien", points(20, { Sorti = 1 }, B.DureeMini - 1, "Normal") == 0)
check("sortir rapporte plus", points(12, { Sorti = 1 }, 300, "Normal") > points(12, {}, 300, "Normal"))
check("le cauchemar rapporte plus", points(12, {}, 300, "Cauchemar") > points(12, {}, 300, "Normal"))
check("une consigne aussi", points(12, {}, 300, "Normal", "Panne") > points(12, {}, 300, "Normal"))
check("difficulté inconnue : normale", points(12, {}, 300, nil) == points(12, {}, 300, "Normal"))
check("jamais plus de 220", points(20, { Sorti = 1, Victoire = 1 }, 900, "Cauchemar", "Panne") <= 220)

-- Grades et ampoules.
for i = 2, #B.Grades do
	check(`grade {i} plus haut`, B.Grades[i].Points > B.Grades[i - 1].Points)
end
local n, grade, after = Bulletin.grade(B, 0)
check("premier grade", n == 1 and grade.Nom == "Nouveau" and after == B.Grades[2])
n, grade, after = Bulletin.grade(B, 1e9)
check("dernier grade", n == #B.Grades and after == nil)
check("juste au palier", (Bulletin.grade(B, B.Grades[3].Points)) == 3)
check("une seule ampoule au début", #Bulletin.lamps(B, 1) == 1)
check("toutes au bout", #Bulletin.lamps(B, #B.Grades) == #B.Lampes)

-- Défis du jour.
local seen = {}
for day = 20000, 20400 do
	local list = Bulletin.daily(B, day)
	local again = Bulletin.daily(B, day)
	local team = 0
	for i, d in list do
		seen[d.Fait] = true
		team += if d.Equipe then 1 else 0
		if again[i] ~= d then
			check("mêmes défis pour tous", false)
		end
	end
	if #list ~= 3 or list[1] == list[2] or list[2] == list[3] or list[1] == list[3] or team > 1 then
		check(`défis du jour {day}`, false, `{#list} défis, {team} en équipe`)
	end
end
for _, d in B.Defis do
	check(`le défi « {d.Texte} » sort`, seen[d.Fait] == true)
end

-- Sauvegarde.
local empty = Bulletin.normalize(nil)
check("données vides", empty.Points == 0 and empty.Parties == 0 and #empty.Defis == 3)
local bad = Bulletin.normalize({ Points = 0 / 0, Parties = -4, Defis = { "x", 2 }, Lampe = 7 })
check(
	"données abîmées",
	bad.Points == 0 and bad.Parties == 0 and bad.Defis[1] == 0 and bad.Defis[2] == 2 and bad.Lampe == ""
)
local day = 20000
local list = Bulletin.daily(B, day)
local facts = { Victoire = 1 }
for _, d in list do
	facts[d.Fait] = d.But
end
local d1, g1 = Bulletin.apply(B, nil, { Faits = facts, Points = 80, Jour = day })
check("première partie du jour", g1.Jour == B.PremiereDuJour and g1.Serie == 0 and d1.Serie == 1)
check("trois défis réussis", g1.Defis == 3 * B.ParDefi and g1.Reussis[1] and g1.Reussis[3])
check("total", d1.Points == 80 + B.PremiereDuJour + 3 * B.ParDefi and g1.Total == d1.Points)
check("victoires", d1.Victoires == 1 and d1.Parties == 1)
local d2, g2 = Bulletin.apply(B, d1, { Faits = facts, Points = 50, Jour = day })
check("défis payés une seule fois", g2.Defis == 0 and g2.Jour == 0 and d2.Points == d1.Points + 50)
local d3, g3 = Bulletin.apply(B, d2, { Faits = {}, Points = 50, Jour = day + 1 })
check("le lendemain : série", d3.Serie == 2 and g3.Serie == B.ParJourDeSuite and d3.Defis[1] == 0)
local d4, g4 = Bulletin.apply(B, d3, { Faits = {}, Points = 50, Jour = day + 5 })
check("série cassée", d4.Serie == 1 and g4.Serie == 0)
local d5, g5 = Bulletin.apply(B, d4, { Faits = {}, Points = 0, Jour = day + 6 })
check("une partie vide ne compte pas pour la série", d5.Jour == day + 5 and g5.Total == 0 and d5.Parties == 5)

-- Conseils : ce qu'il n'a pas essayé ; rien sur l'équipe quand on joue seul.
do
	local textes = {}
	for rang = 1, 9 do
		textes[Bulletin.tip({}, false, function(_, max)
			return math.min(rang, max)
		end)] = true
	end
	local n = 0
	for texte in textes do
		n += 1
		check(`conseil court ({n})`, utf8.len(texte) :: number <= 110, texte)
	end
	check("neuf conseils", n == 9, tostring(n))
	local seul =
		Bulletin.tip({ Aveugle = 1, Coffre = 1, Reveil = 1, Evade = 1, Courant = 1, Page = 2 }, true, math.random)
	check("tout essayé, seul", string.find(seul, "cachettes") ~= nil, seul)
	local reste = Bulletin.tip(
		{ Aveugle = 1, Coffre = 1, Reveil = 1, Evade = 1, Courant = 1, Page = 2, Signal = 1, Libere = 1 },
		false,
		math.random
	)
	check("le seul qui reste", string.find(reste, "barreaux") ~= nil, reste)
end
Check.finish("Bulletin")
