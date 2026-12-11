--[[
	Ambiance côté client : les néons et ampoules marqués « Clignote » par la carte
	(Map/Builder) grésillent au hasard, avec parfois une coupure de une à deux secondes.

	Chaque joueur calcule son propre clignotement (rien ne passe par le réseau). Les lampes
	qui apparaissent plus tard (carte reconstruite, streaming) sont prises en compte.
]]

local CollectionService = game:GetService("CollectionService")

local AmbianceController = {}

local TAG = "Clignote"
local OFF_COLOR = Color3.fromRGB(86, 86, 82) -- même gris que les lampes éteintes de la carte

local running: { [BasePart]: boolean } = {}

local function flicker(part: BasePart)
	local rng = Random.new()
	local light = part:FindFirstChildOfClass("PointLight")
	local brightness = if light then light.Brightness else 1
	local attribute = part:GetAttribute("Couleur")
	local color = if typeof(attribute) == "Color3" then attribute else part.Color
	local isBulb = part:IsA("Part") and part.Shape == Enum.PartType.Ball
	local offMaterial = if isBulb then Enum.Material.Glass else Enum.Material.SmoothPlastic

	-- level : 0 éteinte, 1 pleine lumière (entre les deux : lumière faible et grésillante).
	local function set(level: number)
		local lit = level > 0
		part.Material = if lit then Enum.Material.Neon else offMaterial
		part.Color = if lit then color:Lerp(OFF_COLOR, 1 - level) else OFF_COLOR
		if light then
			light.Enabled = lit
			light.Brightness = brightness * level
		end
	end

	task.wait(rng:NextNumber(0, 4)) -- les lampes ne clignotent pas toutes en même temps
	while running[part] and part.Parent do
		task.wait(rng:NextNumber(1.5, 6))
		if not running[part] then
			break
		end
		for _ = 1, rng:NextInteger(2, 7) do
			set(0)
			task.wait(rng:NextNumber(0.03, 0.14))
			set(rng:NextNumber(0.35, 1))
			task.wait(rng:NextNumber(0.03, 0.2))
		end
		if rng:NextNumber() < 0.25 then
			set(0)
			task.wait(rng:NextNumber(0.6, 2.5))
		end
		set(1)
	end
end

local function add(instance: Instance)
	if instance:IsA("BasePart") and not running[instance] then
		running[instance] = true
		task.spawn(flicker, instance)
	end
end

local function remove(instance: Instance)
	if instance:IsA("BasePart") then
		running[instance] = nil
	end
end

function AmbianceController.Start()
	CollectionService:GetInstanceAddedSignal(TAG):Connect(add)
	CollectionService:GetInstanceRemovedSignal(TAG):Connect(remove)
	for _, instance in CollectionService:GetTagged(TAG) do
		add(instance)
	end
end

return AmbianceController
