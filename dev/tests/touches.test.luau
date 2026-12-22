--[[
	Les vraies touches, avec le défaut du vrai Roblox : une invite affichée garde sa touche pour
	elle (src/client/Touches, simulateur : `sim:press`). Le joueur joue tout au clavier : lire
	une page, se cacher à côté d'une porte, crocheter sa cage et en sortir en marchant, regarder
	un coéquipier.
	  lune run dev/tests/touches.test.luau
]]

local Check = require("./lib/check")
local Partie = require("./lib/partie")
local check = Check.check
local roblox = require("@lune/roblox")
local Enum = roblox.Enum
local KeyCode = Enum.KeyCode
local Vector3 = roblox.Vector3

local jeu = Partie.new({
	client = true,
	avant = function(_, Config)
		Config.Boutique.Actif = false
	end,
})
local sim = jeu.sim
local moi, bob = jeu:entrer("Moi", "Bob")
check("la partie commence", jeu:commencer({ moi, bob }))
local Config = sim:config()
local MouiService = jeu:service("MouiService")
local PrisonService = jeu:service("PrisonService")
local CageService = jeu:service("CageService")
local invites = sim.service("ProximityPromptService")
local gui = moi.PlayerGui
MouiService.Calm(3600)
sim:run(1.5) -- (fin de la cinématique chez moi : les invites reviennent)

local function appuyer(key: any, duree: number?): string?
	local qui = sim:press(key)
	sim:run(duree or 0.1)
	sim:release(key)
	sim:run(0.1)
	return qui
end
-- Les invites sur E que je vois d'ici (sans celle donnée).
local function visibles(sauf: any?): number
	local root = sim:root(moi)
	local n = 0
	for _, prompt in sim.prompts do
		if prompt ~= sauf and prompt.Enabled and prompt.Parent and prompt:IsDescendantOf(sim.workspace) then
			if (jeu:lieu(prompt) - root.Position).Magnitude <= prompt.MaxActivationDistance then
				n += if prompt.KeyboardKeyCode == KeyCode.E then 1 else 0
			end
		end
	end
	return n
end

-- Le simulateur a bien le défaut de Roblox : sans rien d'ouvert, l'invite prend la touche.
local page = jeu:invite("PageInvite")
jeu:approcher(moi, page)
sim:run(0.2)
local CAS = sim.service("ContextActionService")
local recu = 0
CAS:BindActionAtPriority("Temoin", function(_, etat)
	recu += if etat == Enum.UserInputState.Begin then 1 else 0
	return Enum.ContextActionResult.Sink
end, false, 9000, KeyCode.E)
local qui = appuyer(KeyCode.E, page.HoldDuration + 0.1)
CAS:UnbindAction("Temoin")
check("une invite visible garde E, même contre une action prioritaire", recu == 0 and qui ~= nil, `{qui} {recu}`)

-- Une page : E la lit, E la ferme (et ne la rouvre pas).
sim:run(0.5)
local feuille = gui:FindFirstChild("Page")
check("E ouvre la page", feuille ~= nil and feuille.Enabled)
check("les invites s'effacent pendant la lecture", invites.Enabled == false)
check("E la ferme", feuille ~= nil and appuyer(KeyCode.E) == "PageFermer" and not feuille.Enabled)
sim:run(1)
check("elle reste fermée, les invites reviennent", feuille ~= nil and not feuille.Enabled and invites.Enabled ~= false)

-- Cachettes : E pour en sortir, même quand une autre invite est à portée.
do
	local essais, sorties, genees = 0, 0, 0
	-- (celles qui ont une autre invite tout près)
	local function voisine(prompt: any): boolean
		for _, other in sim.prompts do
			if
				other ~= prompt
				and other.KeyboardKeyCode == KeyCode.E
				and not other:HasTag("EntreeCachette")
				and other.Enabled
				and other:IsDescendantOf(sim.workspace)
				and (jeu:lieu(other) - jeu:lieu(prompt)).Magnitude < other.MaxActivationDistance
			then
				return true
			end
		end
		return false
	end
	for _, prompt in jeu:tagged("EntreeCachette") do
		if essais >= 4 then
			break
		elseif prompt:GetAttribute("Occupe") or prompt:GetAttribute("Ferme") or not voisine(prompt) then
			continue
		end
		jeu:faire(moi, prompt)
		sim:run(0.4)
		if moi:GetAttribute("Cache") == nil then
			continue
		end
		essais += 1
		genees += if visibles(prompt) > 0 then 1 else 0
		sim:run(0.8)
		appuyer(KeyCode.E, 0.1)
		sim:run(0.8)
		if moi:GetAttribute("Cache") == nil then
			sorties += 1
		else
			sim:send(moi, "Cachette", "Sortir")
			sim:run(1)
		end
	end
	check(
		`{essais} cachettes ({genees} avec une autre invite à portée) : E en sort toujours`,
		essais > 0 and genees > 0 and sorties == essais,
		`{sorties} sur {essais}`
	)
end

-- En cage.
local camera = sim.workspace.CurrentCamera
local function regarde(): boolean
	return camera:GetAttribute("Spectateur") == true
end
local function maCage(): any
	for _, cage in CageService.GetCages() do
		if cage.Prisoner == moi then
			return cage
		end
	end
	return nil
