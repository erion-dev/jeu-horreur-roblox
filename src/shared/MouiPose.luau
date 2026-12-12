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

-- Squelette au repos (tools/rig_moui.py), en studs, dans le repère de Moui posé au sol :
-- origine entre ses pieds, X vers sa droite, Y en haut, Z vers l'arrière. Position de la
-- tête de chaque os (son pivot) et son parent ; G = côté gauche (X négatif).
MouiPose.Rest = {
	Bassin = Vector3.new(0, 3.55, 0.25),
	Ventre = Vector3.new(0, 4.7, 0.35),
	Poitrine = Vector3.new(0, 5.9, 0.4),
	Cou = Vector3.new(0, 6.85, 0.42),
	Tete = Vector3.new(0, 7.3, 0.12),
	BrasG = Vector3.new(-1.22, 6.38, 0.58),
	AvantBrasG = Vector3.new(-1.97, 5.62, 0.47),
	MainG = Vector3.new(-2.62, 4.95, -0.02),
	BrasD = Vector3.new(1.22, 6.38, 0.58),
	AvantBrasD = Vector3.new(1.97, 5.62, 0.47),
	MainD = Vector3.new(2.62, 4.95, -0.02),
	CuisseG = Vector3.new(-0.55, 3.35, 0.12),
	JambeG = Vector3.new(-0.76, 1.95, 0.42),
	PiedG = Vector3.new(-0.78, 0.68, 0.33),
	CuisseD = Vector3.new(0.55, 3.35, 0.12),
	JambeD = Vector3.new(0.76, 1.95, 0.42),
	PiedD = Vector3.new(0.78, 0.68, 0.33),
}
MouiPose.Parent = {
	Ventre = "Bassin",
	Poitrine = "Ventre",
	Cou = "Poitrine",
	Tete = "Cou",
	BrasG = "Poitrine",
	AvantBrasG = "BrasG",
	MainG = "AvantBrasG",
	BrasD = "Poitrine",
	AvantBrasD = "BrasD",
	MainD = "AvantBrasD",
	CuisseG = "Bassin",
	JambeG = "CuisseG",
	PiedG = "JambeG",
	CuisseD = "Bassin",
	JambeD = "CuisseD",
	PiedD = "JambeD",
}
MouiPose.Hip = Vector3.new(0, 3.35, 0.12) -- entre les deux hanches (pivot pour l'asseoir)
MouiPose.RootOffset = Vector3.new(0, 4.5, 0.25) -- centre de sa HumanoidRootPart (MouiService)
MouiPose.Fingertips = { G = Vector3.new(-3.12, 4.1, -0.12), D = Vector3.new(3.12, 4.1, -0.12) }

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

-- Repère de chaque os pour une pose (cinématique directe), dans le repère de Moui au sol :
-- position du pivot et rotation cumulée depuis le repos. Un point q du modèle au repos,
-- porté par l'os b, se retrouve en frames[b] * (q - Rest[b]) (voir MouiPose.point).
function MouiPose.solve(pose: Pose): { [string]: CFrame }
	local frames: { [string]: CFrame } = {}
	local function rotation(name: string): CFrame
		local p = pose[name]
		return if p then CFrame.Angles(p.r[1], p.r[2], p.r[3]) else CFrame.identity
	end
	local base = pose.Bassin
	local o = if base and base.o then Vector3.new(base.o[1], base.o[2], base.o[3]) else Vector3.zero
	frames.Bassin = CFrame.new(MouiPose.Rest.Bassin + o) * rotation("Bassin")
	for _, name in MouiPose.Bones do
		local parent = MouiPose.Parent[name]
		if parent then
			local pf = frames[parent]
			local at = pf * (MouiPose.Rest[name] - MouiPose.Rest[parent])
			frames[name] = CFrame.new(at) * pf.Rotation * rotation(name)
		end
	end
	return frames
end

-- Position d'un point q du modèle au repos, porté par l'os `bone`, dans une pose résolue.
function MouiPose.point(frames: { [string]: CFrame }, bone: string, q: Vector3): Vector3
	return frames[bone] * (q - MouiPose.Rest[bone])
end

return MouiPose
