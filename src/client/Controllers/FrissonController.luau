--[[
	Événements de peur côté joueur (Config.Frisson ; le téléphone et les portes sont au serveur,
	FrissonService).

	  - La silhouette au bout du couloir : une fois par partie (Silhouette.Max), quand on avance
	    seul dans le calme (Moui en ronde, loin), une petite fille en chemise de nuit, pieds nus,
	    tête penchée sous ses longs cheveux noirs (modèle « Fillette » de
	    ReplicatedStorage.ModelesClient, tools/gen_fantome.py ; à défaut, une silhouette en
	    pavés) se tient immobile au bout de la ligne de vue, entre Distance[1] et Distance[2]
	    studs. Elle disparaît si on la fixe (Regard s, avec un chuchotement), si on s'approche,
	    ou au bout de Duree s. Elle n'existe que chez soi : les autres ne la voient pas.
	  - « Voix » (Remotes.Frisson) : on a décroché le téléphone du bureau ; une respiration au
	    bout du fil, puis une ligne tapée à la machine.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local Config = require(ReplicatedStorage.Shared.Config)
local Son = require(ReplicatedStorage.Shared.Son)
local MessageController = require(script.Parent.MessageController)

local F = Config.Frisson
local S = F.Silhouette
local DARK = Color3.fromRGB(6, 6, 7)
local EYES = Color3.fromRGB(226, 222, 200)
-- Couleur et matériau de chaque morceau du modèle « Fillette » (MeshPart nommés à l'export).
local LOOK = {
	Peau = { Color3.fromRGB(150, 158, 166), Enum.Material.SmoothPlastic },
	Chemise = { Color3.fromRGB(178, 174, 162), Enum.Material.Fabric },
	Cheveux = { Color3.fromRGB(9, 9, 11), Enum.Material.SmoothPlastic },
	Yeux = { EYES, Enum.Material.Neon },
}

local FrissonController = {}

local player = Players.LocalPlayer
local shown = 0
local gameKey: any = nil -- l'heure du réveil de Moui identifie la partie
local figure: Model? = nil

local function inCinematic(): boolean
	local camera = workspace.CurrentCamera
	return camera ~= nil and camera:GetAttribute("Cinematique") == true
end

local function mouiRoot(): (BasePart?, any)
	local model = CollectionService:GetTagged("Moui")[1]
	local root = model and model:FindFirstChild("HumanoidRootPart")
	if model and root and root:IsA("BasePart") then
		return root, model:GetAttribute("Etat")
	end
	return nil, nil
end

-- La fillette (modèle 3D), pieds sur cf, de face. Une pièce invisible « Tete » marque sa tête
-- (regard, chuchotement). nil si le modèle n'est pas chargé.
local function buildGirl(cf: CFrame): Model?
	local shared = ReplicatedStorage:FindFirstChild("ModelesClient")
	local source = shared and shared:FindFirstChild("Fillette")
	if not (source and source:IsA("Model")) then
		return nil
	end
	local model = source:Clone()
	model.Name = "Silhouette"
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.Anchored = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.CastShadow = false
			local look = LOOK[part.Name]
			if look then
				part.Color = look[1]
				part.Material = look[2]
			end
			if part:IsA("MeshPart") then
				part.TextureID = ""
			end
		end
	end
	-- Milieu du dessous (axes du monde, comme à l'import) sur cf.
	model.PrimaryPart = nil
	model.WorldPivot = CFrame.new(model.WorldPivot.Position)
	local box, size = model:GetBoundingBox()
	local bottom = CFrame.new(box.Position - Vector3.new(0, size.Y / 2, 0))
	model:PivotTo(cf * bottom:ToObjectSpace(model:GetPivot()))
	local head = Instance.new("Part")
	head.Name = "Tete"
	head.Anchored, head.CanCollide, head.CanQuery, head.CanTouch = true, false, false, false
	head.Transparency = 1
	head.Size = Vector3.new(0.8, 0.8, 0.8)
	head.CFrame = cf * CFrame.new(0, size.Y * 0.88, 0)
	head.Parent = model
	-- Une lueur froide à peine visible : on la devine avant que la lampe ne la trouve.
	local glow = Instance.new("PointLight")
	glow.Color = Color3.fromRGB(170, 190, 215)
	glow.Brightness = 0.35
	glow.Range = 7
	glow.Shadows = false
	glow.Parent = head
	model.Parent = workspace
	return model
end

-- Petite silhouette d'élève en chemise de nuit, tête baissée, bras ballants (en pavés : si le
-- modèle 3D n'est pas là).
local function build(cf: CFrame): Model
	local model = Instance.new("Model")
	model.Name = "Silhouette"
	local function piece(name: string, size: Vector3, offset: CFrame, shape: Enum.PartType?, color: Color3?)
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Material = if color then Enum.Material.Neon else Enum.Material.SmoothPlastic
		p.Color = color or DARK
		p.Size = size
		if shape then
			p.Shape = shape
		end
		p.CFrame = cf * offset
		p.Parent = model
		return p
	end
	local ball = Enum.PartType.Ball
	piece("Tete", Vector3.new(0.95, 0.95, 0.95), CFrame.new(0, 4.05, 0.05), ball)
	piece("Cheveux", Vector3.new(1, 1.4, 0.45), CFrame.new(0, 3.75, 0.25))
	piece("Cou", Vector3.new(0.3, 0.4, 0.3), CFrame.new(0, 3.5, 0))
	piece("Buste", Vector3.new(1.05, 1.5, 0.5), CFrame.new(0, 2.65, 0))
	piece("Chemise", Vector3.new(1.35, 1.3, 0.6), CFrame.new(0, 1.55, 0))
	for _, x in { -0.25, 0.25 } do
		piece("Jambe", Vector3.new(0.26, 1, 0.28), CFrame.new(x, 0.5, 0))
	end
	for _, x in { -0.68, 0.68 } do
		piece("Bras", Vector3.new(0.2, 2.1, 0.24), CFrame.new(x, 2.3, 0) * CFrame.Angles(0, 0, math.rad(x * 6)))
	end
	for _, x in { -0.17, 0.17 } do
		local eye = piece("Oeil", Vector3.new(0.09, 0.09, 0.09), CFrame.new(x, 4.02, -0.44), ball, EYES)
		eye.Transparency = 0.25
	end
	model.Parent = workspace
	return model
end

local function vanish(model: Model, whisper: boolean)
	if figure ~= model then
		return
	end
	figure = nil
	local head = model:FindFirstChild("Tete")
	if whisper and head and head:IsA("BasePart") then
		local anchor = Instance.new("Part")
		anchor.Anchored, anchor.CanCollide, anchor.CanQuery, anchor.CanTouch = true, false, false, false
		anchor.Transparency = 1
		anchor.Size = Vector3.new(0.2, 0.2, 0.2)
		anchor.CFrame = head.CFrame
		anchor.Parent = workspace
		Son.play("Murmure", anchor, Config.Sons.Murmure, 60)
		Son.play("Frisson", SoundService, Config.Sons.Frisson)
		task.delay(6, function()
			anchor:Destroy()
		end)
	end
	-- Elle s'efface en un battement de paupières.
	local started = os.clock()
	local connection
	connection = RunService.RenderStepped:Connect(function()
		local t = (os.clock() - started) / 0.1
		for _, part in model:GetDescendants() do
			if part:IsA("BasePart") then
				part.LocalTransparencyModifier = math.min(1, t)
			elseif part:IsA("PointLight") then
				part.Brightness = 0.35 * math.max(0, 1 - t)
			end
		end
		if t >= 1 then
			connection:Disconnect()
			model:Destroy()
		end
	end)
end

local function watch(model: Model)
	local started = os.clock()
	local gazed = 0
	local connection
	connection = RunService.RenderStepped:Connect(function(dt)
		local camera = workspace.CurrentCamera
		local head = model:FindFirstChild("Tete")
		if figure ~= model or not (camera and head and head:IsA("BasePart")) then
			connection:Disconnect()
			return
		end
		local offset = head.Position - camera.CFrame.Position
		local flatDistance = Vector3.new(offset.X, 0, offset.Z).Magnitude
		if player:GetAttribute("Etat") ~= nil or inCinematic() then
			connection:Disconnect()
			vanish(model, false)
			return
		end
		if flatDistance < S.Approche then
			connection:Disconnect()
			vanish(model, true)
			return
		end
		local looking = camera.CFrame.LookVector:Dot(offset.Unit) > math.cos(math.rad(6))
		gazed = if looking then gazed + dt else math.max(0, gazed - dt * 0.5)
		if gazed >= S.Regard then
			connection:Disconnect()
			vanish(model, true)
		elseif os.clock() - started > S.Duree then
			connection:Disconnect()
			vanish(model, false)
		end
	end)
end

-- Tout s'y prête ? Au bout de la ligne de vue, assez loin, sur le même sol que nous.
local function trySpawn()
	local camera = workspace.CurrentCamera
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not (camera and character and root and root:IsA("BasePart")) then
		return
	end
	local look = camera.CFrame.LookVector
	local dir = Vector3.new(look.X, 0, look.Z)
	if dir.Magnitude < 0.5 then
		return -- on regarde au sol ou au plafond
	end
	dir = dir.Unit
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local exclude: { Instance } = { character }
	for _, m in CollectionService:GetTagged("Moui") do
		table.insert(exclude, m)
	end
	params.FilterDescendantsInstances = exclude
	params.RespectCanCollide = true
	local eye = root.Position + Vector3.new(0, 1.5, 0)
	local hit = workspace:Raycast(eye, dir * S.Distance[2], params)
	local reach = if hit then hit.Distance else S.Distance[2]
	if reach < S.Distance[1] + 3 then
		return
	end
	local spot = eye + dir * (reach - 3)
	local ground = workspace:Raycast(spot, Vector3.new(0, -12, 0), params)
	local feet = root.Position.Y - 3
	if not ground or math.abs(ground.Position.Y - feet) > 2.5 then
		return -- pas le même sol (un escalier, une trémie)
	end
	-- Rien autour d'elle (elle se tient au milieu du passage).
	for _, side in { -1, 1 } do
		local across = Vector3.new(-dir.Z, 0, dir.X) * side
		if workspace:Raycast(spot, across * 1, params) then
			return
		end
	end
	local base = Vector3.new(spot.X, ground.Position.Y, spot.Z)
	local face = Vector3.new(eye.X, base.Y, eye.Z)
	local cf = CFrame.lookAt(base, face) * CFrame.Angles(math.rad(4), 0, 0)
	shown += 1
	local model = buildGirl(CFrame.lookAt(base, face)) or build(cf)
	figure = model
	watch(model)
end

local function consider()
	if not F.Actif or figure or shown >= S.Max or inCinematic() then
		return
	end
	if workspace:GetAttribute("Phase") ~= "Partie" or player:GetAttribute("Etat") ~= nil then
		return
	end
	if player:GetAttribute("Cache") then
		return
	end
	local reveil = workspace:GetAttribute("Reveil")
	if typeof(reveil) ~= "number" or workspace:GetServerTimeNow() - reveil < F.Debut then
		return
	end
	local root, state = mouiRoot()
	local character = player.Character
	local mine = character and character:FindFirstChild("HumanoidRootPart")
	if not (root and mine and mine:IsA("BasePart")) or state ~= "Ronde" then
		return
	end
	if (root.Position - mine.Position).Magnitude < 45 then
		return
	end
	if math.random() < S.Chance then
		trySpawn()
	end
end

function FrissonController.Start()
	workspace:GetAttributeChangedSignal("Reveil"):Connect(function()
		local key = workspace:GetAttribute("Reveil")
		if key ~= gameKey then
			gameKey = key
			shown = 0
		end
	end)
	gameKey = workspace:GetAttribute("Reveil")

	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Frisson") :: RemoteEvent
	remote.OnClientEvent:Connect(function(kind: string)
		if kind == "Voix" then
			Son.play("TelephoneVoix", SoundService, Config.Sons.TelephoneVoix)
			task.delay(2.5, function()
				MessageController.Note("Au bout du fil, une respiration lourde… puis, tout bas : « Moui. »")
			end)
		end
	end)

	task.spawn(function()
		while true do
			task.wait(1)
			consider()
		end
	end)
end

return FrissonController
