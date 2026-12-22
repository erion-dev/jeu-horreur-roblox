--[[
	Coffre du directeur : son code et ce que l'équipe en sait (CoffreService, CoffreController).
	Logique pure, sans require, testée par dev/tests/coffre.test.luau.

	  Coffre.code(hasard) → { 7, 0, 3 } (trois chiffres différents) ; hasard(a, b) = un entier ;
	  Coffre.mask(code, trouvés) → « 7?3 » (attribut de workspace CoffreCode) ;
	  Coffre.known(masque) → { 7, nil, 3 } sous forme { [rang] = chiffre } ;
	  Coffre.value(chiffres) → 703 ; Coffre.digits(703) → { 7, 0, 3 } ou nil si ce n'est pas un code ;
	  Coffre.Rangs = { « I », « II », « III » }.
]]

local Coffre = {}

Coffre.Rangs = { "I", "II", "III" }

function Coffre.code(random: (number, number) -> number): { number }
	local pool = { 0, 1, 2, 3, 4, 5, 6, 7, 8, 9 }
	local code = {}
	for i = 1, #Coffre.Rangs do
		code[i] = table.remove(pool, random(1, #pool)) :: number
	end
	return code
end

function Coffre.mask(code: { number }, found: { [number]: boolean }): string
	local text = ""
	for i, digit in code do
		text ..= if found[i] then tostring(digit) else "?"
	end
	return text
end

function Coffre.known(mask: unknown): { [number]: number }
	local digits = {}
	if typeof(mask) == "string" then
		for i = 1, #Coffre.Rangs do
			digits[i] = tonumber(string.sub(mask, i, i))
		end
	end
	return digits :: any
end

function Coffre.value(digits: { number }): number
	local value = 0
	for _, digit in digits do
		value = value * 10 + digit
	end
	return value
end

function Coffre.digits(value: unknown): { number }?
	if typeof(value) ~= "number" or value % 1 ~= 0 or value < 0 or value > 999 then
		return nil
	end
	return { value // 100, value // 10 % 10, value % 10 }
end

return Coffre
