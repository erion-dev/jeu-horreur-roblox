--[[
	Tests de Shared/Fantome (la petite fille tourne la tête vers le joueur).
	  lune run dev/tests/fantome.test.luau
]]

local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local load = require("./lib/load")

local Vector3 = roblox.Vector3
local Fantome = load("src/shared/Fantome.luau")
local Config = load("src/shared/Config.luau")
local S = Config.Frisson.Silhouette

local failures, count = 0, 0
local function check(name: string, ok: boolean, detail: any?)
	count += 1
	if not ok then
		failures += 1
		print(`ÉCHEC : {name} {detail or ""}`)
	end
end

-- Les places écrites dans Fantome sont celles du modèle.
local sheet = serde.decode("json", fs.readFile("assets/models/Fillette.json"))
local function same(name: string, a, b: { number })
	check(`place de {name}`, (a - Vector3.new(b[1], b[2], b[3])).Magnitude < 0.02, `{a} / {table.concat(b, ", ")}`)
end
for bone, at in Fantome.Rest do
	same(bone, at, sheet.os[bone])
end
for i, at in Fantome.Eyes do
	same(`l'œil {i}`, at, sheet.yeux[i])
end
check("hauteur du modèle", S.Hauteur == 4.1, S.Hauteur)

-- Où regardent ses yeux : du milieu de la tête vers le milieu des yeux, une fois relevée.
local function gaze(state)
	local frames = Fantome.solve(Fantome.pose(state))
	return frames.Tete
end

for _, side in { -1, 1 } do
	for _, angle in S.Tourne do
		-- Le joueur à 40 studs, de côté par rapport au corps.
		local a = math.rad(angle) * side
		local target = Vector3.new(-math.sin(a) * 40, 4.5, -math.cos(a) * 40)
		local yaw, pitch = Fantome.aim(target)
		check("vise du bon côté", math.abs(yaw - a) < 0.02, `{math.deg(yaw)} / {angle * side}`)
		local state = Fantome.new()
		local before, most, fixed = 0, 0, nil
		for i = 1, math.floor(S.Duree * 60) do
			Fantome.step(state, 1 / 60, yaw, pitch, S)
			most = math.max(most, math.abs(state.Yaw - before))
			before = state.Yaw
			if state.Fixe and not fixed then
				fixed = i / 60
			end
			if i / 60 < S.Attente then
				check("immobile d'abord", state.Yaw == 0 and state.Lift == 0)
			end
		end
		check(`{angle * side}° : elle finit par regarder`, fixed ~= nil)
		check(`{angle * side}° : lentement`, fixed ~= nil and fixed > S.Attente + 1, fixed)
		check(
			`{angle * side}° : il reste du temps pour la fixer`,
			fixed ~= nil and fixed + S.Regard < S.Duree - 0.5,
			fixed
		)
		check("jamais d'un coup", most < math.rad(4), math.deg(most))
		-- Le nez pointe vers le joueur (à la teinte du roulis près).
		local look = gaze(state).LookVector
		local flat = Vector3.new(look.X, 0, look.Z).Unit
		local want = Vector3.new(target.X, 0, target.Z).Unit
		check(
			`{angle * side}° : bien tournée`,
			flat:Dot(want) > math.cos(math.rad(9)),
			math.deg(math.acos(flat:Dot(want)))
		)
		check("elle se penche", math.abs(state.Roll) > math.rad(4), math.deg(state.Roll))
		local roll = state.Roll
		Fantome.snap(state)
		for _ = 1, 10 do
			Fantome.step(state, 1 / 60, yaw, pitch, S)
		end
		check("dernier à-coup", state.Roll == roll and math.abs(Fantome.pose(state).Tete[3]) > math.abs(roll))
	end
end

-- Un joueur derrière elle : le cou ne fait pas le tour.
local state = Fantome.new()
for _ = 1, 2000 do
	Fantome.step(state, 1 / 60, math.rad(170), math.rad(60), S)
end
check("cou limité", math.abs(state.Yaw) <= Fantome.MaxYaw + 1e-6 and state.Pitch <= Fantome.MaxPitch + 1e-6)

print(`Fantôme : {count - failures} réussis, {failures} échoués.`)
process.exit(if failures > 0 then 1 else 0)
