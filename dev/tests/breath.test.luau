-- Souffle retenu dans une cachette (src/shared/Breath.luau). Lancer : lune run dev/tests/breath.test.luau
local Check = require("./lib/check")
local load = require("./lib/load")

local Config = load("src/shared/Config.luau")
local Breath = load("src/shared/Breath.luau")
local check, near = Check.check, Check.near
local S = Config.Cachette

local function run(state, seconds: number, hold: boolean): string
	local mode = ""
	for _ = 1, math.round(seconds / 0.05) do
		mode = Breath.step(state, 0.05, hold)
	end
	return mode
end

local b = Breath.new(S)
near("plein au départ", Breath.ratio(b), 1)
check("respire sans rien faire", Breath.step(b, 0.05, false) == "Respire")
check("retient quand on maintient", Breath.step(b, 0.05, true) == "Retient")

-- Durée d'apnée : environ BreathMax / HoldDrain.
local b2 = Breath.new(S)
local t = 0
while Breath.step(b2, 0.05, true) == "Retient" do
	t += 0.05
	assert(t < 60, "le souffle ne se vide jamais")
end
near("durée d'apnée", t, S.BreathMax / S.HoldDrain, 0.1)
check("halète une fois vidé", b2.gasp > 0 and b2.exhausted)

-- Pendant GaspTime : on halète même en lâchant ou en maintenant la touche.
check("halète encore en maintenant", run(b2, S.GaspTime * 0.5, true) == "Halete")
check("fin du halètement", run(b2, S.GaspTime * 0.6, false) == "Respire")

-- Sous BreathRecover : impossible de retenir à nouveau.
check("encore essoufflé", b2.exhausted and b2.value < S.BreathRecover)
check("ne peut pas retenir sous Recover", Breath.step(b2, 0.05, true) == "Respire")
run(b2, (S.BreathRecover + 5) / S.BreathRegen, false)
check("peut retenir après récupération", not b2.exhausted and Breath.step(b2, 0.05, true) == "Retient")

-- Lâcher avant la fin : pas d'essoufflement, la jauge remonte.
local b3 = Breath.new(S)
run(b3, 2, true)
local low = b3.value
check("respire après avoir lâché", run(b3, 1, false) == "Respire")
check("la jauge remonte", b3.value > low and not b3.exhausted)
run(b3, 20, false)
near("pleine après récupération", Breath.ratio(b3), 1)

Check.finish("Souffle")
