-- Extincteurs (src/shared/Extincteur.luau). Lancer : lune run dev/tests/extincteur.test.luau
local roblox = require("@lune/roblox")
local Check = require("./lib/check")
local load = require("./lib/load")

local Vector3 = roblox.Vector3
local Config = load("src/shared/Config.luau")
local Extincteur = load("src/shared/Extincteur.luau")
local check = Check.check
local E = Config.Extincteur

-- Le jet : un cône devant soi, à portée.
local eye, look = Vector3.new(0, 5, 0), Vector3.new(0, 0, -1)
local function hit(x, y, z)
	return Extincteur.hit(eye, look, Vector3.new(x, y, z), E.Portee, E.Angle)
end
check("devant : touché", hit(0, 5, -8))
check("un peu de côté : touché", hit(2, 5, -8))
check("sur le côté : manqué", not hit(8, 5, -5))
check("derrière : manqué", not hit(0, 5, 8))
check("trop loin : manqué", not hit(0, 5, -(E.Portee + 1)))
check("à bout portant, même de travers : touché", hit(2, 5, 0.5))

-- Le nuage : il cache ce qui est derrière et dedans, le temps de sa durée.
local clouds = { { Position = Vector3.new(0, 5, -10), Radius = 6, Ends = 7 } }
local function hidden(from, to, now)
	return Extincteur.blocked(clouds, from, to, now or 0)
end
check("à travers le nuage : caché", hidden(eye, Vector3.new(0, 4, -20)))
check("dans le nuage : caché", hidden(eye, Vector3.new(1, 4, -10)))
check("à côté du nuage : visible", not hidden(eye, Vector3.new(15, 5, -10)))
check("devant le nuage : visible", not hidden(eye, Vector3.new(0, 5, -3)))
check("nuage dissipé : visible", not hidden(eye, Vector3.new(0, 4, -20), 8))
check("sans nuage : visible", not Extincteur.blocked({}, eye, Vector3.new(0, 4, -20), 0))

-- Le modèle : dans sa boîte, tout soudé, rien ne touche.
local model = Extincteur.build({})
local body = model.PrimaryPart
check("pièce principale", body ~= nil and body.Name == "Corps" and body.Transparency == 1)
local pieces, welds, loose, outside = 0, 0, nil, nil
for _, part in model:GetChildren() do
	if part:IsA("BasePart") and part ~= body then
		pieces += 1
		if part.CanCollide or part.CanQuery or not part.Massless then
			loose = part.Name
		end
		local p = part.CFrame.Position
		local s = Extincteur.Size / 2
		if math.abs(p.X) > s.X + 0.1 or math.abs(p.Y) > s.Y + 0.05 or math.abs(p.Z) > s.Z then
			outside = part.Name
		end
		if part:FindFirstChildOfClass("WeldConstraint") then
			welds += 1
		end
	end
end
check("modèle détaillé", pieces >= 15, tostring(pieces))
check("pièces soudées", welds == pieces, `{welds} / {pieces}`)
check("rien ne touche", loose == nil, loose)
check("dans sa boîte", outside == nil, outside)
local small = Extincteur.build({ Scale = 0.5, Anchored = true })
check("à l'échelle", math.abs(small.PrimaryPart.Size.Y - Extincteur.Size.Y / 2) < 1e-4)
check("ancré : pas de soudure", small:FindFirstChildWhichIsA("WeldConstraint", true) == nil)

-- Réglages : assez long pour s'enfuir, pas assez pour gagner la partie.
check("aveuglé assez longtemps", E.Aveugle >= 4 and E.Aveugle <= 8)
check("la portée ne dépasse pas sa vue", E.Portee < Config.Moui.SightRange / 2)
check("il reste moins rapide qu'un sprint", Config.Moui.Speeds.Poursuite * E.Rage < Config.SprintSpeed)

Check.finish("Extincteurs")
