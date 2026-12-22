--[[
	Garde-fou contre les micro-saccades (CONCEPTION.md, « Fluidité ») :
	  - rien ne fouille la carte entière ni ne change de matière chez le joueur pendant la partie ;
	  - lampes et fenêtres étiquetées, inscriptions invisibles de loin, petites pièces sans ombre ;
	  - lampes allumées en même temps autour d'un joueur, instances de la carte : des plafonds ;
	  - navigation calculée par tranches : même résultat, et des tranches courtes ;
	  - pièces d'ébauche retirées quand un modèle 3D les remplace : jamais celles des scripts.

	lune run dev/tests/fluidite.test.luau
]]

local fs = require("@lune/fs")
local roblox = require("@lune/roblox")
local Check = require("./lib/check")
local load = require("./lib/load")

local check = Check.check
local Instance, Vector3 = roblox.Instance, roblox.Vector3
local Builder = load("src/server/Map/Builder.luau")
local Ebauche = load("src/server/Map/Ebauche.luau")
local Exterieur = load("src/server/Map/Exterieur.luau")
local Habillage = load("src/server/Map/Habillage.luau")
local Plan = load("src/server/Map/Plan.luau")
local NavGrid = load("src/server/Moui/NavGrid.luau")
local NavMap = load("src/server/Moui/NavMap.luau")
local Config = load("src/shared/Config.luau")
local Lumiere = load("src/shared/Lumiere.luau")

-- ------------------------------------------------------------- code du joueur

-- Code sans les commentaires.
local function code(path: string): string
	local text = string.gsub(fs.readFile(path), "%-%-%[%[.-%]%]", "")
	return (string.gsub(text, "%-%-[^\n]*", ""))
end

local function count(text: string, pattern: string): number
	local n = 0
	for _ in string.gmatch(text, pattern) do
		n += 1
	end
	return n
end

local CLIENT = "src/client/"
for _, name in
	{
		"Etiquettes.luau",
		"Lampes.luau",
		"Controllers/AmbianceController.luau",
		"Controllers/LumiereController.luau",
		"Controllers/OrageController.luau",
		"Controllers/RenduController.luau",
		"Controllers/DangerController.luau",
		"Controllers/HudController.luau",
	}
do
	check(`{name} : ne fouille jamais la carte`, count(code(CLIENT .. name), "GetDescendants") == 0)
end
for _, name in
	{
		"Lampes.luau",
		"Controllers/AmbianceController.luau",
		"Controllers/CinematicController.luau",
		"Controllers/LumiereController.luau",
	}
do
	check(`{name} : ne change pas de matière`, count(code(CLIENT .. name), "%.Material%s*=[^=]") == 0)
end
do
	local orage = code(CLIENT .. "Controllers/OrageController.luau")
	local bolt = string.match(orage, "local function drawBolt.-\nend")
	check("orage : l'éclair ressert les mêmes néons", bolt ~= nil and count(bolt, "Instance%.new") == 0)
	check("orage : une seule silhouette", count(orage, 'Instance%.new%("Highlight"%)') == 1)
	local infirmerie = code("src/shared/Infirmerie.luau")
	local from = string.find(infirmerie, "function Infirmerie.apply", 1, true)
	check("infirmerie : trouvée", from ~= nil)
	check(
		"infirmerie : l'animation ne change pas de matière",
		count(string.sub(infirmerie, from or 1), "%.Material%s*=") == 0
	)
end

-- ----------------------------------------------------------- sommeil des lampes

local R = Config.Rendu.Lampes
check("lampe : pleine lumière tout près", Lumiere.reach(Vector3.new(10, 6, 10), R) == 1)
check("lampe : pleine lumière au bout d'un couloir", Lumiere.reach(Vector3.new(R.Loin - R.Fondu, 6, 0), R) == 1)
check("lampe : endormie au loin", Lumiere.reach(Vector3.new(R.Loin, 6, 0), R) == 0)
check("lampe : autre étage, endormie plus tôt", Lumiere.reach(Vector3.new(R.Etage, 19, 0), R) == 0)
check("lampe : autre étage, allumée au-dessus de l'escalier", Lumiere.reach(Vector3.new(12, 19, 0), R) == 1)
check("lampe : étage du dessous", Lumiere.reach(Vector3.new(R.Etage, -7, 0), R) == 0)
do
	local last, smooth = 1, true
	for d = 0, 200 do
		local v = Lumiere.reach(Vector3.new(d, 6, 0), R)
		if v > last or last - v > 0.06 then
			smooth = false
		end
		last = v
	end
	check("lampe : elle pâlit sans à-coup", smooth)
