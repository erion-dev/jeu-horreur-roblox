--[[
	Poses de Moui (src/shared/MouiPose.luau) : lune run dev/tests/mouipose.test.luau [poses.json]
	Avec un chemin en argument, exporte des poses et des séquences pour tools/apercu_moui.py.
]]

local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local Check = require("./lib/check")
local load = require("./lib/load")

local Vector3 = roblox.Vector3
local MouiPose = load("src/shared/MouiPose.luau")
local check = Check.check
local Rest = MouiPose.Rest

local function params(over)
	local p = { phase = 0, walk = 0, run = 0, time = 0 }
	for k, v in over do
		p[k] = v
	end
	return p
end

local STRIKE = math.pi / 2 -- le pied gauche se pose
local POSES = {
	repos = params({}),
	marche_a = params({ phase = STRIKE, walk = 1 }),
	marche_b = params({ phase = 3 * math.pi / 2, walk = 1 }),
	alerte = params({ phase = 1, walk = 1, run = 0.4 }),
	course = params({ phase = STRIKE, walk = 1, run = 1, reach = 1 }),
	elan = params({ wind = 1 }),
	cri = params({ roar = 1, time = 0.04 }),
	fouille = params({ look = 1, sniff = 1, time = 2 }),
	porte_elan = params({ bash = 1, blow = 0.7 }),
	porte_choc = params({ bash = 1, blow = 0 }),
	aveugle = params({ blind = 1, time = 0.4 }),
	emporte = params({ phase = 2, walk = 1, run = 0.3, carry = 1 }),
}

local function finite(n: number): boolean
	return n == n and math.abs(n) < 10
end

-- Points d'une semelle (talon, plante) dans une pose.
local function sole(frames, side: string): { any }
	local ankle = Rest["Pied" .. side]
	local out = {}
	for k, z in { 0.38, -0.72 } do
		out[k] = MouiPose.point(frames, "Pied" .. side, Vector3.new(ankle.X, 0, ankle.Z + z))
	end
	return out
end

local exported, solved = {}, {}
for name, p in POSES do
	local pose = MouiPose.compute(p)
	exported[name] = pose
	solved[name] = MouiPose.solve(pose)
	local whole, clean = true, true
	for _, bone in MouiPose.Bones do
		local b = pose[bone]
		whole = whole and b ~= nil
		clean = clean and b ~= nil and finite(b.r[1]) and finite(b.r[2]) and finite(b.r[3])
	end
	check(`{name} : tous les os`, whole)
	check(`{name} : sans NaN`, clean)
	for _, side in { "G", "D" } do
		local low = math.huge
		for _, q in sole(solved[name], side) do
			low = math.min(low, q.Y)
		end
		check(`{name} : pied {side} jamais sous le sol ({low})`, low > -0.05)
		if p.walk == 0 then
			check(`{name} : pied {side} posé à plat ({low})`, low < 0.06)
		end
		local knee = solved[name]["Jambe" .. side].Position
		local hip, ankle = solved[name]["Cuisse" .. side].Position, solved[name]["Pied" .. side].Position
		check(`{name} : genou {side} plié vers l'avant`, knee.Z < (hip.Z + ankle.Z) / 2 + 0.05)
	end
end

-- En marchant ou en courant, un pied posé ne glisse pas : il recule à la vitesse du sol.
for _, gait in { { "marche", 0, 0.6 }, { "course", 1, 0.42 } } do
	local name, run, stance = gait[1], gait[2], gait[3]
	local stride = if run == 1 then MouiPose.Stride.Run else MouiPose.Stride.Walk
	local worst, deepest, highest = 0, math.huge, 0
	local before = nil
	for i = 0, 200 do
		local u = i / 200 -- depuis la pose du pied gauche
		local frames = MouiPose.solve(
			MouiPose.compute(params({ phase = (STRIKE + u * 2 * math.pi) % (2 * math.pi), walk = 1, run = run }))
		)
		local points = sole(frames, "G")
		local low = math.min(points[1].Y, points[2].Y)
		deepest, highest = math.min(deepest, low), math.max(highest, low)
		if u < stance - 0.01 then
			-- Point d'appui (le plus bas), ramené au sol fixe.
			local at = if points[1].Y < points[2].Y - 0.01 then 1 else 2
			local ground = points[at].Z - stride * u
			if before and before[1] == at then
				worst = math.max(worst, math.abs(ground - before[2]))
			end
			before = { at, ground }
		end
	end
	check(`{name} : le pied posé ne glisse pas ({worst} par 200e de cycle)`, worst < 0.02)
	check(`{name} : jamais sous le sol ({deepest})`, deepest > -0.05)
	check(`{name} : le pied se lève ({highest})`, highest > 0.15)
	check(
		`{name} : arrive et repart sans saut`,
		math.abs(
			select(1, MouiPose.step(0, stride, stance, 0.2)) - select(1, MouiPose.step(0.99999, stride, stance, 0.2))
		) < 0.01
	)
