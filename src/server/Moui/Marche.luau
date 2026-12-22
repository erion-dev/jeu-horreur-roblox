--[[
	Marche de Moui : suit un chemin de Moui/NavMap image par image (logique pure, sans require ;
	testée avec de l'élan et des obstacles par dev/tests/nav.test.luau).

	  local m = Marche.new(NavMap, carte)
	  m:follow(points, but)   nouveau chemin vers `but`
	  m:stop()                plus de chemin
	  m:step(position, vitesse, dt) → direction (à plat, longueur 1) ou nil : rien à suivre,
	    ou arrivé (m.arrived = le but, jusqu'au prochain chemin)
	  m:blocked() → vrai s'il devrait avancer mais n'avance pas : il n'a presque pas bougé
	    (STILL s), ou il bouge sans se rapprocher du but à pied (LOOP s : il tourne en rond)
	  m:lost() → vrai s'il n'est plus sur son chemin (poussé, déplacé : un mur le sépare du point
	    visé depuis ASTRAY s) : il faut le recalculer
	  m:ahead(position, distance) → un point du chemin un peu plus loin (pour l'y remettre)
	  m.target : le point visé.

	Pourquoi pas Humanoid:MoveTo : il s'arrête à environ 1 stud du point demandé. Or, dans un
	virage serré, le point suivant n'est pas encore visible à cette distance : Moui restait
	planté là. Ici, il marche dans une direction recalculée à chaque image ; un point du chemin
	est passé quand il en est tout près, ou quand il l'a frôlé et s'en éloigne (l'élan).
]]

local Marche = {}
Marche.__index = Marche

local REACHED = 1 -- studs : assez près d'un point, si le suivant est déjà visible
local CLOSE = 0.4 -- assez près même si le suivant est caché par un coin
local BRUSHED = 1.4 -- frôlé : passé à moins de ça, puis il s'en éloigne
local SAME = 3 -- deux buts à moins de ça : le même but (chemin recalculé)
local STILL, STILL_MOVE = 0.8, 0.35 -- immobile : moins de 35 % du chemin attendu en 0,8 s
local ASTRAY = 0.3
local LOOP, LOOP_MOVE = 3, 2 -- tourne en rond : moins de 2 studs gagnés en 3 s

local function flat(a: Vector3, b: Vector3): number
	local dx, dz = a.X - b.X, a.Z - b.Z
	return math.sqrt(dx * dx + dz * dz)
end

function Marche.new(NavMap: any, map: any)
	local self = setmetatable({}, Marche)
	self.nav = NavMap
	self.map = map
	self.points = nil :: { Vector3 }?
	self.index = 0
	self.goal = nil :: Vector3?
	self.from = nil :: Vector3? -- le but quand on a commencé à mesurer ses progrès
	self.arrived = nil :: Vector3?
	self.target = nil :: Vector3?
	self.closest = math.huge -- au plus près du point visé
	self:rest()
	return self
end

-- Il a une bonne raison de ne pas avancer (il s'arrête, cogne une porte…) : on oublie ce qu'on
-- savait de ses progrès.
function Marche:rest()
	self.best = math.huge -- plus petit chemin restant
	self.since = 0 -- depuis quand il n'a pas baissé
	self.anchor = nil :: Vector3?
	self.waited, self.expected = 0, 0
	self.astray = 0 -- depuis quand un mur le sépare du point visé
end

function Marche:follow(points: { Vector3 }, goal: Vector3)
	-- (Un joueur qui fuit : le but s'éloigne, le chemin ne raccourcit pas, il ne tourne pas en rond.)
	local before = self.from
	if not before or flat(before, goal) > SAME or math.abs(before.Y - goal.Y) > 4 then
		self.best, self.since, self.from = math.huge, 0, goal
	end
	self.points, self.index, self.goal = points, 1, goal
	self.closest = math.huge
	self.arrived = nil
	self.astray = 0
end

function Marche:stop()
	self.points, self.index, self.goal, self.target = nil, 0, nil, nil
	self.arrived, self.from = nil, nil
	self:rest()
end

function Marche:step(position: Vector3, speed: number, dt: number): Vector3?
	local points = self.points
	if not points then
		return nil
	end
	local nav, map = self.nav, self.map
	local index = self.index
	local target = points[index]
	-- Aussi loin qu'il avance en deux images : il ne tourne pas autour d'un point (serveur lent).
	local close = math.clamp(speed * dt * 2, CLOSE, REACHED)
	while target do
		local after = points[index + 1]
		local seen = after ~= nil and nav.reach(map, position, after)
		local distance = flat(target, position)
		self.closest = math.min(self.closest, distance)
		local passed = seen
			or distance < close
			or (after == nil and distance < REACHED)
			or (self.closest < BRUSHED and distance > self.closest + 0.3)
		if not passed then
			break
		end
		index += 1
		target = points[index]
		self.closest = math.huge
	end
	self.index = index
	self.target = target
	if not target then
		self.arrived = self.goal
		self.points = nil
		self:rest()
		return nil
	end

	-- (Le chemin est dégagé d'un point au suivant : s'il est dessus, il voit toujours le point visé.)
	self.astray = if nav.reach(map, position, target) or nav.squeeze(map, position, target)
		then 0
		else self.astray + dt

	-- Progrès : le chemin qui reste doit baisser, et il doit bouger.
	local left = flat(position, target)
	for i = index + 1, #points do
		left += flat(points[i - 1], points[i])
	end
	if left < self.best - LOOP_MOVE then
		self.best, self.since = left, 0
	else
		self.since += dt
	end
	local anchor = self.anchor
	if not anchor or flat(anchor, position) > math.max(0.5, self.expected * STILL_MOVE) then
		self.anchor, self.waited, self.expected = position, 0, 0
	else
		self.waited += dt
		self.expected = math.min(self.expected + speed * dt, speed * STILL)
	end

	local dx, dz = target.X - position.X, target.Z - position.Z
	local length = math.sqrt(dx * dx + dz * dz)
	if length < 1e-3 then
		return nil
	end
	return Vector3.new(dx / length, 0, dz / length)
end

function Marche:blocked(): boolean
	return self.points ~= nil and (self.waited > STILL or self.since > LOOP)
end

function Marche:lost(): boolean
	return self.points ~= nil and self.astray > ASTRAY
end

function Marche:ahead(position: Vector3, distance: number): Vector3?
	local points = self.points
	if not points then
		return nil
	end
	local at, left = position, distance
	for i = self.index, #points do
		local p = points[i]
		local d = (p - at).Magnitude
		if d >= left then
			return at + (p - at) * (left / d)
		end
		at, left = p, left - d
	end
	return at
end

return Marche
