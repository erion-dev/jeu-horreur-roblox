--[[
	Bulletin de la nuit (Config.Bulletin) : à la fin de chaque partie, l'élève est noté comme en
	1963. Module pur, sans require ni service (dev/tests/bulletin.test.luau).

	Faits d'une partie : { [nom] = nombre } comptés par BulletinService (Repere, Attrape,
	Libere, Sauve, Aveugle, Reveil, Provision, Cle, Sortie, Courant, Page, Evade, Barreaux,
	CouvreFeu, Coffre, Signal, Sorti, Victoire).

	  Bulletin.marks(faits, seul)       → { Discretion, Camaraderie, Courage, Butin } sur 20
	    (seul : la 2e matière est « Débrouillardise »)
	  Bulletin.average(notes)           → moyenne (un chiffre après la virgule)
	  Bulletin.mention(B, moyenne)      → « Tableau d'honneur »...
	  Bulletin.comment(faits, seul)     → l'appréciation du directeur
	  Bulletin.tip(faits, seul, hasard)  → un conseil sur ce qu'il n'a pas essayé cette nuit
	  Bulletin.points(B, moyenne, faits, durée, difficulté, consigne) → bons points de la partie
	  Bulletin.grade(B, points)         → n° du grade, grade, grade suivant (ou nil)
	  Bulletin.daily(B, jour, seul?)    → les défis du jour (les mêmes pour tout le monde)
	  Bulletin.normalize(données)       → données sauvées, complètes et valides
	  Bulletin.apply(B, données, résultat) → nouvelles données, détail des points gagnés
	    résultat = { Faits, Points, Jour } (points de la partie, jour = jours depuis 1970)
	  Bulletin.lamps(B, grade)          → ampoules débloquées, dans l'ordre
]]

local Bulletin = {}

export type Facts = { [string]: number }
export type Marks = { Discretion: number, Camaraderie: number, Courage: number, Butin: number }
export type Data = {
	Points: number,
	Parties: number,
	Victoires: number,
	Jour: number, -- dernier jour joué
	Serie: number, -- jours de suite
	DefisJour: number,
	Defis: { number }, -- avancement des défis du jour
	Lampe: string,
}

local function mark(value: number): number
	return math.clamp(math.floor(value + 0.5), 0, 20)
end

function Bulletin.marks(f: Facts, alone: boolean?): Marks
	local function n(key: string, max: number?): number
		return math.min(f[key] or 0, max or math.huge)
	end
	local second
	if alone then
		second = 8 + 4 * n("Evade") + 3 * n("Courant") + 2 * n("Reveil", 3) + 2 * n("Coffre") + 2 * n("Sorti")
	else
		second = 6 + 5 * n("Libere") + 6 * n("Sauve") + 2 * n("Barreaux", 2) + n("Signal", 4) + 2 * n("Coffre")
	end
	return {
		Discretion = mark(20 - 2.5 * n("Repere") - 3 * n("Attrape")),
		Camaraderie = mark(second),
		Courage = mark(
			5
				+ 5 * n("Aveugle")
				+ 2.5 * n("Reveil", 3)
				+ 4 * n("Courant")
				+ 3 * n("Evade")
				+ 1.5 * n("Barreaux", 2)
				+ n("CouvreFeu", 4)
				+ 2 * n("Sorti")
		),
		Butin = mark(
			2
				+ 4 * n("Provision", 3)
				+ 3 * n("Cle")
				+ 2 * n("Sortie")
				+ 4 * n("Coffre")
				+ 2 * n("Page", 3)
				+ 2 * n("Sorti")
		),
	}
end

function Bulletin.average(m: Marks): number
	return math.floor((m.Discretion + m.Camaraderie + m.Courage + m.Butin) / 4 * 10 + 0.5) / 10
end

