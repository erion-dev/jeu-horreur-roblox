--[[
	Mécaniques d'action, jouées pour de vrai dans le simulateur (dev/tests/lib/moteur.luau) :
	extincteurs (Moui aveuglé, ami lâché, nuage), cachettes trop connues, prisonnier qui tape
	sur ses barreaux ou crochète sa serrure.
	  lune run dev/tests/mecaniques.test.luau
]]

local roblox = require("@lune/roblox")

local Check = require("./lib/check")
local Partie = require("./lib/partie")
local check = Check.check
local Vector3 = roblox.Vector3

local jeu = Partie.new({
	avant = function(_, Config)
		Config.Boutique.Actif = false
	end,
})
local sim = jeu.sim
local alice, bob = jeu:entrer("Alice", "Bob")
check("la partie commence", jeu:commencer({ alice, bob }))
local function workspace_attr(name: string): any
	return sim.workspace:GetAttribute(name)
end
local MouiService = jeu:service("MouiService")
local HideService = jeu:service("HideService")
local Config = sim:config()

-- -------------------------------------------------------- signaux d'équipe
do
	local function dernier(): any
		sim:run(1)
		local m = sim:received(alice, "Signal", "Signal")
		return m and { De = m[3], Cle = m[4], Point = m[5] }
	end
	MouiService.Calm(3600)
	local pile = jeu:invite("PilesInvite")
	local de = bob.Character.Head.Position
	sim:send(bob, "Signal", "Ici", Vector3.new(0 / 0, 0, 0))
	sim:send(bob, "Signal", "Ici", de + Vector3.new(400, 0, 0))
	check("signal absurde refusé", dernier() == nil)
	sim:teleport(bob, Vector3.new(pile.Parent.Position.X + 3, sim:feet(bob).Y, pile.Parent.Position.Z))
	sim:run(0.2)
	sim:send(bob, "Signal", "Ici", pile.Parent.Position)
	local s = dernier()
	check("Bob montre les piles", s and s.De == bob and s.Cle == "Piles", s and tostring(s.Cle))
	check("compté au bulletin", jeu:service("BulletinService").Facts(bob).Signal == 1)
	-- Moui : seulement s'il est en vue.
	jeu:placer(Vector3.new(0, 0, 24)) -- couloir sud, dégagé
	sim:teleport(bob, Vector3.new(8, 0, 24))
	sim:run(0.2)
	local feet = jeu:pieds()
	sim:send(bob, "Signal", "Ici", feet + Vector3.new(0, 4, 0))
	s = dernier()
	check("Bob montre Moui", s and s.Cle == "Moui", s and tostring(s.Cle))
	for _ = 1, 10 do
		sim:send(bob, "Signal", "Ici", bob.Character.Head.Position)
	end
	check("rythme limité", jeu:service("BulletinService").Facts(bob).Signal <= 3)
end

