--[[
	Forme d'un éclair (pur, sans require) : un tronc qui zigzague du nuage jusqu'au sol, et
	quelques fourches plus fines qui s'en détachent et s'éteignent en l'air.
	OrageController le dessine en néon dans le ciel, devant une fenêtre ; dev/apercu/scene.luau
	le pose dans ses aperçus ; dev/tests/foudre.test.luau le vérifie.

	Foudre.bolt(pied, hauteur, graine) → { { a = Vector3, b = Vector3, w = largeur } }
	(même graine → même éclair, du haut vers le bas, segment après segment).
]]

local Foudre = {}

Foudre.Segments = 14 -- tronçons du tronc
Foudre.Largeur = 2 -- largeur du tronc (studs) ; les fourches sont plus fines
Foudre.Zigzag = 0.55 -- écart de côté d'un tronçon, en fraction de sa hauteur
Foudre.Fourches = { 2, 4 } -- nombre de fourches (au hasard entre les deux)
Foudre.Max = 14 + 4 * 6 -- tronçons au plus (Segments, et 6 par fourche)

type Segment = { a: Vector3, b: Vector3, w: number }

function Foudre.bolt(base: Vector3, height: number, seed: number): { Segment }
	local state = math.floor(math.abs(seed)) % 2147483646 + 1
	local function rand(a: number, b: number): number
		state = (state * 16807) % 2147483647
		return a + (b - a) * (state / 2147483647)
	end
	local segments: { Segment } = {}
	local n = Foudre.Segments
	local step = height / n
	local zig = Foudre.Zigzag * step
	-- Tronc : du haut vers le pied, chaque point écarté au hasard, le dernier au pied.
	local points = { base + Vector3.new(rand(-zig, zig) * 3, height, rand(-zig, zig) * 3) }
	for i = 1, n do
		local prev = points[i]
		local p = if i == n
			then base
			else Vector3.new(prev.X + rand(-zig, zig), base.Y + height - i * step, prev.Z + rand(-zig, zig))
		table.insert(points, p)
		local w = Foudre.Largeur * (1 - 0.35 * i / n)
		table.insert(segments, { a = prev, b = p, w = w })
	end
	-- Fourches : depuis des points du tiers haut et du milieu du tronc, vers le bas et de côté.
	local forks = math.floor(rand(Foudre.Fourches[1], Foudre.Fourches[2] + 0.999))
	for _ = 1, forks do
		local k = math.floor(rand(2, n * 0.65))
		local from = points[k + 1]
		local side = rand(0, math.pi * 2)
		local dir = Vector3.new(math.cos(side) * 0.9, -1, math.sin(side) * 0.9).Unit
		local w = Foudre.Largeur * 0.45
		local p = from
		local count = math.floor(rand(3, 6.999))
		for j = 1, count do
			local q = p + dir * step * 0.8 + Vector3.new(rand(-zig, zig) * 0.6, 0, rand(-zig, zig) * 0.6)
			table.insert(segments, { a = p, b = q, w = w * (1 - 0.5 * j / count) })
			p = q
		end
	end
	return segments
end

return Foudre
