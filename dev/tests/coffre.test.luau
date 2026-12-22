--[[
	Coffre du directeur (Shared/Coffre) : le code, ce que l'équipe en sait, les essais refusés.
	  lune run dev/tests/coffre.test.luau
]]

local Check = require("./lib/check")
local load = require("./lib/load")
local check = Check.check
local Coffre = load("src/shared/Coffre.luau")

local seen = {}
for i = 1, 300 do
	local code = Coffre.code(math.random)
	local good = #code == 3
	for a, digit in code do
		good = good and digit >= 0 and digit <= 9 and digit % 1 == 0
		seen[digit] = true
		for b = a + 1, 3 do
			good = good and code[b] ~= digit
		end
	end
	if not good or i == 1 then
		check("trois chiffres différents", good, table.concat(code, " "))
	end
end
local all = true
for digit = 0, 9 do
	all = all and seen[digit]
end
check("tous les chiffres sortent", all)

local code = { 7, 0, 3 }
check("rien de noté", Coffre.mask(code, {}) == "???")
check("deux chiffres notés", Coffre.mask(code, { [1] = true, [3] = true }) == "7?3")
local known = Coffre.known("7?3")
check("relus", known[1] == 7 and known[2] == nil and known[3] == 3)
check("rien : aucun", next(Coffre.known(nil)) == nil and next(Coffre.known("")) == nil)
check("valeur", Coffre.value(code) == 703 and Coffre.value({ 0, 0, 9 }) == 9)
local back = Coffre.digits(703)
check("et retour", back and back[1] == 7 and back[2] == 0 and back[3] == 3)
for _, bad in { "703", -1, 1000, 7.5, 0 / 0, math.huge, {}, true } do
	check(`refusé : {bad}`, Coffre.digits(bad) == nil)
end
check("nil refusé", Coffre.digits(nil) == nil)
Check.finish("Coffre du directeur")
