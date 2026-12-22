--[[
	Cerveau de Moui Barley : machine à états (logique pure, testée par dev/tests/brain.test.luau).
	Schéma de référence : FigJam « IA de Moui Barley ».

	  Ronde      marche d'un point de ronde à l'autre (au hasard parmi les plus proches)
	  Alerte     va voir l'endroit d'un bruit
	  Repere     vient de voir un joueur : s'arrête et crie (RoarTime)
	  Poursuite  fonce sur le joueur ; s'il le perd de vue, suit encore sa piste (TrackTime)
	  Fouille    cherche autour du dernier endroit (SearchTime), puis reprend sa ronde. Il va
	             d'abord flairer (SniffTime) devant les cachettes dont il se méfie (`suspects`)
	  Guet       énervé, il fait parfois semblant de partir après une fouille : quelques pas,
	             puis il attend sans un bruit (GuetTime) que quelqu'un sorte
	  Aveugle    aspergé par un extincteur (blind) : il ne voit ni n'entend plus rien, puis
	             fouille autour de lui
	  Capture    emporte un joueur jusqu'à une cage (piloté par MouiService)

	MouiService lui donne aussi deux fonctions (facultatives : sans elles, à vol d'oiseau) :
	  brain.walk(de, à) → longueur du chemin à pied (math.huge : aucun), pour sa ronde ;
	  brain.around(centre, distance) → endroits atteignables à pied sans faire plus de `distance`
	    studs, pour ses fouilles : il fouille la pièce et ce qui y mène, il ne fait pas le tour de
	    l'internat pour un point au hasard derrière un mur.
	À chaque instant, il lui donne ce que Moui perçoit (update) et applique la
	décision : état, but à atteindre, vitesse, cible, point à regarder.
	Aucun require : les positions sont des Vector3 au niveau du sol (Y = sol de l'étage).
]]

export type Seen = { id: any, position: Vector3 }
export type Input = {
	position: Vector3, -- position de Moui (au sol)
	seen: { Seen }, -- joueurs qu'il voit (ou sent tout près) en ce moment
	heard: Vector3?, -- bruit le plus fort qu'il entend
	targetPosition: Vector3?, -- vraie position de sa cible (pour suivre sa piste), nil si partie
	stuck: boolean?, -- le but est inaccessible : en choisir un autre
	arrived: boolean?, -- il est au plus près du but (qui est contre un mur, un meuble…)
}
export type Decision = {
	state: string,
	goal: Vector3?,
	speed: number,
	target: any?,
	face: Vector3?,
}

export type Check = { front: Vector3, at: Vector3 } -- devant la cachette, et la cachette

local Brain = {}
Brain.__index = Brain

-- Distance à plat ; d'un étage à l'autre (plus de 4 studs de haut), on compte en plus deux
-- fois la hauteur (il faut trouver l'escalier) : un point juste au-dessus n'est pas « là ».
local function flat(a: Vector3, b: Vector3): number
	local d = Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
	local dy = math.abs(a.Y - b.Y)
	return if dy > 4 then d + dy * 2 else d
end
Brain.flat = flat

-- Portée de la vue selon la lampe et la posture du joueur.
function Brain.sightRange(config: any, lampOn: boolean, crouched: boolean): number
	local range = if lampOn then config.SightRangeLamp else config.SightRange
	return if crouched then range * config.CrouchSight else range
end

-- Vrai si target est dans le cône de vue (angle total en degrés) devant look, à plat.
function Brain.inCone(eye: Vector3, look: Vector3, target: Vector3, angle: number): boolean
	local to = Vector3.new(target.X - eye.X, 0, target.Z - eye.Z)
	local forward = Vector3.new(look.X, 0, look.Z)
	if to.Magnitude < 1e-3 then
		return true
	end
	if forward.Magnitude < 1e-3 then
		return false
	end
	return to.Unit:Dot(forward.Unit) >= math.cos(math.rad(angle / 2))
end

-- rand() renvoie un nombre entre 0 et 1 (Random:NextNumber en jeu, math.random en test).
function Brain.new(config: any, patrol: { Vector3 }, rand: (() -> number)?)
	local self = setmetatable({}, Brain)
	self.config = config
	self.patrol = patrol
	self.rand = rand or math.random
	self:reset()
	return self
end

function Brain:reset()
	self.from = nil :: Vector3? -- d'où il venait à sa dernière étape de ronde
	self.spots = {} :: { Vector3 } -- endroits à fouiller autour de `center`
	self.searched = {} :: { Vector3 } -- ceux où il est déjà allé
	self.state = "Ronde"
	self.timer = 0
	self.target = nil
	self.lastSeen = nil :: Vector3?
	self.lost = 0
	self.center = nil :: Vector3?
	self.goal = nil :: Vector3?
	self.ignore = 0
	self.recent = {}
	self.anger = 1 -- niveau de colère (MouiService)
	self.checks = {} :: { Check } -- cachettes à flairer pendant cette fouille
	self.sniffing = nil :: number? -- depuis combien de temps il flaire celle devant lui
	self.blindFor = 0
	self.waiting = nil :: number? -- guet : depuis combien de temps il attend, immobile
	self.waitFor = 0
end

function Brain:enter(state: string)
	self.state = state
	self.timer = 0
end

-- Prochain point de ronde : au hasard parmi les 3 plus proches (à pied) pas visités récemment,
-- plutôt devant lui que d'où il vient : il parcourt l'internat au lieu de faire des allers-retours.
local NEAR = 8 -- points dont on calcule le vrai chemin
local TURN_BACK = 0.8 -- faire demi-tour compte comme 80 % de chemin en plus

function Brain:nextPatrol(position: Vector3): Vector3?
	local list = {}
	for i, p in self.patrol do
		if not table.find(self.recent, i) and flat(p, position) > 3 then
			table.insert(list, { i = i, d = flat(p, position) })
		end
	end
	if #list == 0 then
		if #self.recent == 0 then
			return nil
		end
		table.clear(self.recent)
		return self:nextPatrol(position)
	end
	local function closer(a, b)
		return a.d < b.d
	end
	table.sort(list, closer)
	if self.walk then
		list = table.move(list, 1, math.min(NEAR, #list), 1, {})
		local came = self.from
		local heading = if came then Vector3.new(position.X - came.X, 0, position.Z - came.Z) else Vector3.zero
		for _, item in list do
			local p = self.patrol[item.i]
			item.d = self.walk(position, p)
			local to = Vector3.new(p.X - position.X, 0, p.Z - position.Z)
			if heading.Magnitude > 1 and to.Magnitude > 1 then
				item.d *= 1 + TURN_BACK * (1 - heading.Unit:Dot(to.Unit)) / 2
			end
		end
		table.sort(list, closer)
		self.from = position
	end
	-- (Jamais bien plus loin que le plus proche : pas de grande traversée pour rien.)
	local count = 1
	while count < math.min(3, #list) and list[count + 1].d <= list[1].d * 2 + 10 do
		count += 1
	end
	if not self.walk then
		count = math.min(3, #list)
	end
	local pick = list[1 + math.min(count - 1, math.floor(self.rand() * count))]
	table.insert(self.recent, pick.i)
	while #self.recent > math.min(8, #self.patrol - 1) do
		table.remove(self.recent, 1)
	end
	return self.patrol[pick.i]
end

-- Prochain endroit à fouiller : parmi quelques-uns tirés au hasard, le plus loin de ceux qu'il a
-- déjà vus (il fait le tour de la pièce, il ne piétine pas).
function Brain:searchPoint(position: Vector3?): Vector3
	local spots = self.spots
	if #spots > 0 then
		local best, bestScore = spots[1], -1
		for _ = 1, 6 do
			local spot = spots[1 + math.min(#spots - 1, math.floor(self.rand() * #spots))]
			local score = if position then math.min(flat(spot, position), 12) else 12
			for _, seen in self.searched do
				score = math.min(score, flat(spot, seen))
			end
			if score > bestScore then
				best, bestScore = spot, score
			end
		end
		table.insert(self.searched, best)
		return best
	end
	local c = self.center or Vector3.zero
	local angle = self.rand() * 2 * math.pi
	local r = self.config.SearchRadius * (0.3 + 0.7 * self.rand())
	return c + Vector3.new(math.cos(angle) * r, 0, math.sin(angle) * r)
end

function Brain:startSearch(center: Vector3)
	self.center = center
	self.target = nil
	self:enter("Fouille")
	-- suspects(centre) : cachettes proches dont il se méfie, données par MouiService.
	self.checks = if self.suspects then self.suspects(center) else {}
	self.sniffing = nil
	self.spots = if self.around then self.around(center, self.config.SearchRadius) else {}
	self.searched = {}
	self.goal = if self.checks[1] then self.checks[1].front else self:searchPoint(center)
end

-- MouiService : aspergé en pleine figure, il ne perçoit plus rien pendant `seconds` secondes.
function Brain:blind(seconds: number)
	self.target = nil
	self.goal = nil
	self.blindFor = seconds
	self.ignore = math.max(self.ignore, seconds)
	self:enter("Aveugle")
end

-- Fin d'une fouille sans personne : il reprend sa ronde, ou fait semblant.
function Brain:leaveSearch(position: Vector3)
	local c = self.config
	local chance = if c.GuetChance then c.GuetChance[self.anger] or 0 else 0
	if chance > 0 and self.rand() < chance then
		self:enter("Guet")
		self.waiting = nil
		self.waitFor = c.GuetTime[1] + (c.GuetTime[2] - c.GuetTime[1]) * self.rand()
		if #self.spots > 0 then
			self.goal = self:searchPoint(position)
		else
			local angle = self.rand() * 2 * math.pi
			self.goal = (self.center or position)
				+ Vector3.new(math.cos(angle), 0, math.sin(angle)) * c.SearchRadius * (0.8 + 0.4 * self.rand())
		end
	else
		self:enter("Ronde")
		self.goal = self:nextPatrol(position)
	end
end

-- MouiService : Moui vient d'attraper `target` et l'emporte vers `drop` (devant une cage).
function Brain:startCapture(target: any, drop: Vector3)
	self.target = target
	self:enter("Capture")
	self.goal = drop
end

-- MouiService : le joueur est dans sa cage (ou la capture est annulée).
function Brain:endCapture(position: Vector3)
	self.target = nil
	self.ignore = self.config.IgnoreAfterCapture
	self:enter("Ronde")
	self.goal = self:nextPatrol(position)
end

function Brain:decide(): Decision
	local chasing = self.state == "Poursuite" or self.state == "Repere" or self.state == "Capture"
	local face = if self.state == "Repere" then self.lastSeen else nil
	if self.state == "Fouille" and self.sniffing and self.checks[1] then
		face = self.checks[1].at -- le nez sur la cachette
	elseif self.state == "Guet" and self.waiting then
		face = self.center -- tourné vers là où il a perdu sa proie
	end
	return {
		state = self.state,
		goal = self.goal,
		speed = self.config.Speeds[self.state] or 0,
		target = if chasing then self.target else nil,
		face = face,
	}
end

function Brain:update(dt: number, input: Input): Decision
	local c = self.config
	local pos = input.position
	self.timer += dt
	self.ignore = math.max(0, self.ignore - dt)
	if self.state == "Capture" then
		return self:decide()
	elseif self.state == "Aveugle" then
		if self.timer >= self.blindFor then
			self:startSearch(pos)
		end
		return self:decide()
	end

	-- Un joueur en vue : on le repère (ou on continue de le poursuivre).
	local there = input.arrived == true
	local seen = if self.ignore > 0 then {} else input.seen
	if #seen > 0 then
		local best = seen[1]
		for _, s in seen do
			if s.id == self.target then
				best = s
				break
			elseif flat(s.position, pos) < flat(best.position, pos) then
				best = s
			end
		end
		self.target = best.id
		self.lastSeen = best.position
		self.lost = 0
		if self.state ~= "Poursuite" and self.state ~= "Repere" then
			self:enter("Repere")
		end
	end

	local state = self.state
	if state == "Repere" then
		if self.timer >= c.RoarTime then
			self:enter("Poursuite")
		end
	elseif state == "Poursuite" then
		if #seen == 0 then
			self.lost += dt
			if self.lost < c.TrackTime and input.targetPosition then
				self.lastSeen = input.targetPosition -- il sent encore sa piste
			elseif
				not self.lastSeen
				or flat(pos, self.lastSeen) < 3
				or there
				or input.stuck
				or self.lost > c.TrackTime + 8
			then
				self:startSearch(self.lastSeen or pos)
			end
		end
	elseif input.heard and (state ~= "Alerte" or not self.goal or flat(input.heard, self.goal) > 4) then
		self:enter("Alerte")
		self.goal = input.heard
	elseif state == "Alerte" then
		if not self.goal or flat(pos, self.goal) < 3 or there or input.stuck or self.timer > 25 then
			self:startSearch(self.goal or pos)
		end
	elseif state == "Fouille" then
		local check = self.checks[1]
		if check then
			-- Une cachette dont il se méfie : il s'y plante et flaire, puis passe à la suite.
			local sniffing = self.sniffing
			if sniffing then
				self.sniffing = sniffing + dt
			elseif flat(pos, check.front) < 2.5 or there then
				self.sniffing = 0
				self.goal = nil
			end
			if (self.sniffing or 0) >= c.SniffTime or input.stuck or self.timer > c.SearchTime * 2 then
				table.remove(self.checks, 1)
				self.sniffing = nil
				self.timer = math.min(self.timer, c.SearchTime * 0.6)
				self.goal = if self.checks[1] then self.checks[1].front else self:searchPoint(pos)
			end
		elseif self.timer >= c.SearchTime then
			self:leaveSearch(pos)
		elseif not self.goal or flat(pos, self.goal) < 2.5 or there or input.stuck then
			self.goal = self:searchPoint(pos)
		end
	elseif state == "Guet" then
		local waiting = self.waiting
		if waiting then
			self.waiting = waiting + dt
			if waiting + dt >= self.waitFor then
				self:enter("Ronde")
				self.goal = self:nextPatrol(pos)
			end
		elseif not self.goal or flat(pos, self.goal) < 2.5 or there or input.stuck or self.timer > 5 then
			self.waiting = 0
			self.goal = nil
		end
	else
		if not self.goal or flat(pos, self.goal) < 3 or there or input.stuck then
			self.goal = self:nextPatrol(pos)
		end
	end

	if self.state == "Poursuite" or self.state == "Repere" then
		self.goal = self.lastSeen
	end
	return self:decide()
end

return Brain
