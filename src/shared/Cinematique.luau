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
	  12,25 – 15   contre-plongée : il descend du lit, se tourne vers nous, hurle, fonce ;
	               noir à 15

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
-- Caméra : cinq plans, chacun avec un lent mouvement (position, point visé, champ).

local SHOTS = {
	{ t = 0, from = { V(-6.6, 4.4, -12.5), V(0.4, 3.4, 1), 52 }, to = { V(-5.6, 4.1, -10), V(0.3, 3.5, 1.2), 50 } },
	{ t = 4.2, from = { V(-1.7, 6.5, 3.2), V(-0.05, 4, 4.5), 40 }, to = { V(-1.4, 6.1, 3.5), V(-0.1, 3.95, 4.6), 33 } },
	{ t = 7.3, from = { V(4.8, 5.6, -7.2), V(0, 4.6, 1), 50 }, to = { V(4.3, 5.4, -6.4), V(0.3, 5, 0.6), 50 } },
	{ t = 10.3, from = { V(-6.9, 2.8, -6.8), V(-1.2, 4.6, 0.8), 48 }, to = { V(-6.6, 2.6, -6), V(-1.8, 4.3, 0), 48 } },
	{
		t = 12.25,
		from = { V(-4.6, 1.5, -11.6), V(-3.6, 5, -0.8), 56 },
		to = { V(-4.8, 1.3, -12.4), V(-5.5, 6.4, -5.4), 60 },
	},
}
Cinematique.Shots = SHOTS

-- Secousses : (instant, force) qui retombent vite, plus le cri qui dure.
local IMPACTS = { { 7.5, 0.5 }, { 8.8, 0.25 }, { 9.45, 0.6 }, { 11.15, 0.2 }, { 12.65, 0.3 }, { 14.85, 0.8 } }

local function shakeAt(t: number): number
	local m = 0
	for _, i in IMPACTS do
		if t >= i[1] then
			m += i[2] * math.exp(-(t - i[1]) * 6)
		end
	end
	return m + 0.45 * bump(t, 13.4, 14.35)
end

-- Comme CFrame.lookAt de Roblox (celui de Lune, qui fait tourner les tests, ne regarde pas
-- dans la bonne direction) : X à droite, Y en haut, regarde vers -Z.
local function lookAt(from: Vector3, to: Vector3, up: Vector3?): CFrame
	local look = (to - from).Unit
	local right = look:Cross(up or Vector3.yAxis).Unit
	return CFrame.fromMatrix(from, right, right:Cross(look))
end

local function camera(t: number): (CFrame, number)
	local index = 1
	for i, shot in SHOTS do
		if t >= shot.t then
			index = i
		end
	end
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
	{ t = 0, hip = V(0, 3.43, 0), pitch = 90, yaw = 0 },
	{ t = 7.45, hip = V(0, 3.43, 0), pitch = 90, yaw = 0 },
	{ t = 7.9, hip = V(0, 3.05, 0.05), pitch = -8, yaw = 0, ease = "jolt" }, -- redressé d'un coup
	{ t = 8.15, hip = V(0, 3.05, 0.05), pitch = 2, yaw = 0 },
	{ t = 8.6, hip = V(0, 3.05, 0.05), pitch = 0, yaw = 0 },
	{ t = 11, hip = V(0, 3.05, 0.05), pitch = 0, yaw = 0 },
	{ t = 11.9, hip = V(-2, 3.05, 0.1), pitch = 0, yaw = 90 }, -- pivote, jambes hors du lit
	{ t = 12.25, hip = V(-3.2, 3, 0), pitch = 0, yaw = 90 },
	{ t = 12.75, hip = V(-4.4, 3.35, -0.2), pitch = 0, yaw = 90 }, -- debout
	{ t = 12.85, hip = V(-4.4, 3.35, -0.2), pitch = 0, yaw = 90 },
	{ t = 13.35, hip = V(-5.5, 3.35, -1.88), pitch = 0, yaw = 0 }, -- se tourne vers nous
	{ t = 14.3, hip = V(-5.5, 3.35, -1.88), pitch = 0, yaw = 0 },
	{ t = 14.9, hip = V(-5.5, 3.35, -6.38), pitch = 0, yaw = 0, ease = "out" }, -- il fonce sur nous
	{ t = 15.4, hip = V(-5.5, 3.35, -6.38), pitch = 0, yaw = 0 },
}
Cinematique.Body = BODY

-- Poses écrites en degrés : { Os = { rx, ry, rz } } (voir MouiPose pour les sens).
local ARMS_DOWN = 16
local function deg(spec: { [string]: { number } }): { [string]: any }
	local pose = {}
	for name, r in spec do
		pose[name] = { r = { rad(r[1]), rad(r[2]), rad(r[3]) } }
	end
	return pose
