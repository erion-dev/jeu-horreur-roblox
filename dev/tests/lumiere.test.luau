--[[
	Tests de Shared/Lumiere (étalonnage par lieu, rebond de la lampe, accoutumance au noir).
	  lune run dev/tests/lumiere.test.luau
]]

local process = require("@lune/process")
local load = require("./lib/load")

local Lumiere = load("src/shared/Lumiere.luau")
local Config = load("src/shared/Config.luau")

local failures, count = 0, 0
local function check(name: string, ok: boolean, detail: any?)
	count += 1
	if not ok then
		failures += 1
		print(`ÉCHEC : {name} {detail or ""}`)
	end
end

local moods = Config.Rendu.Ambiances
local function place(y: number, lobby: boolean): string?
	local _, name = Lumiere.mood(moods, y, lobby)
	return name
end
-- Yeux du joueur debout (4,5) et accroupi (2) à chaque étage.
for _, eye in { 2, 4.5 } do
	check("cave", place(-13 + eye, false) == "Cave", place(-13 + eye, false))
	check("rez-de-chaussée", place(eye, false) == "Rez", place(eye, false))
	check("étage", place(13 + eye, false) == "Etage", place(13 + eye, false))
	check("grenier", place(26 + eye, false) == "Grenier", place(26 + eye, false))
	check("parloir", place(eye, true) == "Parloir", place(eye, true))
end
for name, mood in moods do
	check(`{name} : pas de blanc délavé`, math.abs(mood.Brightness) <= 0.05 and math.abs(mood.Contrast) <= 0.2)
	check(`{name} : teinte discrète`, math.min(mood.Tint.R, mood.Tint.G, mood.Tint.B) >= 0.8)
end

local a, b = moods.Rez, moods.Cave
check("glisse : départ", Lumiere.toward(a, b, 0).Saturation == a.Saturation)
check("glisse : arrivée", math.abs(Lumiere.toward(a, b, 1).Contrast - b.Contrast) < 1e-6)
check("glisse : jamais au-delà", math.abs(Lumiere.toward(a, b, 5).Contrast - b.Contrast) < 1e-6)

for _, height in { 320, 390, 720, 1080, 1440, 2160, 4320 } do
	local k = Lumiere.texel(height)
	check(`trame : agrandissement entier à {height}`, k >= 1 and k == math.floor(k), k)
end
check("trame : 1 à 1 en Full HD", Lumiere.texel(1080) == 1 and Lumiere.texel(720) == 1)
check("trame : doublée en 4K", Lumiere.texel(2160) == 2)

-- Bande de parasites : traverse tout l'écran, puis se cache le temps de la pause.
local B = Config.Rendu.Bande
for danger = 0, 1 do
	local phase, shown, hidden, first, last = 0, 0, 0, nil, nil
	local previous = -math.huge
	repeat
		local top
		phase, top = Lumiere.band(phase, 1 / 60, danger, B)
		if top and hidden == 0 then
			check("bande : descend toujours", phase < 1 / 60 or top > previous, top)
			first, last, previous = first or top, top, top
			shown += 1 / 60
		elseif not top then
			hidden += 1 / 60
		end
	until hidden > 0 and top
	check(`bande : part d'au-dessus (danger {danger})`, first < -B.Haut + 0.05, first)
	check(`bande : sort par le bas (danger {danger})`, last > 0.95, last)
	check(`bande : durée (danger {danger})`, math.abs(shown - B.Traverse[danger + 1]) < 0.1, shown)
	check(`bande : pause (danger {danger})`, math.abs(hidden - B.Pause[danger + 1]) < 0.1, hidden)
end
check("bande : discrète au calme", B.Calme >= 0.9 and B.Danger < B.Calme)

local R = Config.Flashlight.Range
check("rebond : rien au bout", Lumiere.bounce(R, R) == 0 and Lumiere.bounce(R + 5, R) == 0)
check("rebond : plus fort de près", Lumiere.bounce(5, R) > Lumiere.bounce(20, R))
check("rebond : le nez au mur n'éblouit pas", Lumiere.bounce(0.5, R) < Lumiere.bounce(5, R))
for d = 0, R do
	local v = Lumiere.bounce(d, R)
	check(`rebond entre 0 et 1 à {d}`, v >= 0 and v <= 1, v)
end

local eyes = Config.Rendu.Yeux
local level = 0
for _ = 1, 60 * eyes.Lente do
	level = Lumiere.eyes(level, 1 / 60, true, eyes)
end
check("yeux : habitués", level > 0.99, level)
for _ = 1, 60 * eyes.Vite + 1 do
	level = Lumiere.eyes(level, 1 / 60, false, eyes)
end
check("yeux : éblouis", level < 0.01, level)

print(`Lumière : {count - failures} réussis, {failures} échoués.`)
process.exit(if failures > 0 then 1 else 0)
