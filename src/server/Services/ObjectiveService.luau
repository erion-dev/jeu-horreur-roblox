--[[
	Objectifs d'une partie : voler la nourriture, trouver la clé, ouvrir la sortie, s'enfuir.

	  Objets à porter : la clé du cadenas (étiquette « Cle ») et les provisions
	  (Config.Objectifs.Provisions, 3) : le sac posé sur la caisse de nourriture de la
	  chambre froide, plus des conserves et du pain posés à chaque partie sur des places
	  « PlaceProvision » tirées au hasard (Plan.Provisions, autant d'étages différents que
	  possible). Le porteur a l'attribut Nourriture = nombre de provisions qu'il porte. À chaque partie, la clé est posée au
	  hasard sur le tableau à clés du bureau du surveillant (sa place dans la carte) ou à une
	  des places étiquetées « PlaceCle » (bureau du directeur, malle du grenier). Invite « Prendre » / « Voler » (E). Le porteur a l'attribut Cle ou
	  Nourriture (Player). Attrapé par Moui, il lâche ce qu'il porte là où il a été pris :
	  un coéquipier peut le ramasser.
	  Sortie (étiquette « Sortie ») : maintenir E sur le cadenas avec la clé. La chaîne
	  cliquette pendant l'ouverture : Moui l'entend de loin (Config.Objectifs.UnlockNoise).
	  Les planches tombent, les battants s'ouvrent sur le perron.
	  S'enfuir : passer la façade par la porte ouverte (Etat = « Sorti »). Les provisions
	  portées sortent avec lui. Quand plus personne n'est libre dans l'internat : victoire si
	  toutes les provisions sont sorties, sinon défaite (CageService).

	Attributs de workspace pour le HUD : NourritureVolee (toutes trouvées), CleTrouvee,
	SortieOuverte, NourritureSortie (toutes sorties), Provisions (nombre à trouver),
	ProvisionsTrouvees, ProvisionsSorties. RemoteEvent Remotes.Partie : « PasDeCle », « SortieOuverte »,
	« Sorti » (+ nom du joueur, avec ou sans nourriture), « Lache » (+ objet).
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local CageService = require(script.Parent:WaitForChild("CageService"))
local NoiseService = require(script.Parent:WaitForChild("NoiseService"))

local O = Config.Objectifs

type Item = {
	Key: string, -- attribut du porteur : « Cle » ou « Nourriture »
	Model: Model,
	Home: CFrame,
	HomeParent: Instance,
	Prompt: ProximityPrompt,
	Carrier: Player?,
	Taken: string, -- attribut de workspace mis à true la première fois qu'on le prend
	Found: boolean, -- déjà pris une fois pendant cette partie
	Out: boolean, -- sorti de l'internat avec son porteur
}

local ObjectiveService = {}

local remote: RemoteEvent
local items: { Item } = {}
local store: Folder
local lastGround: { [Player]: Vector3 } = {}
local provisionSpots: { BasePart } = {}
local doorOpen = false
local exitDoor: Model? = nil
local doorSaved: { [BasePart]: { CFrame: CFrame, Transparency: number, CanCollide: boolean } } = {}
local padlockPrompt: ProximityPrompt? = nil
local keyHomes: { CFrame } = {} -- places possibles de la clé (la première : le tableau)

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function mainPart(model: Model): BasePart?
	local best, size = nil, -1
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") and part.Size.Magnitude > size then
			best, size = part, part.Size.Magnitude
		end
	end
	return best
end

local function setState(name: string, value: any)
	if workspace:GetAttribute(name) ~= value then
		workspace:SetAttribute(name, value)
	end
end

-- Attributs du porteur : Cle (true) et Nourriture (nombre de provisions portées).
local function updateCarry(player: Player)
	if not player.Parent then
		return
	end
	local key, food = false, 0
	for _, item in items do
		if item.Carrier == player and not item.Out then
			if item.Key == "Cle" then
				key = true
			elseif item.Key == "Nourriture" then
				food += 1
			end
		end
	end
	player:SetAttribute("Cle", if key then true else nil)
	player:SetAttribute("Nourriture", if food > 0 then food else nil)
end

-- Compte des provisions trouvées et sorties (liste des objectifs).
local function updateFood()
	local total, found, out = 0, 0, 0
	for _, item in items do
		if item.Key == "Nourriture" then
			total += 1
			found += if item.Found then 1 else 0
			out += if item.Out then 1 else 0
		end
	end
	setState("Provisions", total)
	setState("ProvisionsTrouvees", found)
	setState("ProvisionsSorties", out)
	setState("NourritureVolee", total > 0 and found >= total)
	setState("NourritureSortie", total > 0 and out >= total)
end

---------------------------------------------------------------------------------------
-- Objets à porter

local function pickUp(item: Item, player: Player)
	if item.Carrier or player:GetAttribute("Etat") ~= nil or player:GetAttribute("Cache") then
		return
	end
	local root = rootOf(player)
	local part = item.Prompt.Parent :: BasePart
	if not root or (root.Position - part.Position).Magnitude > item.Prompt.MaxActivationDistance + 6 then
		return
	end
	item.Carrier = player
	item.Found = true
	item.Model.Parent = store
	updateCarry(player)
	if item.Key == "Nourriture" then
		updateFood()
	else
		setState(item.Taken, true)
	end
end

-- Le porteur est pris (ou s'en va) : l'objet tombe là où il était.
local function drop(item: Item, at: Vector3?)
	local carrier = item.Carrier
	if not carrier then
		return
	end
	item.Carrier = nil
	updateCarry(carrier)
	if not at then
		item.Model:PivotTo(item.Home)
		item.Model.Parent = item.HomeParent
		return
	end
	local height = item.Model:GetExtentsSize().Y
	item.Model:PivotTo(CFrame.new(at + Vector3.new(0, height / 2 + 0.05, 0)) * CFrame.Angles(0, math.random() * 6, 0))
	item.Model.Parent = item.HomeParent
	remote:FireAllClients("Lache", item.Key)
end

local function dropAll(player: Player)
	for _, item in items do
		if item.Carrier == player and not item.Out then
			drop(item, lastGround[player])
		end
	end
end

local function makeItem(key: string, model: Model, action: string, object: string, taken: string): Item?
	local part = mainPart(model)
	if not part then
		return nil
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "Prendre"
	prompt.ActionText = action
	prompt.ObjectText = object
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	prompt.HoldDuration = 0.3
	prompt.Style = Enum.ProximityPromptStyle.Custom -- dessinée par PromptController
	prompt.MaxActivationDistance = 7
	prompt.RequiresLineOfSight = false
	prompt.Parent = part
	prompt:AddTag("Objet")
	local item: Item = {
		Key = key,
		Model = model,
		Home = model:GetPivot(),
		HomeParent = model.Parent :: Instance,
		Prompt = prompt,
		Carrier = nil,
		Taken = taken,
		Found = false,
		Out = false,
	}
	prompt.Triggered:Connect(function(player)
		pickUp(item, player)
	end)
	table.insert(items, item)
	return item
end

-- Sac de provisions posé sur la caisse de nourriture de la chambre froide.
local function buildSack(crate: Model): Model?
	local box = crate:FindFirstChild("Caisse")
	if not (box and box:IsA("BasePart")) then
		return nil
	end
	local sack = Instance.new("Model")
	sack.Name = "SacDeProvisions"
	local base = box.CFrame * CFrame.new(-0.5, box.Size.Y / 2, -0.2)
	local function part(
		name: string,
		size: Vector3,
		offset: CFrame,
		material: Enum.Material,
		color: Color3,
		shape: Enum.PartType?
	)
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.CFrame = base * offset
		p.Material = material
		p.Color = color
		p.Anchored = true
		p.CanCollide = false
		p.CastShadow = true
		if shape then
			p.Shape = shape
		end
		p.Parent = sack
		return p
	end
	local body = part(
		"Sac",
		Vector3.new(1.5, 1.3, 1.2),
		CFrame.new(0, 0.85, 0),
		Enum.Material.Fabric,
		Color3.fromRGB(150, 118, 74)
	)
	part("Col", Vector3.new(0.7, 0.35, 0.6), CFrame.new(0, 1.65, 0), Enum.Material.Fabric, Color3.fromRGB(120, 92, 56))
	part(
		"Ficelle",
		Vector3.new(0.75, 0.1, 0.65),
		CFrame.new(0, 1.55, 0),
		Enum.Material.Fabric,
		Color3.fromRGB(70, 50, 30)
	)
	part(
		"Pain",
		Vector3.new(0.9, 0.4, 0.45),
		CFrame.new(0.2, 1.75, 0.1) * CFrame.Angles(0, 0, 0.5),
		Enum.Material.Sand,
		Color3.fromRGB(176, 128, 72)
	)
	local glow = Instance.new("PointLight")
	glow.Color = Color3.fromRGB(255, 210, 150)
	glow.Range = 6
	glow.Brightness = 0.5
	glow.Parent = body
	sack.PrimaryPart = body
	sack.Parent = crate
	return sack
end

-- Une provision posée par terre : un cageot de conserves, ou un panier de pain. Une petite
-- lueur pour la repérer.
local function buildProvision(kind: string): Model
	local m = Instance.new("Model")
	m.Name = kind
	local function part(
		name: string,
		size: Vector3,
		cf: CFrame,
		material: Enum.Material,
		color: Color3,
		shape: Enum.PartType?
	)
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.CFrame = cf
		p.Material = material
		p.Color = color
		p.Anchored = true
		p.CanCollide = false
		p.CanTouch = false
		if shape then
			p.Shape = shape
		end
		p.Parent = m
		return p
	end
	local body
	if kind == "Conserves" then
		body = part(
			"Cageot",
			Vector3.new(1.8, 0.6, 1.2),
			CFrame.new(0, 0.3, 0),
			Enum.Material.WoodPlanks,
			Color3.fromRGB(128, 100, 70)
		)
		for i, x in { -0.5, 0, 0.5 } do
			local can = CFrame.new(x, 0.85, if i == 2 then 0.15 else -0.1) * CFrame.Angles(0, 0, math.rad(90))
			part(
				"Conserve",
				Vector3.new(0.6, 0.45, 0.45),
				can,
				Enum.Material.Metal,
				Color3.fromRGB(150, 154, 156),
				Enum.PartType.Cylinder
			)
			part(
				"Etiquette",
				Vector3.new(0.3, 0.47, 0.47),
				can,
				Enum.Material.SmoothPlastic,
				Color3.fromRGB(150, 50, 40),
				Enum.PartType.Cylinder
			)
		end
	else
		body = part(
			"Panier",
			Vector3.new(1.6, 0.55, 1.1),
			CFrame.new(0, 0.28, 0),
			Enum.Material.Fabric,
			Color3.fromRGB(120, 92, 56)
		)
		part(
			"Torchon",
			Vector3.new(1.4, 0.06, 0.9),
			CFrame.new(0, 0.58, 0),
			Enum.Material.Fabric,
			Color3.fromRGB(190, 182, 160)
		)
		for i, x in { -0.4, 0.35 } do
			local loaf = CFrame.new(x, 0.75, if i == 1 then -0.1 else 0.15) * CFrame.Angles(0, math.rad(20 * i), 0)
			part("Pain", Vector3.new(0.9, 0.4, 0.5), loaf, Enum.Material.Sand, Color3.fromRGB(176, 128, 72))
		end
	end
	local glow = Instance.new("PointLight")
	glow.Color = Color3.fromRGB(255, 210, 150)
	glow.Range = 6
	glow.Brightness = 0.5
	glow.Parent = body
	m.PrimaryPart = body
	return m
end

---------------------------------------------------------------------------------------
-- Sortie

-- Les battants pivotent sur leur bord extérieur, vers le perron (sud).
local function hingeSwing(leaf: BasePart, center: Vector3): CFrame
	local local_ = leaf.CFrame:PointToObjectSpace(center)
	local hx = if local_.X > 0 then -leaf.Size.X / 2 else leaf.Size.X / 2 -- bord loin du centre
	local best, bestZ = leaf.CFrame, -math.huge
	for _, sign in { -1, 1 } do
		local cf = leaf.CFrame
			* CFrame.new(hx, 0, 0)
			* CFrame.Angles(0, sign * math.rad(100), 0)
			* CFrame.new(-hx, 0, 0)
		if cf.Position.Z > bestZ then
			best, bestZ = cf, cf.Position.Z
		end
	end
	return best
end

local function save(part: BasePart)
	if not doorSaved[part] then
		doorSaved[part] = { CFrame = part.CFrame, Transparency = part.Transparency, CanCollide = part.CanCollide }
	end
end

local function openDoor()
	local door = exitDoor
	if doorOpen or not door then
		return
	end
	doorOpen = true
	local leaves = {}
	local sum, count = Vector3.zero, 0
	for _, part in door:GetChildren() do
		if part:IsA("BasePart") and part.Name == "Battant" then
			table.insert(leaves, part)
			sum += part.Position
			count += 1
		end
	end
	local center = if count > 0 then sum / count else door:GetPivot().Position
	local moves: { [BasePart]: CFrame } = {}
	for _, leaf in leaves do
		moves[leaf] = hingeSwing(leaf, center) * leaf.CFrame:Inverse() -- déplacement du battant
	end
	for _, part in door:GetChildren() do
		if not part:IsA("BasePart") then
			continue
		end
		save(part)
		if part.Name == "Planche" or part.Name == "Chaine" or part.Name == "Cadenas" then
			part.Transparency = 1
			part.CanCollide = false
		elseif part.Name == "Battant" or part.Name == "Ferrure" then
			-- Les ferrures suivent le battant le plus proche.
			local nearest, d = nil, math.huge
			for _, leaf in leaves do
				local dist = (leaf.Position - part.Position).Magnitude
				if dist < d then
					nearest, d = leaf, dist
				end
			end
			if nearest then
				part.CFrame = moves[nearest] * part.CFrame
			end
			part.CanCollide = false
		end
	end
	if padlockPrompt then
		padlockPrompt.Enabled = false
	end
	setState("SortieOuverte", true)
	remote:FireAllClients("SortieOuverte")
end

local function closeDoor()
	for part, saved in doorSaved do
		if part.Parent then
			part.CFrame = saved.CFrame
			part.Transparency = saved.Transparency
			part.CanCollide = saved.CanCollide
		end
	end
	table.clear(doorSaved)
	doorOpen = false
	if padlockPrompt then
		padlockPrompt.Enabled = true
	end
end

local function carries(player: Player, key: string): Item?
	for _, item in items do
		if item.Key == key and item.Carrier == player then
			return item
		end
	end
	return nil
end

local function setupExit(door: Model)
	exitDoor = door
	local padlock = door:FindFirstChild("Cadenas")
	if not (padlock and padlock:IsA("BasePart")) then
		return
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "Cadenas"
	prompt.ActionText = "Ouvrir le cadenas"
	prompt.ObjectText = "Grande porte"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	prompt.HoldDuration = O.UnlockTime
	prompt.Style = Enum.ProximityPromptStyle.Custom -- dessinée par PromptController
	prompt.MaxActivationDistance = 8
	prompt.RequiresLineOfSight = false
	prompt.Parent = padlock
	prompt:AddTag("Cadenas")
	padlockPrompt = prompt
	prompt.PromptButtonHoldBegan:Connect(function(player)
		if carries(player, "Cle") and not doorOpen then
			NoiseService.Emit(padlock.Position, O.UnlockNoise, O.UnlockTime)
		end
	end)
	prompt.Triggered:Connect(function(player)
		if doorOpen or player:GetAttribute("Etat") ~= nil then
			return
		end
		local key = carries(player, "Cle")
		if not key then
			remote:FireClient(player, "PasDeCle")
			return
		end
		-- La clé reste dans le cadenas.
		key.Carrier = nil
		updateCarry(player)
		NoiseService.Emit(padlock.Position, O.UnlockNoise, 1.5)
		openDoor()
	end)
end

-- Perron devant la grande porte : on y arrive en s'enfuyant (invisible tant que la porte
-- est fermée, puisqu'elle bouche le passage).
local function buildPorch(door: Model)
	local at = door:GetPivot().Position
	local folder = Instance.new("Folder")
	folder.Name = "Dehors"
	local function part(name: string, size: Vector3, cf: CFrame, props: { [string]: any })
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.CFrame = cf
		p.Anchored = true
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		for key, value in props do
			(p :: any)[key] = value
		end
		p.Parent = folder
		return p
	end
	local x, z0 = at.X, 62.5
	local stone = { Material = Enum.Material.Concrete, Color = Color3.fromRGB(70, 72, 74) }
	part("Perron", Vector3.new(22, 1, 14), CFrame.new(x, -0.5, z0 + 7), stone)
	local wall = { Transparency = 1, CanQuery = false, CastShadow = false }
	part("Limite", Vector3.new(1, 14, 14), CFrame.new(x - 11.5, 6, z0 + 7), wall)
	part("Limite", Vector3.new(1, 14, 14), CFrame.new(x + 11.5, 6, z0 + 7), wall)
	part("Limite", Vector3.new(24, 14, 1), CFrame.new(x, 6, z0 + 14.5), wall)
	local lamp = part("ClairDeLune", Vector3.new(1, 1, 1), CFrame.new(x, 10, z0 + 8), wall)
	local moon = Instance.new("PointLight")
	moon.Color = Color3.fromRGB(150, 170, 220)
	moon.Range = 18
	moon.Brightness = 0.8
	moon.Parent = lamp
	folder.Parent = door.Parent
end

---------------------------------------------------------------------------------------
-- S'enfuir et fin de partie

local function escape(player: Player)
	player:SetAttribute("Etat", "Sorti")
	local count = 0
	for _, item in items do
		if item.Key == "Nourriture" and item.Carrier == player and not item.Out then
			item.Out = true
			count += 1
		end
	end
	updateFood()
	remote:FireAllClients("Sorti", player.DisplayName, count > 0)
	CageService.CheckEnd()
end

local function result(): (string?, string?)
	local prisoners, escaped = 0, 0
	for _, player in Players:GetPlayers() do
		local state = player:GetAttribute("Etat")
		if state == "Sorti" then
			escaped += 1
		elseif state == "Prisonnier" or state == "Emporte" then
			prisoners += 1
		end
	end
	local total, out = 0, 0
	for _, item in items do
		if item.Key == "Nourriture" then
			total += 1
			out += if item.Out then 1 else 0
		end
	end
	if total > 0 and out >= total then
		if prisoners == 0 then
			return "Victoire", "Tout le monde est sorti avec la nourriture."
		end
		return "Victoire",
			`Avec la nourriture… mais {prisoners} {if prisoners > 1
				then "joueurs sont restés"
				else "joueur est resté"} dans les cages.`
	end
	if escaped > 0 then
		local missing = total - out
		return "Defaite",
			if out == 0
				then "La nourriture est restée dans l'internat."
				else `Il manquait {missing} {if missing > 1 then "provisions" else "provision"}.`
	end
	return nil, nil
end

local function watch()
	for _, player in Players:GetPlayers() do
		local root = rootOf(player)
		local state = player:GetAttribute("Etat")
		if root and state == nil and not player:GetAttribute("Cache") then
			local hum = (root.Parent :: Instance):FindFirstChildOfClass("Humanoid")
			local hip = if hum then hum.HipHeight + root.Size.Y / 2 else 3
			lastGround[player] = root.Position - Vector3.new(0, hip, 0) -- au sol de son étage
			if doorOpen and root.Position.Z > O.EscapeZ then
				escape(player)
			end
		end
	end
end

-- Nouvelle partie : objets à leur place (la clé à une place tirée au hasard), porte refermée.
-- Places des provisions de cette partie : tirées au hasard, sur des étages différents tant
-- que possible.
local function pickProvisionSpots(count: number): { BasePart }
	local list = table.clone(provisionSpots)
	for i = #list, 2, -1 do
		local j = math.random(1, i)
		list[i], list[j] = list[j], list[i]
	end
	local picked, levels = {}, {}
	for pass = 1, 2 do
		for _, spot in list do
			if #picked >= count then
				break
			end
			local level = math.round(spot.Position.Y / 13)
			if not table.find(picked, spot) and (pass == 2 or not levels[level]) then
				table.insert(picked, spot)
				levels[level] = true
			end
		end
	end
	return picked
end

function ObjectiveService.Reset()
	local extra = {}
	for _, item in items do
		if item.Key == "Nourriture" and item.Model.Name ~= "SacDeProvisions" then
			table.insert(extra, item)
		end
	end
	local spots = pickProvisionSpots(#extra)
	for i, item in extra do
		local spot = spots[i]
		if spot then
			local height = item.Model:GetExtentsSize().Y
			item.Home = CFrame.new(spot.Position + Vector3.new(0, height / 2 - 0.05, 0))
				* CFrame.Angles(0, math.random() * 2 * math.pi, 0)
		end
	end
	for _, item in items do
		item.Carrier = nil
		item.Found, item.Out = false, false
		if item.Key == "Cle" and #keyHomes > 0 then
			item.Home = keyHomes[math.random(1, #keyHomes)]
		end
		item.Model:PivotTo(item.Home)
		item.Model.Parent = item.HomeParent
	end
	for _, player in Players:GetPlayers() do
		updateCarry(player)
	end
	closeDoor()
	for _, name in { "CleTrouvee", "SortieOuverte" } do
		setState(name, false)
	end
	updateFood()
end

function ObjectiveService.Init()
	remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Partie") :: RemoteEvent
end

function ObjectiveService.Start()
	store = Instance.new("Folder")
	store.Name = "ObjetsPortes"
	store.Parent = ServerStorage

	local key = CollectionService:GetTagged("Cle")[1]
	if key and key:IsA("Model") then
		local item = makeItem("Cle", key, "Prendre", "Clé du cadenas", "CleTrouvee")
		if item then
			keyHomes = { item.Home }
			for _, spot in CollectionService:GetTagged("PlaceCle") do
				if spot:IsA("BasePart") then
					table.insert(keyHomes, spot.CFrame)
				end
			end
		end
	end
	local crate = CollectionService:GetTagged("Nourriture")[1]
	local sack = crate and crate:IsA("Model") and buildSack(crate)
	if sack then
		makeItem("Nourriture", sack, "Voler", "Provisions", "NourritureVolee")
	end
	-- Les autres provisions : conserves et pain, posés au hasard à chaque partie.
	for _, spot in CollectionService:GetTagged("PlaceProvision") do
		if spot:IsA("BasePart") then
			table.insert(provisionSpots, spot)
		end
	end
	local folder = Instance.new("Folder")
	folder.Name = "Provisions"
	folder.Parent = workspace
	local kinds = { "Conserves", "Pain" }
	for i = 2, O.Provisions do
		local model = buildProvision(kinds[(i - 2) % #kinds + 1])
		model.Parent = folder
		makeItem("Nourriture", model, "Voler", "Provisions", "NourritureVolee")
	end
	local door = CollectionService:GetTagged("Sortie")[1]
	if door and door:IsA("Model") then
		setupExit(door)
		buildPorch(door)
	end
	ObjectiveService.Reset()
	CageService.SetResult(result)
	CageService.OnDefeat(ObjectiveService.Reset)
	print(`[ObjectiveService] {#items} objets, sortie {if exitDoor then "prête" else "introuvable"}.`)

	local function onPlayer(player: Player)
		player:GetAttributeChangedSignal("Etat"):Connect(function()
			local state = player:GetAttribute("Etat")
			if state == "Emporte" or state == "Prisonnier" then
				dropAll(player) -- là où Moui l'a attrapé
			end
		end)
		player.CharacterRemoving:Connect(function()
			if player:GetAttribute("Etat") ~= "Sorti" then
				dropAll(player)
			end
		end)
	end
	Players.PlayerAdded:Connect(onPlayer)
	for _, player in Players:GetPlayers() do
		onPlayer(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		dropAll(player)
		lastGround[player] = nil
	end)

	while true do
		task.wait(0.2)
		watch()
	end
end

return ObjectiveService
