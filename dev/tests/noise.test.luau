-- Niveaux de bruit (src/shared/Noise.luau). Lancer : lune run dev/tests/noise.test.luau
local Check = require("./lib/check")
local load = require("./lib/load")

local Config = load("src/shared/Config.luau")
local Noise = load("src/shared/Noise.luau")
local check = Check.check

local function level(speed: number): (number, number)
	return Noise.fromSpeed(speed, Config)
end

check("immobile = silence", level(0) == 0)
check("presque immobile = silence", level(0.5) == 0)
check("accroupi = discret", level(Config.CrouchSpeed) == 1)
check("marche = marche", level(Config.WalkSpeed) == 2)
check("course = course", level(Config.SprintSpeed) == 3)

local _, r1 = level(Config.CrouchSpeed)
local _, r2 = level(Config.WalkSpeed)
local _, r3 = level(Config.SprintSpeed)
check("rayons croissants", r1 < r2 and r2 < r3)
check("rayon de course", r3 == Config.Noise.Sprint)
for i = 0, 3 do
	check(`nom du niveau {i}`, type(Noise.Names[i]) == "string")
end

Check.finish("Bruit")
