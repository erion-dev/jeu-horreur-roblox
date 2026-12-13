-- Réveil mécanique (src/shared/Reveil.luau). Lancer : lune run dev/tests/reveil.test.luau
local roblox = require("@lune/roblox")
local Check = require("./lib/check")
local load = require("./lib/load")

local Vector3 = roblox.Vector3
local CFrame = roblox.CFrame

local Config = load("src/shared/Config.luau")
local Reveil = load("src/shared/Reveil.luau")
local check, near = Check.check, Check.near
local R = Config.Reveil
local GRAVITY = 196.2 -- gravité de Roblox par défaut (workspace.Gravity)

check(
	"réglages cohérents",
	R.Nombre >= 1 and R.Vitesse > 0 and R.Sonnerie > 0 and R.Bruit > R.BruitChute and R.Ecrase > 0 and R.VolMax > 1
)

-- Modèle
local model = Reveil.build()
local corps = model.PrimaryPart
check("le Corps est la pièce principale", corps ~= nil and corps.Name == "Corps")
local parts, loose, colliders, heavy = 0, {}, 0, 0
local low, high = math.huge, -math.huge
for _, p in model:GetDescendants() do
	if p:IsA("BasePart") then
		parts += 1
		if p.CanCollide then
			colliders += 1
		end
		if p ~= corps then
			if not p.Massless then
				heavy += 1
			end
			local weld = p:FindFirstChildOfClass("WeldConstraint")
			if not (weld and weld.Part0 == corps and weld.Part1 == p) then
				table.insert(loose, p.Name)
			end
		end
		if p ~= corps then
			-- Hauteur réelle (boules et cylindres tournés autour de Y : Size.Y reste la hauteur).
			local c = p.CFrame.Position
			local half = p.Size.Y / 2
			low = math.min(low, c.Y - half)
			high = math.max(high, c.Y + half)
		end
	end
end
check("entre 15 et 30 pièces", parts >= 15 and parts <= 30, tostring(parts))
check("tout est soudé au Corps", #loose == 0, table.concat(loose, ", "))
check("seul le Corps touche le décor", colliders == 1, tostring(colliders))
check("les décors n'ont pas de masse", heavy == 0, tostring(heavy))
check("le Corps ne se voit pas", corps ~= nil and corps.Transparency == 1)
check("pas ancré par défaut", corps ~= nil and corps.Anchored == false)
check("ancré sur demande", Reveil.build({ Anchored = true }).PrimaryPart.Anchored == true)
near("bas des pieds = Reveil.Bottom", low, -Reveil.Bottom, 0.02)
near("hauteur totale = Reveil.Height", high - low, Reveil.Height, 0.03)
check(
	"le Corps couvre le boîtier et les pieds",
	corps ~= nil and math.abs(corps.Size.Y / 2 - Reveil.Bottom) < 1e-4 and corps.Size.X >= 0.95
)

local function find(name: string): any
	return model:FindFirstChild(name)
end
check("cadran devant (-Z), clé derrière", find("Cadran").CFrame.Position.Z < 0 and find("Cle").CFrame.Position.Z > 0)
-- 3 h 07 vu de face (depuis -Z) : la droite du cadran est vers -X.
local hours = find("AiguilleHeures").CFrame.Position
local minutes = find("AiguilleMinutes").CFrame.Position
check("aiguille des heures vers 3 h", hours.X < -0.06 and math.abs(hours.Y) < 0.03, tostring(hours))
check("aiguille des minutes vers 7 min", minutes.X < -0.05 and minutes.Y > 0.05, tostring(minutes))
local tip = find("AiguilleHeures").CFrame * Vector3.new(0, 0.12, 0)
check("l'aiguille part du centre", (tip - hours).Magnitude > 0.1 and tip.X < hours.X)
check("deux cloches en haut", #(function()
	local list = {}
	for _, p in model:GetChildren() do
		if p.Name == "Cloche" and p.CFrame.Position.Y > 0.4 then
			table.insert(list, p)
		end
	end
	return list
end)() == 2)

local small = Reveil.build({ Scale = 0.5 })
near("échelle 0,5", small.PrimaryPart.Size.Y, corps.Size.Y * 0.5, 1e-4)
near(
	"échelle 0,5 : cloche",
	small:FindFirstChild("Cloche").CFrame.Position.Y,
	find("Cloche").CFrame.Position.Y * 0.5,
	1e-4
)

-- Pose sur un meuble : les pieds sur le dessus.
local surface = CFrame.new(10, 3, -4) * CFrame.Angles(0, math.rad(30), 0)
local rest = Reveil.restOn(surface)
near("posé : pieds sur le dessus", (rest * Vector3.new(0, -Reveil.Bottom, 0)).Y, 3, 1e-6)
near("posé : même orientation", rest.LookVector:Dot(surface.LookVector), 1, 1e-6)

-- Lancer
local flat = Reveil.velocity(Vector3.new(0, 0, -1), R)
near("regard à plat : élan vers le haut", flat.Y, R.Elan, 1e-6)
near("regard à plat : vitesse", Vector3.new(flat.X, 0, flat.Z).Magnitude, R.Vitesse, 1e-6)
check(
	"regard nul : pas de NaN",
	Reveil.velocity(Vector3.zero, R).Magnitude == Reveil.velocity(Vector3.zero, R).Magnitude
)

local head = Vector3.new(0, 4.5, 0) -- œil du joueur, sol à 0
local function range(pitch: number): (number, number)
	local a = math.rad(pitch)
	local landing, t = Reveil.flight(head, Reveil.velocity(Vector3.new(0, math.sin(a), -math.cos(a)), R), GRAVITY, 0)
	return Vector3.new(landing.X, 0, landing.Z).Magnitude, t
end
local d0, t0 = range(0)
local dUp, tUp = range(25)
local dDown = range(-45)
print(
	`Portée : {math.round(d0)} studs à plat ({string.format("%.2f", t0)} s), {math.round(dUp)} vers le haut, {math.round(
		dDown
	)} vers le bas.`
)
check("à plat : 18 à 40 studs (un couloir, une pièce)", d0 >= 18 and d0 <= 40, tostring(d0))
check("vers le haut : plus loin", dUp > d0 and dUp <= 75, tostring(dUp))
check("vers le bas : à ses pieds", dDown < 10, tostring(dDown))
check("vol plus court que VolMax", tUp < R.VolMax, tostring(tUp))
local apex = head.Y + (R.Elan + R.Vitesse * math.sin(math.rad(25))) ^ 2 / (2 * GRAVITY)
check("vers le haut : passe sous un plafond de 12", apex < 12.5, tostring(apex))

-- Tremblement de la sonnerie
local biggest, turn = 0, 0
for i = 0, 200 do
	local cf = Reveil.shake(i / 200)
	biggest = math.max(biggest, cf.Position.Magnitude)
	local _, _, z = cf:ToOrientation()
	turn = math.max(turn, math.abs(z))
end
check("tremble peu (déplacement)", biggest > 0.005 and biggest < 0.06, tostring(biggest))
check("tremble peu (rotation)", turn > 0.01 and turn < 0.12, tostring(turn))
near("au départ : presque immobile", Reveil.shake(0).Position.Magnitude, 0, 0.001)

Check.finish("Réveil")
