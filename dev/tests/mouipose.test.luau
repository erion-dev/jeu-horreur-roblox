--[[
	Poses de Moui (src/shared/MouiPose.luau) : lune run dev/tests/mouipose.test.luau [poses.json]
	Avec un chemin en argument, exporte quelques poses pour tools/rig_moui.py --poses.
]]

local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")
local Check = require("./lib/check")
local load = require("./lib/load")

local MouiPose = load("src/shared/MouiPose.luau")
local check = Check.check

local function params(over)
	local p = { phase = 0, walk = 0, run = 0, reach = 0, roar = 0, look = 0, time = 0 }
	for k, v in over do
		p[k] = v
	end
	return p
end

local POSES = {
	repos = params({}),
	marche_a = params({ phase = math.pi / 2, walk = 1 }),
	marche_b = params({ phase = 3 * math.pi / 2, walk = 1 }),
	course = params({ phase = math.pi / 2, walk = 1, run = 1, reach = 1 }),
	cri = params({ roar = 1 }),
	fouille = params({ look = 1, time = 2 }),
}

local function finite(n: number): boolean
	return n == n and math.abs(n) < 10
end

local exported = {}
for name, p in POSES do
	local pose = MouiPose.compute(p)
	exported[name] = pose
	for _, bone in MouiPose.Bones do
		local b = pose[bone]
		check(`{name} : os {bone} présent`, b ~= nil)
		if b then
			local ok = finite(b.r[1]) and finite(b.r[2]) and finite(b.r[3])
			check(`{name} : {bone} sans NaN`, ok)
		end
	end
end

-- Au repos : jambes droites, bras simplement redescendus, symétriques.
local rest = exported.repos
check("repos : cuisses droites", rest.CuisseG.r[1] == 0 and rest.CuisseD.r[1] == 0)
check("repos : bras redescendus", math.abs(rest.BrasG.r[3] - MouiPose.ArmsDown) < 1e-9)
check("repos : bras symétriques", math.abs(rest.BrasG.r[3] + rest.BrasD.r[3]) < 1e-9)
-- En marche : les jambes balancent à l'opposé, chaque bras à l'opposé de sa jambe.
local a = exported.marche_a
check("marche : jambes opposées", a.CuisseG.r[1] > 0 and a.CuisseD.r[1] < 0)
check("marche : bras opposé à la jambe", a.BrasG.r[1] < 0 and a.BrasD.r[1] > 0)
check("marche : genoux pliés vers l'arrière", a.JambeG.r[1] <= 0 and a.JambeD.r[1] <= 0)
-- En courant : bras tendus vers l'avant.
check("course : bras tendus", exported.course.BrasG.r[1] > math.rad(50))
-- Phase : avance avec la vitesse, reste entre 0 et 2π.
local phase = MouiPose.advance(0, 1, MouiPose.Stride.Walk, 0)
check("phase : un cycle par longueur de pas", math.abs(phase) < 1e-6 or math.abs(phase - 2 * math.pi) < 1e-6)
check("phase : avance", MouiPose.advance(0, 0.1, 8, 0) > 0)

local out = process.args[1]
if out then
	fs.writeFile(out, serde.encode("json", exported))
	print(`Poses exportées : {out}`)
end

Check.finish("Poses de Moui")
