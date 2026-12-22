--[[
	Poses de Moui Barley calculées par script (logique pure, sans Roblox) : une masse lourde
	qui respire, avance à grands pas, charge bras tendus, hurle, flaire, enfonce les portes et
	emporte sa victime sur l'épaule.

	- Pieds : plantés au sol (cinématique inverse) ; ils ne glissent pas, même quand le corps
	  se penche, se tasse avant de crier ou change d'allure.
	- Buste, tête et bras : balancements tirés de vrais mouvements (MouiSquelette, généré par
	  tools/gen_marche.py), plus la posture de chaque situation.
	- Poids : le bassin se tasse après chaque pas, le ventre et les clés suivent en retard.

	Utilisé par MouiAnimationController (client) et par dev/tests/mouipose.test.luau, qui
	exporte aussi des poses pour les vérifier en image (tools/apercu_moui.py).

	Chaque os reçoit une rotation { rx, ry, rz } (radians, appliquée comme
	CFrame.Angles(rx, ry, rz)) dans le repère de Moui : X vers sa droite, Y en haut, Z vers
	l'arrière. rx > 0 envoie vers l'avant un membre qui pend ; rx < 0 penche le dos vers
	l'avant. Le bassin peut aussi se décaler (o, en studs). Les angles sont relatifs à la
	pose de base du modèle (debout, voûté, bras pendants).
]]

local Squelette = require(script.Parent.MouiSquelette)

export type Params = {
	phase: number, -- phase de la marche (radians) : pied gauche posé à π/2, droit à 3π/2
	walk: number, -- 0 immobile → 1 en marche
	run: number, -- 0 → 1 course
	time: number, -- secondes (respiration, tics, balancements)
	reach: number?, -- 0 → 1 bras tendus vers l'avant (poursuite)
	look: number?, -- -1 → 1 tourne la tête et le buste vers sa gauche (fouille)
	sniff: number?, -- 0 → 1 penché, il flaire (fouille)
	wind: number?, -- 0 → 1 il se ramasse avant de crier
	roar: number?, -- 0 → 1 cri
	carry: number?, -- 0 → 1 victime sur l'épaule gauche
	bash: number?, -- 0 → 1 il enfonce une porte
	blow: number?, -- 0 → 1 entre deux coups d'épaule (0 = le choc)
	blind: number?, -- 0 → 1 aveuglé : un bras devant les yeux, l'autre qui fauche l'air
}

export type BonePose = { r: { number }, o: { number }? }
export type Pose = { [string]: BonePose }

local MouiPose = {}