-- --------------------------------------------------- coffre du directeur
do
	local Bulletin = jeu:service("BulletinService")
	local chiffres = jeu:tagged("ChiffreInvite")
	check("trois chiffres tracés", #chiffres == 3, tostring(#chiffres))
	local double = nil
	for _, m in jeu:tagged("Cle") do
		if m.Name == "DoubleDeLaCle" then
			double = m
		end
	end
	check("le double de la clé est rangé", double == nil or not double:IsDescendantOf(sim.workspace))
	local code = {}
	for _, invite in chiffres do
		local rang, chiffre = string.match(invite.Parent.Craie.Texte.Text, "^(I+) — (%d)$")
		code[#rang] = tonumber(chiffre)
	end
	check("Bob note un chiffre", jeu:faire(bob, chiffres[1]))
	sim:run(0.3)
	check("toute l'équipe le sait", sim:received(alice, "Coffre", "Chiffre") ~= nil)
	local masque = workspace_attr("CoffreCode")
	check("un seul chiffre connu", #(string.gsub(masque, "?", "")) == 1, masque)
	local vrai = code[1] * 100 + code[2] * 10 + code[3]
	sim:send(alice, "Coffre", "Essai", vrai)
	check("pas de loin", not workspace_attr("CoffreOuvert"))
	local coffre = jeu:invite("CoffreInvite")
	check("Alice va au coffre", jeu:faire(alice, coffre))
	sim:run(0.3)
	check("le cadran s'ouvre", sim:received(alice, "Coffre", "Cadran") ~= nil)
	sim:send(alice, "Coffre", "Essai", "abc")
	sim:send(alice, "Coffre", "Essai", (vrai + 1) % 1000)
	sim:run(0.3)
	check("mauvais code", sim:received(alice, "Coffre", "Rate") ~= nil and not workspace_attr("CoffreOuvert"))
	sim:send(alice, "Coffre", "Essai", vrai)
	check("trop tôt", not workspace_attr("CoffreOuvert"))
	sim:run(Config.Coffre.Delai)
	sim:send(alice, "Coffre", "Essai", vrai)
	sim:run(2)
	check("le bon code l'ouvre", workspace_attr("CoffreOuvert") == true and workspace_attr("CoffreCode") ~= masque)
	check("compté pour les deux", Bulletin.Facts(alice).Coffre == 1 and Bulletin.Facts(bob).Coffre == 1)
	for _, m in jeu:tagged("Cle") do
		if m.Name == "DoubleDeLaCle" then
			double = m
		end
	end
	check("le double est dedans", double ~= nil and double:IsDescendantOf(sim.workspace))
	local invite = double:FindFirstChildWhichIsA("ProximityPrompt", true)
	check("Alice prend le double", jeu:faire(alice, invite) and alice:GetAttribute("Cle") == true)
	check("la porte a tourné", (coffre.Parent.Position - coffre.Parent.Parent.Socle.Position).Magnitude > 2)
	jeu:service("CoffreService").Reset()
	jeu:service("ObjectiveService").Reset()
	sim:run(0.2)
	check("tout se referme", not workspace_attr("CoffreOuvert") and workspace_attr("CoffreCode") == "")
	check("et le double est rangé", not double:IsDescendantOf(sim.workspace) and not alice:GetAttribute("Cle"))
end

-- ------------------------------------------------------------- extincteurs
do
	local invites = jeu:tagged("ExtincteurInvite")
	check("extincteurs accrochés", #invites == Config.Extincteur.Nombre, tostring(#invites))
	check("Bob en décroche un", jeu:faire(bob, invites[1]) and bob:GetAttribute("ExtincteurEnMain") == true)
	check("il le tient", bob.Character:FindFirstChild("ExtincteurEnMain") ~= nil)
	jeu:faire(bob, jeu:invite("ExtincteurInvite"))
	check("un seul à la fois", #jeu:tagged("ExtincteurInvite") == Config.Extincteur.Nombre - 1)
	jeu:faire(bob, jeu:invite("ReveilInvite"))
	check("pas de réveil en plus", not bob:GetAttribute("ReveilEnMain"))

	check("Moui emporte Alice", jeu:attraper(alice))
	sim:run(1)
	local feet = jeu:pieds()
	-- Bob devant Moui, dans un endroit dégagé.
	sim:teleport(bob, feet + Vector3.new(0, 0, 6))
	sim:send(bob, "Extincteur", "Vaporiser", Vector3.new(0 / 0, 0, 0))
	check("direction absurde refusée", bob:GetAttribute("ExtincteurEnMain") == true)
	local head = bob.Character.Head.Position
	sim:send(bob, "Extincteur", "Vaporiser", (jeu.moui.HumanoidRootPart.Position - head).Unit)
	sim:run(0.2)
	check("Moui aveuglé", jeu.moui:GetAttribute("Etat") == "Aveugle", `{jeu.moui:GetAttribute("Etat")}`)
	check("il lâche Alice", alice:GetAttribute("Etat") == nil, `{alice:GetAttribute("Etat")}`)
	check("extincteur vide", not bob:GetAttribute("ExtincteurEnMain"))
	check("jet montré à tous", sim:received(alice, "Extincteur", "Jet") ~= nil)
	local at = jeu:pieds()
	sim:run(3)
	check("il ne poursuit personne", jeu.moui:GetAttribute("Etat") == "Aveugle" and (jeu:pieds() - at).Magnitude < 2)
	check("Alice tient debout, hors de lui", (sim:feet(alice) - jeu:pieds()).Magnitude > 1.5)
	sim:teleport(alice, Vector3.new(-60, 0, -46)) -- (ils s'enfuient)
	sim:teleport(bob, Vector3.new(-60, 0, -42))
	sim:run(2.8)
	check("puis il repart", jeu.moui:GetAttribute("Etat") ~= "Aveugle")
	MouiService.Calm(3600)

	-- Attrapé avec un extincteur : il tombe par terre et se ramasse.
	check("Alice en décroche un", jeu:faire(alice, jeu:invite("ExtincteurInvite")))
	local left = #jeu:tagged("ExtincteurInvite")
	sim:run(0.5)
	check("Moui la prend", jeu:attraper(alice))
	sim:run(0.3)
	check(
		"elle l'a lâché",
		not alice:GetAttribute("ExtincteurEnMain") and #jeu:tagged("ExtincteurInvite") == left + 1
	)
	MouiService.Daze(3600)
	jeu:enCage(alice)
	MouiService.Calm(3600)
	jeu:faire(
		bob,
		jeu:invite("PorteCage", function(p)
			return p:GetAttribute("Active")
		end)
	)
	check("Bob la libère", alice:GetAttribute("Etat") == nil)
end

-- ---------------------------------------------------- cachettes trop connues
do
	local placard = jeu:invite("EntreeCachette", function(p)
		return jeu:lieu(p).Y > 0 and jeu:lieu(p).Y < 8
	end)
	jeu:faire(alice, placard)
	check("première fois : inconnue", HideService.IsHidden(alice) and not alice:GetAttribute("Connue"))
	local front = HideService.Get(alice).Spot.Front
	check("Moui ne s'en méfie pas", #HideService.Suspects(front, 10, 2) == 0)
	sim:run(1.5)
	sim:send(alice, "Cachette", "Sortir")
	sim:run(1.5)
	jeu:faire(alice, placard)
	check("deuxième fois : il la connaît", alice:GetAttribute("Connue") == true)
	check("il ira la flairer", #HideService.Suspects(front, 10, 2) == 1)
	check("pas à un autre étage", #HideService.Suspects(front + Vector3.new(0, 13, 0), 10, 2) == 0)
	sim:run(1.5)
	sim:send(alice, "Cachette", "Sortir")
	sim:run(0.5)
	check("ressortie", not HideService.IsHidden(alice) and alice:GetAttribute("Connue") == nil)
end

-- --------------------------------------------------- consignes de la nuit
do
	local ConsigneService = jeu:service("ConsigneService")
	local C = Config.Consignes
	check("première nuit ordinaire", workspace_attr("Consigne") == nil)
	-- Les cadenas : la moitié des cachettes fermées.
	ConsigneService.Apply("Cadenas")
	local all, locked = jeu:tagged("EntreeCachette"), {}
	for _, prompt in all do
		if prompt:GetAttribute("Ferme") then
			table.insert(locked, prompt)
		end
	end
	check("la moitié des cachettes fermée", math.abs(#locked - #all / 2) <= 1, `{#locked}/{#all}`)
	jeu:faire(alice, locked[1])
	check("on n'entre pas dans une cachette fermée", not HideService.IsHidden(alice))
	-- La panne.
	local before = alice:GetAttribute("Piles")
	ConsigneService.Apply("Panne")
	check("cachettes rouvertes", not locked[1]:GetAttribute("Ferme"))
	check("panne dès le début", workspace_attr("Courant") == false)
	check("piles de rechange", alice:GetAttribute("Piles") == math.min(Config.Lampe.Reserve, before + 1))
	jeu:service("PowerService").Restore(true)
	-- Le couvre-feu : Alice marche, Bob reste immobile.
	C.CouvreFeu.Premiere = { 2, 2 }
	ConsigneService.Apply("CouvreFeu")
	check(
		"la cloche sonne",
		sim:untilTrue(5, function()
			return workspace_attr("Cloche") ~= nil
		end)
	)
	sim:run(C.CouvreFeu.Delai + 0.5)
	local feet = sim:feet(alice)
	sim:walk(alice, feet + Vector3.new(6, 0, 0))
	sim:run(C.CouvreFeu.Silence + 0.5)
	check("Alice a bougé : entendue", sim:received(alice, "Consigne", "Bouge") ~= nil)
	check("Bob est resté sage", sim:received(bob, "Consigne", "Sage") ~= nil)
	check("et pas l'inverse", sim:received(bob, "Consigne", "Bouge") == nil)
	ConsigneService.Apply(nil)
	check("nuit ordinaire", workspace_attr("Consigne") == nil and workspace_attr("Cloche") == nil)
end

-- ------------------ porte fermée qui n'est pas en ligne droite vers le but
do
	local DoorService = jeu:service("DoorService")
	sim:teleport(alice, Vector3.new(-2, 13, -40)) -- (douches, 1er étage)
	MouiService.Calm(3600)
	check("Moui la prend dans les douches", jeu:attraper(alice))
	local porte = DoorService.Ahead(Vector3.new(-2, 13, -36), Vector3.new(0, 0, 1), 1, 12)
	check("une porte ouverte devant lui", porte ~= nil)
	DoorService.Slam(porte)
	check(
		"il la défonce",
		sim:untilTrue(12, function()
			return porte.Cassee
		end)
	)
	check("et l'emporte en cage", jeu:enCage(alice))
	MouiService.Calm(3600)
	jeu:faire(
		bob,
		jeu:invite("PorteCage", function(p)
			return p:GetAttribute("Active")
		end)
	)
end

-- ------------------------------------------------- le prisonnier peut agir
do
	local P = Config.Prison
	local CageService = jeu:service("CageService")
	local BulletinService = jeu:service("BulletinService")
	local function compte(fact: string): number
		return BulletinService.Facts(alice)[fact] or 0
	end
	check("épingles posées", #jeu:tagged("EpingleInvite") == P.Epingles, tostring(#jeu:tagged("EpingleInvite")))
	check("Alice en ramasse une", jeu:faire(alice, jeu:invite("EpingleInvite")) and alice:GetAttribute("Epingles") == 1)
	local function mine(tag: string, player: any): any
		return jeu:invite(tag, function(p)
			return p:GetAttribute("Prisonnier") == player.UserId
		end)
	end
	local function lockUp(player: any)
		MouiService.Calm(3600)
		sim:run(0.5)
		check(`Moui prend {player.Name}`, jeu:attraper(player))
		check(`{player.Name} en cage`, jeu:enCage(player))
		MouiService.Calm(3600)
		sim:run(1)
	end
	local function try(player: any, hits: { boolean })
		for _, hit in hits do
			sim:send(player, "Prison", "Essai", hit)
			sim:run(if hit then P.Intervalle + 0.1 else P.Crochet.Pause)
		end
	end

	lockUp(alice)
	check("l'épingle reste en poche", alice:GetAttribute("Epingles") == 1)
	-- Barreaux.
	local bars = mine("BarreauxInvite", alice)
	check("elle peut taper sur ses barreaux", bars ~= nil)
	sim:use(alice, bars, true)
	sim:use(alice, bars, true)
	check("un seul vacarme à la fois", compte("Barreaux") == 1, tostring(compte("Barreaux")))
	sim:use(bob, bars, true)
	check("pas depuis l'extérieur", compte("Barreaux") == 1 and not BulletinService.Facts(bob).Barreaux)
	-- Serrure : deux ratés, puis trois réussites.
	try(alice, { true, true, true })
	check("rien sans ouvrir l'épreuve", alice:GetAttribute("Etat") == "Prisonnier")
	sim:use(alice, mine("SerrureInvite", alice), true)
	check("l'épreuve s'ouvre", sim:received(alice, "Prison", "Ouvrir") ~= nil)
	sim:send(alice, "Prison", "Essai", true)
	sim:send(alice, "Prison", "Essai", true)
	sim:send(alice, "Prison", "Essai", true)
	check("pas plus vite que la main", alice:GetAttribute("Etat") == "Prisonnier")
	check("son épreuve se recale", sim:received(alice, "Prison", "Compte") ~= nil)
	sim:run(0.5)
	try(alice, { false, true, true })
	-- Porte qui se referme : jamais sur celle qui est encore dedans.
	sim:send(alice, "Prison", "Essai", true)
	local cage = nil
	for _, c in CageService.GetCages() do
		if (sim:feet(alice) - c.Inside).Magnitude < 4 then
			cage = c
		end
	end
	sim:run(1)
	check("la porte s'ouvre", cage ~= nil and cage.Door:GetAttribute("Ouverte") == true and cage.Angle > 90)
	sim:run(Config.Cage.CloseDelay + 2)
	check("elle attend qu'elle soit sortie", cage.Door:GetAttribute("Ouverte") == true)
	sim:teleport(bob, cage.Inside + cage.Facing * 12 - Vector3.new(2, cage.Inside.Y, 0))
	sim:teleport(alice, cage.Inside + cage.Facing * 12 - Vector3.new(0, cage.Inside.Y, 0))
	sim:run(1.5)
	check("puis se referme", cage.Door:GetAttribute("Ouverte") == false)
	check("elle s'évade", alice:GetAttribute("Etat") == nil and compte("Evade") == 1, `{alice:GetAttribute("Etat")}`)
	check("l'épingle est restée dans la serrure", alice:GetAttribute("Epingles") == 0)

	-- Tout le monde en cage, une épingle en poche : la défaite attend.
	check("Bob en ramasse une", jeu:faire(bob, jeu:invite("EpingleInvite")) and bob:GetAttribute("Epingles") == 1)
	lockUp(alice)
	lockUp(bob)
	check("dernière chance", workspace_attr("Espoir") ~= nil and not CageService.IsDefeated())
	sim:use(bob, mine("SerrureInvite", bob), true)
	-- Une connexion qui hoquette livre les trois coups d'un seul bloc : ils comptent quand même.
	sim:run(2)
	for _ = 1, 3 do
		sim:send(bob, "Prison", "Essai", true)
	end
	sim:run(0.1)
	check("Bob sauve la partie", bob:GetAttribute("Etat") == nil and workspace_attr("Espoir") == nil)
	check("la partie continue", not CageService.IsDefeated())
	jeu:faire(
		bob,
		jeu:invite("PorteCage", function(p)
			return p:GetAttribute("Active")
		end)
	)
	check("il libère Alice", alice:GetAttribute("Etat") == nil)

	-- L'épingle casse : plus d'espoir, c'est la défaite.
	check("Bob en ramasse une autre", jeu:faire(bob, jeu:invite("EpingleInvite")))
	lockUp(alice)
	lockUp(bob)
	sim:use(bob, mine("SerrureInvite", bob), true)
	try(bob, { false, false, false })
	check("l'épingle casse", bob:GetAttribute("Epingles") == 0)
	check("alors c'est la défaite", CageService.IsDefeated())
	sim:run(Config.DefeatDelay + 2)
	check(
		"nouvelle partie : poches vides, épingles remises",
		alice:GetAttribute("Epingles") == 0 and #jeu:tagged("EpingleInvite") == P.Epingles
	)
end

-- ------------------------------------------------------------------- groupe électrogène
do
	local PowerService = jeu:service("PowerService")
	local G = sim:config().Generateur
	local dora = jeu:entrer("Dora")
	dora:SetAttribute("Etat", nil)
	PowerService.Cut()
	sim:run(0.5)
	local start = jeu:invite("GenerateurInvite")
	check("coupure : on peut le relancer", start ~= nil and not PowerService.IsOn())
	jeu:faire(dora, start)
	check("le QTE s'ouvre", sim:received(dora, "Generateur", "Ouvrir") ~= nil)
	sim:send(dora, "Generateur", "Tirer", true)
	for _ = 1, G.Tirages do
		sim:send(dora, "Generateur", "Tirer", true)
	end
	check("pas plus vite que la main", not PowerService.IsOn())
	check("son QTE se recale", sim:received(dora, "Generateur", "Compte") ~= nil)
	-- Une connexion qui hoquette livre les tirages d'un seul bloc : ils comptent quand même.
	sim:run(G.Intervalle * (G.Tirages + 1))
	for _ = 1, G.Tirages do
		sim:send(dora, "Generateur", "Tirer", true)
	end
	sim:run(0.1)
	check("le courant revient", PowerService.IsOn())
end

check("pas d'erreur du jeu", #sim.errors == 0, sim.errors[1])

Check.finish("Mécaniques simulées")
