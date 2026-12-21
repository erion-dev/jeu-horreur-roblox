--[[
	Pose des modèles 3D du décor (calculs purs, testés par dev/tests/pose3d.test.luau).

	Un modèle arrive de Roblox avec l'unité et l'orientation choisies par l'import : ses pièces
	peuvent être tournées de 90° (le FBX a Z en haut). On les remet dans le repère du meuble
	(studs, sol à Y = 0, devant vers -Z) d'après la boîte connue du modèle (Map/Modeles.luau :
	Taille, et Centre = milieu du dessous dans ce repère).
]]

local Pose3D = {}

export type Piece = { CFrame: CFrame, Size: Vector3 }

local function abs3(v: Vector3): Vector3
	return Vector3.new(math.abs(v.X), math.abs(v.Y), math.abs(v.Z))
end

-- Demi-taille, dans le monde, de la boîte alignée d'une pièce tournée.
local function reach(cf: CFrame, size: Vector3): Vector3
	return (abs3(cf.RightVector) * size.X + abs3(cf.UpVector) * size.Y + abs3(cf.LookVector) * size.Z) / 2
end

-- Boîte alignée (coin bas, coin haut) de plusieurs pièces.
function Pose3D.box(pieces: { Piece }): (Vector3, Vector3)
	local lo = Vector3.new(math.huge, math.huge, math.huge)
	local hi = -lo
	for _, p in pieces do
		local half = reach(p.CFrame, p.Size)
		lo = lo:Min(p.CFrame.Position - half)
		hi = hi:Max(p.CFrame.Position + half)
	end
	return lo, hi
end

-- Étire une pièce de `k` selon les axes du modèle (pièce droite ou tournée de 90°).
function Pose3D.stretch(piece: Piece, k: Vector3): Piece
	local cf = piece.CFrame
	local function along(axis: Vector3): number
		return abs3(axis):Dot(k)
	end
	return {
		CFrame = (cf - cf.Position) + cf.Position * k,
		Size = piece.Size * Vector3.new(along(cf.RightVector), along(cf.UpVector), along(cf.LookVector)),
	}
end

-- Pièces remises dans le repère du meuble : la boîte devient `size`, le milieu de son dessous
-- `center`.
function Pose3D.normalize(pieces: { Piece }, size: Vector3, center: Vector3): { Piece }
	local lo, hi = Pose3D.box(pieces)
	local box = (hi - lo):Max(Vector3.new(1e-4, 1e-4, 1e-4))
	local bottom = Vector3.new((lo.X + hi.X) / 2, lo.Y, (lo.Z + hi.Z) / 2)
	local out = {}
	for i, p in pieces do
		local q = Pose3D.stretch({ CFrame = p.CFrame - bottom, Size = p.Size }, size / box)
		out[i] = { CFrame = q.CFrame + center, Size = q.Size }
	end
	return out
end

-- Facteur d'étirement d'un modèle de taille `size` ajusté à `fit` (nil = taille d'origine ;
-- 0 sur un axe = cet axe garde sa taille).
function Pose3D.factor(size: Vector3, fit: Vector3?): Vector3
	if not fit then
		return Vector3.one
	end
	local function axis(from: number, to: number): number
		return if to > 0 and from > 0 then to / from else 1
	end
	return Vector3.new(axis(size.X, fit.X), axis(size.Y, fit.Y), axis(size.Z, fit.Z))
end

return Pose3D