end

local function merge(base: { [string]: any }, over: { [string]: any }): { [string]: any }
	local pose = table.clone(base)
	for name, p in over do
		pose[name] = p
	end
	return pose
end

local LEGS_SIT = { CuisseG = { 90, 0, 0 }, CuisseD = { 90, 0, 0 } }
local function sitting(spec: { [string]: { number } }): { [string]: any }
	local full = table.clone(LEGS_SIT)
	for k, v in spec do
		full[k] = v
	end
	return deg(full)
end

local POSES = {
	Couche = deg({ -- bras le long du corps, mains posées sur le matelas
		BrasG = { -16, 0, ARMS_DOWN },
		BrasD = { -16, 0, -ARMS_DOWN },
		AvantBrasG = { -4, 0, 0 },
		AvantBrasD = { -4, 0, 0 },
		MainG = { 0, 0, 0 },
		MainD = { 0, 0, 0 },
		Cou = { 14, 0, 0 },
		Tete = { 10, 0, 0 },
	}),
	Sursaut = sitting({
		Ventre = { -14, 0, 0 },
		Poitrine = { -4, 0, 0 },
		Cou = { -8, 0, 0 },
		Tete = { -6, 0, 0 },
		BrasG = { 38, 0, ARMS_DOWN - 12 },
		BrasD = { 38, 0, -(ARMS_DOWN - 12) },
		AvantBrasG = { 30, 0, 0 },
		AvantBrasD = { 30, 0, 0 },
	}),
	Assis = sitting({
		Ventre = { -10, 0, 0 },
		Cou = { -4, 0, 0 },
		BrasG = { 20, 0, ARMS_DOWN },
		BrasD = { 20, 0, -ARMS_DOWN },
		AvantBrasG = { 25, 0, 0 },
		AvantBrasD = { 25, 0, 0 },
	}),
	-- Main droite sur le masque (angles cherchés par dev/tests/cinematique.test.luau).
	MainMasque = sitting({
		Ventre = { -10, 0, 0 },
		Tete = { -10, -5, 0 },
		BrasG = { 20, 0, ARMS_DOWN },
		AvantBrasG = { 25, 0, 0 },
		BrasD = { 90, 70, -4 },
		AvantBrasD = { 1, 55, 0 },
		MainD = { 49, 0, 0 },
	}),
	Arrache = sitting({
		Ventre = { -10, -18, 0 },
		Poitrine = { 0, -8, 0 },
		Tete = { -4, -22, 0 },
		BrasG = { 25, 0, ARMS_DOWN },
		AvantBrasG = { 25, 0, 0 },
		BrasD = { 55, 0, 62 },
		AvantBrasD = { 12, 0, 0 },
		MainD = { -10, 0, 0 },
	}),
	Souffle = sitting({
		Ventre = { -12, -6, 0 },
		Tete = { -8, 10, 0 },
		BrasG = { 22, 0, ARMS_DOWN },
		AvantBrasG = { 25, 0, 0 },
		BrasD = { 28, 0, 4 },
		AvantBrasD = { 24, 0, 0 },
	}),
	-- Main gauche sur les électrodes de la poitrine (angles cherchés par le test).
	MainPoitrine = sitting({
		Ventre = { -12, 4, 0 },
		Tete = { -20, 8, 0 },
		BrasD = { 25, 0, 20 },
		AvantBrasD = { 20, 0, 0 },
		BrasG = { 44, -41, 36 },
		AvantBrasG = { 25, -60, 0 },
		MainG = { 45, 0, 0 },
	}),
	ArracheFils = sitting({
		Ventre = { -10, 15, 0 },
		Tete = { -6, 18, 0 },
		BrasD = { 25, 0, 10 },
		AvantBrasD = { 20, 0, 0 },
		BrasG = { 45, 0, -70 },
		AvantBrasG = { 15, 0, 0 },
	}),
	Lache = sitting({
		Ventre = { -12, 4, 0 },
		Tete = { -8, 6, 0 },
		BrasD = { 20, 0, -4 },
		AvantBrasD = { 20, 0, 0 },
		BrasG = { 25, 0, -20 },
		AvantBrasG = { 20, 0, 0 },
	}),
	Bord = deg({
		CuisseG = { 88, 0, 0 },
		CuisseD = { 88, 0, 0 },
		JambeG = { -88, 0, 0 },
		JambeD = { -88, 0, 0 },
		Ventre = { -18, 0, 0 },
		Tete = { -10, 0, 0 },
		BrasG = { -10, 0, ARMS_DOWN + 6 },
		BrasD = { -10, 0, -(ARMS_DOWN + 6) },
		AvantBrasG = { 8, 0, 0 },
		AvantBrasD = { 8, 0, 0 },
	}),
	Releve = deg({
		CuisseG = { 50, 0, 0 },
		CuisseD = { 50, 0, 0 },
		JambeG = { -55, 0, 0 },
		JambeD = { -55, 0, 0 },
		PiedG = { 8, 0, 0 },
		PiedD = { 8, 0, 0 },
		Ventre = { -32, 0, 0 },
		Cou = { -10, 0, 0 },
		BrasG = { 40, 0, ARMS_DOWN },
		BrasD = { 40, 0, -ARMS_DOWN },
		AvantBrasG = { 30, 0, 0 },
		AvantBrasD = { 30, 0, 0 },
	}),
}
Cinematique.Poses = POSES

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