end
check("nuances : bornes", Lumiere.step(-1, 14) == 0 and Lumiere.step(2, 14) == 1)
check("nuances : arrondi", Lumiere.step(0.5, 14) == 0.5 and Lumiere.step(0.51, 14) == 0.5)

-- ------------------------------------------- Etiquettes et Lampes, pour de faux

-- Les deux modules tournent ici avec de faux services Roblox : pièces en tables simples, images
-- avancées à la main (`tick`).
do
	local luau = require("@lune/luau")
	local waiting: { thread } = {}
	local function tick()
		local list = waiting
		waiting = {}
		for _, thread in list do
			assert(coroutine.resume(thread))
		end
	end
	local function pause()
		table.insert(waiting, coroutine.running())
		coroutine.yield()
	end
	local function spawn(fn, ...)
		assert(coroutine.resume(coroutine.create(fn), ...))
	end
	local tags: { [string]: { any } } = {}
	local signals: { [string]: { (any) -> () } } = {}
	local function signal(name: string)
		return {
			Connect = function(_, fn)
				signals[name] = signals[name] or {}
				table.insert(signals[name], fn)
			end,
		}
	end
	local function fire(name: string, instance: any)
		for _, fn in signals[name] or {} do
			fn(instance)
		end
	end
	local services = {
		CollectionService = {
			GetTagged = function(_, tag)
				return table.clone(tags[tag] or {})
			end,
			GetInstanceAddedSignal = function(_, tag)
				return signal(tag .. "+")
			end,
			GetInstanceRemovedSignal = function(_, tag)
				return signal(tag .. "-")
			end,
		},
		RunService = { Heartbeat = { Wait = pause } },
	}
	local function node(value: any)
		return {
			value = value,
			WaitForChild = function(self, name)
				return self.value[name]
			end,
		}
	end
	services.ReplicatedStorage = node({ Shared = node({ Config = Config, Lumiere = Lumiere }) }) :: any
	local world: any = {}
	local function run(path: string, siblings: any): any
		return luau.load(luau.compile(fs.readFile(path)), {
			debugName = path,
			environment = {
				game = {
					GetService = function(_, name)
						return services[name]
					end,
				},
				workspace = {
					FindFirstChild = function()
						return world
					end,
				},
				script = { Parent = node(siblings) },
				require = function(module)
					return module
				end,
				task = { defer = spawn, spawn = spawn },
				Vector3 = Vector3,
				Color3 = roblox.Color3,
				typeof = function(v)
					return if type(v) == "table" and v.IsA then "Instance" else (typeof :: any)(v)
				end,
			},
			injectGlobals = true,
		})()
	end
	local function lamp(x: number, inside: boolean, y: number?): any
		local light = { Enabled = true, Brightness = 0.9 }
		return {
			Position = Vector3.new(x, y or 6, 0),
			Color = roblox.Color3.new(1, 1, 1),
			Light = light,
			Parent = world,
			IsA = function(_, class)
				return class == "BasePart"
			end,
			IsDescendantOf = function()
				return inside
			end,
			FindFirstChildOfClass = function(self)
				return self.Light
			end,
			GetAttribute = function()
				return roblox.Color3.new(1, 0.8, 0.6)
			end,
		}
	end
	local near, distant, above, lobby = lamp(5, true), lamp(200, true), lamp(60, true, 19), lamp(10, false)
	tags.Lampe = { near, distant, above, lobby }

	local Etiquettes = run("src/client/Etiquettes.luau", {})
	local Lampes = run("src/client/Lampes.luau", { Etiquettes = Etiquettes })
	check("lampes : celles de l'internat", #Lampes.list() == 3)
	Lampes.update(Vector3.zero)
	check("lampes : la proche éclaire", near.Light.Enabled and math.abs(near.Light.Brightness - 0.9) < 0.01)
	check("lampes : la lointaine dort", not distant.Light.Enabled and not Lampes.lit(distant))
	check("lampes : celle d'un autre étage dort", not above.Light.Enabled)
	Lampes.set(near, 0)
	check("lampes : grésillement, sans éteindre la lumière", near.Light.Brightness == 0 and near.Light.Enabled)
	check("lampes : éteinte, le tube est sombre", near.Color.R < 0.1)
	Lampes.set(near, 1)
	check("lampes : rallumée", math.abs(near.Light.Brightness - 0.9) < 0.01 and near.Color.R > 0.9)
	Lampes.power(false)
	check("lampes : coupure de courant", not near.Light.Enabled and near.Color.R < 0.1 and not Lampes.lit(near))
	check("lampes : le parloir garde sa lumière", lobby.Light.Enabled)
	Lampes.update(Vector3.new(190, 0, 0))
	check("lampes : sans courant, on ne réveille rien", not distant.Light.Enabled)
	Lampes.power(true)
	tick()
	tick()
	check("lampes : courant revenu", distant.Light.Enabled and distant.Light.Brightness > 0.5)
	check("lampes : loin du joueur, elle dort toujours", not near.Light.Enabled)
	local late = lamp(195, true)
	fire("Lampe+", late)
	fire("Lampe+", late)
	check("lampes : une arrivée tardive, comptée une fois", #Lampes.list() == 4 and late.Light.Enabled)
	fire("Lampe-", late)
	check("lampes : retirée de la carte", #Lampes.list() == 3 and not Lampes.lit(late))

	local seen = 0
	tags.Test = {}
	for i = 1, 10 do
		tags.Test[i] = lamp(i, true)
	end
	Etiquettes.watch("Test", function()
		seen += 1
	end, nil, 3)
	local steps = { seen }
	for _ = 1, 5 do
		tick()
		table.insert(steps, seen)
	end
	local gentle = steps[#steps] == 10
	for i = 2, #steps do
		gentle = gentle and steps[i] - steps[i - 1] <= 3
	end
	check("étiquettes : trois objets par image au plus", gentle, table.concat(steps, " "))
	local first = Etiquettes.first("Test")
	check("étiquettes : le premier objet", first == tags.Test[1])
	fire("Test-", first)
	check("étiquettes : retiré, on passe au suivant", Etiquettes.first("Test") == tags.Test[2])
end

-- ---------------------------------------------------------------------- carte

Builder.Images = setmetatable({}, {
	__index = function()
		return 123
	end,
}) :: any
local internat = Instance.new("Folder")
internat.Name = "Internat"
Plan.build(Builder, internat)
Habillage.build(Builder, Plan, internat, Builder.Images)
local parloir = Instance.new("Folder")
parloir.Name = "Parloir"
Plan.buildLobby(Builder, parloir)
local P = Plan.Parloir
Habillage.build(
	Builder,
	Plan,
	parloir,
	Builder.Images,
	{ { Name = "Parloir", Rect = P.Hall, Y = 0, Height = P.Height } }
)
local dehors = Instance.new("Folder")
dehors.Name = "Exterieur"
Exterieur.build(Builder, Plan, dehors, true)

local BUDGET = { Internat = 18500, Parloir = 1800, Exterieur = 1800 } -- instances
local lamps: { any } = {} -- lumières qui peuvent dormir
for _, map in { internat, parloir, dehors } do
	local all = map:GetDescendants()
	check(`{map.Name} : instances`, #all <= BUDGET[map.Name], `{#all} / {BUDGET[map.Name]}`)
	local far, shade, lost, bare, windows, blind = 0, 0, 0, 0, 0, 0
	for _, d in all do
		if d:IsA("SurfaceGui") then
			if not (d.MaxDistance > 0 and d.MaxDistance <= Builder.GuiDistance) then
				far += 1
			end
		elseif d:IsA("PointLight") and d.Enabled then
			local part = d.Parent
			table.insert(lamps, { Position = part.CFrame.Position, Shadows = d.Shadows })
			if not (part:HasTag("Lampe") or part:HasTag("Lueur")) then
				-- (petites lueurs sans ombre : page, clé, voyant… elles ne coûtent presque rien)
				if d.Shadows or d.Range > 9 then
					lost += 1
				end
			end
			if part:HasTag("Lampe") and part:GetAttribute("Force") ~= d.Brightness then
				bare += 1
			end
		elseif d:IsA("BasePart") then
			if d.CastShadow and d.Size.Magnitude < Builder.SmallShadow and d.Transparency < 1 then
				shade += 1
			end
			if d:HasTag("VitreDehors") then
				windows += 1
				if not d:FindFirstChildOfClass("SurfaceLight") then
					blind += 1
				end
			end
		end
	end
	check(`{map.Name} : inscriptions cachées de loin`, far == 0, tostring(far))
	check(`{map.Name} : petites pièces sans ombre`, shade <= 5, tostring(shade))
	check(`{map.Name} : lampes étiquetées`, lost == 0, `{lost} oubliées`)
	check(`{map.Name} : force des lampes connue`, bare == 0, tostring(bare))
	check(`{map.Name} : fenêtres et leur clair de lune`, blind == 0, `{blind} sur {windows}`)
	if map == internat then
		check("internat : des fenêtres étiquetées", windows >= 15, tostring(windows))
	end
end

-- Lampes allumées en même temps, vues de chaque point de ronde de Moui.
do
	local worst, sum, n = 0, 0, 0
	for _, p in Plan.Patrol do
		local eye = Vector3.new(p[1], Plan.Levels[p[3] or 1].Y + 5, p[2])
		local on = 0
		for _, l in lamps do
			if l.Shadows and Lumiere.reach(l.Position - eye, R) > 0 then
				on += 1
			end
		end
		worst, sum, n = math.max(worst, on), sum + on, n + 1
	end
	print(`  lampes à ombres : {#lamps} en tout, {math.round(sum / n)} allumées en moyenne, {worst} au plus`)
	check("lampes à ombres allumées en même temps", worst <= 55, tostring(worst))
	check("lampes à ombres en moyenne", sum / n <= 38, tostring(sum / n))
end

-- ----------------------------------------------------------------- navigation

do
	local options = Plan.navigation()
	options.cell, options.radius, options.height = Config.Moui.NavCell, Config.Moui.NavRadius, Config.Moui.NavHeight
	local parts = internat:GetDescendants()
	local plain = NavMap.build(NavGrid, parts, options)

	-- Pendant chaque pause, une autre recherche passe (Moui qui poursuit quelqu'un).
	local function goal(i: number): Vector3
		local p = Plan.Patrol[i]
		return Vector3.new(p[1], Plan.Levels[p[3] or 1].Y, p[2])
	end
	local pauses, longest, last = 0, 0, os.clock()
	local function breathe()
		pauses += 1
		longest = math.max(longest, os.clock() - last)
		if pauses % 50 == 0 then
			NavMap.findPath(plain, goal(1), goal(2))
		end
		last = os.clock()
	end
	options.breathe = breathe
	local sliced = NavMap.build(NavGrid, parts, options)
	local same = #sliced.grids == #plain.grids and #sliced.ends == #plain.ends
	for i, grid in plain.grids do
		local other = sliced.grids[i]
		same = same
			and buffer.tostring(grid.blocked) == buffer.tostring(other.blocked)
			and buffer.tostring(grid.solid) == buffer.tostring(other.solid)
			and buffer.tostring(grid.zone) == buffer.tostring(other.zone)
	end
	check("navigation : par tranches, même carte", same)
	check("navigation : beaucoup de pauses", pauses > 200, tostring(pauses))
	check("navigation : tranches courtes", longest < 0.03, `{math.round(longest * 1000)} ms`)
	local fields = true
	for i = 1, 6 do
		local a, b = NavMap.field(plain, goal(i)), NavMap.field(sliced, goal(i), breathe)
		fields = fields and a ~= nil and b ~= nil and buffer.tostring(a.field.dist) == buffer.tostring(b.field.dist)
	end
	check("navigation : par tranches, mêmes distances", fields)
end

-- ------------------------------------------------------------------- ébauches

do
	-- Noms de pièces cherchés par les scripts : gardés.
	for _, name in { "Pose", "Porte", "Battant", "Socle", "Poignee", "Cadran", "Tige", "Balancier", "Combine", "Bloc" } do
		check(`ébauche : « {name} » gardée`, Ebauche.Names[name] == true)
	end
	local function own(holder: any, visit: (any) -> ())
		for _, child in holder:GetChildren() do
			if not child:HasTag("ModeleDecor") then
				visit(child)
				own(child, visit)
			end
		end
	end
	local removed, wrong = 0, 0
	for _, map in { internat, parloir, dehors } do
		for _, holder in map:GetDescendants() do
			if holder:HasTag("ModeleDecor") and holder:GetAttribute("Cacher") then
				own(holder, function(d)
					if d:IsA("BasePart") and not d:GetAttribute("Garder") and Ebauche.useless(d) then
						removed += 1
						if d.CanCollide or d.CanQuery or d:GetAttribute("Ferme") or #d:GetChildren() > 0 then
							wrong += 1
						end
					end
				end)
			end
		end
	end
	print(`  pièces d'ébauche retirées : {removed}`)
	check("ébauche : des milliers de pièces retirées", removed > 2500, tostring(removed))
	check("ébauche : aucune pièce utile retirée", wrong == 0, tostring(wrong))
end

Check.finish("Fluidité")
