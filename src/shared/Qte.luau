--[[
	QTE du groupe électrogène (GeneratorController) : une aiguille fait des allers-retours sur
	une jauge ; il faut tirer le cordon quand elle est dans la zone verte, G.Tirages fois
	d'affilée. À chaque tirage réussi, la zone rétrécit (G.Zones) et l'aiguille accélère
	(G.Vitesses). Un raté remet le compte à zéro et étouffe le moteur G.Pause secondes.

	  Qte.new(G, échelle?, graine?) → état (échelle : largeur de la zone, niveau de difficulté)
	  Qte.step(état, dt)            → fait avancer l'aiguille (et la pause après un raté)
	  Qte.inZone(état, x?)          → l'aiguille (ou x) est dans la zone verte
	  Qte.press(état)               → « Touche », « Fini », « Rate » ou « Pause » (on ne peut pas tirer)
	  Qte.sync(état, réussis)       → se recale sur le compte du serveur

	Positions entre 0 (gauche) et 1 (droite). Module pur (aucun require), testé par
	dev/tests/qte.test.luau.
]]

local Qte = {}

export type Settings = {
	Tirages: number,
	Zones: { number },
	Vitesses: { number },
	Pause: number,
}

export type State = {
	G: Settings,
	Scale: number,
	Seed: number,
	Needle: number, -- position de l'aiguille
	Dir: number, -- 1 vers la droite, -1 vers la gauche
	Hits: number, -- tirages réussis d'affilée
	Zone: number, -- centre de la zone verte
	Width: number, -- largeur de la zone verte
	Speed: number, -- allers par seconde
	Pause: number, -- secondes avant de pouvoir retirer (après un raté)
}

local MARGIN = 0.04 -- la zone ne touche pas les bords
-- Secondes, au moins, avant que l'aiguille atteigne la nouvelle zone : le temps de la voir, et
-- plus que l'intervalle vérifié par le serveur (Config.*.Intervalle), sinon il refuserait un coup
-- réussi.
Qte.MinTravel = 0.4

local function random(s: State): number
	s.Seed = (s.Seed * 16807) % 2147483647
	return s.Seed / 2147483647
end

local function pick<T>(list: { T }, i: number): T
	return list[math.clamp(i, 1, #list)]
end

-- Secondes avant que l'aiguille entre dans une zone centrée en `zone` (rebond compris).
local function travel(s: State, zone: number): number
	local low, high = zone - s.Width / 2, zone + s.Width / 2
	local distance
	if s.Dir > 0 then
		distance = if s.Needle <= low then low - s.Needle else (1 - s.Needle) + (1 - high)
	else
		distance = if s.Needle >= high then s.Needle - high else s.Needle + low
	end
	return math.max(distance, 0) / s.Speed
end
Qte.travel = travel

-- Nouvelle zone, loin de l'aiguille (sinon on tirerait deux fois au même endroit) et de là où elle
-- va (le temps de réagir).
local function place(s: State)
	local i = s.Hits + 1
	s.Width = math.clamp(pick(s.G.Zones, i) * s.Scale, 0.05, 0.6)
	s.Speed = pick(s.G.Vitesses, i)
	local lo, hi = MARGIN + s.Width / 2, 1 - MARGIN - s.Width / 2
	local function good(zone: number): boolean
		return math.abs(zone - s.Needle) >= 0.3 and travel(s, zone) >= Qte.MinTravel
	end
	local zone = lo + (hi - lo) * random(s)
	for _ = 1, 8 do
		if good(zone) then
			break
		end
		zone = lo + (hi - lo) * random(s)
	end
	if not good(zone) then
		zone = if travel(s, hi) > travel(s, lo) then hi else lo
	end
	s.Zone = zone
end

function Qte.new(G: Settings, scale: number?, seed: number?): State
	local s: State = {
		G = G,
		Scale = scale or 1,
		Seed = math.max(1, math.floor(seed or 1)) % 2147483647,
		Needle = 0,
		Dir = 1,
		Hits = 0,
		Zone = 0.5,
		Width = 0.2,
		Speed = 1,
		Pause = 0,
	}
	place(s)
	return s
end

function Qte.step(s: State, dt: number)
	if s.Pause > 0 then
		s.Pause = math.max(0, s.Pause - dt)
		return -- moteur étouffé : l'aiguille retombe à gauche et attend
	end
	local x = s.Needle + s.Dir * s.Speed * dt
	-- Rebonds aux deux bouts (même pour un grand pas de temps).
	while x > 1 or x < 0 do
		if x > 1 then
			x, s.Dir = 2 - x, -1
		else
			x, s.Dir = -x, 1
		end
	end
	s.Needle = x
end

function Qte.inZone(s: State, x: number?): boolean
	return math.abs((x or s.Needle) - s.Zone) <= s.Width / 2
end

-- Le serveur n'a compté que `hits` réussites (un message perdu ou refusé) : on repart de là,
-- plutôt que de rester devant une épreuve « finie » qui n'ouvre rien.
function Qte.sync(s: State, hits: number)
	s.Hits = math.clamp(math.floor(hits), 0, s.G.Tirages - 1)
	place(s)
end

function Qte.press(s: State): string
	if s.Pause > 0 or s.Hits >= s.G.Tirages then
		return "Pause"
	end
	if Qte.inZone(s) then
		s.Hits += 1
		if s.Hits >= s.G.Tirages then
			return "Fini"
		end
		place(s)
		return "Touche"
	end
	s.Hits = 0
	s.Pause = s.G.Pause
	s.Needle, s.Dir = 0, 1
	place(s)
	return "Rate"
end

return Qte
