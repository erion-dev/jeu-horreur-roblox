--[[
	Lampes de la carte (étiquette « Lampe » : néons et ampoules ; « Lueur » : bougies, lampes de
	bureau), chez chaque joueur. Un seul endroit règle leur lumière, d'après ce que demandent les
	autres et la distance :
	  - Lampes.list() : les lampes de l'internat (pas celles du parloir, ni les lueurs) ;
	  - Lampes.set(pièce, niveau) : 0 éteinte, 1 pleine lumière (grésillement, frisson) ;
	  - Lampes.power(allumé) : coupure de courant ; au retour, elles se rallument de proche en
	    proche, quelques-unes par image ;
	  - Lampes.lit(pièce) : éclaire-t-elle en ce moment ? Lampes.near(pièce) : assez près pour
	    qu'on la voie grésiller ?
	  - Lampes.update(position) : cinq fois par seconde (LumiereController), endort les lampes trop
	    loin ou à un autre étage (Config.Rendu.Lampes) et réveille les autres.

	Une lampe éteinte garde sa matière (du néon presque noir) : changer de matière oblige Roblox à
	refaire tout un paquet de pièces, et l'image se fige un instant.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Lumiere = require(Shared:WaitForChild("Lumiere"))
local Etiquettes = require(script.Parent:WaitForChild("Etiquettes"))

local Lampes = {}

local R = Config.Rendu.Lampes
local DARK = Color3.fromRGB(17, 17, 16) -- tube éteint
local RELIGHT = 5 -- lampes rallumées par image au retour du courant

type Lampe = {
	Part: BasePart,
	Light: PointLight,
	Position: Vector3,
	Brightness: number,
	Color: Color3?, -- nil : la pièce garde sa couleur (lueurs)
	Main: boolean, -- lampe de l'internat (elle dépend du courant)
	Level: number, -- demandé : 0 éteinte, 1 pleine lumière
	Powered: boolean,
	Reach: number, -- part de lumière selon la distance (0 : endormie)
	Shown: number, -- luminosité appliquée
	Tint: number, -- niveau de couleur appliqué
}

local lamps: { [BasePart]: Lampe } = {}
local mains: { BasePart } = {}
local powered = true
local wave = 0 -- numéro du dernier changement de courant
local eye = Vector3.zero -- position de la caméra

local function apply(l: Lampe)
	local level = if l.Powered then l.Level else 0
	local light = l.Light
	local brightness = l.Brightness * level * l.Reach
	if math.abs(brightness - l.Shown) > 0.004 or (brightness == 0 and l.Shown ~= 0) then
		l.Shown = brightness
		light.Brightness = brightness
	end
	-- (un grésillement ne touche qu'à la luminosité ; endormie ou sans courant, elle s'éteint)
	local on = l.Powered and l.Reach > 0
	if light.Enabled ~= on then
		light.Enabled = on
	end
	local color = l.Color
	if color and level ~= l.Tint then
		l.Tint = level
		l.Part.Color = if level > 0 then DARK:Lerp(color, level) else DARK
	end
end

local add: (Instance, boolean) -> ()
function add(part: Instance, main: boolean)
	if not part:IsA("BasePart") or lamps[part] then
		return
	end
	local light = part:FindFirstChildOfClass("PointLight")
	if not light then
		part.ChildAdded:Once(function() -- la pièce arrive avant sa lumière
			add(part, main)
		end)
		return
	end
	if not light.Enabled then
		return -- lampe grillée : elle ne s'allume jamais
	end
	local color = part:GetAttribute("Couleur")
	local l: Lampe = {
		Part = part,
		Light = light,
		Position = part.Position,
		Brightness = light.Brightness,
		Color = if typeof(color) == "Color3" then color else nil,
		Main = main,
		Level = 1,
		Powered = powered or not main,
		Reach = 1,
		Shown = light.Brightness,
		Tint = 1,
	}
	lamps[part] = l
	if main then
		table.insert(mains, part)
	end
	l.Reach = Lumiere.reach(l.Position - eye, R)
	apply(l)
end

local function remove(part: Instance)
	lamps[part :: BasePart] = nil
	local at = table.find(mains, part :: BasePart)
	if at then
		table.remove(mains, at)
	end
end

function Lampes.list(): { BasePart }
	return mains
end

function Lampes.set(part: BasePart, level: number)
	local l = lamps[part]
	if l and l.Level ~= level then
		l.Level = level
		apply(l)
	end
end

function Lampes.lit(part: BasePart): boolean
	local l = lamps[part]
	return l ~= nil and l.Powered and l.Level > 0 and l.Reach > 0
end

function Lampes.near(part: BasePart): boolean
	local l = lamps[part]
	return l ~= nil and l.Reach > 0 and (l.Position - eye).Magnitude < R.Gresille
end

function Lampes.power(on: boolean)
	powered = on
	wave += 1
	local mine = wave
	if not on then
		for _, part in mains do
			local l = lamps[part]
			l.Powered = false
			apply(l)
		end
		return
	end
	local order = table.clone(mains)
	table.sort(order, function(a, b)
		return (lamps[a].Position - eye).Magnitude < (lamps[b].Position - eye).Magnitude
	end)
	task.spawn(function()
		for i, part in order do
			local l = lamps[part]
			if wave ~= mine then
				return -- le courant a encore changé
			end
			if l then
				l.Powered = true
				apply(l)
			end
			if i % RELIGHT == 0 then
				RunService.Heartbeat:Wait()
			end
		end
	end)
end

function Lampes.update(position: Vector3)
	eye = position
	for _, l in lamps do
		local reach = Lumiere.reach(l.Position - position, R)
		if reach ~= l.Reach then
			l.Reach = reach
			apply(l)
		end
	end
end

Etiquettes.watch("Lampe", function(part)
	local map = workspace:FindFirstChild("Internat")
	add(part, map ~= nil and part:IsDescendantOf(map))
end, remove)
Etiquettes.watch("Lueur", function(part)
	add(part, false)
end, remove)

return Lampes
