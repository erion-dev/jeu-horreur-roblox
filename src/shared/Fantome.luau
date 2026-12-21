--[[
	Le fantôme de la petite fille (FrissonController) : comment sa tête se tourne vers le joueur.
	Pur, sans require, testé par dev/tests/fantome.test.luau.

	Elle est de trois quarts dos, tête basse. Après une attente, sa tête se tourne vers le
	joueur, lentement et par à-coups (comme des vertèbres qui craquent), le cou puis le buste
	suivent un peu ; elle le suit s'il bouge. Une fois qu'elle le regarde (`Fixe`), sa tête
	s'incline peu à peu sur le côté, trop loin. `snap` : le dernier à-coup avant de disparaître.

	Repère du modèle : pieds à l'origine, devant vers -Z, X à droite ; angles en radians :
	lacet + vers sa gauche (-X), tangage + vers le haut, roulis autour de son regard. La pose
	donne pour chaque os une rotation CFrame.Angles(x, y, z) dans ce repère, relative à l'os
	parent (comme MouiPose). Les places du cou et des yeux viennent de assets/models/Fillette.json
	(tools/gen_fantome.py) ; le test vérifie qu'elles n'ont pas changé.
]]

local Fantome = {}

Fantome.Bones = { "Racine", "Buste", "Cou", "Tete" }
-- Os et yeux au repos, en studs, pour la hauteur 4,1 (Config.Frisson.Silhouette.Hauteur).
Fantome.Rest = {
	Racine = Vector3.new(0.001, 2.162, 0.037),
	Buste = Vector3.new(0.001, 2.408, 0.089),
	Cou = Vector3.new(0.001, 3.371, 0.083),
	Tete = Vector3.new(0.001, 3.611, -0.038),
}
Fantome.Eyes = { Vector3.new(-0.103, 3.59, -0.302), Vector3.new(0.068, 3.615, -0.315) }

-- Part de la rotation prise par chaque os.
local SHARE = { Buste = 0.18, Cou = 0.34, Tete = 0.48 }
Fantome.MaxYaw = math.rad(82) -- au-delà, le cou se tordrait trop
Fantome.MaxPitch = math.rad(28)
local RAISE = math.rad(16) -- la tête, baissée au repos, se relève jusqu'à regarder droit devant

export type Settings = {
	Attente: number, -- secondes immobile avant de bouger
	Vitesse: number, -- vitesse moyenne de la tête (degrés par seconde)
	Penche: number, -- inclinaison de la tête une fois qu'elle regarde (degrés)
}
export type State = {
	T: number,
	Yaw: number,
	Pitch: number,
	Roll: number,
	Lift: number, -- 0 : tête basse ; 1 : relevée
	Fixe: boolean, -- elle regarde le joueur
	Snap: number, -- temps depuis le dernier à-coup (-1 : pas encore)
}

function Fantome.new(): State
	return { T = 0, Yaw = 0, Pitch = 0, Roll = 0, Lift = 0, Fixe = false, Snap = -1 }
end

-- Lacet et tangage pour regarder un point (dans le repère du modèle) depuis la tête.
function Fantome.aim(point: Vector3): (number, number)
	local d = point - Fantome.Rest.Tete
	local flat = math.sqrt(d.X * d.X + d.Z * d.Z)
	return math.atan2(-d.X, -d.Z), math.atan2(d.Y, flat)
end

-- À-coups : la tête avance par saccades (moyenne 1).
function Fantome.jerk(t: number): number
	local wave = math.max(0, math.sin(t * 7.3)) ^ 2 + 0.6 * math.max(0, math.sin(t * 4.1 + 1.3)) ^ 3
	return 0.3 + wave * 1.8
end

local function step(from: number, to: number, most: number): number
	return from + math.clamp(to - from, -most, most)
end

function Fantome.step(state: State, dt: number, yaw: number, pitch: number, settings: Settings)
	state.T += dt
	if state.Snap >= 0 then
		state.Snap += dt
		return
	end
	if state.T < settings.Attente then
		return
	end
	local goalYaw = math.clamp(yaw, -Fantome.MaxYaw, Fantome.MaxYaw)
	local goalPitch = math.clamp(pitch, -Fantome.MaxPitch, Fantome.MaxPitch)
	local speed = math.rad(settings.Vitesse) * Fantome.jerk(state.T)
	-- Elle ralentit en arrivant.
	local left = math.abs(goalYaw - state.Yaw)
	speed *= math.clamp(left / math.rad(12), 0.25, 1)
	state.Yaw = step(state.Yaw, goalYaw, speed * dt)
	state.Pitch = step(state.Pitch, goalPitch, speed * 0.5 * dt)
	state.Lift = step(state.Lift, 1, dt * speed / math.rad(60))
	if left < math.rad(4) and state.Lift > 0.6 then
		state.Fixe = true
	end
	if state.Fixe then
		-- La tête s'incline du côté où elle s'est tournée.
		local side = if state.Yaw >= 0 then 1 else -1
		state.Roll = step(state.Roll, math.rad(settings.Penche) * side, math.rad(settings.Penche) * dt * 0.7)
	end
end

-- Dernier à-coup (la tête bascule d'un coup sec).
function Fantome.snap(state: State)
	if state.Snap < 0 then
		state.Snap = 0
	end
end

-- Rotation de chaque os : { x, y, z } pour CFrame.Angles, dans le repère du modèle.
function Fantome.pose(state: State): { [string]: { number } }
	local breath = math.sin(state.T * 1.6) * math.rad(0.7)
	local lift = state.Lift * RAISE + state.Pitch
	local jolt = 0
	if state.Snap >= 0 then
		local t = math.clamp(state.Snap / 0.07, 0, 1)
		jolt = math.rad(30) * t * (if state.Yaw >= 0 then 1 else -1)
	end
	local pose = { Racine = { 0, 0, 0 } }
	for _, bone in { "Buste", "Cou", "Tete" } do
		local share = SHARE[bone]
		-- Le buste ne se redresse pas : seuls le cou et la tête se lèvent.
		local up = if bone == "Buste" then breath else lift * share / (SHARE.Cou + SHARE.Tete)
		local roll = if bone == "Tete" then state.Roll * 0.7 + jolt elseif bone == "Cou" then state.Roll * 0.3 else 0
		pose[bone] = { up, state.Yaw * share, roll }
	end
	return pose
end

-- Place de la tête et des yeux dans le repère du modèle pour une pose (cinématique directe).
function Fantome.solve(pose: { [string]: { number } }): { [string]: CFrame }
	local frames = {}
	local parent, from = CFrame.identity, Vector3.zero
	for _, bone in Fantome.Bones do
		local at = Fantome.Rest[bone]
		local r = pose[bone]
		parent = parent * CFrame.new(at - from) * CFrame.Angles(r[1], r[2], r[3])
		from = at
		frames[bone] = parent
	end
	return frames
end

return Fantome
