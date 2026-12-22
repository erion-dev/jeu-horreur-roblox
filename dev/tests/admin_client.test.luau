--[[
	Panneau d'administration vu par le joueur (AdminController, Ui/AdminView) : le créateur
	l'ouvre avec [P], choisit un joueur, un onglet, clique ; un joueur ordinaire ne voit rien.
	  lune run dev/tests/admin_client.test.luau
]]

local Check = require("./lib/check")
local Partie = require("./lib/partie")
local check = Check.check
local KeyCode = require("@lune/roblox").Enum.KeyCode

-- Le créateur (1001), sur le serveur de son groupe.
do
	local jeu = Partie.new({ client = true, studio = false, creator = 1001, privateServer = "groupe" })
	local sim = jeu.sim
	local moi, bob = jeu:entrer("Moi", "Bob")
	sim:run(1.5)
	local gui = moi.PlayerGui:FindFirstChild("Administration")
	check("j'ai le panneau", gui ~= nil)
	local panneau, bouton = gui.Panneau, gui.Admin
	local function onglet(key: string): any
		return panneau.Onglets:FindFirstChild(key)
	end
	local function case(nom: string): any
		for _, c in panneau.Boutons:GetChildren() do
			if c:IsA("TextButton") and c.Visible and c.Nom.Text == nom then
				return c
			end
		end
		return nil
	end
	local function cliquer(button: any): boolean
		local ok = button ~= nil and sim:click(button)
		sim:run(0.5)
		return ok
	end
	local function resultat(): string
		return panneau.Resultat.Text
	end

	check("le bouton ADMIN se voit", bouton.Visible and not panneau.Visible)
	sim:press(KeyCode.P)
	sim:release(KeyCode.P)
	check("[P] ouvre", panneau.Visible and not bouton.Visible)
	check("la souris est libre", panneau.Fermer.Modal)
	check("j'ai les 9 fournitures", case("Passe-partout") ~= nil and case("Plan de l'internat") ~= nil)
	check("un clic en donne une", cliquer(case("Passe-partout")))
	check("en stock", case("Passe-partout").Detail.Text == "En stock : 1", case("Passe-partout").Detail.Text)
	check("le résultat s'écrit", string.find(resultat(), "toi", 1, true) ~= nil, resultat())

	check("je choisis Bob", cliquer(panneau.Pour.Autre))
	check("un clic pour Bob", cliquer(case("Passe-partout")))
	check("c'est lui qui le reçoit", string.find(bob:GetAttribute("Stock") or "", "PassePartout=1", 1, true) ~= nil)
	check("pas moi", string.find(moi:GetAttribute("Stock"), "PassePartout=1", 1, true) ~= nil)

	-- En partie : [R] change d'onglet, l'extincteur arrive dans ma main.
	check("la partie commence", jeu:commencer({ moi, bob }))
	check("le panneau reste ouvert", panneau.Visible)
	sim:press(KeyCode.R)
	sim:release(KeyCode.R)
	sim:run(0.3)
	check("[R] : onglet suivant", case("Extincteur") ~= nil)
	cliquer(panneau.Pour.Moi)
	cliquer(case("Extincteur"))
	check("extincteur en main", moi:GetAttribute("ExtincteurEnMain") == true, resultat())
	check("la case le dit", case("Extincteur").Detail.Text == "En main")
	check("devant la caméra aussi", sim.workspace.CurrentCamera:FindFirstChild("ExtincteurTenu", true) ~= nil)
	check("partie de test annoncée", string.find(panneau.Test.Text, "Partie de test", 1, true) ~= nil)
	cliquer(onglet("Moui"))
	check("plus de choix du joueur", not panneau.Pour.Visible and panneau.TouteLaPartie.Visible)
	cliquer(case("Figer Moui"))
	check("Moui figé", jeu.moui:GetAttribute("Fige") == true and resultat() == "Moui est figé.", resultat())
	cliquer(onglet("Lieux"))
	cliquer(case("Chapelle"))
	check("j'arrive à la chapelle", math.abs(sim:feet(moi).Y - 13) < 1, tostring(sim:feet(moi)))

	-- Bob s'en va pendant qu'il est choisi : on ne vise personne d'autre à sa place.
	cliquer(panneau.Pour.Autre)
	sim:leave(bob)
	sim:run(0.5)
	check("plus d'autre joueur à choisir", not panneau.Pour.Autre.Visible)

	cliquer(panneau.Fermer)
	check("fermé", not panneau.Visible and bouton.Visible)
	check("un toucher sur ADMIN l'ouvre", cliquer(bouton) and panneau.Visible)
	check("pas d'erreur du jeu", #sim.errors == 0, sim.errors[1])
end

-- Un joueur ordinaire.
do
	local jeu = Partie.new({ client = true, studio = false, creator = 5, privateServer = "groupe" })
	local sim = jeu.sim
	local moi = jeu:entrer("Moi")
	sim:run(2)
	sim:press(KeyCode.P)
	sim:release(KeyCode.P)
	sim:run(0.3)
	check("un joueur ordinaire n'a pas de panneau", moi.PlayerGui:FindFirstChild("Administration") == nil)
	check("pas d'erreur chez lui", #sim.errors == 0, sim.errors[1])
end

Check.finish("Panneau d'administration (joueur)")