MouiPose.Rest = Squelette.Repos :: { [string]: Vector3 }
MouiPose.Parent = Squelette.Parents :: { [string]: string }
MouiPose.Bones = Squelette.Ordre :: { string }
MouiPose.Fingertips = Squelette.Doigts
MouiPose.Eyes = Squelette.Yeux
-- Entre les deux hanches (pivot pour l'asseoir) ; centre de sa HumanoidRootPart (MouiService).
MouiPose.Hip = (MouiPose.Rest.CuisseG + MouiPose.Rest.CuisseD) / 2
MouiPose.RootOffset = Vector3.new(0, 4.5, MouiPose.Rest.Bassin.Z)

MouiPose.Stride = { Walk = 6.2, Run = 10.5 } -- studs par cycle (deux pas)
MouiPose.Shoulder = Vector3.new(-1.25, 7.55, -0.1) -- où repose la victime (épaule gauche)

local STANCE = { Walk = 0.6, Run = 0.42 } -- part du cycle où un pied reste posé
local LIFT = { Walk = 0.22, Run = 0.5 } -- hauteur de la semelle en avançant
local DROP = { Walk = 0.42, Run = 0.55 } -- genoux pliés : le bassin descend
local HEEL, BALL = 0.38, -0.72 -- talon et plante du pied, depuis la cheville (Z)

local Rest = MouiPose.Rest
local SIDES = { "G", "D" }

local rad = math.rad
local sin, cos, exp = math.sin, math.cos, math.exp
local TAU = 2 * math.pi

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

local function smooth(t: number): number
	t = math.clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

-- Avance la phase de marche selon la vitesse (studs/s) : pas plus longs en courant.
function MouiPose.advance(phase: number, dt: number, speed: number, run: number): number
	local stride = lerp(MouiPose.Stride.Walk, MouiPose.Stride.Run, run)
	return (phase + dt * speed / stride * TAU) % TAU
end

---------------------------------------------------------------------------------------
-- Petites choses vivantes

-- Tic nerveux : une secousse brève de temps en temps, jamais au même moment (-1 à 1).
local function twitch(time: number, period: number, seed: number): number
	local n = math.floor(time / period)
	local h = (sin(n * 127.1 + seed * 311.7) * 43758.5453) % 1
	local t = time - n * period - h * (period - 0.8)
	if t < 0 or t > 0.8 then
		return 0
	end
	local way = if (h * 10) % 1 > 0.5 then 1 else -1
	return way * (if t < 0.07 then t / 0.07 else exp(-(t - 0.07) * 7))
end

-- Saccades du regard : il se fixe un instant, puis saute ailleurs (-1 à 1).
local function dart(time: number, seed: number): number
	local n = math.floor(time / 0.85)
	local function at(k: number): number
		return ((sin(k * 78.233 + seed * 41.7) * 43758.5453) % 1) * 2 - 1
	end
	return lerp(at(n - 1), at(n), smooth((time / 0.85 - n) / 0.07))
end

-- Rebond amorti après chaque pas : `d` = phase écoulée depuis la pose du dernier pied (0 à π).
local function settle(d: number): number
	return exp(-1.9 * d) * sin(4.2 * d)
end

---------------------------------------------------------------------------------------
-- Jambes

-- Place d'un pied à l'instant u de son cycle (0 = il se pose, puis reste au sol jusqu'à
-- `stance`) : avance (Z), hauteur de la semelle, bascule du pied (> 0 : pointe levée).
function MouiPose.step(u: number, stride: number, stance: number, lift: number): (number, number, number)
	local reach = stride * stance / 2
	if u < stance then
		local tilt = 0
		if u < 0.1 then
			tilt = rad(17) * (1 - smooth(u / 0.1)) -- le talon d'abord
		elseif u > stance - 0.2 then
			tilt = -rad(36) * smooth((u - stance + 0.2) / 0.2) ^ 1.3 -- puis il déroule
		end
		return -reach + stride * u, 0, tilt
	end
	local v = (u - stance) / (1 - stance)
	-- Retour vers l'avant ; à la même vitesse que le sol au départ et à l'arrivée.
	local m = stride * (1 - stance) * 0.8
	local v2, v3 = v * v, v * v * v
	local z = reach * (2 * v3 - 3 * v2 + 1) + m * (v3 - 2 * v2 + v) - reach * (3 * v2 - 2 * v3) + m * (v3 - v2)
	local tilt = if v < 0.2
		then lerp(-rad(36), -rad(46), smooth(v / 0.2))
		else lerp(-rad(46), rad(17), smooth((v - 0.2) / 0.75))
	return z, lift * sin(math.pi * v) ^ 1.2, tilt
end

local function unit(v: Vector3): Vector3
	return if v.Magnitude > 1e-6 then v.Unit else Vector3.zero
end

local function segment(direction: Vector3, hinge: Vector3): CFrame
	local y = -unit(direction)
	local x = unit(hinge - y * hinge:Dot(y))
	return CFrame.fromMatrix(Vector3.zero, x, y, x:Cross(y))
end

local function euler(c: CFrame): { number }
	local rx, ry, rz = c:ToEulerAnglesXYZ()
	return { rx, ry, rz }
end

-- Membre à deux segments : rotations (dans le repère de Moui) des deux os pour que la fin du
-- second arrive en `goal`, le pli tourné vers `pole`. `a`, `b`, `c` : places au repos.
local function limb(from: Vector3, goal: Vector3, pole: Vector3, a: Vector3, b: Vector3, c: Vector3): (CFrame, CFrame)
	local l1, l2 = (b - a).Magnitude, (c - b).Magnitude
	local function plane(start: Vector3, stop: Vector3): (Vector3, Vector3, Vector3)
		local axis = unit(stop - start)
		local side = unit(pole - axis * pole:Dot(axis))
		return axis, side, axis:Cross(side)
	end
	local axis, side, hinge = plane(from, goal)
	local long = math.clamp((goal - from).Magnitude, math.abs(l1 - l2) + 0.05, (l1 + l2) * 0.998)
	local c1 = math.clamp((l1 * l1 + long * long - l2 * l2) / (2 * l1 * long), -1, 1)
	local bend = from + axis * (l1 * c1) + side * (l1 * math.sqrt(1 - c1 * c1))
	local stop = from + axis * long
	local _, _, restHinge = plane(a, c)
	local first = segment(bend - from, hinge) * segment(b - a, restHinge):Inverse()
	local second = segment(stop - bend, hinge) * segment(c - b, restHinge):Inverse()
	return first, second
end

---------------------------------------------------------------------------------------
-- Mains

-- Axe autour duquel les doigts se ferment (d'après leur pli au repos).
local CURL: { [string]: Vector3 } = {}
for _, side in SIDES do
	local a = Rest["Phalanges" .. side] - Rest["Doigts" .. side]
	local b = MouiPose.Fingertips[side] - Rest["Phalanges" .. side]
	local axis = a:Cross(b)
	-- Doigts vers le bas, ils se ferment vers la cuisse.
	CURL[side] = if axis.Magnitude > 1e-3 then axis.Unit else Vector3.zAxis * (if side == "G" then 1 else -1)
end

-- Ferme les doigts : 0 au repos, 1 poing serré, négatif : doigts raides et écartés.
function MouiPose.hand(pose: Pose, side: string, close: number, thumb: number?)
	pose["Doigts" .. side] = { r = euler(CFrame.fromAxisAngle(CURL[side], rad(72) * close)) }
	pose["Phalanges" .. side] = { r = euler(CFrame.fromAxisAngle(CURL[side], rad(88) * math.max(close, close * 0.3))) }
	pose["Pouce" .. side] = { r = euler(CFrame.fromAxisAngle(CURL[side], rad(30) * (thumb or close))) }
end

-- Repère d'un seul os (comme MouiPose.solve, sans calculer les autres).
local function frameOf(pose: Pose, name: string): CFrame
	local parent = MouiPose.Parent[name]
	local p = pose[name]
	local own = if p then CFrame.Angles(p.r[1], p.r[2], p.r[3]) else CFrame.identity
	if not parent then
		local o = p and p.o
		return CFrame.new(Rest[name] + (if o then Vector3.new(o[1], o[2], o[3]) else Vector3.zero)) * own
	end
	return frameOf(pose, parent) * CFrame.new(Rest[name] - Rest[parent]) * own
end
MouiPose.frameOf = frameOf

-- Plie un bras pour que le poignet arrive en `goal` (repère de Moui, au sol), dans une pose
-- déjà posée jusqu'aux épaules ; `pole` : côté du coude ; `weight` : 0 → 1.
function MouiPose.armTo(pose: Pose, side: string, goal: Vector3, pole: Vector3, weight: number)
	if weight <= 0 then
		return
	end
	local shoulder = frameOf(pose, "Epaule" .. side)
	local names = { "Bras" .. side, "AvantBras" .. side, "Main" .. side }
	local from = shoulder * (Rest[names[1]] - Rest["Epaule" .. side])
	local first, second = limb(from, goal, pole, Rest[names[1]], Rest[names[2]], Rest[names[3]])
	local parent = shoulder.Rotation
	for k, turn in { parent:Inverse() * first, first:Inverse() * second } do
		local r = if pose[names[k]] then pose[names[k]].r else { 0, 0, 0 }
		local own = CFrame.Angles(r[1], r[2], r[3])
		pose[names[k]] = { r = euler(own:Lerp(turn, weight)) }
	end
end

-- Pose la paume d'une main sur le point `at` (repère de Moui) : doigts vers `fingers`, paume
-- tournée vers `palm`, coude du côté de `pole`.
function MouiPose.grasp(
	pose: Pose,
	side: string,
	at: Vector3,
	fingers: Vector3,
	palm: Vector3,
	pole: Vector3,
	weight: number
)
	if weight <= 0 then
		return
	end
	local function basis(along: Vector3, face: Vector3): CFrame
		local y = unit(along)
		local z = unit(face - y * face:Dot(y))
		return CFrame.fromMatrix(Vector3.zero, y:Cross(z), y, z)
	end
	local wrist = Rest["Main" .. side]
	local along = Rest["Doigts" .. side] - wrist
	local face = CURL[side]:Cross(unit(along)) -- là où les doigts se ferment
	local turn = basis(fingers, palm) * basis(along, face):Inverse()
	MouiPose.armTo(pose, side, at - turn * (along * 0.75 + face * 0.2), pole, weight)
	local forearm = frameOf(pose, "AvantBras" .. side).Rotation
	local r = if pose["Main" .. side] then pose["Main" .. side].r else { 0, 0, 0 }
	pose["Main" .. side] = { r = euler(CFrame.Angles(r[1], r[2], r[3]):Lerp(forearm:Inverse() * turn, weight)) }
end

-- Plie une jambe pour que la cheville arrive en `goal` (repère de Moui), pied orienté comme
-- `foot` ; `pole` : côté du genou.
function MouiPose.legTo(pose: Pose, side: string, goal: Vector3, pole: Vector3, foot: CFrame, weight: number)
	if weight <= 0 then
		return
	end
	local pelvis = frameOf(pose, "Bassin")
	local names = { "Cuisse" .. side, "Jambe" .. side, "Pied" .. side }
	local first, second =
		limb(pelvis * (Rest[names[1]] - Rest.Bassin), goal, pole, Rest[names[1]], Rest[names[2]], Rest[names[3]])
	local turns = { pelvis.Rotation:Inverse() * first, first:Inverse() * second, second:Inverse() * foot.Rotation }
	for k, name in names do
		local r = if pose[name] then pose[name].r else { 0, 0, 0 }
		pose[name] = { r = euler(CFrame.Angles(r[1], r[2], r[3]):Lerp(turns[k], weight)) }
	end
end

-- Tourne un œil vers le point `at` (repère de Moui), au plus de `most` radians.
function MouiPose.eyeTo(pose: Pose, side: string, at: Vector3, most: number, weight: number)
	local head = frameOf(pose, "Tete")
	local name = "Oeil" .. side
	local d = unit((head * CFrame.new((Rest[name] or MouiPose.Eyes[side]) - Rest.Tete)):PointToObjectSpace(at))
	local yaw = math.clamp(math.atan2(-d.X, -d.Z), -most, most)
	local pitch = math.clamp(math.asin(math.clamp(d.Y, -1, 1)), -most, most)
	local r = if pose[name] then pose[name].r else { 0, 0, 0 }
	pose[name] = { r = { lerp(r[1], pitch, weight), lerp(r[2], yaw, weight), 0 } }
end

---------------------------------------------------------------------------------------

-- Balancement d'un os, d'après les vrais mouvements (cos et sin de chaque harmonique).
local function sway(curve: any, waves: { number }, axis: number): number
	if not curve then
		return 0
	end
	local total = 0
	for k, c in curve[axis] do
		total += c * waves[k]
	end
	return total
end

function MouiPose.compute(p: Params): Pose
	local phase, time = p.phase, p.time
	local walk, run = p.walk, p.run
	local reach, look, sniff = p.reach or 0, p.look or 0, p.sniff or 0
	local wind, roar, carry = p.wind or 0, p.roar or 0, p.carry or 0
	local bash, blow = p.bash or 0, p.blow or 0
	local blind = p.blind or 0
	local reel = blind * sin(time * 2.3) -- il titube
	local swat = blind * sin(time * 4.1) -- le bras libre balaie devant lui
	local still = 1 - walk

	local waves = {}
	for k = 1, Squelette.Harmoniques do
		waves[2 * k - 1], waves[2 * k] = cos(k * phase), sin(k * phase)
	end
	local pose: Pose = {}
	-- Posture (degrés) plus balancement de la marche et de la course.
	local arms = 1 - 0.55 * reach - 0.3 * bash
	local function bone(name: string, rx: number, ry: number, rz: number, gain: number?)
		local g = walk * (gain or 1)
		local out = { rad(rx), rad(ry), rad(rz) }
		for a = 1, 3 do
			out[a] += g * lerp(sway(Squelette.Marche[name], waves, a), sway(Squelette.Course[name], waves, a), run)
		end
		pose[name] = { r = out }
	end

	-- Souffle : lourd, plus rapide et plus ample quand il court ou quand il vient de crier.
	local breath = sin(time * lerp(1.5, 3.4, math.max(run, reach)))
	local chest = breath * lerp(1, 1.7, math.max(run, reach))
	local tic, tic2 = twitch(time, 5.3, 1), twitch(time, 7.9, 2)
	local shake = roar * sin(time * 38) -- tremblement du cri

	-- Coup d'épaule : recul (0 → 0,3), il s'arme (→ 0,78), il frappe (→ 1 = le choc).
	local back = smooth(blow / 0.6) * (1 - smooth((blow - 0.8) / 0.2))
	local hit = bash * (1 - back)
	local arm = bash * back

	-- Bassin : descend, se tasse après chaque pas, roule vers la jambe d'appui.
	local since = (phase - math.pi / 2) % math.pi -- depuis la pose du dernier pied
	local beat = cos(2 * (phase - math.pi / 2) - 0.5)
	local height = -walk * lerp(DROP.Walk, DROP.Run, run) + walk * lerp(-0.09, 0.16, run) * beat
	height -= walk * lerp(0.1, 0.06, run) * settle(since)
	height += 0.03 * still * breath - 0.05 * still
	height -= 0.5 * wind + 0.22 * roar + 0.22 * sniff + 0.25 * bash + 0.1 * reach + 0.3 * blind
	local side = walk * lerp(0.2, 0.1, run) * cos(phase) + 0.09 * still * sin(time * 0.55)
	local forward = -0.12 * reach - 0.35 * roar + 0.3 * wind - 0.85 * hit + 0.35 * arm - 0.15 * sniff
	bone(
		"Bassin",
		-3 * reach - 5 * wind + 2 * roar - 8 * hit,
		26 * hit - 20 * arm + 5 * look,
		2.5 * still * sin(time * 0.55)
	)

	-- Dos : voûté, penché sur sa proie en courant ; il se ramasse puis se déploie pour crier.
	bone(
		"Ventre",
		-4 * walk
			- 9 * run
			- 9 * reach
			- 14 * wind
			- 8 * roar
			- 13 * sniff
			- 6 * hit
			- 9 * blind
			- 2.2 * walk * settle(since),
		9 * look + 17 * hit - 13 * arm + 8 * swat,
		1.5 * shake + 5 * reel
	)
	bone(
		"Poitrine",
		1.8 * chest - 3 * run - 5 * reach - 10 * wind + 9 * roar - 6 * sniff - 6 * blind,
		10 * look + 10 * hit - 10 * arm + 10 * swat,
		2 * tic2 * still + 4 * reel
	)
	-- Tête : basse, elle reste braquée devant lui pendant que le corps bouge ; tics ; flair.
	local nose = sniff * math.max(0, sin(time * 11)) * (if sin(time * 1.1) > 0.2 then 1 else 0)
	local lean = 4 * walk + 12 * run + 14 * reach + 6 * sniff -- redressée d'autant que le dos se penche
	bone(
		"Cou",
		0.45 * lean - 7 * wind - 9 * roar + 4 * nose - 1.2 * chest,
		17 * look - 14 * hit + 10 * arm + 5 * tic,
		4 * tic + 6 * look * sniff - 5 * carry
	)
	bone(
		"Tete",
		0.5 * lean - 9 * wind + 13 * roar + 6 * nose + 2 * shake,
		23 * look - 14 * hit + 11 * arm + 9 * tic + 2.5 * shake,
		7 * sin(time * 0.37) * (1 - run) * (1 - reach) + 8 * tic + 9 * look * sniff - 4 * carry
	)
	-- Mâchoire : serrée ; elle pend un peu quand il souffle, s'ouvre en grand pour crier.
	local jaw = 3 + 2 * breath + 8 * run + 7 * reach + 6 * nose + 27 * roar - 4 * wind + 9 * hit
	pose.Machoire = { r = { -rad(jaw + 2 * shake), rad(2.5 * tic2), 0 } }

	-- Yeux : ils sautent d'un point à l'autre, en avance sur la tête, et se fixent sur sa proie ;
	-- le droit, mort, suit mal.
	local fixed = math.max(reach, roar, wind)
	for k, name in SIDES do
		local alive = if name == "G" then 1 else 0.35
		local late = time - 0.12 * (k - 1)
		pose["Oeil" .. name] = {
			r = {
				rad(alive * (1 - fixed) * 5 * dart(late, 2) + 4 * fixed),
				rad(alive * (1 - fixed) * (13 * dart(late, 1) + 12 * look)),
				0,
			},
		}
	end

	for _, name in SIDES do
		local s = if name == "G" then 1 else -1 -- rz > 0 ramène le bras gauche vers le corps
		local right = if name == "D" then 1 else 0
		-- Épaules : montent avec le souffle, remontées dans le cou quand il se ramasse.
		local up = 1.6 * chest + 9 * wind + 7 * roar + 5 * reach + 8 * bash * right
		bone("Epaule" .. name, 0, s * (-8 * reach + 7 * wind + 6 * roar), -s * up)
		-- Bras : pendants et un peu écartés ; tendus vers sa proie, l'un plus loin que l'autre,
		-- il griffe l'air ; grands ouverts pour crier.
		local claw = sin(phase + (if name == "G" then 0 else math.pi)) * 13 * reach * walk
		local swing = sin(time * 0.8 + s) * 1.5 * still
		bone(
			"Bras" .. name,
			lerp(4 + swing + 3 * walk, (if name == "D" then 92 else 66) + claw, reach)
				- 24 * wind
				- 27 * roar
				- 14 * sniff * right
				+ bash * lerp(18, 34, right)
				+ blind * right * 58,
			s * (-10 * reach - 4 * roar),
			s * (-5 - 4 * walk + 3 * reach - 21 * roar - 9 * wind) + 3 * shake + right * (14 * blind + 34 * swat),
			arms
		)
		bone(
			"AvantBras" .. name,
			lerp(9 + 2 * chest + 10 * run * walk, 20 - 0.5 * claw, reach)
				+ 34 * wind
				+ 24 * roar
				+ 10 * sniff
				+ bash * lerp(30, 62, right),
			0,
			0,
			arms
		)
		bone(
			"Main" .. name,
			lerp(5, -14, reach) + 6 * sin(time * 0.9 + 2 * s) * still + 14 * roar + 12 * wind,
			0,
			s * 6 * reach,
			arms
		)
		-- Doigts : à demi fermés, ils travaillent ; crochus en courant ; poings avant le cri.
		local fingers = 0.16 + 0.07 * sin(time * 1.3 + 3 * s) + 0.35 * math.max(0, s * tic2)
		fingers = lerp(fingers, 0.3 + 0.012 * claw, reach)
		fingers = lerp(fingers, 1, math.max(wind, bash))
		fingers = lerp(fingers, 0.5, roar)
		MouiPose.hand(pose, name, fingers, lerp(fingers, 0, math.max(reach, roar)))
	end

	-- Le trousseau de clés pend et balance en retard.
	pose.Cles = {
		r = {
			rad(-6 * walk * sin(phase - 1) - 3 * run) - pose.Bassin.r[1],
			0,
			rad(9 * walk * cos(phase - 1.2)) - pose.Bassin.r[3],
		},
	}

	-- Jambes : pieds plantés ; le bassin ne monte jamais plus haut que ne le permet la jambe.
	local stride = lerp(MouiPose.Stride.Walk, MouiPose.Stride.Run, run)
	local stance = lerp(STANCE.Walk, STANCE.Run, run)
	local lift = lerp(LIFT.Walk, LIFT.Run, run)
	local turn = CFrame.Angles(pose.Bassin.r[1], pose.Bassin.r[2], pose.Bassin.r[3])
	local goals, feet = {}, {}
	local limit = math.huge
	for k, name in SIDES do
		local ankle = Rest["Pied" .. name]
		local z, y, tilt = MouiPose.step((phase / TAU - 0.25 - 0.5 * (k - 1)) % 1, stride, stance, lift)
		tilt *= walk
		-- Le pied bascule autour du talon (pointe levée) ou de la plante (talon levé).
		local pivot = Vector3.new(0, -ankle.Y, if tilt > 0 then HEEL else BALL)
		local foot = CFrame.Angles(tilt, 0, 0)
		-- Immobile : un pied un peu en avant ; appuyé contre une porte : bien campé.
		local stand = (if name == "G" then -0.16 else 0.14) * still * (1 + 2.5 * math.max(bash, wind, roar))
		local base = Vector3.new(ankle.X * lerp(1, 0.86, walk), ankle.Y + y * walk, ankle.Z + z * walk + stand)
		goals[name] = base + pivot - foot * pivot
		feet[name] = foot
		local hip = Rest.Bassin + turn * (Rest["Cuisse" .. name] - Rest.Bassin) + Vector3.new(side, 0, forward)
		local d = goals[name] - hip
		local long = (Rest["Jambe" .. name] - Rest["Cuisse" .. name]).Magnitude
			+ (ankle - Rest["Jambe" .. name]).Magnitude
		limit = math.min(limit, d.Y + math.sqrt(math.max((long * 0.99) ^ 2 - d.X * d.X - d.Z * d.Z, 0.01)))
	end
	-- Le plus petit des deux, sans à-coup.
	height = -0.04 * math.log(exp(-height / 0.04) + exp(-limit / 0.04))
	pose.Bassin.o = { side, height, forward }
	for k, name in SIDES do
		local thigh, knee, ankle = Rest["Cuisse" .. name], Rest["Jambe" .. name], Rest["Pied" .. name]
		local hip = Rest.Bassin + Vector3.new(side, height, forward) + turn * (thigh - Rest.Bassin)
		local out = if k == 1 then -0.22 else 0.22 -- genoux un peu ouverts
		local first, second = limb(hip, goals[name], Vector3.new(out, 0, -1), thigh, knee, ankle)
		pose["Cuisse" .. name] = { r = euler(turn:Inverse() * first) }
		pose["Jambe" .. name] = { r = euler(first:Inverse() * second) }
		pose["Pied" .. name] = { r = euler(second:Inverse() * feet[name]) }
	end

	-- Victime sur l'épaule : le bras gauche passe par-dessus ses jambes et les serre.
	if carry > 0 then
		local at = MouiPose.Shoulder + Vector3.new(side, height, forward)
		MouiPose.armTo(pose, "G", at + Vector3.new(-0.7, 0.1, -1.15), Vector3.new(-1, -0.5, 0.2), carry)
		MouiPose.hand(pose, "G", lerp(0.2, 0.62, carry))
	end

	-- Aveuglé : l'avant-bras gauche plaqué devant les yeux.
	if blind > 0 then
		local head = frameOf(pose, "Tete")
		local eyes = head * ((MouiPose.Eyes.G + MouiPose.Eyes.D) / 2 - Rest.Tete)
		local out = head.Rotation
		MouiPose.armTo(pose, "G", eyes + out * Vector3.new(0.5, -0.05, -0.55), Vector3.new(-1, -0.35, -0.3), blind)
		MouiPose.hand(pose, "G", lerp(0.2, 0.8, blind))
	end
	return pose
end

---------------------------------------------------------------------------------------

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
	frames.Bassin = CFrame.new(Rest.Bassin + o) * rotation("Bassin")
	for _, name in MouiPose.Bones do
		local parent = MouiPose.Parent[name]
		if parent then
			local pf = frames[parent]
			local at = pf * (Rest[name] - Rest[parent])
			frames[name] = CFrame.new(at) * pf.Rotation * rotation(name)
		end
	end
	return frames
end

-- Position d'un point q du modèle au repos, porté par l'os `bone`, dans une pose résolue.
function MouiPose.point(frames: { [string]: CFrame }, bone: string, q: Vector3): Vector3
	return frames[bone] * (q - Rest[bone])
end

return MouiPose
