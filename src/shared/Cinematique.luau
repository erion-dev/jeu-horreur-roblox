--[[
	Cinématique du réveil de Moui Barley, au début de chaque partie (logique pure, aucun
	require : MouiPose et Infirmerie sont passés à Cinematique.new).

	Moui est couché dans l'infirmerie, sanglé, branché à un respirateur à soufflet, à un
	moniteur cardiaque et à une perfusion. Son œil s'ouvre, son cœur s'emballe. Il se
	redresse d'un coup (les sangles cèdent), arrache le masque (le chariot du respirateur
	se renverse et la cloche en verre éclate), arrache les électrodes et la perfusion,
	descend du lit, se tourne vers nous, hurle et fonce : noir. Ensuite il part à la
	poursuite des joueurs (MouiService).

	Plans (secondes) :
	  0    – 4,2   plan large : le lit, le soufflet qui monte et descend, le bip lent
	  4,2  – 7,3   gros plan sur son visage masqué : son œil s'allume, sa main tressaille
	  7,3  – 10,3  il se redresse et arrache le masque ; le chariot tombe vers la caméra
	  10,3 – 12,25 il arrache les électrodes et la perfusion, pivote vers le bord du lit
	  12,25 – 13,5 contre-plongée : il descend du lit et se tourne vers nous
	  13,5 – 14,35 gros plan : il hurle
	  14,35 – 15   contre-plongée : il fonce sur nous ; noir à 15

	timeline:sample(t) donne une image, dans le repère du lit (Cinematique.Origin) :
	caméra (secousses comprises) et champ de vision, placement de Moui (repère de ses pieds,
	voir MouiPose) et pose de ses os, matériel médical (pour Infirmerie.apply), lumières,
	fondu au noir.
]]

local Cinematique = {}

Cinematique.Duration = 15.4 -- secondes, noir final compris
Cinematique.Black = 15 -- coupe au noir
-- Repère du lit de Moui dans l'internat (même point que Plan.Infirmerie) : au sol, au
-- centre du lit, devant (pied du lit) tourné vers le sud.
Cinematique.Origin = CFrame.new(63, 0, -11.5) * CFrame.Angles(0, math.pi, 0)
-- Où il se tient à la fin (repère du lit) : Config.Moui.StartPosition dans l'internat.
Cinematique.EndFeet = Vector3.new(-5.5, 0, -6.5)

-- Une porte battante posée ouverte dans l'infirmerie boucherait des plans : à cacher si sa
-- charnière (position dans le monde) est à moins de 14 studs du lit, au même étage.
function Cinematique.hides(hinge: Vector3): boolean
	local d = hinge - Cinematique.Origin.Position
	return math.abs(d.Y) < 5 and Vector3.new(d.X, 0, d.Z).Magnitude < 14
end

local rad = math.rad
local V = Vector3.new

local function smooth(s: number): number
	s = math.clamp(s, 0, 1)
	return s * s * (3 - 2 * s)
end

local EASE = {
	smooth = smooth,
	linear = function(s: number): number
		return math.clamp(s, 0, 1)
	end,
	out = function(s: number): number -- démarre d'un coup, finit en douceur
		s = math.clamp(s, 0, 1)
		return 1 - (1 - s) ^ 3
	end,
	jolt = function(s: number): number -- démarre vite, finit en douceur (moins brutal que out)
		s = math.clamp(s, 0, 1)
		return 1 - (1 - s) ^ 2
	end,
	inq = function(s: number): number -- accélère (chute)
		s = math.clamp(s, 0, 1)
		return s * s
	end,
}

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

-- Impulsion douce entre t0 et t1 (0 → 1 → 0).
local function bump(t: number, t0: number, t1: number): number
	if t <= t0 or t >= t1 then
		return 0
	end
	return math.sin(math.pi * (t - t0) / (t1 - t0))
end

