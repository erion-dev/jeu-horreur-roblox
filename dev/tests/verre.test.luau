-- Bouts de verre (src/shared/Eclats.luau, VerreService). Lancer : lune run dev/tests/verre.test.luau
local roblox = require("@lune/roblox")
local Check = require("./lib/check")
local load = require("./lib/load")

local CFrame = roblox.CFrame
local Instance = roblox.Instance
local Vector3 = roblox.Vector3
local Config = load("src/shared/Config.luau")
local Eclats = load("src/shared/Eclats.luau")
local check = Check.check

local V = Config.Verre
check("verre actif, au moins 1 bande", V.Actif and V.Nombre >= 1)
check("écart entre deux bandes", V.Ecart >= 10)
check("le verre fait du bruit, moins accroupi", Config.Sol.Verre.Accroupi < Config.Sol.Verre.Marche)

-- Une bande en travers d'un couloir (le long de X, puis de Z) : tout reste dans la bande,
-- au ras du sol, et rien ne touche.
for _, case in { { "X", CFrame.new(10, 13, -24) }, { "Z", CFrame.new(-78, 0, 0) * CFrame.Angles(0, math.pi / 2, 0) } } do
	local cf = case[2]
	local model = Instance.new("Model")
	local n = Eclats.build(model, cf, 10.4, 3, 12345)
	local parts = model:GetChildren()
	check(`bande {case[1]} : des éclats`, n == #parts and n >= 40, tostring(n))
	local outside, high, solid, wedges = 0, 0, 0, 0
	for _, p in parts do
		local q = cf:PointToObjectSpace(p.CFrame.Position)
		if math.abs(q.X) > 10.4 / 2 + 0.6 or math.abs(q.Z) > 3 / 2 + 1 then
			outside += 1
		end
		if q.Y < 0 or q.Y > 0.4 then
			high += 1
		end
		if p.CanCollide or p.CanTouch or p.CanQuery then
			solid += 1
		end
		if p.ClassName == "WedgePart" then
			wedges += 1
		end
	end
	check(`bande {case[1]} : dans la bande`, outside == 0, tostring(outside))
	check(`bande {case[1]} : au ras du sol`, high == 0, tostring(high))
	check(`bande {case[1]} : rien ne touche`, solid == 0, tostring(solid))
	check(`bande {case[1]} : éclats de vitre triangulaires`, wedges >= 30, tostring(wedges))
	check(`bande {case[1]} : bouteilles cassées`, model:FindFirstChild("Goulot") ~= nil)
end

-- Même graine : mêmes éclats ; autre graine : autres éclats.
local a, b, c = Instance.new("Model"), Instance.new("Model"), Instance.new("Model")
Eclats.build(a, CFrame.new(), 10, 3, 7)
Eclats.build(b, CFrame.new(), 10, 3, 7)
Eclats.build(c, CFrame.new(), 10, 3, 8)
local same = #a:GetChildren() == #b:GetChildren()
for i, p in a:GetChildren() do
	local o = b:GetChildren()[i]
	if not o or (o.CFrame.Position - p.CFrame.Position).Magnitude > 1e-6 then
		same = false
	end
end
check("même graine : mêmes éclats", same)
check(
	"autre graine : autres éclats",
	(a:GetChildren()[1].CFrame.Position - c:GetChildren()[1].CFrame.Position).Magnitude > 1e-4
)
check("vecteurs", Vector3.new(1, 0, 0).X == 1)

Check.finish("Verre")