end
local ecran = gui:FindFirstChild("Serrure")
local aiguille = ecran:FindFirstChild("Aiguille", true)
local zone = ecran:FindFirstChild("Zone", true)
local function pousser(appui: () -> any): any
	local qui = nil
	sim:untilTrue(8, function()
		if math.abs(aiguille.Position.X.Scale - zone.Position.X.Scale) < zone.Size.X.Scale * 0.3 then
			qui = appui()
			return true
		end
		return false
	end)
	sim:run(0.1)
	return qui
end
local function parE(): any
	local qui = sim:press(KeyCode.E)
	sim:step(1 / 60)
	sim:release(KeyCode.E)
	return qui
end
local function parClic(): any
	local qui = sim:press(Enum.UserInputType.MouseButton1)
	sim:step(1 / 60)
	sim:release(Enum.UserInputType.MouseButton1)
	return qui
end

check("me voilà en cage", jeu:attraper(moi) and jeu:enCage(moi))
MouiService.Calm(3600)
sim:run(Config.Spectateur.Delai + 1)
check("sans épingle, je regarde Bob", regarde())
appuyer(KeyCode.V)
check("V me ramène à moi", not regarde())
appuyer(KeyCode.V)
check("V : je le regarde de nouveau", regarde())
appuyer(KeyCode.E, 0.5)
check("sans épingle, E ne crochète rien", not ecran.Enabled)

check("une épingle", PrisonService.Give(moi))
sim:run(0.3)
appuyer(KeyCode.E, 0.5)
check("E ouvre l'épreuve de la serrure", ecran.Enabled)
check("et je reviens à ma propre vue", not regarde())
check("l'invite « Crocheter » s'efface", invites.Enabled == false)
local cage = maCage()
check("premier coup : E arrive à l'épreuve", pousser(parE) == "SerrureAgir")
-- Même si une invite restait affichée, l'appui compte (et une seule fois).
invites.Enabled = true
local prise = pousser(parE)
check(
	"deuxième coup, invite revenue : E compte quand même",
	string.find(prise or "", "Invite") ~= nil,
	tostring(prise)
)
check("toujours en cage après deux coups", moi:GetAttribute("Etat") == "Prisonnier")
invites.Enabled = false
check("troisième coup, au clic", pousser(parClic) == "SerrureAgir")
sim:run(0.7)
check("je suis libre", moi:GetAttribute("Etat") == nil, tostring(moi:GetAttribute("Etat")))
check("l'épreuve est fermée", not ecran.Enabled)
check("la porte est grande ouverte", cage.Angle == 100 and cage.Door:GetAttribute("Ouverte") == true, `{cage.Angle}`)

-- Le passage est vraiment libre : une boîte de la carrure d'un joueur, de la cage au dehors.
do
	local libre, contre = true, ""
	local params = { __type = "OverlapParams", FilterDescendantsInstances = { moi.Character } } :: any
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true
	local side = Vector3.new(-cage.Facing.Z, 0, cage.Facing.X)
	local out = cage.Drop - cage.Inside
	local x = Vector3.new(out.X, 0, out.Z):Dot(side) -- la porte est décalée d'un côté de la cage
	for z = 0, 6, 0.5 do
		local at = cage.Inside + side * x + cage.Facing * z + Vector3.new(0, 3, 0)
		local cf = roblox.CFrame.fromMatrix(at, side, Vector3.yAxis)
		for _, part in sim.workspace:GetPartBoundsInBox(cf, Vector3.new(2.1, 4, 1.2), params) do
			libre, contre = false, `{part:GetFullName()} à {z}`
		end
	end
	check("la porte laisse passer un joueur", libre, contre)
end
-- Et j'en sors à pied : dans l'axe de la porte, puis tout droit.
do
	local side = Vector3.new(-cage.Facing.Z, 0, cage.Facing.X)
	local out = cage.Drop - cage.Inside
	local x = Vector3.new(out.X, 0, out.Z):Dot(side)
	sim:walk(moi, cage.Inside + side * (x + (if x > 0 then 0.9 else -0.9)), 8)
	sim:run(1.5)
	sim:walk(moi, cage.Inside + side * x + cage.Facing * 9, 10)
	sim:run(3)
	local d = sim:feet(moi) - cage.Inside
	check("je sors de la cage à pied", d:Dot(cage.Facing) > 5, `{d}`)
end
sim:run(Config.Cage.CloseDelay + 2)
check("la porte se referme derrière moi", cage.Angle == 0 and #cage.DoorSolid > 0)
local solide = true
for _, part in cage.DoorSolid do
	solide = solide and (part.Parent == nil or part.CanCollide)
end
check("fermée, elle arrête de nouveau", solide)

-- Repris avec une épingle en poche : ma vue ne part pas chez Bob.
check("une autre épingle", PrisonService.Give(moi))
MouiService.Spare(moi, 0)
check("repris", jeu:attraper(moi) and jeu:enCage(moi))
MouiService.Calm(3600)
sim:run(Config.Spectateur.Delai + 1.5)
check("avec une épingle, je garde ma vue", not regarde())

check("pas d'erreur du jeu", #sim.errors == 0, sim.errors[1])
Check.finish("Touches")