end

-- Marche : jambes et bras opposés, le corps se déplace vers la jambe d'appui.
local a = solved.marche_a
check("marche : pied gauche devant", a.PiedG.Position.Z < a.PiedD.Position.Z - 2)
check("marche : mains loin du ventre", math.abs(a.MainG.Position.X) > 1.5 and math.abs(a.MainD.Position.X) > 1.5)
-- Poursuite : penché, mains tendues vers sa proie, tête relevée vers elle.
local c = solved.course
local reachD = MouiPose.point(c, "PhalangesD", MouiPose.Fingertips.D)
check(`course : main droite tendue ({reachD})`, reachD.Z < -3.2 and reachD.Y > 4)
local function gaze(frames): number -- hauteur du regard (degrés, > 0 vers le haut)
	return math.deg(math.asin((frames.Tete.Rotation * Vector3.new(0, 0, -1)).Y))
end
check(`course : il regarde devant lui ({gaze(c)}°)`, math.abs(gaze(c)) < 16)
check(`marche : il regarde devant lui ({gaze(a)}°)`, math.abs(gaze(a)) < 14)
-- Cri : bouche grande ouverte, bras écartés ; avant, il se ramasse.
local jaw = math.deg(-exported.cri.Machoire.r[1])
check(`cri : bouche grande ouverte ({jaw}°)`, jaw > 24 and jaw < 40)
check("cri : bras écartés", solved.cri.MainD.Position.X - solved.cri.MainG.Position.X > 4.4)
check(`cri : il fixe sa proie ({gaze(solved.cri)}°)`, math.abs(gaze(solved.cri)) < 16)
check("cri : il se ramasse d'abord", solved.elan.Tete.Position.Y < solved.cri.Tete.Position.Y - 0.5)
-- Fouille : la tête tourne vers sa gauche.
check("fouille : tête tournée", (solved.fouille.Tete.Rotation * Vector3.new(0, 0, -1)).X < -0.4)
-- Porte : l'épaule droite part en arrière puis s'écrase en avant.
check("porte : coup d'épaule", solved.porte_choc.BrasD.Position.Z < solved.porte_elan.BrasD.Position.Z - 1.2)
-- Emporte : la main gauche tient les jambes de la victime, devant l'épaule.
local hand = solved.emporte.MainG.Position
check(`emporte : main sur l'épaule ({hand})`, hand.Y > 6 and hand.Z < -0.8)
-- Phase : avance avec la vitesse, reste entre 0 et 2π.
local phase = MouiPose.advance(0, 1, MouiPose.Stride.Walk, 0)
check("phase : un cycle par longueur de pas", math.abs(phase) < 1e-6 or math.abs(phase - 2 * math.pi) < 1e-6)
check("phase : avance", MouiPose.advance(0, 0.1, 8, 0) > 0)

local out = process.args[1]
if out then
	-- Séquences : 8 images d'un cycle, du cri, d'un coup dans la porte.
	local sequences = { marche = {}, course = {}, porte = {}, cri = {} }
	for i = 0, 7 do
		local t = i / 8
		sequences.marche[i + 1] = MouiPose.compute(params({ phase = t * 2 * math.pi, walk = 1, time = t }))
		sequences.course[i + 1] =
			MouiPose.compute(params({ phase = t * 2 * math.pi, walk = 1, run = 1, reach = 1, time = t }))
		sequences.porte[i + 1] = MouiPose.compute(params({ bash = 1, blow = t, time = t }))
	end
	fs.writeFile(out, serde.encode("json", { poses = exported, sequences = sequences }))
	print(`Poses exportées : {out}`)
end

Check.finish("Poses de Moui")
