-- Endurance du sprint (src/shared/Stamina.luau). Lancer : lune run dev/tests/stamina.test.luau
local Check = require("./lib/check")
local load = require("./lib/load")

local Config = load("src/shared/Config.luau")
local Stamina = load("src/shared/Stamina.luau")
local check, near = Check.check, Check.near
local S = Config.Stamina

local function run(state, seconds: number, wantsSprint: boolean, moving: boolean): boolean
	local running = false
	local steps = math.round(seconds / 0.05)
	for _ = 1, steps do
		running = Stamina.step(state, 0.05, wantsSprint, moving)
	end
	return running
end

-- Départ : pleine, pas essoufflé.
local s = Stamina.new(S)
near("pleine au départ", Stamina.ratio(s), 1)
check("pas essoufflé au départ", not s.exhausted)

-- Courir à l'arrêt ne coûte rien.
check("pas de course immobile", not run(s, 1, true, false))
near("rien dépensé immobile", Stamina.ratio(s), 1)

-- Court jusqu'à vider l'endurance ; renvoie la durée de course.
local function drain(state): number
	local t = 0
	while Stamina.step(state, 0.05, true, true) do
		t += 0.05
		assert(t < 60, "l'endurance ne se vide jamais")
	end
	return t
end

-- Environ 5 s de course (Max / Drain).
local duration = S.Max / S.Drain
near("durée de course", drain(s), duration, 0.1)
check("essoufflé une fois vidé", s.exhausted)
check("ne court plus une fois vidé", not Stamina.step(s, 0.05, true, true))
near("vide", s.value, 0)

-- Pas de récupération pendant RegenDelay (même en tenant Maj), puis récupération.
run(s, S.RegenDelay * 0.8, true, true)
near("pause avant de récupérer", s.value, 0)
run(s, 1, true, true)
check("récupère après la pause", s.value > 0)

-- Essoufflé : on ne recourt qu'au-dessus de Recover.
local s2 = Stamina.new(S)
drain(s2)
run(s2, S.RegenDelay + (S.Recover * 0.5) / S.Regen, false, true)
check("encore essoufflé sous Recover", s2.exhausted)
check("ne peut pas recourir sous Recover", not Stamina.step(s2, 0.05, true, true))
local s3 = Stamina.new(S)
drain(s3)
run(s3, S.RegenDelay + (S.Recover + 5) / S.Regen, false, true)
check("plus essoufflé après Recover", not s3.exhausted)
check("peut recourir après Recover", Stamina.step(s3, 0.05, true, true))

-- Lâcher Maj avant d'être vidé : pas d'essoufflement, on peut recourir tout de suite.
local s4 = Stamina.new(S)
run(s4, duration / 2, true, true)
run(s4, 0.2, false, true)
check("pas essoufflé si on s'arrête avant", not s4.exhausted)
check("recourt tout de suite", Stamina.step(s4, 0.05, true, true))

-- Remonte jusqu'au maximum, jamais au-delà.
run(s3, 30, false, false)
near("revient au maximum", Stamina.ratio(s3), 1)

Check.finish("Endurance")
