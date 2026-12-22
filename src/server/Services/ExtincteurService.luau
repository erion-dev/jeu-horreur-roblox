--[[
	Extincteurs : de quoi se défendre une seule fois (Config.Extincteur, Shared/Extincteur).

	À chaque partie, quelques extincteurs sont accrochés au hasard sur les places
	« PlaceExtincteur » des murs (les autres crochets restent vides). Un joueur libre en décroche
	un (invite « Décrocher » étiquetée « ExtincteurInvite », E) : un seul objet en main à la fois
	(attributs du Player « ExtincteurEnMain » et « ReveilEnMain »).

	Vaporiser (RemoteEvent Remotes.Extincteur, « Vaporiser » + direction du regard) : un jet
	devant soi. Moui touché (dans le cône, à portée, sans mur entre les deux) est aveuglé
	(MouiService.Blind) et lâche le joueur qu'il emporte. Le nuage qui reste lui cache tout le
	monde un moment (MouiService.AddCloud). Le jet s'entend de loin. Chaque client dessine le
	jet et le nuage (« Jet » + joueur, départ, direction, centre du nuage).

	Attrapé par Moui, le joueur lâche son extincteur sur place.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Difficulte = require(ReplicatedStorage.Shared.Difficulte)
local Extincteur = require(ReplicatedStorage.Shared.Extincteur)
local Son = require(ReplicatedStorage.Shared.Son)
local BulletinService = require(script.Parent:WaitForChild("BulletinService"))
local CageService = require(script.Parent:WaitForChild("CageService"))
local MouiService = require(script.Parent:WaitForChild("MouiService"))
local NoiseService = require(script.Parent:WaitForChild("NoiseService"))

local E = Config.Extincteur
local S = Config.Sons
local HELD = "ExtincteurEnMain"
local HAND_SCALE = 0.62
local REACH = 12 -- studs : au-delà, invite déclenchée de travers

local ExtincteurService = {}

local folder: Folder
local remote: RemoteEvent
local spots: { CFrame } = {}
local takenAt: { [Player]: number } = {}
local lastGround: { [Player]: Vector3 } = {}
local rng = Random.new()

local function rootOf(player: Player): (BasePart?, Humanoid?)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if root and root:IsA("BasePart") and humanoid and humanoid.Health > 0 then
		return root, humanoid
	end
	return nil, nil
end

local function free(player: Player): boolean
	return player:GetAttribute("Etat") == nil and player:GetAttribute("Cache") == nil and rootOf(player) ~= nil
end

local function removeHand(player: Player)
	local character = player.Character
	local model = character and character:FindFirstChild(HELD)
	if model then
		model:Destroy()
	end
end

-- L'extincteur sous la main droite du porteur (vu par les autres ; lui voit la copie
-- d'ExtincteurController).
local function giveHand(player: Player)
	local character = player.Character
	local hand = character and (character:FindFirstChild("RightHand") or character:FindFirstChild("Right Arm"))
	if not (character and hand and hand:IsA("BasePart")) then
		return
	end
	removeHand(player)
	local model = Extincteur.build({ Scale = HAND_SCALE, Name = HELD })
	local body = model.PrimaryPart :: BasePart
	body.CanCollide = false
	body.CanQuery = false
	body.CanTouch = false
	body.Massless = true
	local weld = Instance.new("Weld")
	weld.Part0 = hand
	weld.Part1 = body
	weld.C0 = CFrame.new(0, -hand.Size.Y / 2 - 0.62, -0.1)
	weld.Parent = body
	model.Parent = character
end

local function pickUp(model: Model, player: Player)
	local body = model.PrimaryPart
	local root = rootOf(player)
	if model.Parent ~= folder or not body or not root or not free(player) then
		return
	end
	if player:GetAttribute(HELD) or player:GetAttribute("ReveilEnMain") then
		return -- mains pleines
	end
	if (root.Position - body.Position).Magnitude > REACH then
		return
	end
	model:Destroy()
	takenAt[player] = os.clock()
	player:SetAttribute(HELD, true)
	giveHand(player)
	Son.play("ExtincteurPrend", root, S.ExtincteurPrend, 50)
end

-- AdminService : un extincteur dans la main d'un joueur libre qui a les mains vides.
function ExtincteurService.Give(player: Player): boolean
	if not free(player) or player:GetAttribute(HELD) or player:GetAttribute("ReveilEnMain") then
		return false
	end
	takenAt[player] = os.clock()
	player:SetAttribute(HELD, true)
	giveHand(player)
	return true
end

local function place(cf: CFrame)
	local model = Extincteur.build({ Anchored = true })
	local body = model.PrimaryPart :: BasePart
	body.CanCollide = false
	body.CanQuery = false
	body.CanTouch = false
	model:PivotTo(cf)
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "PrendreExtincteur"
	prompt.ActionText = "Décrocher"
	prompt.ObjectText = "Extincteur"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	prompt.HoldDuration = 0.4
	prompt.MaxActivationDistance = 8
	prompt.RequiresLineOfSight = false
	prompt.Style = Enum.ProximityPromptStyle.Custom -- dessinée par PromptController
	prompt:AddTag("ExtincteurInvite")
	prompt.Parent = body
	prompt.Triggered:Connect(function(player)
		pickUp(model, player)
	end)
	model.Parent = folder
end

-- Le porteur est pris (ou s'en va) : l'extincteur tombe là où il était.
local function drop(player: Player)
	if not player:GetAttribute(HELD) then
		return
	end
	player:SetAttribute(HELD, nil)
	removeHand(player)
	local ground = lastGround[player]
	if ground then
		place(CFrame.new(ground + Vector3.new(0, 0.45, 0)) * CFrame.Angles(math.pi / 2, 0, rng:NextNumber(0, 6.28)))
	end
end

local function mouiModel(): Model?
	local moui = CollectionService:GetTagged("Moui")[1]
	return if moui and moui:IsA("Model") and moui.Parent == workspace then moui else nil
end

local function spray(player: Player, look: unknown)
	if typeof(look) ~= "Vector3" or look.Magnitude ~= look.Magnitude or look.Magnitude < 0.1 then
		return
	end
	if not (free(player) and player:GetAttribute(HELD)) or os.clock() - (takenAt[player] or 0) < E.Delai then
		return
	end
	local character = player.Character
	local head = character and character:FindFirstChild("Head")
	if not (character and head and head:IsA("BasePart")) then
		return
	end
	player:SetAttribute(HELD, nil)
	removeHand(player)

	local dir = (look :: Vector3).Unit
	local eye = head.Position
	local moui = mouiModel()
	local ignore: { Instance } = { folder }
	if moui then
		table.insert(ignore, moui)
	end
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(ignore, p.Character)
		end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	params.RespectCanCollide = true

	-- Le nuage se forme à mi-portée, devant le premier mur.
	local wall = workspace:Raycast(eye, dir * E.Portee, params)
	local length = math.min(E.Portee * 0.55, if wall then math.max(wall.Distance - 1, 0.5) else math.huge)
	local center = eye + dir * length
	MouiService.AddCloud(center, E.NuageRayon, E.NuageDuree)
	remote:FireAllClients("Jet", player, eye, dir, center)
	Son.play("ExtincteurJet", head, S.ExtincteurJet, S.ExtincteurDistance)

	local hit, saved = false, nil
	if moui then
		local base = moui:GetPivot().Position
		for _, height in { 0, 2.6 } do -- le torse, puis la tête
			local target = base + Vector3.new(0, height, 0)
			if
				Extincteur.hit(eye, dir, target, E.Portee, E.Angle)
				and not workspace:Raycast(eye, target - eye, params)
			then
				hit = true
				break
			end
		end
	end
	if hit then
		hit, saved = MouiService.Blind(E.Aveugle)
	end
	if hit then
		BulletinService.Count(player, "Aveugle")
		if saved then
			BulletinService.Count(player, "Sauve")
		end
	else
		NoiseService.Emit(eye, E.Bruit, 0.6) -- manqué : il a tout entendu
	end
end

-- Nouvelle partie : tout le monde les mains vides, et d'autres places tirées au hasard.
function ExtincteurService.Reset()
	for _, player in Players:GetPlayers() do
		player:SetAttribute(HELD, nil)
		removeHand(player)
	end
	folder:ClearAllChildren()
	local order = table.clone(spots)
	rng:Shuffle(order)
	local level = Difficulte.level(Config.Difficulte, workspace:GetAttribute("Difficulte"))
	for i = 1, math.min(Difficulte.count(E.Nombre, level, "Extincteurs"), #order) do
		place(order[i])
	end
end

function ExtincteurService.Init()
	remote = Instance.new("RemoteEvent")
	remote.Name = "Extincteur"
	remote.Parent = ReplicatedStorage:WaitForChild("Remotes")
	folder = Instance.new("Folder")
	folder.Name = "Extincteurs"
	folder.Parent = workspace
end

function ExtincteurService.Start()
	if not E.Actif then
		return
	end
	for _, spot in CollectionService:GetTagged("PlaceExtincteur") do
		if spot:IsA("BasePart") then
			table.insert(spots, spot.CFrame)
		end
	end
	remote.OnServerEvent:Connect(function(player: Player, action: unknown, look: unknown)
		if action == "Vaporiser" then
			spray(player, look)
		end
	end)

	local function onPlayer(player: Player)
		player:GetAttributeChangedSignal("Etat"):Connect(function()
			local state = player:GetAttribute("Etat")
			if state == "Emporte" or state == "Prisonnier" then
				drop(player)
			elseif state ~= nil and player:GetAttribute(HELD) then
				player:SetAttribute(HELD, nil) -- sorti, ou de retour au parloir
				removeHand(player)
			end
		end)
		player.CharacterRemoving:Connect(function()
			if player:GetAttribute("Etat") == nil then
				drop(player)
			end
		end)
	end
	Players.PlayerAdded:Connect(onPlayer)
	for _, player in Players:GetPlayers() do
		onPlayer(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		drop(player)
		lastGround[player] = nil
		takenAt[player] = nil
	end)

	ExtincteurService.Reset()
	CageService.OnDefeat(ExtincteurService.Reset)
	workspace:GetAttributeChangedSignal("Difficulte"):Connect(ExtincteurService.Reset)
	print(`[ExtincteurService] {#folder:GetChildren()} extincteurs accrochés ({#spots} places).`)

	while true do
		task.wait(0.2)
		for _, player in Players:GetPlayers() do
			if player:GetAttribute(HELD) and free(player) then
				local root, humanoid = rootOf(player)
				if root and humanoid then
					lastGround[player] = root.Position - Vector3.new(0, humanoid.HipHeight + root.Size.Y / 2, 0)
				end
			end
		end
	end
end

return ExtincteurService