-- Clé encadrant t dans une liste triée { t = ... } : (a, b, progression 0..1 adoucie).
local function between(keys: { any }, t: number): (any, any, number)
	if t <= keys[1].t then
		return keys[1], keys[1], 0
	end
	for i = 1, #keys - 1 do
		local a, b = keys[i], keys[i + 1]
		if t < b.t then
			local s = (t - a.t) / (b.t - a.t)
			return a, b, (EASE[b.ease or "smooth"])(s)
		end
	end
	local last = keys[#keys]
	return last, last, 0
end

---------------------------------------------------------------------------------------
-- Caméra : sept plans, chacun avec un lent mouvement (position, point visé, champ) et sa
-- lumière d'appoint (position, point éclairé, force).

local SHOTS = {
	{
		t = 0,
		from = { V(-6.6, 4.4, -12.5), V(0.4, 3.4, 1), 52 },
		to = { V(-5.6, 4.1, -10), V(0.3, 3.5, 1.2), 50 },
		light = { V(-7.5, 8.6, -4), V(0, 3.4, 1.5), 1.6 },
	},
	{
		t = 4.2,
		from = { V(-1.25, 6.6, 4.8), V(-0.05, 4.1, 4.45), 40 },
		to = { V(-1.45, 5.55, 4.85), V(-0.27, 4.1, 4.6), 33 },
		light = { V(-3.6, 7.5, 3), V(0, 4.1, 4.6), 1.4 },
	},
	{
		t = 7.3,
		from = { V(4.8, 5.6, -7.2), V(0, 4.8, 1), 48 },
		to = { V(4.3, 5.4, -6.4), V(0.2, 5.4, 0.6), 44 },
		light = { V(-4, 7, -7), V(0, 6, 0.5), 3 },
	},
	{
		t = 10.3,
		from = { V(-6.9, 2.8, -6.8), V(-1.2, 4.8, 0.8), 48 },
		to = { V(-6.6, 2.6, -6), V(-1.8, 4.7, 0), 46 },
		light = { V(-8, 7.5, -3), V(-1, 6, 0.8), 2.6 },
	},
	{
		t = 12.25,
		from = { V(-4.5, 1.7, -11.2), V(-3.9, 4.9, -0.8), 54 },
		to = { V(-4.7, 1.8, -10.8), V(-5.3, 5.6, -2), 50 },
		light = { V(-7.8, 5.5, -12.5), V(-5.5, 5.8, -3), 3.2 },
	},
	{
		t = 13.5, -- le cri, en gros plan
		from = { V(-4.5, 5.7, -8), V(-5.25, 6.85, -3), 44 },
		to = { V(-4.7, 5.8, -7.3), V(-5.3, 6.95, -3), 40 },
		light = { V(-8.2, 5, -9), V(-5.3, 6.9, -3), 2.6 },
	},
	{
		t = 14.35,
		from = { V(-4.8, 1.9, -10.6), V(-5.4, 6.4, -3.5), 58 },
		to = { V(-4.95, 2, -10.4), V(-5.6, 6.4, -4.4), 62 },
		light = { V(-7.8, 5.5, -12.5), V(-5.5, 5.8, -4), 3.2 },
	},
}
Cinematique.Shots = SHOTS

-- Secousses : (instant, force) qui retombent vite, plus le cri qui dure.
local IMPACTS = {
	{ 7.5, 0.5 }, -- les sangles cèdent
	{ 8.8, 0.25 },
	{ 9.45, 0.6 }, -- le chariot se renverse
	{ 11.15, 0.2 },
	{ 11.92, 0.25 }, -- ses bottes touchent le sol
	{ 12.82, 0.3 },
	{ 13.1, 0.3 },
	{ 13.4, 0.4 },
	{ 14.55, 0.5 },
	{ 14.82, 0.8 },
}

local function shakeAt(t: number): number
	local m = 0
	for _, i in IMPACTS do
		if t >= i[1] then
			m += i[2] * math.exp(-(t - i[1]) * 6)
		end
	end
	return m + 0.55 * bump(t, 13.5, 14.45)
end

-- Comme CFrame.lookAt de Roblox (celui de Lune, qui fait tourner les tests, ne regarde pas
-- dans la bonne direction) : X à droite, Y en haut, regarde vers -Z.
local function lookAt(from: Vector3, to: Vector3, up: Vector3?): CFrame
	local look = (to - from).Unit
	local right = look:Cross(up or Vector3.yAxis).Unit
	return CFrame.fromMatrix(from, right, right:Cross(look))
end

local function shotAt(t: number): number
	local index = 1
	for i, shot in SHOTS do
		if t >= shot.t then
			index = i
		end
	end
	return index
end

local function camera(t: number): (CFrame, number)
	local index = shotAt(t)
	local shot = SHOTS[index]
	local finish = if SHOTS[index + 1] then SHOTS[index + 1].t else Cinematique.Duration
	local s = smooth((t - shot.t) / (finish - shot.t))
	local a, b = shot.from, shot.to
	local position = a[1]:Lerp(b[1], s)
	local target = a[2]:Lerp(b[2], s)
	local m = shakeAt(t)
	local wobble = CFrame.Angles(
		m * 0.035 * (math.sin(t * 61) + 0.5 * math.sin(t * 37)),
		m * 0.035 * (math.sin(t * 53 + 1) + 0.5 * math.sin(t * 29)),
		m * 0.02 * math.sin(t * 47 + 2)
	)
	return lookAt(position, target) * wobble, lerp(a[3], b[3], s)
end

---------------------------------------------------------------------------------------
-- Moui : placement (pivot entre ses hanches) et pose des os.

-- hip : position du pivot (MouiPose.Hip) dans le repère du lit ; pitch : basculé en
-- arrière (90 = couché sur le dos) ; yaw : tourné vers sa gauche (90 = vers l'est).
local BODY = {
	{ t = 0, hip = V(0, 3.24, 0.9), pitch = 90, yaw = 0 },
	{ t = 7.42, hip = V(0, 3.24, 0.9), pitch = 90, yaw = 0 },
	{ t = 7.93, hip = V(0, 3.22, 0.9), pitch = -8, yaw = 0, ease = "jolt" }, -- redressé d'un coup
	{ t = 8.15, hip = V(0, 3.2, 0.9), pitch = 2, yaw = 0 },
	{ t = 8.6, hip = V(0, 3.2, 0.9), pitch = 0, yaw = 0 },
	{ t = 10.95, hip = V(0, 3.2, 0.9), pitch = 0, yaw = 0 },
	{ t = 11.45, hip = V(-0.9, 3.24, 0.6), pitch = 5, yaw = 48 }, -- pivote, jambes hors du lit
	{ t = 11.95, hip = V(-2.15, 3.2, 0.25), pitch = 0, yaw = 90 },
	{ t = 12.25, hip = V(-2.3, 3.2, 0.25), pitch = -4, yaw = 90 },
	{ t = 12.65, hip = V(-3.75, 3.95, 0.2), pitch = -4, yaw = 86 }, -- il se hisse debout
	{ t = 12.95, hip = V(-4.75, 4.12, -0.6), pitch = 0, yaw = 48 },
	{ t = 13.35, hip = V(-5.3, 4.16, -1.95), pitch = 0, yaw = 4 }, -- se tourne vers nous
	{ t = 14.35, hip = V(-5.3, 4.16, -1.95), pitch = 0, yaw = 0 },
	{ t = 14.95, hip = V(-5.5, 4.223, -6.525), pitch = 0, yaw = 0, ease = "out" }, -- il fonce sur nous
	{ t = 15.4, hip = V(-5.5, 4.223, -6.525), pitch = 0, yaw = 0 },
}
Cinematique.Body = BODY

-- Pieds : chevilles (repère du lit), pied tourné (yaw, degrés) et pointe levée (tilt) ; entre
-- deux clés, le pied se lève de `lift` ; entre deux fois la même place, il ne glisse pas.
local BED_G, BED_D = V(-0.8, 3.02, -2.85), V(0.8, 3.02, -2.85) -- talons sur le matelas
local EDGE_G, EDGE_D = V(-4, 0.384, 1.2), V(-4, 0.384, -0.75) -- au sol, assis au bord du lit
local STEP_G, STEP_D = V(-5.55, 0.384, 0.35), V(-4.25, 0.384, -2.35)
local STAND_G = V(-6.4, 0.384, -1.85)
local CHARGE_D, CHARGE_G = V(-4.45, 0.384, -5.2), V(-6.45, 0.384, -7.6)
local FEET = {
	G = {
		{ t = 0, at = BED_G, yaw = 22, tilt = 68 },
		{ t = 11, at = BED_G, yaw = 22, tilt = 68 },
		{ t = 11.35, at = V(-2.9, 3.35, -1.7), yaw = 60, tilt = 40 },
		{ t = 11.65, at = V(-4.2, 1.7, 0.7), yaw = 88, tilt = 8 },
		{ t = 11.9, at = EDGE_G, yaw = 96, tilt = 0, ease = "inq" },
		{ t = 12.5, at = EDGE_G, yaw = 96, tilt = 0 },
		{ t = 12.82, at = STEP_G, yaw = 74, tilt = 0, lift = 0.35 },
		{ t = 13.12, at = STEP_G, yaw = 74, tilt = 0 },
		{ t = 13.4, at = STAND_G, yaw = 14, tilt = 0, lift = 0.4 },
		{ t = 14.52, at = STAND_G, yaw = 14, tilt = 0 },
		{ t = 14.82, at = CHARGE_G, yaw = 6, tilt = 0, lift = 0.7 },
	},
	D = {
		{ t = 0, at = BED_D, yaw = -22, tilt = 68 },
		{ t = 11.08, at = BED_D, yaw = -22, tilt = 68 },
		{ t = 11.5, at = V(-2.7, 3.4, -2), yaw = 50, tilt = 40 },
		{ t = 11.78, at = V(-4.2, 1.6, -0.95), yaw = 82, tilt = 8 },
		{ t = 12.02, at = EDGE_D, yaw = 80, tilt = 0, ease = "inq" },
		{ t = 12.8, at = EDGE_D, yaw = 80, tilt = 0 },
		{ t = 13.1, at = STEP_D, yaw = -8, tilt = 0, lift = 0.4 },
		{ t = 14.3, at = STEP_D, yaw = -8, tilt = 0 },
		{ t = 14.55, at = CHARGE_D, yaw = -4, tilt = 0, lift = 0.7 },
	},
}

-- Poses écrites en degrés : { Os = { rx, ry, rz } } (voir MouiPose pour les sens).
local function deg(spec: { [string]: { number } }): { [string]: any }
	local pose = {}
	for name, r in spec do
		pose[name] = { r = { rad(r[1]), rad(r[2]), rad(r[3]) } }
	end
	return pose
end

-- Respiration du respirateur : compression du soufflet (0 → 1), une période de 3,2 s.
local BREATH = 3.2
local function breath(t: number): number
	return 0.5 - 0.5 * math.cos(2 * math.pi * t / BREATH)
end

---------------------------------------------------------------------------------------
-- Cœur (moniteur) : fréquence, puis électrodes arrachées à 10,6 s.

local DISCONNECT = 10.6
local function bpm(t: number): number
	if t < 4.8 then
		return 52
	elseif t < 7.2 then
		return lerp(52, 128, (t - 4.8) / 2.4)
	end
	return lerp(128, 142, math.clamp((t - 7.2) / 3, 0, 1))
end

-- Forme d'un battement (ondes P, QRS, T) pour une phase de 0 à 1.
local function beat(phi: number): number
	local function g(center: number, width: number, height: number): number
		local x = (phi - center) / width
		return height * math.exp(-x * x)
	end
	return g(0.12, 0.035, 0.12)
		+ g(0.235, 0.012, -0.12)
		+ g(0.255, 0.016, 1)
		+ g(0.28, 0.014, -0.28)
		+ g(0.45, 0.05, 0.25)
end
-- (Calculée une fois : le moniteur en lit 256 points par image.)
local BEAT = {}
for i = 0, 511 do
	BEAT[i] = beat(i / 512)
end

---------------------------------------------------------------------------------------

export type Strap = { links: { CFrame }, len: number }
export type Frame = {
	t: number,
	camera: CFrame,
	fov: number,
	body: CFrame, -- repère de ses pieds (MouiPose)
	pose: { [string]: any },
	cart: CFrame,
	bellows: number,
	needle: number,
	lamp: boolean,
	glass: boolean,
	pole: CFrame,
	mask: CFrame,
	pads: { CFrame },
	lineEnd: Vector3,
	straps: { Strap },
	shards: { CFrame }?,
	trace: { number },
	rate: string,
	spo2: string,
	warn: boolean,
	blink: boolean,
	alarm: number,
	key: number,
	fill: CFrame, -- lumière d'appoint du plan
	fillLevel: number,
	eye: Vector3,
	eyeLevel: number,
	shake: number,
	fade: number,
}

local MASK_POINT = V(0, 7.2, -1.62) -- centre du masque sur son visage (repère du modèle)
Cinematique.MaskPoint = MASK_POINT
local PADS = { -- électrodes : (os, point du modèle, sur la peau)
	{ "Poitrine", V(0.62, 6.2, -0.98) },
	{ "Ventre", V(0.4, 5.6, -1.06) },
	{ "Ventre", V(-0.62, 5.5, -0.97) },
}
local PADS_FLOOR = { V(-3.3, 0.04, -0.6), V(-3.75, 0.04, 0.5), V(-3.1, 0.04, 1.6) }
local IV_POINT = V(-1.72, 5.45, -0.52) -- aiguille de la perfusion, pli du coude gauche
local IV_FLOOR = V(-3.2, 0.03, -1.6)
local MASK_FLOOR = CFrame.new(5.8, 0.45, -2) * CFrame.Angles(0, rad(35), 0) * CFrame.Angles(0, 0, rad(90)) -- sur le côté
-- Sangles : du bord du lit au milieu du corps (x, y), par-dessus lui ; l'autre moitié en miroir.
local STRAPS = {
	{ z = 2.75, over = { { 2.72, 2.5 }, { 2.42, 3.35 }, { 1.8, 4.05 }, { 1, 4.4 }, { 0, 4.55 } } }, -- poitrine
	{ z = -0.1, over = { { 2.72, 2.5 }, { 1.85, 3.5 }, { 1.2, 4.2 }, { 0.6, 4.35 }, { 0, 4.3 } } }, -- cuisses
}
Cinematique.StrapSegments = 9 -- maillons par moitié (Infirmerie.Segments.Strap)
local STRAP_BREAK = 7.5
local CART_TIP, CART_IMPACT = 8.75, 9.45
local POLE_TIP, POLE_IMPACT, POLE_ANGLE = 10.7, 11.15, 44
local GRAB_MASK, RELEASE_MASK = 8.55, 8.8
local GRAB_PADS, RELEASE_PADS = 10.5, 10.8
local RIP_MASK = 8.6

-- Instants clés (secondes), pour la bande-son (tools/gen_sons.py, via l'export de
-- dev/tests/cinematique.test.luau --sons).
Cinematique.Moments = {
	Oeil = 5.3, -- son œil s'allume
	Sangles = STRAP_BREAK,
	MasqueTenu = GRAB_MASK,
	MasqueArrache = RIP_MASK,
	MasqueLache = RELEASE_MASK,
	ChariotBascule = CART_TIP,
	ChariotChoc = CART_IMPACT,
	ElectrodesTenues = GRAB_PADS,
	Debranche = DISCONNECT,
	ElectrodesLachees = RELEASE_PADS,
	PerfusionArrachee = 10.75,
	PiedBascule = POLE_TIP,
	PiedChoc = POLE_IMPACT,
	Cri = 13.55,
	CriFin = 14.35,
	Elan = 14.35,
	Noir = Cinematique.Black,
}

function Cinematique.new(MouiPose: any, Infirmerie: any)
	local self = {}

	-- Phase cumulée du cœur, tous les 1/100 s.
	local phases = { 0 }
	local acc = 0
	for i = 1, math.ceil(Cinematique.Duration * 100) + 300 do
		acc += bpm((i - 1) / 100 - 3) / 60 / 100
		phases[i + 1] = acc
	end
	local function phaseAt(t: number): number
		local x = (t + 3) * 100
		local i = math.clamp(math.floor(x), 0, #phases - 2)
		return lerp(phases[i + 1], phases[i + 2], x - i)
	end

	-- Instants des pics du cœur (onde R : le bip du moniteur), jusqu'au débranchement.
	function self.beats(): { number }
		local list = {}
		local R = 0.255 -- phase du pic dans un battement (voir beat)
		local step = 0.001
		local t = 0
		while t < DISCONNECT do
			local a, b = phaseAt(t) - R, phaseAt(t + step) - R
			if math.floor(b) > math.floor(a) then
				local k = math.floor(b)
				table.insert(list, t + step * (k - a) / (b - a))
			end
			t += step
		end
		return list
	end

	local eyes = MouiPose.Eyes
	local OUT = { G = -1, D = 1 } -- côté de chaque main (X)

	-- Pose de base assis sur le lit, mains à plat sur le matelas ; `spec` : la posture du dos et de
	-- la tête ; `free` : bras qui ne s'appuie pas.
	local function seated(t: number, body: CFrame, spec: { [string]: { number } }, free: string?): any
		local pose = deg(spec)
		local heave = math.sin(t * 5.2) -- il souffle comme un bœuf
		pose.Poitrine = pose.Poitrine or { r = { 0, 0, 0 } }
		pose.Poitrine.r[1] += rad(2.5) * heave
		for _, side in { "G", "D" } do
			pose["Epaule" .. side] = { r = { 0, 0, rad(OUT[side] * (5 + 2.5 * heave)) } }
			MouiPose.hand(pose, side, 0.12)
			if not (free and free:find(side)) then
				local at = body:PointToObjectSpace(V(OUT[side] * 2.05, 2.66, 0.75))
				local out = V(OUT[side], 0.1, 0.35)
				MouiPose.grasp(pose, side, at, V(OUT[side] * 0.35, -0.25, -1), V(0, -1, 0), out, 1)
			end
		end
		return pose
	end

	-- Couché : inconscient, les yeux révulsés ; il ne respire que par la machine. Puis l'œil
	-- gauche se braque sur nous, la main droite tressaille, les poings se ferment.
	local function couche(t: number, body: CFrame): any
		local c = breath(t)
		local twitch = bump(t, 4.9, 5.25) + 1.6 * bump(t, 6.1, 6.5)
		local tense = smooth((t - 6.9) / 0.5)
		local awake = if t < 5.3 then 0 else 1 - math.exp(-(t - 5.3) * 26)
		local turn = smooth((t - 5.9) / 1.1)
		local pose = deg({
			Ventre = { 7 - 1.5 * c, 0, 0 },
			Poitrine = { 10 + 3.5 * c + 4 * tense, 0, 0 },
			Cou = { 20 - 4 * tense, 5 * turn, 0 },
			Tete = { -26 + 3 * math.sin(t * 40) * bump(t, 5.2, 5.5), 15 * turn, 4 * turn },
			Machoire = { -8 - 3 * c, 0, 0 },
			EpauleG = { 0, 0, -3 * c - 6 * tense },
			EpauleD = { 0, 0, 3 * c + 6 * tense },
		})
		for _, side in { "G", "D" } do
			local jerk = if side == "D" then twitch else 0.3 * twitch
			local at = V(OUT[side] * 2.15, 3.95 + 0.1 * jerk, 0.62 - 0.3 * jerk)
			MouiPose.hand(pose, side, math.clamp(0.2 + 0.4 * jerk + 0.8 * tense, 0, 1))
			MouiPose.grasp(
				pose,
				side,
				at,
				V(OUT[side] * 0.12, -1, -0.5 * jerk),
				V(OUT[side] * -0.35, 0, 1),
				V(OUT[side], 0, 0.2),
				1
			)
		end
		local lens = body:PointToObjectSpace(camera(t).Position)
		for side in OUT do
			local rolled = { rad(34 + 2 * math.sin(t * 23)), rad(if side == "G" then 6 else -8), 0 }
			pose["Oeil" .. side] = { r = rolled }
			MouiPose.eyeTo(pose, side, lens, rad(30), awake * (if side == "G" then 1 else 0.7))
		end
		return pose
	end

	-- Redressé d'un coup, bras projetés, bouche ouverte sous le masque.
	local function sursaut(t: number, body: CFrame): any
		local pose = seated(t, body, {
			Ventre = { -12, 0, 0 },
			Poitrine = { -12, 0, 0 },
			Cou = { 6, 0, 0 },
			Tete = { 6, 0, 0 },
			Machoire = { -22, 0, 0 },
			BrasG = { 62, 0, -16 },
			BrasD = { 70, 0, 20 },
			AvantBrasG = { 34, 0, 0 },
			AvantBrasD = { 26, 0, 0 },
			MainG = { -18, 0, 0 },
			MainD = { -18, 0, 0 },
		}, "GD")
		return pose
	end

	-- Repère de sa tête et point du masque, pour une pose dont le dos est réglé.
	local function maskGoal(pose: any): (CFrame, Vector3)
		local head = MouiPose.frameOf(pose, "Tete")
		return head, head * (MASK_POINT - MouiPose.Rest.Tete)
	end

	-- La main droite empoigne le masque par le côté.
	local function mainMasque(t: number, body: CFrame): any
		local pose = seated(t, body, {
			Ventre = { -10, 0, 0 },
			Poitrine = { -8, -6, 0 },
			Cou = { 0, -4, 0 },
			Tete = { -4 + 2 * math.sin(t * 31), -6, -5 },
			Machoire = { -10, 0, 0 },
		}, "D")
		local head, at = maskGoal(pose)
		MouiPose.hand(pose, "D", 0.42, 0.1)
		local side = head.Rotation
		MouiPose.grasp(
			pose,
			"D",
			at + side * V(0.3, -0.05, -0.22),
			side * V(-0.35, 0.9, -0.2),
			side * V(-0.75, 0, 0.65),
			V(0.9, -1, -0.1),
			1
		)
		return pose
	end

	-- Il l'arrache : le bras part loin sur sa droite, la tête part de l'autre côté.
	local function arrache(t: number, body: CFrame): any
		local pose = seated(t, body, {
			Ventre = { -6, -14, 0 },
			Poitrine = { -2, -14, 0 },
			Cou = { 6, 14, 6 },
			Tete = { 4, 22, 8 },
			Machoire = { -30, 0, 0 },
		}, "D")
		MouiPose.hand(pose, "D", 0.42, 0.1)
		MouiPose.grasp(pose, "D", V(3.3, 6.5, -1.6), V(0.8, 0.5, -0.5), V(-0.2, -0.5, 0.8), V(0.4, -1, 0.3), 1)
		return pose
	end

	-- Première bouffée d'air : la tête renversée, la bouche béante.
	local function bouffee(t: number, body: CFrame): any
		return seated(t, body, {
			Ventre = { -4, 0, 0 },
			Poitrine = { 6, 0, 0 },
			Cou = { 6, 0, 0 },
			Tete = { 14, 4, 5 },
			Machoire = { -34, 0, 0 },
		})
	end

	-- Voûté, il nous regarde par en dessous.
	local function fixe(t: number, body: CFrame): any
		local pose = seated(t, body, {
			Ventre = { -16, 0, 0 },
			Poitrine = { -12, -6, 0 },
			Cou = { 4, -12, 0 },
			Tete = { 6, -18, -9 },
			Machoire = { -12 - 3 * math.sin(t * 5.2), 0, 0 },
		})
		local lens = body:PointToObjectSpace(camera(t).Position)
		for side in OUT do
			MouiPose.eyeTo(pose, side, lens, rad(28), 1)
		end
		return pose
	end

	-- La main gauche se referme sur les électrodes.
	local function mainPoitrine(t: number, body: CFrame): any
		local pose = seated(t, body, {
			Ventre = { -14, 4, 0 },
			Poitrine = { -10, 6, 0 },
			Cou = { -8, 0, 0 },
			Tete = { -14, 4, 4 },
			Machoire = { -9, 0, 0 },
			OeilG = { -22, -6, 0 },
			OeilD = { -12, 0, 0 },
		}, "G")
		local function pad(i: number): Vector3
			local name = PADS[i][1]
			return MouiPose.frameOf(pose, name) * (PADS[i][2] - MouiPose.Rest[name])
		end
		local a, b = pad(1), pad(2)
		local chest = MouiPose.frameOf(pose, "Poitrine").Rotation
		MouiPose.hand(pose, "G", 0.45)
		MouiPose.grasp(
			pose,
			"G",
			(a + b) / 2 + chest * V(-0.1, 0, -0.14),
			chest * V(0.95, 0.2, -0.05),
			chest * V(0, 0, 1),
			V(-1, -0.6, -0.5),
			1
		)
		return pose
	end

	-- Il arrache les fils d'un revers.
	local function arracheFils(t: number, body: CFrame): any
		local pose = seated(t, body, {
			Ventre = { -8, 14, 0 },
			Poitrine = { -4, 14, 0 },
			Cou = { 2, 8, 0 },
			Tete = { 0, 12, -4 },
			Machoire = { -26, 0, 0 },
		}, "G")
		MouiPose.hand(pose, "G", 0.75)
		MouiPose.grasp(pose, "G", V(-3.4, 6, -1.7), V(-0.8, 0.2, -0.6), V(0.3, -0.6, 0.6), V(-0.4, -1, 0.3), 1)
		return pose
	end

	-- Assis au bord du lit, puis penché en avant, mains crispées sur le matelas.
	local function bord(lean: number)
		return function(t: number, body: CFrame): any
			local pose = deg({
				Ventre = { -12 - 10 * lean, 0, 0 },
				Poitrine = { -8 - 8 * lean + 2 * math.sin(t * 5.2), 0, 0 },
				Cou = { 2 + 4 * lean, -8 * lean, 0 },
				Tete = { 4 + 8 * lean, -16 * lean, -6 * lean },
				Machoire = { -14, 0, 0 },
				EpauleG = { 0, 0, -8 },
				EpauleD = { 0, 0, 8 },
			})
			for _, side in { "G", "D" } do
				MouiPose.hand(pose, side, 0.35)
				local at = V(OUT[side] * 1.95, 0, 0.15) + V(0, MouiPose.Hip.Y - 0.56, 0)
				MouiPose.grasp(pose, side, at, V(OUT[side] * 0.3, -0.35, -1), V(0, -1, 0), V(OUT[side], 0.2, 0.6), 1)
			end
			return pose
		end
	end

	-- Debout : il se déplie, se tourne vers nous, se ramasse, hurle, puis charge.
	local function debout(t: number, body: CFrame): any
		local charge = smooth((t - 14.35) / 0.4)
		local rise = 1 - smooth((t - 12.6) / 0.7)
		local pose = MouiPose.compute({
			phase = 1.2 + 4 * charge * (t - 14.35),
			walk = charge,
			run = charge,
			time = t * 1.6,
			wind = smooth((t - 13.3) / 0.14) * (1 - smooth((t - 13.5) / 0.1)) + 0.35 * rise,
			roar = smooth((t - 13.5) / 0.12) * (1 - smooth((t - 14.3) / 0.3)),
			reach = charge,
		})
		pose.Bassin.o[1], pose.Bassin.o[3] = 0, 0
		-- Vu d'en bas : il baisse la tête vers nous, sinon le cri ne montre que son menton.
		local down = smooth((t - 13.1) / 0.3)
		pose.Cou.r[1] -= rad(9) * down
		pose.Tete.r[1] -= rad(14) * down
		if t > 12.9 then -- son regard ne nous lâche plus
			local lens = body:PointToObjectSpace(camera(t).Position)
			for side in OUT do
				MouiPose.eyeTo(pose, side, lens, rad(26), 1)
			end
		end
		return pose
	end

	local POSE_KEYS = {
		{ t = 0, pose = couche },
		{ t = 7.42, pose = couche },
		{ t = 7.88, pose = sursaut, ease = "jolt" },
		{ t = 8.05, pose = sursaut },
		{ t = 8.45, pose = mainMasque },
		{ t = GRAB_MASK, pose = mainMasque },
		{ t = RELEASE_MASK, pose = arrache, ease = "jolt" },
		{ t = 9.2, pose = bouffee },
		{ t = 9.45, pose = bouffee },
		{ t = 9.8, pose = fixe },
		{ t = 10, pose = fixe },
		{ t = 10.4, pose = mainPoitrine },
		{ t = GRAB_PADS, pose = mainPoitrine },
		{ t = 10.75, pose = arracheFils, ease = "jolt" },
		{ t = 10.95, pose = arracheFils },
		{ t = 11.8, pose = bord(0) },
		{ t = 12.2, pose = bord(1) },
		{ t = 12.7, pose = debout },
		{ t = Cinematique.Duration, pose = debout },
	}

	-- Entre deux poses : chaque os tourne par le plus court chemin.
	local NONE = { r = { 0, 0, 0 } }
	local function blend(a: any, b: any, s: number): any
		if s <= 0 then
			return a
		end
		local pose = {}
		for _, name in MouiPose.Bones do
			local pa, pb = a[name] or NONE, b[name] or NONE
			local from = CFrame.Angles(pa.r[1], pa.r[2], pa.r[3])
			local x, y, z = from:Lerp(CFrame.Angles(pb.r[1], pb.r[2], pb.r[3]), s):ToEulerAnglesXYZ()
			pose[name] = { r = { x, y, z } }
			local oa, ob = pa.o, pb.o
			if oa or ob then
				local p, q = oa or { 0, 0, 0 }, ob or { 0, 0, 0 }
				pose[name].o = { lerp(p[1], q[1], s), lerp(p[2], q[2], s), lerp(p[3], q[3], s) }
			end
		end
		return pose
	end

	-- Placement de ses pieds (repère MouiPose) et pose des os à l'instant t.
	function self.moui(t: number): (CFrame, any)
		local a, b, s = between(BODY, t)
		local body = CFrame.new(a.hip:Lerp(b.hip, s))
			* CFrame.Angles(0, rad(lerp(a.yaw, b.yaw, s)), 0)
			* CFrame.Angles(rad(lerp(a.pitch, b.pitch, s)), 0, 0)
			* CFrame.new(-MouiPose.Hip)
		local ka, kb, ks = between(POSE_KEYS, t)
		local pose = blend(ka.pose(t, body), if ks > 0 then kb.pose(t, body) else nil, ks)
		for side, keys in FEET do
			local fa, fb, fs = between(keys, t)
			local at = fa.at:Lerp(fb.at, fs) + V(0, (fb.lift or 0) * math.sin(math.pi * fs), 0)
			local foot = CFrame.Angles(0, rad(lerp(fa.yaw, fb.yaw, fs)), 0)
				* CFrame.Angles(rad(lerp(fa.tilt, fb.tilt, fs)), 0, 0)
			local pole = V(OUT[side] * 0.25, 0.6, -1)
			MouiPose.legTo(pose, side, body:PointToObjectSpace(at), pole, body.Rotation:Inverse() * foot, 1)
		end
		return body, pose
	end

	-- Os résolus à l'instant t (gardés pour les appels suivants au même instant).
	local cachedT: number? = nil
	local cachedBody, cachedFrames, cachedPose = CFrame.identity, {} :: { [string]: CFrame }, nil :: any
	local function solved(t: number): (CFrame, { [string]: CFrame }, any)
		if t ~= cachedT then
			local body, pose = self.moui(t)
			cachedT, cachedBody, cachedFrames, cachedPose = t, body, MouiPose.solve(pose), pose
		end
		return cachedBody, cachedFrames, cachedPose
	end

	-- Repère d'un os (dans le repère du lit) à l'instant t, au point q du modèle.
	local function bone(t: number, name: string, q: Vector3): CFrame
		local body, frames = solved(t)
		return body * frames[name] * CFrame.new(q - MouiPose.Rest[name])
	end
	self.bone = bone

	local Y90 = CFrame.Angles(0, rad(90), 0) -- électrode : son axe X sort de la peau
	local FLAT = CFrame.Angles(0, 0, rad(90)) -- électrode à plat au sol
	local releaseMask: CFrame? = nil
	local maskGrip: CFrame? = nil
	local padRelease: { CFrame }? = nil

	local function maskAt(t: number): CFrame
		if t < GRAB_MASK then
			return bone(t, "Tete", MASK_POINT)
		end
		local grip = maskGrip
		if not grip then
			local hand = bone(GRAB_MASK, "MainD", MouiPose.Rest.MainD)
			grip = hand:Inverse() * bone(GRAB_MASK, "Tete", MASK_POINT)
			maskGrip = grip
		end
		if t < RELEASE_MASK then
			return bone(t, "MainD", MouiPose.Rest.MainD) * (grip :: CFrame)
		end
		local from = releaseMask
		if not from then
			from = bone(RELEASE_MASK, "MainD", MouiPose.Rest.MainD) * (grip :: CFrame)
			releaseMask = from
		end
		local s = math.clamp((t - RELEASE_MASK) / 0.45, 0, 1)
		local p = (from :: CFrame).Position:Lerp(MASK_FLOOR.Position, s) + V(0, 1.6 * 4 * s * (1 - s), 0)
		local spin = CFrame.Angles(0, 0, rad(540) * s)
		local rot = (from :: CFrame).Rotation:Lerp(MASK_FLOOR.Rotation, smooth(s)) * spin:Lerp(CFrame.identity, s)
		if s >= 1 then
			local slide = math.clamp((t - RELEASE_MASK - 0.45) / 0.3, 0, 1)
			p = MASK_FLOOR.Position + V(0.2, 0, -0.25) * EASE.out(slide)
			rot = MASK_FLOOR.Rotation
		end
		return CFrame.new(V(p.X, math.max(p.Y, 0.45), p.Z)) * rot
	end

	-- Électrodes dans sa paume gauche (repère de l'os MainG) : il les rassemble dans sa main
	-- pendant qu'elle est sur sa poitrine, puis les arrache.
	local palm = (MouiPose.Rest.DoigtsG - MouiPose.Rest.MainG) * 0.75
	local inHand = {
		CFrame.new(palm + V(0.12, 0.05, -0.12)) * Y90,
		CFrame.new(palm + V(-0.1, 0.08, -0.1)) * Y90,
		CFrame.new(palm + V(0, -0.1, -0.14)) * Y90,
	}
	local function padsAt(t: number): { CFrame }
		if t < GRAB_PADS then
			local list = {}
			local gather = smooth((t - (GRAB_PADS - 0.5)) / 0.45)
			local hand = if gather > 0 then bone(t, "MainG", MouiPose.Rest.MainG) else nil
			for i, pad in PADS do
				local on = bone(t, pad[1], pad[2]) * Y90
				table.insert(list, if hand then on:Lerp(hand * inHand[i], gather) else on)
			end
			return list
		end
		local grip = inHand
		if t < RELEASE_PADS then
			local hand = bone(t, "MainG", MouiPose.Rest.MainG)
			local list = {}
			for _, g in grip :: { CFrame } do
				table.insert(list, hand * g)
			end
			return list
		end
		local from = padRelease
		if not from then
			local hand = bone(RELEASE_PADS, "MainG", MouiPose.Rest.MainG)
			from = {}
			for _, g in grip :: { CFrame } do
				table.insert(from, hand * g)
			end
			padRelease = from
		end
		local s = EASE.inq((t - RELEASE_PADS) / 0.45)
		local list = {}
		for i, f in from :: { CFrame } do
			local to = CFrame.new(PADS_FLOOR[i]) * FLAT
			table.insert(list, f:Lerp(to, s))
		end
		return list
	end

	local function lineAt(t: number): Vector3
		if t < 10.75 then
			return bone(t, "AvantBrasG", IV_POINT).Position
		end
		local from = bone(10.75, "AvantBrasG", IV_POINT).Position
		return from:Lerp(IV_FLOOR, EASE.inq((t - 10.75) / 0.4))
	end

	local function cartAt(t: number): CFrame
		local hw = Infirmerie.Cart.HalfWidth
		local angle = 0
		if t >= CART_IMPACT then
			angle = 90 - 7 * bump(t, CART_IMPACT, CART_IMPACT + 0.3)
		elseif t >= CART_TIP then
			angle = 90 * EASE.inq((t - CART_TIP) / (CART_IMPACT - CART_TIP))
		end
		local drag = V(0, 0, -0.3 * smooth((t - 8.7) / 0.12)) -- le tuyau le tire d'abord vers le lit
		return Infirmerie.Layout.Cart
			* CFrame.new(drag)
			* CFrame.new(hw, 0, 0)
			* CFrame.Angles(0, 0, -rad(angle))
			* CFrame.new(-hw, 0, 0)
	end

	local function poleAt(t: number): CFrame
		local angle = 0
		if t >= POLE_IMPACT then
			angle = POLE_ANGLE - 4 * bump(t, POLE_IMPACT, POLE_IMPACT + 0.22)
		elseif t >= POLE_TIP then
			angle = POLE_ANGLE * EASE.inq((t - POLE_TIP) / (POLE_IMPACT - POLE_TIP))
		end
		local h = Infirmerie.Pole.Hinge
		return Infirmerie.Layout.Pole * CFrame.new(h) * CFrame.Angles(0, 0, rad(angle)) * CFrame.new(-h)
	end

	-- Sangles : chaque moitié est une chaîne de maillons partant du bord du lit, posée par-dessus
	-- lui ; elles cèdent quand il se redresse, claquent en l'air et retombent le long du lit.
	local LINKS = Cinematique.StrapSegments
	local chains = {}
	for i, strap in STRAPS do
		local over = {}
		local total = 0
		for k, p in strap.over do
			over[k] = V(p[1], p[2], 0)
			total += if k > 1 then (over[k] - over[k - 1]).Magnitude else 0
		end
		local len = total / LINKS
		local function along(d: number): Vector3
			for k = 2, #over do
				local piece = (over[k] - over[k - 1]).Magnitude
				if d <= piece or k == #over then
					return over[k - 1]:Lerp(over[k], math.min(d / piece, 1))
				end
				d -= piece
			end
			return over[#over]
		end
		-- Angle de chaque maillon, tendu sur lui puis pendu (couché au sol s'il est trop long).
		local tight, loose = {}, {}
		local y = strap.over[1][2]
		for k = 1, LINKS do
			local d = along(k * len) - along((k - 1) * len)
			tight[k] = math.atan2(d.Y, d.X)
			local down = y - len > 0.1
			loose[k] = if down then rad(-86 + 5 * math.sin(k * 2 + i)) else rad(6 * math.sin(k * 3))
			y -= if down then len * math.sin(-loose[k]) else 0
		end
		chains[i] = { z = strap.z, from = over[1], len = len, tight = tight, loose = loose }
	end

	-- (Tendues, puis tombées : toujours la même table, que Infirmerie.apply ne repose pas.)
	local strapsBefore, strapsAfter = nil :: { Strap }?, nil :: { Strap }?
	local function strapsAt(t: number): { Strap }
		local settled = t > STRAP_BREAK + 1.2
		local kept = if t < STRAP_BREAK then strapsBefore elseif settled then strapsAfter else nil
		if kept then
			return kept
		end
		local list = {}
		for i, chain in chains do
			for _, side in { 1, -1 } do
				local links = {}
				local at = chain.from
				for k = 1, LINKS do
					-- Le bout suit avec du retard (coup de fouet), et rebondit un peu.
					local u = t - STRAP_BREAK - 0.018 * k - (if side < 0 then 0.03 else 0) - 0.02 * i
					local s = smooth(u / 0.38)
					local whip = 0.5 * bump(u, 0.05, 0.42) * k / LINKS + 0.1 * bump(u, 0.38, 0.8)
					local a = lerp(chain.tight[k], chain.loose[k], s) + whip
					local d = V(math.cos(a), math.sin(a), 0)
					local to = at + d * chain.len
					to = V(to.X, math.max(to.Y, 0.05), 0)
					local x = (to - at).Unit
					local n = V(x.Y, -x.X, 0) -- le dessus du cuir
					local middle = (at + to) / 2
					links[k] = CFrame.fromMatrix(
						V(middle.X * side, middle.Y, chain.z),
						V(x.X * side, x.Y, 0),
						V(n.X * side, n.Y, 0)
					)
					at = to
				end
				table.insert(list, { links = links, len = chain.len })
			end
		end
		if t < STRAP_BREAK then
			strapsBefore = list
		elseif settled then
			strapsAfter = list
		end
		return list
	end

	local shardTargets: { CFrame } = {}
	local glassAt = cartAt(CART_IMPACT) * Infirmerie.Cart.Glass
	do
		local seed = 7
		local function rnd(): number
			seed = (seed * 16807) % 2147483647
			return seed / 2147483647
		end
		for i = 1, 10 do
			local a = (i / 10) * 2 * math.pi + rnd() * 0.5
			local r = 0.8 + rnd() * 1.6
			local x = math.min(glassAt.X + math.cos(a) * r, 8.2)
			local z = glassAt.Z + math.sin(a) * r
			table.insert(shardTargets, CFrame.new(x, 0.03, z) * CFrame.Angles(0, rnd() * 6.28, 0))
		end
	end

	local function shardsAt(t: number): { CFrame }?
		if t < CART_IMPACT then
			return nil
		end
		local s = EASE.out((t - CART_IMPACT) / 0.5)
		local list = {}
		for _, target in shardTargets do
			local p = glassAt:Lerp(target.Position, s) + V(0, 0.6 * 4 * s * (1 - s), 0)
			table.insert(list, CFrame.new(p) * target.Rotation)
		end
		return list
	end

	local function trace(t: number): { number }
		local values = {}
		local window = 2.6
		local n = Infirmerie.Trace
		for i = 1, n do
			local best = 0
			for k = 0, 3 do
				local tau = t - (1 - (i - 1 + k / 4) / (n - 1)) * window
				if tau < DISCONNECT then
					local v = BEAT[math.floor(phaseAt(tau) % 1 * 512)]
					if math.abs(v) > math.abs(best) then
						best = v
					end
				end
			end
			values[i] = best
		end
		return values
	end

	-- Lumière de cinéma : grésille quand il se redresse, au choc du chariot et au cri.
	local function keyLight(t: number): number
		local k = 1
		if t > 7.5 and t < 7.8 then
			k = if math.sin(t * 90) > 0.2 then 1 else 0.15
		elseif t > 9.45 and t < 9.6 then
			k = 0.35
		elseif t > 13.5 and t < 14.2 then
			k = if math.sin(t * 70) > 0.6 then 0.25 else 1
		end
		return k
	end

	function self.sample(t: number): Frame
		local cam, fov = camera(t)
		local body, frames, pose = solved(t)
		local light = SHOTS[shotAt(t)].light
		local c = breath(math.min(t, CART_IMPACT))
		local alarm = 0
		if t >= RIP_MASK then
			alarm = math.clamp(0.5 + 0.7 * math.sin(2 * math.pi * 2 * (t - RIP_MASK)), 0, 1)
		end
		local disconnected = t >= DISCONNECT
		local spo2 = if t < RIP_MASK
			then "96"
			else tostring(math.round(lerp(96, 86, math.clamp((t - RIP_MASK) / 2, 0, 1))))
		return {
			t = t,
			camera = cam,
			fov = fov,
			body = body,
			pose = pose,
			cart = cartAt(t),
			bellows = c,
			needle = c * (1 - smooth((t - RIP_MASK) / 0.3)),
			lamp = t >= RIP_MASK and t < CART_IMPACT and (t * 4) % 1 < 0.5,
			glass = t < CART_IMPACT,
			pole = poleAt(t),
			mask = maskAt(t),
			pads = padsAt(t),
			lineEnd = lineAt(t),
			straps = strapsAt(t),
			shards = shardsAt(t),
			trace = trace(t),
			rate = if disconnected then "---" else tostring(math.round(bpm(t))),
			spo2 = if disconnected then "--" else spo2,
			warn = disconnected,
			blink = (t * 2) % 1 < 0.65,
			alarm = alarm,
			key = keyLight(t),
			fill = lookAt(light[1], light[2]),
			fillLevel = light[3] * (0.35 + 0.65 * keyLight(t)),
			eye = (body * frames.Tete * (eyes.G - MouiPose.Rest.Tete)),
			eyeLevel = smooth((t - 5.3) / 0.5),
			shake = shakeAt(t),
			fade = if t >= Cinematique.Black then 1 else 1 - smooth(t / 1.2),
		}
	end

	-- État du matériel après le réveil (posé dans l'internat par MapService).
	function self.final(): Frame
		local f = self.sample(Cinematique.Duration)
		f.alarm = 1
		f.blink = true
		return f
	end

	return self
end

return Cinematique
