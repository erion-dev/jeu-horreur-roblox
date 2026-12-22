--[[
	Signaux d'équipe chez le joueur (serveur : SignalService ; vue : Ui/SignalView).
	[G], croix gauche ou le bouton SIGNAL du téléphone : montre l'endroit que l'on regarde.
	Le signal de chacun reste quelques secondes, visible à travers les murs, avec la distance.
	Un panneau par joueur, prêt d'avance, qui ressert.

	SignalController.CanSignal() (il y a quelqu'un pour le voir) ; SignalController.Signal().
]]

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local Config = require(ReplicatedStorage.Shared.Config)
local Son = require(ReplicatedStorage.Shared.Son)
local Ui = script.Parent.Parent:WaitForChild("Ui")
local Kit = require(Ui.Kit)
local SignalView = require(Ui.SignalView)

local SignalController = {}

type Mark = { Holder: Part, Gui: BillboardGui, View: any, Until: number, Name: string }

local G = Config.Signal
local POOL = 4 -- un par joueur
local METERS = 0.28 -- mètres par stud
local REFRESH = 0.2

local player = Players.LocalPlayer
local remote: RemoteEvent? = nil
local marks: { Mark } = {}
local owners: { [Player]: Mark } = {}
local mates = 0 -- coéquipiers dans la même partie
local nextRefresh = 0

local function countMates()
	local n = 0
	for _, other in Players:GetPlayers() do
		if other ~= player and other:GetAttribute("Etat") ~= "Attente" then
			n += 1
		end
	end
	mates = n
end

function SignalController.CanSignal(): boolean
	local state = player:GetAttribute("Etat")
	local camera = workspace.CurrentCamera
	return mates > 0
		and (state == nil or state == "Prisonnier")
		and player.Character ~= nil
		and camera ~= nil
		and not camera:GetAttribute("Cinematique")
		and not camera:GetAttribute("Spectateur")
end

function SignalController.Signal()
	local camera = workspace.CurrentCamera
	local character = player.Character
	if not remote or not camera or not character or not SignalController.CanSignal() then
		return
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character, camera }
	local from, look = camera.CFrame.Position, camera.CFrame.LookVector
	local hit = workspace:Raycast(from, look * G.Portee, params)
	remote:FireServer("Ici", if hit then hit.Position else from + look * G.Portee)
end

local function makeMark(): Mark
	local holder = Instance.new("Part")
	holder.Name = "PointSignal"
	holder.Anchored = true
	holder.CanCollide = false
	holder.CanQuery = false
	holder.CanTouch = false
	holder.CastShadow = false
	holder.Transparency = 1
	holder.Size = Vector3.new(0.1, 0.1, 0.1)
	holder.Parent = workspace
	local gui = Instance.new("BillboardGui")
	gui.Name = "Signal"
	gui.AlwaysOnTop = true
	gui.LightInfluence = 0
	gui.ResetOnSpawn = false
	gui.Adornee = holder
	gui.Enabled = false
	local view = SignalView.build(Kit, gui)
	gui.Parent = player:WaitForChild("PlayerGui")
	return { Holder = holder, Gui = gui, View = view, Until = 0, Name = "" }
end

local function refresh(mark: Mark)
	local camera = workspace.CurrentCamera
	if camera then
		local distance = (camera.CFrame.Position - mark.Holder.Position).Magnitude * METERS
		SignalView.setDetail(mark.View, `{mark.Name}  ·  {math.max(1, math.round(distance))} m`)
	end
end

local function onSignal(from: Player, key: string, at: Vector3)
	local kind = G.Genres[key] or G.Genres.Ici
	-- Son panneau, sinon le plus ancien.
	local mark = owners[from]
	if not mark then
		mark = marks[1]
		for _, other in marks do
			if other.Until < mark.Until then
				mark = other
			end
		end
		for owner, used in owners do
			if used == mark then
				owners[owner] = nil
			end
		end
		owners[from] = mark
	end
	mark.Holder.Position = at
	mark.Gui.Size = UDim2.fromOffset(SignalView.Size.X, SignalView.Size.Y)
	-- Le losange est sur le point montré.
	mark.Gui.StudsOffset = Vector3.zero
	mark.Gui.SizeOffset = Vector2.new(0, 49 / SignalView.Size.Y - 0.5)
	mark.Name = if from == player then "Toi" else from.DisplayName
	mark.Until = os.clock() + (if key == "Moui" then G.DureeMoui else G.Duree)
	SignalView.set(Kit, mark.View, kind.Texte, Kit.Colors[kind.Couleur])
	refresh(mark)
	mark.Gui.Enabled = true
	Son.play("Signal", SoundService, Config.Sons.Signal, nil, if key == "Moui" then 0.8 else 1)
end

local function update()
	local now = os.clock()
	if now < nextRefresh then
		return
	end
	nextRefresh = now + REFRESH
	for _, mark in marks do
		if mark.Gui.Enabled then
			if now >= mark.Until then
				mark.Gui.Enabled = false
			else
				refresh(mark)
			end
		end
	end
end

local function onAction(_: string, state: Enum.UserInputState): Enum.ContextActionResult
	if state ~= Enum.UserInputState.Begin or not SignalController.CanSignal() then
		return Enum.ContextActionResult.Pass
	end
	SignalController.Signal()
	return Enum.ContextActionResult.Sink
end

local function clear()
	for _, mark in marks do
		mark.Gui.Enabled = false
	end
	table.clear(owners)
end

function SignalController.Start()
	if not G.Actif then
		return
	end
	for i = 1, POOL do
		marks[i] = makeMark()
	end
	local event = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Signal") :: RemoteEvent
	remote = event
	event.OnClientEvent:Connect(function(action: string, from: Player, key: string, at: Vector3)
		if action == "Signal" and from then
			onSignal(from, key, at)
		end
	end)
	local function watch(other: Player)
		other:GetAttributeChangedSignal("Etat"):Connect(countMates)
		countMates()
	end
	Players.PlayerAdded:Connect(watch)
	for _, other in Players:GetPlayers() do
		watch(other)
	end
	Players.PlayerRemoving:Connect(function(other)
		owners[other] = nil
		task.defer(countMates)
	end)
	player:GetAttributeChangedSignal("Etat"):Connect(function()
		if player:GetAttribute("Etat") == "Attente" then
			clear()
		end
	end)
	ContextActionService:BindAction("Signaler", onAction, false, Enum.KeyCode.G, Enum.KeyCode.DPadLeft)
	RunService.Heartbeat:Connect(update)
end

return SignalController