---------------------------------------------------------------------------------------

export type Strap = { cf: CFrame, len: number }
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
	eye: Vector3,
	eyeLevel: number,
	shake: number,
	fade: number,
}

local MASK_POINT = V(0, 7.48, -0.8) -- centre du masque sur son visage (repère du modèle)
local EYE_POINT = V(-0.13, 7.78, -0.62) -- son œil vivant (le gauche)
local PADS = { -- électrodes : (os, point du modèle)
	{ "Poitrine", V(0.55, 6.25, -0.74) },
	{ "Poitrine", V(-0.55, 6.25, -0.74) },
	{ "Ventre", V(0, 5.1, -1.32) },
}
local PADS_FLOOR = { V(-3.3, 0.03, -0.6), V(-3.75, 0.03, 0.4), V(-3.1, 0.03, 1.3) }
local IV_POINT = V(-2.3, 5.25, 0.15) -- aiguille de la perfusion, avant-bras gauche
local IV_FLOOR = V(-3.2, 0.03, -1.6)
local MASK_FLOOR = CFrame.new(5.8, 0.45, -2) * CFrame.Angles(0, rad(35), 0) * CFrame.Angles(0, 0, rad(90)) -- sur le côté
local STRAPS = { { z = 2.65, top = 4.32 }, { z = -1.05, top = 3.96 } } -- poitrine, cuisses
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
	Cri = 13.45,
	CriFin = 14.3,
	Elan = 14.3,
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

	local idle = MouiPose.compute({ phase = 0, walk = 0, run = 0, reach = 0, roar = 0, look = 0, time = 0 })

	local function couche(t: number)
		local c = breath(t)
		local twitch = bump(t, 4.9, 5.25) + 1.6 * bump(t, 6.1, 6.5)
		return merge(
			POSES.Couche,
			deg({
				BrasG = { -16, 0, ARMS_DOWN },
				BrasD = { -16 + 8 * twitch, 0, -ARMS_DOWN },
				AvantBrasD = { -4 + 18 * twitch, 0, 0 },
				MainD = { 35 * twitch, 0, 0 }, -- sa main se soulève : elle tressaille
				Poitrine = { -3 * c, 0, 0 },
				Ventre = { -1.5 * c, 0, 0 },
				Tete = { 10, -10 * bump(t, 6.2, 7.4), 0 },
			})
		)
	end
	local function walking(t: number)
		local phase = (t - 12.85) * 4.6 / MouiPose.Stride.Walk * 2 * math.pi
		return MouiPose.compute({ phase = phase, walk = 1, run = 0, reach = 0, roar = 0, look = 0, time = t })
	end
	local function roaring(t: number)
		local pose = MouiPose.compute({ phase = 0, walk = 0, run = 0, reach = 0, roar = 1, look = 0, time = t })
		local shiver = rad(3) * math.sin(t * 57)
		local function add(name: string, rx: number, ry: number, rz: number)
			local r = pose[name].r
			pose[name] = { r = { r[1] + rad(rx), r[2] + rad(ry), r[3] + rad(rz) }, o = pose[name].o }
		end
		add("Poitrine", 6, 0, 0)
		add("Tete", 6, math.deg(shiver), 0)
		add("BrasG", -10, 0, 34) -- bras moins écartés (le mur est tout près), griffes levées
		add("BrasD", -10, 0, -34)
		add("AvantBrasG", 30, 0, 0)
		add("AvantBrasD", 30, 0, 0)
		return pose
	end
	local function lunging(t: number)
		local pose =
			MouiPose.compute({ phase = math.pi / 2, walk = 1, run = 1, reach = 1, roar = 0, look = 0, time = t })
		local function add(name: string, rx: number, rz: number)
			local r = pose[name].r
			pose[name] = { r = { r[1] + rad(rx), r[2], r[3] + rad(rz) }, o = pose[name].o }
		end
		add("Ventre", -10, 0)
		add("BrasG", 0, 24)
		add("BrasD", 0, -24)
		return pose
	end
	local function static(pose: any)
		return function(_: number)
			return pose
		end
	end

	local POSE_KEYS = {
		{ t = 0, pose = couche },
		{ t = 7.45, pose = couche },
		{ t = 7.9, pose = static(POSES.Sursaut), ease = "jolt" },
		{ t = 8.1, pose = static(POSES.Assis) },
		{ t = 8.45, pose = static(POSES.MainMasque) },
		{ t = GRAB_MASK, pose = static(POSES.MainMasque) },
		{ t = RELEASE_MASK, pose = static(POSES.Arrache), ease = "smooth" },
		{ t = 9.5, pose = static(POSES.Souffle) },
		{ t = 10, pose = static(POSES.MainPoitrine) },
		{ t = GRAB_PADS, pose = static(POSES.MainPoitrine) },
		{ t = 10.75, pose = static(POSES.ArracheFils), ease = "smooth" },
		{ t = 11, pose = static(POSES.Lache) },
		{ t = 11.9, pose = static(POSES.Bord) },
		{ t = 12.25, pose = static(POSES.Releve) },
		{ t = 12.75, pose = static(idle) },
		{ t = 12.85, pose = static(idle) },
		{ t = 13.35, pose = walking },
		{ t = 13.45, pose = roaring },
		{ t = 14.3, pose = roaring },
		{ t = 14.9, pose = lunging, ease = "out" },
		{ t = Cinematique.Duration, pose = lunging },
	}

	local function blend(a: any, b: any, s: number): any
		local pose = {}
		for _, name in MouiPose.Bones do
			local pa, pb = a[name], b[name]
			local ra = if pa then pa.r else { 0, 0, 0 }
			local rb = if pb then pb.r else { 0, 0, 0 }
			local oa = if pa and pa.o then pa.o else nil
			local ob = if pb and pb.o then pb.o else nil
			local p: any = { r = { lerp(ra[1], rb[1], s), lerp(ra[2], rb[2], s), lerp(ra[3], rb[3], s) } }
			if oa or ob then
				local x, y = oa or { 0, 0, 0 }, ob or { 0, 0, 0 }
				p.o = { lerp(x[1], y[1], s), lerp(x[2], y[2], s), lerp(x[3], y[3], s) }
			end
			pose[name] = p
		end
		return pose
	end

	-- Placement de ses pieds (repère MouiPose) et pose des os à l'instant t.
	function self.moui(t: number): (CFrame, any)
		local a, b, s = between(BODY, t)
		local hip = a.hip:Lerp(b.hip, s)
		local pitch = lerp(a.pitch, b.pitch, s)
		local yaw = lerp(a.yaw, b.yaw, s)
		local body = CFrame.new(hip)
			* CFrame.Angles(0, rad(yaw), 0)
			* CFrame.Angles(rad(pitch), 0, 0)
			* CFrame.new(-MouiPose.Hip)
		local ka, kb, ks = between(POSE_KEYS, t)
		return body, blend(ka.pose(t), kb.pose(t), ks)
	end

	-- Os résolus à l'instant t (gardés pour les appels suivants au même instant).
	local cachedT, cachedBody, cachedFrames = nil :: number?, CFrame.identity, {} :: { [string]: CFrame }
	local function solved(t: number): (CFrame, { [string]: CFrame })
		if t ~= cachedT then
			local body, pose = self.moui(t)
			cachedT, cachedBody, cachedFrames = t, body, MouiPose.solve(pose)
		end
		return cachedBody, cachedFrames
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
	local palm = (MouiPose.Fingertips.G - MouiPose.Rest.MainG) * 0.5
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

	-- Sangles : chaque moitié part du bord du lit ; elles cèdent quand il se redresse et
	-- retombent le long du lit.
	local function strapsAt(t: number): { Strap }
		local list = {}
		local s = EASE.out((t - STRAP_BREAK) / 0.45)
		for _, strap in STRAPS do
			for _, side in { 1, -1 } do
				local anchor = V(side * 2.75, 2.5, strap.z)
				local top = V(0, strap.top, strap.z)
				local d0 = top - anchor
				local a0 = math.atan2(d0.Y, d0.X)
				local a1 = math.atan2(-1, side * 0.12)
				if side < 0 then
					a1 += 2 * math.pi -- par-dessus, vers l'extérieur du lit
				end
				local a = lerp(a0, a1, s)
				local len = lerp(d0.Magnitude, 2.3, s)
				local dir = V(math.cos(a), math.sin(a), 0)
				local center = anchor + dir * (len / 2)
				local cf = CFrame.fromMatrix(center, dir, Vector3.zAxis:Cross(dir))
				table.insert(list, { cf = cf, len = len })
			end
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
					local v = beat(phaseAt(tau) % 1)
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
		local body, pose = self.moui(t)
		local _, frames = solved(t)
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
			eye = (body * frames.Tete * (EYE_POINT - MouiPose.Rest.Tete)),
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
