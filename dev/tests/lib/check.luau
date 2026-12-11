--[[
	Petit outil de test : check(nom, condition, détail?) compte les réussites et les
	échecs ; finish() affiche le bilan et quitte avec le code 1 s'il y a un échec.
]]

local process = require("@lune/process")

local passed, failed = 0, 0

local Check = {}

function Check.check(name: string, ok: boolean, detail: string?)
	if ok then
		passed += 1
	else
		failed += 1
		print(`  ÉCHEC : {name}{if detail then " (" .. detail .. ")" else ""}`)
	end
end

function Check.near(name: string, a: number, b: number, tolerance: number?)
	Check.check(name, math.abs(a - b) <= (tolerance or 1e-6), `{a} au lieu de {b}`)
end

function Check.finish(title: string)
	print(`{title} : {passed} réussis, {failed} échoués.`)
	if failed > 0 then
		process.exit(1)
	end
end

return Check
