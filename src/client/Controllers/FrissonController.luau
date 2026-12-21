--[[
	Événements de peur côté joueur (Config.Frisson ; le téléphone, les portes et l'horloge sont
	au serveur, FrissonService). Les frissons qu'on vit seul n'existent que chez soi (les autres
	ne voient et n'entendent rien) ; le metteur en scène Shared/Frissons les espace (Seul.Ecart)
	et n'en lance qu'un à la fois, quand Moui fait sa ronde loin de soi (Seul.Calme), avec une
	chance Seul.Chance par seconde ; chacun est essayé seulement si tout s'y prête.

	  - La silhouette au bout du couloir : une fois par partie (Silhouette.Max), une petite
	    fille en chemise de nuit, pieds nus,
	    tête penchée sous ses longs cheveux noirs (modèle « Fillette » de
	    ReplicatedStorage.ModelesClient, tools/gen_fantome.py ; à défaut, une silhouette en
	    pavés) se tient immobile au bout de la ligne de vue, entre Distance[1] et Distance[2]
	    studs, de trois quarts dos ; sa tête se tourne lentement vers le joueur (os du modèle,
	    Shared/Fantome). Quand ils se sont regardés Regard s, sa tête bascule d'un coup et elle
	    disparaît (chuchotement) ; aussi si on s'approche, ou au bout de Duree s.
	  - Les lampes (Lampes) : les lampes allumées devant soi s'éteignent une à une, de la plus
	    loin à la plus proche (une ampoule qui grille), le noir, puis elles se rallument
	    (AmbianceController.Wave).
	  - L'armoire (Armoire) : des coups frappés de l'intérieur d'une armoire ou d'un casier libre
	    tout près ; ses portes tremblent ; tout s'arrête net quand on s'approche.
	  - La balle (Balle) : une petite balle rouge sort d'un côté du passage devant soi, rebondit,
	    roule et s'arrête ; elle n'est plus là quand on regarde ailleurs.
	  - Le souffle (Souffle) : immobile depuis quelques secondes, on sent un souffle froid dans
	    le cou (son juste derrière la tête, givre au bord de l'écran) ; il s'arrête dès qu'on se
	    retourne ou qu'on bouge.
	  - « Horloge » (Remotes.Frisson, pour tout le monde) : l'horloge de la galerie sonne treize
	    coups (son calé sur l'heure du serveur) et son balancier se remet à battre.
	  - « Voix » (Remotes.Frisson) : on a décroché le téléphone du bureau ; une respiration au
	    bout du fil, puis une ligne tapée à la machine.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local Assets = require(ReplicatedStorage.Shared.Assets)
local Config = require(ReplicatedStorage.Shared.Config)
local Fantome = require(ReplicatedStorage.Shared.Fantome)
local Frissons = require(ReplicatedStorage.Shared.Frissons)
local Son = require(ReplicatedStorage.Shared.Son)
local AmbianceController = require(script.Parent.AmbianceController)
local MessageController = require(script.Parent.MessageController)

local F = Config.Frisson
local S = F.Silhouette
local DARK = Color3.fromRGB(6, 6, 7)
local EYES = Color3.fromRGB(226, 222, 200)
local FrissonController = {}

local player = Players.LocalPlayer
local gameKey: any = nil -- l'heure du réveil de Moui identifie la partie
local figure: Model? = nil
local onGone: (() -> ())? = nil -- fin du frisson de la silhouette
local director = Frissons.new(F)
local busy = false -- un frisson est en cours
local busyAt = 0
local still = 0 -- secondes sans bouger
local lastPosition: Vector3? = nil
local rng = Random.new()

type Run = (done: () -> ()) -> ()
-- La fillette qui bouge : sa place, son état (Shared/Fantome), ses os et leur repos, ses yeux.
type Girl = {
	Frame: CFrame,
	State: Fantome.State,
	Bones: { [string]: Bone },
	Rest: { [string]: CFrame },
	Head: BasePart,
	Eyes: { BasePart },
}

local function rootPart(): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

-- Rayons qui ignorent soi-même, Moui et la silhouette.
local function rayParams(): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local exclude: { Instance } = {}
	if player.Character then
		table.insert(exclude, player.Character)
	end
	for _, m in CollectionService:GetTagged("Moui") do
		table.insert(exclude, m)
	end
	if figure then
		table.insert(exclude, figure)
	end
	params.FilterDescendantsInstances = exclude
	params.RespectCanCollide = true
	return params
end

-- Regard à plat (nil si on regarde au sol ou au plafond).
local function flatLook(): Vector3?
	local camera = workspace.CurrentCamera
	if not camera then
		return nil
	end
	local look = camera.CFrame.LookVector
	local dir = Vector3.new(look.X, 0, look.Z)
	return if dir.Magnitude < 0.5 then nil else dir.Unit
end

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

-- Pose les os et les yeux de la fillette d'après son état.
local function poseGirl(girl: Girl)
	local pose = Fantome.pose(girl.State)
	for name, bone in girl.Bones do
		local r, q = pose[name], girl.Rest[name]
		bone.Transform = q:Inverse() * CFrame.Angles(r[1], r[2], r[3]) * q
	end
	local head = girl.Frame * Fantome.solve(pose).Tete
	girl.Head.CFrame = head * CFrame.new(0, 0.25, 0)
	for i, eye in girl.Eyes do
		eye.CFrame = head * CFrame.new(Fantome.Eyes[i] - Fantome.Rest.Tete)
	end
end

-- La fillette (modèle 3D), pieds sur cf, devant vers son LookVector. Une pièce invisible « Tete »
-- marque sa tête (regard, chuchotement). nil si le modèle n'est pas chargé ou n'a pas ses os.
local function buildGirl(cf: CFrame): (Model?, Girl?)
	local shared = ReplicatedStorage:FindFirstChild("ModelesClient")
	local source = shared and shared:FindFirstChild("Fillette")
	if not (source and source:IsA("Model")) then
		return nil, nil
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
		end
	end
	-- Milieu du dessous (axes du monde, comme à l'import) sur cf.
	model.PrimaryPart = nil
	model.WorldPivot = CFrame.new(model.WorldPivot.Position)
	local box, size = model:GetBoundingBox()
	local bottom = CFrame.new(box.Position - Vector3.new(0, size.Y / 2, 0))
	model:PivotTo(cf * bottom:ToObjectSpace(model:GetPivot()))

	local bones, rest = {}, {}
	for _, name in Fantome.Bones do
		local bone = model:FindFirstChild(name, true)
		if not (bone and bone:IsA("Bone")) then
			model:Destroy()
			return nil, nil -- ancien modèle sans squelette
		end
		bones[name] = bone
		rest[name] = (cf:Inverse() * bone.WorldCFrame).Rotation
	end

	local function marker(name: string, diameter: number): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Shape = Enum.PartType.Ball
		p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
		p.Size = Vector3.one * diameter
		p.Parent = model
		return p
	end
	local head = marker("Tete", 0.8)
	head.Transparency = 1
	-- Une lueur froide à peine visible : on la devine avant que la lampe ne la trouve.
	local glow = Instance.new("PointLight")
	glow.Color = Color3.fromRGB(170, 190, 215)
	glow.Brightness = 0.35
	glow.Range = 7
	glow.Shadows = false
	glow.Parent = head
	local eyes = {}
	for i in Fantome.Eyes do
		local eye = marker("Oeil", 0.07)
		eye.Material = Enum.Material.Neon
		eye.Color = EYES
		eyes[i] = eye
	end
	local girl: Girl = { Frame = cf, State = Fantome.new(), Bones = bones, Rest = rest, Head = head, Eyes = eyes }
	poseGirl(girl)
	model.Parent = workspace
	return model, girl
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
	if onGone then
		local done = onGone
		onGone = nil
		task.delay(1, done)
	end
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

local function watch(model: Model, girl: Girl?)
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
		local ready, needed = true, 0.35
		if girl then
			local state = girl.State
			local yaw, pitch = Fantome.aim(girl.Frame:PointToObjectSpace(camera.CFrame.Position))
			Fantome.step(state, dt, yaw, pitch, S)
			poseGirl(girl)
			if state.Snap >= 0 then
				if state.Snap > 0.28 then
					connection:Disconnect()
					vanish(model, true)
				end
				return
			end
			-- Tant qu'elle ne nous regarde pas, on peut la voir se retourner.
			ready, needed = state.Fixe, S.Regard
		end
		gazed = if looking and ready then gazed + dt else math.max(0, gazed - dt * 0.5)
		if gazed >= needed then
			if girl then
				Fantome.snap(girl.State) -- sa tête bascule, puis elle n'est plus là
				return
			end
			connection:Disconnect()
			vanish(model, true)
		elseif os.clock() - started > S.Duree then
			connection:Disconnect()
			vanish(model, false)
		end
	end)
end

-- Silhouette : au bout de la ligne de vue, assez loin, sur le même sol que nous.
local function planSilhouette(): Run?
	local root = rootPart()
	local dir = flatLook()
	if not (root and dir) then
		return nil
	end
	local params = rayParams()
	local eye = root.Position + Vector3.new(0, 1.5, 0)
	local hit = workspace:Raycast(eye, dir * S.Distance[2], params)
	local reach = if hit then hit.Distance else S.Distance[2]
	if reach < S.Distance[1] + 3 then
		return nil
	end
	local spot = eye + dir * (reach - 3)
	local ground = workspace:Raycast(spot, Vector3.new(0, -12, 0), params)
	local feet = root.Position.Y - 3
	if not ground or math.abs(ground.Position.Y - feet) > 2.5 then
		return nil -- pas le même sol (un escalier, une trémie)
	end
	-- Rien autour d'elle (elle se tient au milieu du passage).
	for _, side in { -1, 1 } do
		local across = Vector3.new(-dir.Z, 0, dir.X) * side
		if workspace:Raycast(spot, across * 1, params) then
			return nil
		end
	end
	local base = Vector3.new(spot.X, ground.Position.Y, spot.Z)
	local face = Vector3.new(eye.X, base.Y, eye.Z)
	return function(done)
		local cf = CFrame.lookAt(base, face) * CFrame.Angles(math.rad(4), 0, 0)
		-- Le corps de trois quarts dos : seule la tête viendra vers nous.
		local side = if rng:NextNumber() < 0.5 then -1 else 1
		local angle = math.rad(rng:NextNumber(S.Tourne[1], S.Tourne[2])) * side
		local girlModel, girl = buildGirl(CFrame.lookAt(base, face) * CFrame.Angles(0, angle, 0))
		local model = girlModel or build(cf)
		figure = model
		onGone = done
		watch(model, girl)
	end
end

-- Lampes : les lampes allumées devant soi, qu'on voit, de la plus loin à la plus proche.
local function planLamps(): Run?
	local L = F.Lampes
	local root = rootPart()
	local dir = flatLook()
	if not (root and dir) or workspace:GetAttribute("Courant") == false then
		return nil
	end
	local params = rayParams()
	local eye = root.Position + Vector3.new(0, 1.5, 0)
	local feet = root.Position.Y - 3
	local found = {}
	for _, lamp in AmbianceController.Lamps() do
		local light = lamp:FindFirstChildOfClass("PointLight")
		if not (light and light.Enabled and lamp.Material == Enum.Material.Neon) then
			continue
		end
		local offset = lamp.Position - root.Position
		local flat = Vector3.new(offset.X, 0, offset.Z)
		local height = lamp.Position.Y - feet
		if height < 3 or height > 14 or flat.Magnitude < 3 or flat.Magnitude > L.Portee then
			continue
		end
		if flat.Unit:Dot(dir) < 0.6 then
			continue
		end
		local toLamp = lamp.Position - eye
		local blocked = workspace:Raycast(eye, toLamp * 0.97, params)
		if not blocked or blocked.Instance:IsDescendantOf(lamp.Parent :: Instance) then
			table.insert(found, { Part = lamp, Distance = flat.Magnitude })
		end
	end
	if #found < L.Min then
		return nil
	end
	table.sort(found, function(a, b)
		return a.Distance < b.Distance
	end)
	local list = {}
	for i = math.min(#found, L.Nombre), 1, -1 do
		table.insert(list, found[i].Part) -- de la plus loin à la plus proche
	end
	return function(done)
		if not AmbianceController.Wave(list, L.Pas, L.Noir) then
			done()
			return
		end
		task.delay(#list * L.Pas + 0.3, function()
			Son.play("Frisson", SoundService, Config.Sons.Frisson * 0.7)
		end)
		task.delay(#list * L.Pas + L.Noir + 0.5, done)
	end
end

-- Pièces d'une armoire ou d'un casier qui tremblent sous les coups (les portes et ce qui est dessus).
local FRONT = {
	Porte = true,
	Moulure = true,
	Panneau = true,
	Poignee = true,
	Charniere = true,
	Serrure = true,
	Aeration = true,
	Etiquette = true,
}
local KNOCKS = { 0, 0.26, 0.5, 2.1, 2.95 } -- instants des coups dans Coups.ogg

-- Armoire : une armoire ou un casier libre tout près, sur notre sol.
local function planWardrobe(): Run?
	local W = F.Armoire
	local root = rootPart()
	if not root then
		return nil
	end
	local best, bestDistance = nil, math.huge
	for _, m in CollectionService:GetTagged("Cachette") do
		local kind = m:GetAttribute("Type")
		if not (m:IsA("Model") and (kind == "Placard" or kind == "Casier")) or m:GetAttribute("Occupe") then
			continue
		end
		local door = m:FindFirstChild("Porte")
		if not (door and door:IsA("BasePart")) then
			continue
		end
		local offset = door.Position - root.Position
		local flat = Vector3.new(offset.X, 0, offset.Z).Magnitude
		if math.abs(offset.Y) < 5 and flat >= W.Distance[1] and flat <= W.Distance[2] and flat < bestDistance then
			best, bestDistance = m, flat
		end
	end
	if not best then
		return nil
	end
	local model = best :: Model
	return function(done)
		local door = model:FindFirstChild("Porte") :: BasePart
		local parts: { [BasePart]: CFrame } = {}
		for _, part in model:GetChildren() do
			if part:IsA("BasePart") and FRONT[part.Name] then
				parts[part] = part.CFrame
			elseif part.Name == "Modele" then
				-- Modèle 3D (DecorService) : tout le meuble tremble.
				for _, mesh in part:GetDescendants() do
					if mesh:IsA("BasePart") then
						parts[mesh] = mesh.CFrame
					end
				end
			end
		end
		local pivot = door.CFrame
		local sound = Son.play("Coups", door, Config.Sons.Coups, 45)
		if sound then
			sound.PlaybackSpeed = 1 -- calé sur les secousses des portes (KNOCKS)
		end
		local started = os.clock()
		local connection
		connection = RunService.RenderStepped:Connect(function()
			local t = os.clock() - started
			local shake = 0
			for _, k in KNOCKS do
				if t >= k and t < k + 0.14 then
					shake = 1 - (t - k) / 0.14
				end
			end
			local jolt = pivot
				* CFrame.new(0, 0, -0.03 * shake)
				* CFrame.Angles(0, math.rad(rng:NextNumber(-1.2, 1.2) * shake), 0)
				* pivot:Inverse()
			for part, cf in parts do
				part.CFrame = if shake > 0 then jolt * cf else cf
			end
			local mine = rootPart()
			local offset = if mine then door.Position - mine.Position else Vector3.zero
			local near = mine ~= nil and Vector3.new(offset.X, 0, offset.Z).Magnitude < F.Armoire.Approche
			if near or t > 4.4 or player:GetAttribute("Etat") ~= nil or model:GetAttribute("Occupe") then
				connection:Disconnect()
				if sound and sound.Parent then
					sound:Destroy() -- tout s'arrête net
				end
				for part, cf in parts do
					part.CFrame = cf
				end
				done()
			end
		end)
	end
end

-- Hauteur de la balle au-dessus du sol : trois rebonds (comme Balle.ogg), puis elle roule.
local BOUNCES = { { 0, 0.42, 0.9 }, { 0.42, 0.68, 0.35 }, { 0.68, 0.84, 0.12 } }
local function ballHeight(t: number): number
	for _, b in BOUNCES do
		if t >= b[1] and t < b[2] then
			local u = (t - b[1]) / (b[2] - b[1])
			return 4 * b[3] * u * (1 - u)
		end
	end
	return 0
end

-- Balle : elle traverse le passage devant soi, d'un côté à l'autre.
local function planBall(): Run?
	local B = F.Balle
	local root = rootPart()
	local dir = flatLook()
	if not (root and dir) then
		return nil
	end
	local params = rayParams()
	local eye = root.Position + Vector3.new(0, 1.5, 0)
	local hit = workspace:Raycast(eye, dir * B.Distance[2], params)
	local reach = if hit then hit.Distance else B.Distance[2]
	if reach < B.Distance[1] + 2 then
		return nil
	end
	local spot = eye + dir * rng:NextNumber(B.Distance[1], math.min(B.Distance[2], reach - 2))
	local ground = workspace:Raycast(spot, Vector3.new(0, -12, 0), params)
	if not ground or math.abs(ground.Position.Y - (root.Position.Y - 3)) > 2.5 then
		return nil
	end
	local radius = 0.35
	local base = Vector3.new(spot.X, ground.Position.Y + radius, spot.Z)
	if workspace:Raycast(eye, base - eye, params) then
		return nil -- on ne verrait pas la balle
	end
	local across = Vector3.new(-dir.Z, 0, dir.X)
	local function room(side: number): number
		local h = workspace:Raycast(base, across * side * B.Course, params)
		return if h then h.Distance - radius - 0.2 else B.Course
	end
	local side = if rng:NextNumber() < 0.5 then -1 else 1
	local from, to = room(side), room(-side)
	if from < 2 then
		side, from, to = -side, to, from
	end
	if from < 2 or to < 1 then
		return nil
	end
	local start = base + across * side * from
	local finish = base - across * side * math.min(to, 2.5)
	return function(done)
		local ball = Instance.new("Part")
		ball.Name = "Balle"
		ball.Shape = Enum.PartType.Ball
		ball.Size = Vector3.new(radius * 2, radius * 2, radius * 2)
		ball.Color = Color3.fromRGB(140, 36, 32)
		ball.Material = Enum.Material.SmoothPlastic
		ball.Anchored, ball.CanCollide, ball.CanQuery, ball.CanTouch = true, false, false, false
		ball.CFrame = CFrame.new(start)
		ball.Parent = workspace
		local stripe = Instance.new("Part") -- une bande pâle : on la voit tourner
		stripe.Name = "Bande"
		stripe.Shape = Enum.PartType.Cylinder
		stripe.Size = Vector3.new(0.12, radius * 2 + 0.02, radius * 2 + 0.02)
		stripe.Color = Color3.fromRGB(196, 178, 140)
		stripe.Material = Enum.Material.SmoothPlastic
		stripe.Anchored, stripe.CanCollide, stripe.CanQuery, stripe.CanTouch = true, false, false, false
		stripe.Parent = ball
		local sound = Son.play("Balle", ball, Config.Sons.Balle, 60)
		if sound then
			sound.PlaybackSpeed = 1
		end
		local path = finish - start
		local axis = Vector3.yAxis:Cross(path.Unit)
		local started = os.clock()
		local stoppedAt: number? = nil
		local away = 0
		local connection
		connection = RunService.RenderStepped:Connect(function(dt)
			local t = os.clock() - started
			local u = math.min(1, t / B.Duree)
			local travelled = 1 - (1 - u) ^ 2.2 -- elle ralentit
			local position = start + path * travelled + Vector3.new(0, ballHeight(t), 0)
			local spin = CFrame.fromAxisAngle(axis, path.Magnitude * travelled / radius)
			ball.CFrame = CFrame.new(position) * spin
			stripe.CFrame = ball.CFrame * CFrame.Angles(0, math.rad(90), 0)
			if u >= 1 and not stoppedAt then
				stoppedAt = os.clock()
				done()
			end
			if stoppedAt then
				-- Elle n'est plus là quand on regarde ailleurs (ou au bout de Reste s).
				local camera = workspace.CurrentCamera
				local seen = camera ~= nil
					and camera.CFrame.LookVector:Dot((position - camera.CFrame.Position).Unit) > 0.45
				away = if seen then 0 else away + dt
				if away > 1 or os.clock() - (stoppedAt :: number) > B.Reste or player:GetAttribute("Etat") ~= nil then
					connection:Disconnect()
					ball:Destroy()
				end
			end
		end)
	end
end

-- Souffle : immobile depuis un moment, un souffle froid juste derrière la tête.
local function planBreath(): Run?
	local B = F.Souffle
	local root = rootPart()
	local dir = flatLook()
	if still < B.Immobile or not (root and dir) then
		return nil
	end
	return function(done)
		local camera = workspace.CurrentCamera :: Camera
		local start = root.Position
		local anchor = Instance.new("Part")
		anchor.Name = "Souffle"
		anchor.Transparency = 1
		anchor.Size = Vector3.new(0.2, 0.2, 0.2)
		anchor.Anchored, anchor.CanCollide, anchor.CanQuery, anchor.CanTouch = true, false, false, false
		anchor.CFrame = camera.CFrame * CFrame.new(0.25, -0.15, 1.2)
		anchor.Parent = workspace
		local sound = Son.play("SouffleNuque", anchor, Config.Sons.SouffleNuque, 30)
		-- Du givre au bord de l'écran.
		local gui = Instance.new("ScreenGui")
		gui.Name = "Givre"
		gui.IgnoreGuiInset = true
		gui.ResetOnSpawn = false
		gui.DisplayOrder = 3
		local frost = Instance.new("ImageLabel")
		frost.BackgroundTransparency = 1
		frost.Size = UDim2.fromScale(1, 1)
		frost.ScaleType = Enum.ScaleType.Stretch
		local id = (Assets.Images :: any).Vignette
		frost.Image = if typeof(id) == "number" then `rbxassetid://{id}` else ""
		frost.ImageColor3 = Color3.fromRGB(170, 200, 228)
		frost.ImageTransparency = 1
		frost.Parent = gui
		gui.Parent = player:WaitForChild("PlayerGui")
		local started = os.clock()
		local ending: number? = nil
		local connection
		connection = RunService.RenderStepped:Connect(function()
			local t = os.clock() - started
			anchor.CFrame = camera.CFrame * CFrame.new(0.25, -0.15, 1.2)
			if not ending then
				frost.ImageTransparency = 1 - 0.6 * math.clamp(t / 1.5, 0, 1)
				local look = flatLook()
				local turned = look ~= nil and look:Dot(dir) < math.cos(math.rad(B.Tourne))
				local mine = rootPart()
				local moved = not mine or (mine.Position - start).Magnitude > 1.5
				if turned or moved or t > 4.2 or player:GetAttribute("Etat") ~= nil then
					ending = os.clock()
					if (turned or moved) and sound and sound.Parent then
						sound:Destroy() -- personne derrière : le silence, d'un coup
					end
				end
			else
				local u = (os.clock() - ending) / 0.6
				frost.ImageTransparency = 0.4 + 0.6 * math.clamp(u, 0, 1)
				if u >= 1 then
					connection:Disconnect()
					gui:Destroy()
					task.delay(3, function()
						anchor:Destroy()
					end)
					done()
				end
			end
		end)
	end
end

local PLANS: { [string]: () -> Run? } = {
	Silhouette = planSilhouette,
	Lampes = planLamps,
	Armoire = planWardrobe,
	Balle = planBall,
	Souffle = planBreath,
}

-- Chaque seconde : un frisson à soi, si tout s'y prête.
local function consider()
	local root = rootPart()
	if root and lastPosition and (root.Position - lastPosition).Magnitude < 0.6 then
		still += 1
	else
		still = 0
	end
	lastPosition = if root then root.Position else nil
	if busy and os.clock() - busyAt > 60 then
		busy = false -- (filet : un frisson qui ne s'est jamais terminé)
	end
	if not F.Actif or busy or figure or inCinematic() then
		return
	end
	if workspace:GetAttribute("Phase") ~= "Partie" or player:GetAttribute("Etat") ~= nil then
		return
	end
	if player:GetAttribute("Cache") or not root then
		return
	end
	local reveil = workspace:GetAttribute("Reveil")
	if typeof(reveil) ~= "number" then
		return
	end
	local elapsed = workspace:GetServerTimeNow() - reveil
	if not director:ready(elapsed) then
		return
	end
	local moui, state = mouiRoot()
	if not moui or state ~= "Ronde" or (moui.Position - root.Position).Magnitude < F.Seul.Calme then
		return
	end
	if rng:NextNumber() >= F.Seul.Chance then
		return
	end
	local runs, possible = {}, {}
	for _, kind in director:allowed(elapsed) do
		local plan = PLANS[kind]
		local run = plan and plan()
		if run then
			runs[kind] = run
			possible[kind] = true
		end
	end
	local kind = director:choose(elapsed, possible, rng:NextNumber())
	if not kind then
		return
	end
	director:done(kind, elapsed)
	busy, busyAt = true, os.clock()
	local finished = false
	runs[kind](function()
		if not finished then
			finished = true
			busy = false
		end
	end)
end

-- L'horloge de la galerie sonne treize coups (heure du serveur du départ) : le son, calé, et
-- le balancier qui bat pendant les coups.
local function strike(start: number)
	local H = F.Horloge
	local map = workspace:FindFirstChild("Internat")
	local clock: Instance? = nil
	for _, c in CollectionService:GetTagged("Comtoise") do
		if map and c:IsDescendantOf(map) then
			clock = c
			break
		end
	end
	local face = clock and clock:FindFirstChild("Cadran")
	if not (clock and face and face:IsA("BasePart")) then
		return
	end
	local late = workspace:GetServerTimeNow() - start
	local sound = Son.play("HorlogeCoups", face, Config.Sons.HorlogeCoups, Config.Sons.HorlogeDistance)
	if sound then
		sound.PlaybackSpeed = 1
		if late > 0.25 then
			sound.TimePosition = late
		end
	end
	local rod = clock:FindFirstChild("Tige")
	if not (rod and rod:IsA("BasePart")) then
		return
	end
	-- La tige et sa lentille pivotent ensemble autour du haut de la tige, dans le plan du cadran.
	local parts: { [BasePart]: CFrame } = { [rod] = rod.CFrame }
	local bob = clock:FindFirstChild("Balancier")
	if bob and bob:IsA("BasePart") then
		parts[bob] = bob.CFrame
	end
	local top = rod.CFrame * CFrame.new(0, rod.Size.Y / 2, 0)
	local stop = H.Debut + H.Coups * H.Ecart
	local connection
	connection = RunService.RenderStepped:Connect(function()
		local t = workspace:GetServerTimeNow() - start - H.Debut
		if t > stop or not rod.Parent then
			connection:Disconnect()
			for part, cf in parts do
				part.CFrame = cf
			end
			return
		end
		local fade = math.clamp((stop - H.Debut - t) / 2, 0, 1)
		local angle = if t > 0 then 0.22 * fade * math.sin(math.pi * t / H.Ecart) else 0
		local swing = top * CFrame.Angles(0, 0, angle) * top:Inverse()
		for part, cf in parts do
			part.CFrame = swing * cf
		end
	end)
end

function FrissonController.Start()
	workspace:GetAttributeChangedSignal("Reveil"):Connect(function()
		local key = workspace:GetAttribute("Reveil")
		if key ~= gameKey then
			gameKey = key
			director:reset()
		end
	end)
	gameKey = workspace:GetAttribute("Reveil")

	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Frisson") :: RemoteEvent
	remote.OnClientEvent:Connect(function(kind: string, value: any)
		if kind == "Horloge" and typeof(value) == "number" then
			strike(value)
		elseif kind == "Voix" then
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
