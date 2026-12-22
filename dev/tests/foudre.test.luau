-- Éclairs dans le ciel (src/shared/Foudre.luau, OrageController). Lancer : lune run dev/tests/foudre.test.luau
local roblox = require("@lune/roblox")
local Check = require("./lib/check")
local load = require("./lib/load")

local Vector3 = roblox.Vector3
local Config = load("src/shared/Config.luau")
local Foudre = load("src/shared/Foudre.luau")
local check = Check.check

local O = Config.Orage
check("réglages : distance et hauteur", O.Distance[1] > 20 and O.Distance[2] >= O.Distance[1] and O.Hauteur > 50)
check("réglages : autour de l'internat, hors du bâtiment", O.Autour[1] > 110 and O.Autour[2] >= O.Autour[1])
check("réglages : pluie", O.Pluie.Portee > 10 and O.Pluie.Debit > 0 and O.Pluie.Vitesse > 0)

local base = Vector3.new(120, 0, -40)
for seed = 1, 60 do
	local segments = Foudre.bolt(base, O.Hauteur, seed * 7919)
	local n = Foudre.Segments
	check(`éclair {seed} : assez de néons prêts`, #segments <= Foudre.Max, `{#segments} / {Foudre.Max}`)
	-- Le tronc : continu, du nuage au pied.
	local linked, thin, below, far = true, false, false, false
	for i = 1, n do
		local s = segments[i]
		if i > 1 and (segments[i - 1].b - s.a).Magnitude > 1e-6 then
			linked = false
		end
	end
	for _, s in segments do
		if s.w <= 0.05 or s.w > Foudre.Largeur + 1e-6 then
			thin = true
		end
		for _, p in { s.a, s.b } do
			if p.Y < base.Y - 1e-6 then
				below = true
			end
			local flat = Vector3.new(p.X - base.X, 0, p.Z - base.Z).Magnitude
			if flat > O.Hauteur * 0.6 then
				far = true
			end
		end
	end
	local top, foot = segments[1].a, segments[n].b
	if seed <= 3 or not (linked and not thin and not below and not far) then
		check(`éclair {seed} : tronc continu`, linked)
		check(`éclair {seed} : part du nuage`, math.abs(top.Y - (base.Y + O.Hauteur)) < 1e-6)
		check(`éclair {seed} : touche le sol au pied`, (foot - base).Magnitude < 1e-6)
		check(`éclair {seed} : largeurs`, not thin)
		check(`éclair {seed} : rien sous le sol`, not below)
		check(`éclair {seed} : reste près de son pied`, not far)
	end
	local forks = #segments - n
	if forks < 3 * Foudre.Fourches[1] then
		check(`éclair {seed} : des fourches`, false, tostring(forks))
	end
end
check("même graine, même éclair", Foudre.bolt(base, 100, 42)[5].b == Foudre.bolt(base, 100, 42)[5].b)
check("autre graine, autre éclair", Foudre.bolt(base, 100, 42)[5].b ~= Foudre.bolt(base, 100, 43)[5].b)

Check.finish("Foudre")
