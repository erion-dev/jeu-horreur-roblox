--[[
	Coffre du directeur (Config.Coffre, Shared/Coffre) : `Builder:safe` dans son bureau, au 1er
	étage. À chaque partie :
	  - un code au hasard ; ses trois chiffres (« II — 7 ») sont tracés à la craie sur trois murs
	    parmi les places « PlaceChiffre » ; l'invite « Noter » (ChiffreInvite) les montre à toute
	    l'équipe (attribut de workspace CoffreCode, « 7?3 ») ;
	  - l'invite du coffre (CoffreInvite) ouvre le cadran chez le joueur (Remotes.Coffre
	    « Cadran ») ; il envoie « Essai » + 0..999, le serveur vérifie distance et rythme ;
	    raté : « Rate », et la molette grince (Moui entend) ;
	  - ouvert (attribut de workspace CoffreOuvert) : le double de la clé du cadenas
	    (ObjectiveService.SpareKey) et une médaille porte-bonheur (attribut Medaille, ShopService).
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Coffre = require(ReplicatedStorage.Shared.Coffre)
local Config = require(ReplicatedStorage.Shared.Config)
local Objets = require(ReplicatedStorage.Shared.Objets)
local Son = require(ReplicatedStorage.Shared.Son)
local BulletinService = require(script.Parent:WaitForChild("BulletinService"))
local CageService = require(script.Parent:WaitForChild("CageService"))
local NoiseService = require(script.Parent:WaitForChild("NoiseService"))
local ObjectiveService = require(script.Parent:WaitForChild("ObjectiveService"))

local CoffreService = {}

local K = Config.Coffre
local S = Config.Sons
local CHALK = Color3.fromRGB(226, 226, 216)

local remote: RemoteEvent
local folder: Folder
local safe: Model
local door: BasePart
local prompt: ProximityPrompt
local closed: { [BasePart]: CFrame } = {} -- pièces de la porte, coffre fermé
local code: { number } = { 0, 0, 0 }
local found: { [number]: boolean } = {}
local writers: { [Player]: boolean } = {} -- ceux qui ont noté un chiffre
local lastTry: { [Player]: number } = {}
local opened = false
local round = 0
local rng = Random.new()

local function free(player: Player): boolean
	return player:GetAttribute("Etat") == nil and not player:GetAttribute("Cache")
end

local function near(player: Player, at: Vector3, distance: number): boolean
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return root ~= nil and root:IsA("BasePart") and (root.Position - at).Magnitude <= distance
end

local function newPrompt(tag: string, action: string, object: string, hold: number, parent: Instance): ProximityPrompt
	local p = Instance.new("ProximityPrompt")
	p.Name = tag
	p.ActionText = action
	p.ObjectText = object
	p.KeyboardKeyCode = Enum.KeyCode.E
	p.GamepadKeyCode = Enum.KeyCode.ButtonX
	p.HoldDuration = hold
	p.MaxActivationDistance = 7
	p.RequiresLineOfSight = false
	p.Style = Enum.ProximityPromptStyle.Custom -- dessinée par PromptController
	p:AddTag(tag)
	p.Parent = parent
	return p
end

---------------------------------------------------------------------------------------
-- Chiffres à la craie

local function writeDigit(spot: BasePart, rank: number)
	local part = Instance.new("Part")
	part.Name = "Chiffre" .. rank
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	part.Size = spot.Size
	part.CFrame = spot.CFrame
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Craie"
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 70
	gui.MaxDistance = 40
	gui.LightInfluence = 0.92 -- il faut l'éclairer pour bien le lire
	local label = Instance.new("TextLabel")
	label.Name = "Texte"
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Rotation = rng:NextInteger(-7, 7)
	label.Text = `{Coffre.Rangs[rank]} — {code[rank]}`
	label.TextColor3 = CHALK
	label.TextTransparency = 0.12
	label.TextScaled = true
	label.FontFace = Font.new("rbxasset://fonts/families/PermanentMarker.json")
	label.Parent = gui
	gui.Parent = part
	part.Parent = folder
	local p = newPrompt("ChiffreInvite", "Noter", "Un chiffre à la craie", 0.4, part)
	p.Triggered:Connect(function(player)
		if found[rank] or not free(player) or not near(player, part.Position, 13) then
			return
		end
		found[rank] = true
		writers[player] = true
		p:Destroy()
		workspace:SetAttribute("CoffreCode", Coffre.mask(code, found))
		Son.play("Craie", part, S.Craie, 40)
		for _, other in Players:GetPlayers() do
			if other:GetAttribute("Etat") ~= "Attente" then
				remote:FireClient(other, "Chiffre", player, rank, code[rank])
			end
		end
	end)
end

---------------------------------------------------------------------------------------
-- Porte et contenu

local function poseDoor(turn: number) -- 0 : fermée, 1 : grande ouverte
	local hinge = safe:GetAttribute("Charniere") :: CFrame
	local swing = hinge * CFrame.Angles(0, -math.rad(K.Angle) * turn, 0) * hinge:Inverse()
	for part, cf in closed do
		part.CFrame = swing * cf
	end
end

local function swingOpen()
	local mine = round
	local t = 0
	while t < 1 and round == mine do
		t = math.min(1, t + RunService.Heartbeat:Wait() / K.Ouverture)
		poseDoor(1 - (1 - t) ^ 3)
	end
end

local function placeContents()
	local shelf = safe:FindFirstChild("Tablette") :: BasePart
	local top = shelf.CFrame * CFrame.new(0, shelf.Size.Y / 2, 0)
	ObjectiveService.SpareKey(top * CFrame.new(0.55, 0.05, 0) * CFrame.Angles(math.rad(90), 0, 0))
	if not Config.Boutique.Actif then
		return -- (l'effet de la médaille vient de ShopService)
	end
	local medal = Objets.build("Medaille", top * CFrame.new(-0.45, 0.06, 0.6) * CFrame.Angles(math.rad(-90), 0, 0))
	medal.Name = "MedailleDuDirecteur"
	medal.Parent = folder
	local handle = medal.PrimaryPart or medal:FindFirstChildWhichIsA("BasePart", true)
	if not handle then
		medal:Destroy()
		return
	end
	local p = newPrompt("MedailleInvite", "Prendre", "Médaille porte-bonheur", 0.3, handle)
	p.Triggered:Connect(function(player)
		if not free(player) or player:GetAttribute("Medaille") or not near(player, handle.Position, 13) then
			return
		end
		medal:Destroy()
		player:SetAttribute("Medaille", true)
		remote:FireClient(player, "Medaille")
	end)
end

local function open(player: Player)
	opened = true
	prompt.Enabled = false
	door.CanCollide = false
	workspace:SetAttribute("CoffreCode", Coffre.mask(code, { true, true, true }))
	workspace:SetAttribute("CoffreOuvert", true)
	Son.play("CoffreOuvre", door, S.CoffreOuvre, 60)
	NoiseService.Emit(door.Position, K.BruitOuvre, 1)
	remote:FireAllClients("Ouvert", player)
	writers[player] = true
	for writer in writers do
		if writer.Parent then
			BulletinService.Count(writer, "Coffre")
		end
	end
	placeContents()
	task.spawn(swingOpen)
end

local function try(player: Player, value: unknown)
	local digits = Coffre.digits(value)
	local now = os.clock()
	if
		not digits
		or opened
		or not free(player)
		or not near(player, door.Position, K.Distance + 2)
		or now - (lastTry[player] or -math.huge) < K.Delai
	then
		return
	end
	lastTry[player] = now
	if Coffre.value(digits) == Coffre.value(code) then
		open(player)
	else
		remote:FireClient(player, "Rate")
		Son.play("CoffreRate", door, S.CoffreRate, 60)
		NoiseService.Emit(door.Position, K.BruitRate, 1)
	end
end

---------------------------------------------------------------------------------------

-- AdminService : toute l'équipe connaît le code.
function CoffreService.Reveal(): boolean
	if opened then
		return false
	end
	for rank = 1, #code do
		found[rank] = true
	end
	for _, part in folder:GetChildren() do
		local p = part:FindFirstChild("ChiffreInvite")
		if p then
			p:Destroy()
		end
	end
	workspace:SetAttribute("CoffreCode", Coffre.mask(code, found))
	return true
end

function CoffreService.Reset()
	round += 1
	folder:ClearAllChildren()
	table.clear(found)
	table.clear(writers)
	opened = false
	prompt.Enabled = true
	door.CanCollide = true
	poseDoor(0)
	workspace:SetAttribute("CoffreOuvert", false)
	workspace:SetAttribute("CoffreCode", "")
	code = Coffre.code(function(a, b)
		return rng:NextInteger(a, b)
	end)
	local spots = CollectionService:GetTagged("PlaceChiffre")
	rng:Shuffle(spots)
	for rank = 1, math.min(#code, #spots) do
		writeDigit(spots[rank] :: BasePart, rank)
	end
end

function CoffreService.Init()
	remote = Instance.new("RemoteEvent")
	remote.Name = "Coffre"
	remote.Parent = ReplicatedStorage:WaitForChild("Remotes")
	folder = Instance.new("Folder")
	folder.Name = "ChosesDuCoffre"
	folder.Parent = workspace
end

function CoffreService.Start()
	local model = CollectionService:GetTagged("Coffre")[1]
	local body = model and model:FindFirstChild("PorteCoffre")
	if not K.Actif or not model or not model:IsA("Model") or not body or not body:IsA("BasePart") then
		return
	end
	safe, door = model, body
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") and part:GetAttribute("Battant") then
			closed[part] = part.CFrame
		end
	end
	prompt = newPrompt("CoffreInvite", "Composer le code", "Coffre du directeur", 0, door)
	prompt.Triggered:Connect(function(player)
		if not opened and free(player) then
			remote:FireClient(player, "Cadran", door.Position)
		end
	end)
	remote.OnServerEvent:Connect(function(player: Player, action: unknown, value: unknown)
		if action == "Essai" then
			try(player, value)
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		lastTry[player] = nil
		writers[player] = nil
	end)
	CoffreService.Reset()
	CageService.OnDefeat(CoffreService.Reset)
	print("[CoffreService] Coffre du directeur fermé, chiffres tracés.")
end

return CoffreService
