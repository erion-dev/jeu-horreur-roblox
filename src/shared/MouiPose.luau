--[[
	Poses de Moui Barley calculées par script (logique pure, sans Roblox) : marche lourde,
	course bras tendus, cri quand il repère quelqu'un, tête qui fouille les alentours.

	Utilisé par MouiAnimationController (client) et par dev/tests/mouipose.test.luau, qui
	exporte aussi des poses pour les vérifier en image dans Blender (tools/rig_moui.py).

	Chaque os reçoit une rotation { rx, ry, rz } (radians, appliquée comme
	CFrame.Angles(rx, ry, rz)) dans le repère de Moui : X vers sa droite, Y en haut, Z vers
	l'arrière. rx > 0 envoie vers l'avant un membre qui pend ; rx < 0 penche le dos vers
	l'avant. Le bassin peut aussi se décaler (o, en studs). Les angles sont relatifs à la
	pose de base du modèle (bras écartés).
]]

export type Params = {
	phase: number, -- phase de la marche (radians)
	walk: number, -- 0 immobile → 1 en marche
	run: number, -- 0 → 1 course
	reach: number, -- 0 → 1 bras tendus vers l'avant (poursuite, capture)
	roar: number, -- 0 → 1 cri (vient de repérer un joueur)
	look: number, -- -1 → 1 tourne la tête (fouille)
	time: number, -- secondes (respiration, balancements)
}

export type BonePose = { r: { number }, o: { number }? }
export type Pose = { [string]: BonePose }

local MouiPose = {}

MouiPose.Bones = {
	"Bassin",
	"Ventre",
	"Poitrine",
	"Cou",
	"Tete",
	"BrasG",
	"AvantBrasG",
	"MainG",
	"BrasD",
	"AvantBrasD",
	"MainD",
	"CuisseG",
	"JambeG",
	"PiedG",
	"CuisseD",
	"JambeD",
	"PiedD",
}

MouiPose.Stride = { Walk = 5.5, Run = 7.5 } -- studs par cycle de pas (deux pas)
MouiPose.ArmsDown = math.rad(16) -- les bras écartés du modèle redescendent le long du corps

local rad = math.rad

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

-- Avance la phase de marche selon la vitesse (studs/s) : pas plus longs en courant.
function MouiPose.advance(phase: number, dt: number, speed: number, run: number): number
	local stride = lerp(MouiPose.Stride.Walk, MouiPose.Stride.Run, run)
	return (phase + dt * speed / stride * 2 * math.pi) % (2 * math.pi)
end

function MouiPose.compute(p: Params): Pose
	local s, c = math.sin(p.phase), math.cos(p.phase)
	local walk, run, reach, roar = p.walk, p.run, p.reach, p.roar
	local amp = walk * lerp(1, 1.45, run)
	local breath = math.sin(p.time * 1.6)
	local pose: Pose = {}

	-- Jambes : la cuisse balance, le genou plie pendant que la jambe revient vers l'avant,
	-- le pied reste à peu près à plat.
	local thigh = rad(24) * amp
	local kneeAmp = rad(38) * walk * lerp(1, 1.3, run)
	local thighG, thighD = thigh * s, -thigh * s
	local kneeG = -(rad(6) * walk + kneeAmp * math.max(0, c))
	local kneeD = -(rad(6) * walk + kneeAmp * math.max(0, -c))
	pose.CuisseG = { r = { thighG, 0, 0 } }
	pose.CuisseD = { r = { thighD, 0, 0 } }
	pose.JambeG = { r = { kneeG, 0, 0 } }
	pose.JambeD = { r = { kneeD, 0, 0 } }
	pose.PiedG = { r = { -(thighG + kneeG) * 0.7, 0, 0 } }
	pose.PiedD = { r = { -(thighD + kneeD) * 0.7, 0, 0 } }

	-- Bassin : descend quand les jambes sont écartées, roule et tourne avec les pas.
	pose.Bassin = {
		r = { 0, rad(5) * amp * s, rad(3) * amp * s },
		o = { 0, -0.13 * amp * math.abs(s) - 0.15 * run * walk, 0 },
	}
	-- Dos : penché en avant en marchant (plus en courant), contre-rotation des épaules.
	pose.Ventre = { r = { -(rad(4) * walk + rad(9) * run), -rad(4) * amp * s, 0 } }
	pose.Poitrine = { r = { rad(1.2) * breath + rad(7) * roar, 0, -rad(2) * amp * s } }

	-- Tête : fouille à gauche et à droite, en avant pendant la course, en arrière pour crier.
	local sway = math.sin(p.time * 0.7)
	pose.Cou = { r = { rad(8) * roar - rad(4) * run, rad(16) * p.look, 0 } }
	pose.Tete = {
		r = { rad(18) * roar - rad(6) * run, rad(14) * p.look, rad(2) * sway * (1 - run) },
	}

	-- Bras : redescendus le long du corps, ils balancent à l'opposé des jambes ; tendus vers
	-- l'avant pour attraper ; écartés et levés quand il crie.
	for _, side in { "G", "D" } do
		local sign = if side == "G" then 1 else -1 -- rz > 0 rabat le bras gauche, < 0 le droit
		local swing = -rad(18) * amp * s * sign
		local pump = rad(8) * run * s * sign
		local rx = lerp(swing, rad(72) + pump, reach)
		local rz = sign * (lerp(MouiPose.ArmsDown, rad(4), reach) - rad(28) * roar)
		pose["Bras" .. side] = { r = { rx, 0, rz } }
		local elbow = rad(10) + rad(12) * amp * math.max(0, -s * sign)
		pose["AvantBras" .. side] = { r = { lerp(elbow, rad(14), reach) + rad(35) * roar, 0, 0 } }
		pose["Main" .. side] = { r = { lerp(rad(6), -rad(10), reach), 0, 0 } }
	end
	return pose
end

return MouiPose
