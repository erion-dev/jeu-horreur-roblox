--[[
	Tests de Shared/Pose3D (pose des modèles 3D du décor).
	  lune run dev/tests/pose3d.test.luau
]]

local process = require("@lune/process")
local roblox = require("@lune/roblox")
local load = require("./lib/load")

local CFrame, Vector3 = roblox.CFrame, roblox.Vector3
local Pose3D = load("src/shared/Pose3D.luau")

local failures = 0
local function check(name: string, ok: boolean, detail: string?)
	if not ok then
		failures += 1
		print(`ÉCHEC : {name} {detail or ""}`)
	end
end
local function near(a: Vector3, b: Vector3): boolean
	return (a - b).Magnitude < 1e-3
end

-- Pièce couchée par l'import (rotation de -90° autour de X), en centimètres, loin de l'origine.
local turned = CFrame.new(500, 20, -30) * CFrame.Angles(-math.pi / 2, 0, 0)
local piece = { CFrame = turned, Size = Vector3.new(200, 60, 100) } -- local : X, Z du monde, Y du monde
local lo, hi = Pose3D.box({ piece })
check("boîte d'une pièce tournée", near(hi - lo, Vector3.new(200, 100, 60)), tostring(hi - lo))

local size, center = Vector3.new(2, 3, 0.9), Vector3.new(0.5, 0, 0.1)
local fixed = Pose3D.normalize({ piece }, size, center)
lo, hi = Pose3D.box(fixed)
check("remise à la taille du meuble", near(hi - lo, size), tostring(hi - lo))
check(
	"milieu du dessous à sa place",
	near(Vector3.new((lo.X + hi.X) / 2, lo.Y, (lo.Z + hi.Z) / 2), center),
	tostring(lo)
)
check("la rotation de l'import est gardée", near(fixed[1].CFrame.RightVector, turned.RightVector))

-- Étirement d'un modèle de plusieurs pièces : la boîte suit, les pièces restent jointives.
local two = {
	{ CFrame = CFrame.new(-1, 1, 0), Size = Vector3.new(2, 2, 1) },
	{ CFrame = CFrame.new(1, 1, 0) * CFrame.Angles(0, math.pi / 2, 0), Size = Vector3.new(1, 2, 2) },
}
local k = Pose3D.factor(Vector3.new(4, 2, 1), Vector3.new(6, 0, 2))
check("facteur : 0 garde l'axe", near(k, Vector3.new(1.5, 1, 2)), tostring(k))
check("facteur : sans ajustement", near(Pose3D.factor(size, nil), Vector3.one))
lo, hi = Pose3D.box({ Pose3D.stretch(two[1], k), Pose3D.stretch(two[2], k) })
check("étirement de deux pièces", near(hi - lo, Vector3.new(6, 2, 2)), tostring(hi - lo))
local a, b = Pose3D.box({ Pose3D.stretch(two[1], k) }), Pose3D.box({ Pose3D.stretch(two[2], k) })
check("pièces jointives après étirement", math.abs((a.X + 3) - b.X) < 1e-3, `{a.X} {b.X}`)

print(if failures == 0 then "pose3d : tout est bon" else `pose3d : {failures} échec(s)`)
process.exit(if failures == 0 then 0 else 1)
