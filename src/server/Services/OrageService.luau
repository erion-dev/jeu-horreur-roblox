--[[
	Orage (Config.Orage) : le serveur choisit l'heure de chaque éclair et le dit à tout le
	monde ; chaque client joue l'éclair et le tonnerre à la même heure (OrageController).

	Attribut de workspace « Eclair » = « heure;délai;force » : heure du serveur de l'éclair
	(workspace:GetServerTimeNow()), délai avant le tonnerre (s ; court = orage proche) et force
	(0,5 à 1 ; proche = fort). Pendant la partie : un 1er éclair Premier s après le départ, puis
	toutes les Intervalle s ; au parloir, toutes les Parloir s.
	Le tonnerre couvre les pas : NoiseService.Mask(Couvre, DureeCouvre) quand il gronde.
	Ciel d'orage : nuages bas et sombres (Terrain.Clouds, Config.Orage.Nuages), vus par les
	fenêtres ; OrageController les illumine à chaque éclair.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local NoiseService = require(script.Parent:WaitForChild("NoiseService"))

local O = Config.Orage
local LEAD = 0.2 -- l'heure annoncée est un peu en avance : le message arrive à temps

local OrageService = {}

local rng = Random.new()

local function between(range: { number }): number
	return rng:NextNumber(range[1], range[2])
end

local function strike()
	local near = rng:NextNumber() -- 0 = juste au-dessus, 1 = loin
	local delay = O.Tonnerre[1] + (O.Tonnerre[2] - O.Tonnerre[1]) * near
	local strength = 1 - 0.5 * near
	local at = workspace:GetServerTimeNow() + LEAD
	workspace:SetAttribute("Eclair", string.format("%.3f;%.2f;%.2f", at, delay, strength))
	task.delay(LEAD + delay, function()
		NoiseService.Mask(O.Couvre, O.DureeCouvre)
	end)
end

local function clouds()
	local terrain = workspace:FindFirstChildOfClass("Terrain")
	if not terrain or terrain:FindFirstChildOfClass("Clouds") then
		return
	end
	local c = Instance.new("Clouds")
	c.Cover = O.Nuages.Couverture
	c.Density = O.Nuages.Densite
	c.Color = O.Nuages.Couleur
	c.Parent = terrain
end

function OrageService.Start()
	if not O.Actif then
		return
	end
	clouds()
	local phase = workspace:GetAttribute("Phase")
	local nextAt = os.clock() + between(O.Parloir)
	while true do
		task.wait(0.5)
		local now = workspace:GetAttribute("Phase")
		if now ~= phase then
			phase = now
			nextAt = os.clock() + between(if now == "Partie" then O.Premier else O.Parloir)
		end
		if os.clock() >= nextAt then
			strike()
			nextAt = os.clock() + between(if phase == "Partie" then O.Intervalle else O.Parloir)
		end
	end
end

return OrageService