function Bulletin.mention(B: any, average: number): string
	for _, m in B.Mentions do
		if average >= m[1] then
			return m[2]
		end
	end
	return B.Mentions[#B.Mentions][2]
end

-- La première phrase qui convient (de la plus remarquable à la plus banale).
function Bulletin.comment(f: Facts, alone: boolean?): string
	local function n(key: string): number
		return f[key] or 0
	end
	if n("Sauve") > 0 then
		return "A vidé un extincteur sur Moui pour sauver un camarade. J’hésite entre la punition et la médaille."
	elseif n("Evade") > 0 then
		return "S’est évadé avec une épingle à cheveux. On vérifiera désormais les coiffures."
	elseif n("Coffre") > 0 then
		return "A ouvert MON coffre. Convocation demain matin, première heure."
	elseif n("Libere") >= 2 then
		return "Ouvre les cages plus vite que Moui ne les remplit. Mauvaise influence."
	elseif n("Sorti") > 0 and n("Repere") == 0 then
		return "Personne ne l’a vu passer, pas même Moui. Inquiétant."
	elseif n("Attrape") >= 3 then
		return "Connaît nos cages mieux que sa chambre. Peut mieux faire."
	elseif n("Provision") >= 3 then
		return "Le garde-manger est vide. L’élève, lui, a bien dîné."
	elseif n("Aveugle") > 0 then
		return "A repeint Moui en blanc. L’extincteur sera déduit de l’argent de poche."
	elseif n("Libere") > 0 then
		return "Ne laisse pas ses camarades derrière lui. C’est rare, ici."
	elseif n("Courant") > 0 then
		return "Bricole le groupe électrogène en pleine nuit. Un avenir d’électricien."
	elseif n("Sorti") > 0 then
		return "A quitté l’établissement sans autorisation. Et sans se retourner."
	elseif n("Barreaux") > 0 then
		return "Tapage nocturne sur les barreaux. Moui n’a pas fermé l’œil."
	elseif n("Reveil") > 0 then
		return "Lance les réveils au lieu de les écouter."
	elseif n("Attrape") == 0 then
		return "Élève prudent. Trop, peut-être."
	elseif alone then
		return "Se promène seul la nuit. Je ne le lui conseille pas."
	end
	return "Manque de discrétion. Moui, lui, est très satisfait."
end

-- Conseils : { fait qui montre qu'il connaît déjà, texte, à plusieurs seulement }.
local TIPS: { { any } } = {
	{ "Aveugle", "Un extincteur en pleine figure aveugle Moui. S’il porte quelqu’un, il le lâche." },
	{ "Coffre", "Trois chiffres à la craie, et le coffre du directeur s’ouvre. Il y garde un double de la clé." },
	{ "Reveil", "Un réveil lancé au bout du couloir occupe Moui un bon moment." },
	{ "Evade", "Une épingle à cheveux ramassée par terre ouvre la serrure de ta propre cage." },
	{ "Courant", "Quand la lumière saute, le groupe électrogène est au sous-sol, sous la cuisine." },
	{ "Page", "Les feuilles qui luisent dans le noir racontent ce qui est arrivé à Marthe." },
	{ "Signal", "Montre un endroit à tes coéquipiers sans un bruit : touche G, ou bouton SIGNAL.", true },
	{ "Barreaux", "En cage, tape sur les barreaux : Moui accourt, et tes amis ont le champ libre.", true },
	{ "Libere", "Un prisonnier se libère en ouvrant sa cage. Attends que Moui s’éloigne.", true },
}

function Bulletin.tip(f: Facts, alone: boolean, random: (number, number) -> number): string
	local list = {}
	for _, tip in TIPS do
		if (f[tip[1]] or 0) == 0 and not (tip[3] and alone) then
			table.insert(list, tip[2])
		end
	end
	return if #list > 0 then list[random(1, #list)] else "Moui se méfie des cachettes trop utilisées. Changes-en souvent."
end

function Bulletin.points(
	B: any,
	average: number,
	f: Facts,
	seconds: number,
	level: string?,
	rule: string?,
	bonus: number
): number
	if seconds < B.DureeMini then
		return 0 -- partie abandonnée tout de suite : rien
	end
	local total = B.Presence + average * B.ParNote
	if (f.Sorti or 0) > 0 then
		total += B.Evasion
	end
	if (f.Victoire or 0) > 0 then
		total += B.Victoire
	end
	total *= B.Difficulte[level or ""] or 1
	if rule then
		total *= bonus
	end
	return math.floor(total + 0.5)
end

function Bulletin.grade(B: any, points: number): (number, any, any?)
	local index = 1
	for i, g in B.Grades do
		if points >= g.Points then
			index = i
		end
	end
	return index, B.Grades[index], B.Grades[index + 1]
end

function Bulletin.lamps(B: any, grade: number): { any }
	local list = {}
	for _, lamp in B.Lampes do
		if grade >= lamp.Grade then
			table.insert(list, lamp)
		end
	end
	return list
end

-- Trois défis différents, tirés d'après le numéro du jour ; un seul demande un coéquipier.
function Bulletin.daily(B: any, day: number): { any }
	local seed = (day * 48271 + 11) % 2147483647
	local function roll(n: number): number
		seed = (seed * 16807 + 13) % 2147483647
		return seed % n + 1
	end
	local pool = table.clone(B.Defis)
	local list, team = {}, false
	while #list < B.DefisParJour and #pool > 0 do
		local d = table.remove(pool, roll(#pool)) :: any
		if not d.Equipe or not team then
			team = team or d.Equipe == true
			table.insert(list, d)
		end
	end
	return list
end

local function whole(value: any): number
	return if typeof(value) == "number" and value == value and value > 0 then math.floor(value) else 0
end

function Bulletin.normalize(raw: any): Data
	local t = if typeof(raw) == "table" then raw else {}
	local progress = {}
	if typeof(t.Defis) == "table" then
		for i = 1, 3 do
			progress[i] = whole(t.Defis[i])
		end
	else
		progress = { 0, 0, 0 }
	end
	return {
		Points = whole(t.Points),
		Parties = whole(t.Parties),
		Victoires = whole(t.Victoires),
		Jour = whole(t.Jour),
		Serie = whole(t.Serie),
		DefisJour = whole(t.DefisJour),
		Defis = progress,
		Lampe = if typeof(t.Lampe) == "string" then t.Lampe else "",
	}
end

-- Le jour a changé : les défis repartent de zéro.
function Bulletin.today(data: Data, day: number): Data
	local d = table.clone(data)
	if d.DefisJour ~= day then
		d.DefisJour = day
		d.Defis = { 0, 0, 0 }
	else
		d.Defis = table.clone(d.Defis)
	end
	return d
end

export type Gain = { Partie: number, Jour: number, Serie: number, Defis: number, Total: number, Reussis: { boolean } }

function Bulletin.apply(B: any, raw: any, result: { Faits: Facts, Points: number, Jour: number }): (Data, Gain)
	local d = Bulletin.today(Bulletin.normalize(raw), result.Jour)
	local gain: Gain = { Partie = result.Points, Jour = 0, Serie = 0, Defis = 0, Total = 0, Reussis = {} }
	d.Parties += 1
	if (result.Faits.Victoire or 0) > 0 then
		d.Victoires += 1
	end
	if result.Points > 0 and d.Jour ~= result.Jour then
		d.Serie = if d.Jour == result.Jour - 1 then d.Serie + 1 else 1
		d.Jour = result.Jour
		gain.Jour = B.PremiereDuJour
		gain.Serie = B.ParJourDeSuite * math.min(d.Serie - 1, B.SerieMax)
	end
	for i, challenge in Bulletin.daily(B, result.Jour) do
		local before = d.Defis[i] or 0
		local after = math.min(challenge.But, before + (result.Faits[challenge.Fait] or 0))
		d.Defis[i] = after
		gain.Reussis[i] = after >= challenge.But and before < challenge.But
		if gain.Reussis[i] then
			gain.Defis += B.ParDefi
		end
	end
	gain.Total = gain.Partie + gain.Jour + gain.Serie + gain.Defis
	d.Points += gain.Total
	return d, gain
end

return Bulletin
