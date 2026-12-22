--[[
	Le vrai client et le vrai serveur ensemble dans le simulateur (dev/tests/lib/moteur.luau) :
	les nouvelles mécaniques vues par le joueur (extincteur en main, épreuve de la serrure).
	  lune run dev/tests/client.test.luau
]]

local Check = require("./lib/check")
local Partie = require("./lib/partie")
local check = Check.check
local KeyCode = require("@lune/roblox").Enum.KeyCode

local jeu = Partie.new({
	client = true,
	avant = function(_, Config)
		Config.Boutique.Actif = false
	end,
})
local sim = jeu.sim
local moi, bob = jeu:entrer("Moi", "Bob")
check("la partie commence", jeu:commencer({ moi, bob }))
local MouiService = jeu:service("MouiService")
local Config = sim:config()
local gui = moi.PlayerGui

-- Extincteur : en main, puis vidé avec la gâchette.
check("je décroche un extincteur", jeu:faire(moi, jeu:invite("ExtincteurInvite")))
sim:run(1)
check("il est devant moi", sim.workspace.CurrentCamera:FindFirstChild("ExtincteurTenu", true) ~= nil)
sim:press(KeyCode.ButtonR2)
sim:run(0.3)
sim:release(KeyCode.ButtonR2)
sim:run(1)
check("vidé", not moi:GetAttribute("ExtincteurEnMain"))

-- Épingle, cage, serrure.
check("je ramasse une épingle", jeu:faire(moi, jeu:invite("EpingleInvite")) and moi:GetAttribute("Epingles") == 1)
check("Moui me prend", jeu:attraper(moi) and jeu:enCage(moi))
MouiService.Calm(3600)
sim:run(2)
local function mine(tag: string): any
	return jeu:invite(tag, function(p)
		return p:GetAttribute("Prisonnier") == moi.UserId
	end)
end
local serrure, barreaux = mine("SerrureInvite"), mine("BarreauxInvite")
check("les invites de ma cage s'allument", serrure.Enabled and barreaux.Enabled)
local autres = 0
for _, tag in { "SerrureInvite", "BarreauxInvite" } do
	for _, prompt in jeu:tagged(tag) do
		if prompt.Enabled and prompt ~= serrure and prompt ~= barreaux then
			autres += 1
		end
	end
end
check("pas celles des autres cages", autres == 0, tostring(autres))
sim:use(moi, barreaux, true)
sim:run(0.3)
check("barreaux : il faut attendre", barreaux:GetAttribute("Bloque") == true)
sim:use(moi, serrure, true)
sim:run(0.2)
local ecran = gui:FindFirstChild("Serrure")
check("l'épreuve de la serrure s'affiche", ecran ~= nil and ecran.Enabled)
local aiguille = ecran:FindFirstChild("Aiguille", true)
local zone = ecran:FindFirstChild("Zone", true)
local function pousser(): boolean
	-- Appuie quand l'aiguille est dans le vert, comme un joueur.
	return sim:untilTrue(6, function()
		if math.abs(aiguille.Position.X.Scale - zone.Position.X.Scale) < zone.Size.X.Scale * 0.3 then
			sim:press(KeyCode.E)
			sim:step(1 / 60)
			sim:release(KeyCode.E)
			return true
		end
		return false
	end)
end
-- Le serveur refuse un coup (ici : il exige 4 s entre deux) : l'épreuve se recale sur son compte et
-- continue, au lieu de rester sur « La serrure cède ! » devant une cage fermée.
local intervalle = Config.Prison.Intervalle
Config.Prison.Intervalle = 4
pousser()
pousser()
sim:run(0.2)
check("coup refusé : l'épreuve continue", ecran.Enabled and moi:GetAttribute("Etat") == "Prisonnier")
Config.Prison.Intervalle = intervalle
sim:run(4)
-- Puis il enchaîne, aussi vite que l'aiguille le permet.
local coups = 0
while moi:GetAttribute("Etat") == "Prisonnier" and coups < 5 do
	coups += 1
	pousser()
	sim:step(1 / 60)
end
check("deux coups de plus ont suffi", coups == 2, tostring(coups))
check("je me suis évadé", moi:GetAttribute("Etat") == nil, `{moi:GetAttribute("Etat")}`)
check("l'épreuve se ferme", not ecran.Enabled)

-- Signaux d'équipe : G montre l'endroit que je regarde, Bob me montre un endroit.
do
	local BulletinService = jeu:service("BulletinService")
	sim:press(KeyCode.G)
	sim:release(KeyCode.G)
	sim:run(0.3)
	check("G : signal envoyé", BulletinService.Facts(moi).Signal == 1, tostring(BulletinService.Facts(moi).Signal))
	local function panneaux(): number
		local n = 0
		for _, g in gui:GetChildren() do
			if g.Name == "Signal" and g.Enabled then
				n += 1
			end
		end
		return n
	end
	check("mon signal est à l'écran", panneaux() == 1, tostring(panneaux()))
	sim:send(bob, "Signal", "Ici", bob.Character.Head.Position + require("@lune/roblox").Vector3.new(0, 0, 3))
	sim:run(0.3)
	check("celui de Bob aussi", panneaux() == 2, tostring(panneaux()))
	sim:run(sim:config().Signal.Duree + 0.5)
	check("ils disparaissent", panneaux() == 0, tostring(panneaux()))
end

-- Coffre du directeur : le cadran au clavier.
do
	local coffre = jeu:invite("CoffreInvite")
	local cadran = gui:FindFirstChild("Coffre")
	jeu:faire(moi, coffre)
	sim:run(0.3)
	check("le cadran s'ouvre", cadran.Enabled)
	for _, touche in { KeyCode.Four, KeyCode.Zero, KeyCode.Up } do
		sim:press(touche)
		sim:release(touche)
	end
	local function roue(i: number): string
		return cadran:FindFirstChild("Roue" .. i, true).Chiffre.Text
	end
	check("chiffres composés", roue(1) == "4" and roue(2) == "0" and roue(3) == "1", roue(1) .. roue(2) .. roue(3))
	sim:press(KeyCode.E)
	sim:release(KeyCode.E)
	sim:run(0.3)
	local message = cadran:FindFirstChild("Message", true).Text
	check("mauvais code", string.find(message, "grince") ~= nil, message)
	sim:press(KeyCode.Backspace)
	sim:release(KeyCode.Backspace)
	check("retour le ferme", not cadran.Enabled)
end

-- Fin de partie : le bulletin s'ouvre au parloir, puis se ferme.
local BulletinService = jeu:service("BulletinService")
BulletinService.Count(moi, "Provision", 3)
MouiService.Calm(3600)
check("Bob est pris", jeu:attraper(bob) and jeu:enCage(bob))
check("moi aussi", jeu:attraper(moi) and jeu:enCage(moi))
local feuille = gui:FindFirstChild("Bulletin")
check(
	"le bulletin s'ouvre après l'écran de fin",
	sim:untilTrue(25, function()
		return feuille.Enabled
	end)
)
sim:run(2)
check("mes notes sont écrites", string.find(feuille:FindFirstChild("Ligne4", true).Valeur.Text, "/ 20") ~= nil)
check("la mention est tamponnée", feuille:FindFirstChild("Cachet", true).Visible)
sim:press(KeyCode.E)
sim:release(KeyCode.E)
check("[E] le ferme", not feuille.Enabled)

check("pas d'erreur du jeu", #sim.errors == 0, sim.errors[1])
Check.finish("Client simulé")
