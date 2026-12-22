--[[
	Mode spectateur : en cage ou sorti, on regarde ses coéquipiers encore dans l'internat
	au lieu d'une vue figée (Config.Spectateur, calculs dans Shared/Spectateur).

	  - Possible quand l'Etat du joueur est « Prisonnier » ou « Sorti », pendant la partie,
	    hors cinématique et avant l'écran de fin.
	  - La caméra passe toute seule sur un coéquipier après Config.Spectateur.Delai s, sauf si
	    on a choisi sa propre vue, ou si on est en cage avec une épingle (on a sa serrure à
	    crocheter : SpectateController.Home() ramène aussi à soi quand l'épreuve s'ouvre). Coéquipiers : Etat nil (libre) ou « Emporte », triés par nom.
	  - Caméra derrière lui, un peu au-dessus, qui revient doucement dans son dos quand on ne la
	    tourne plus ; elle s'approche quand un mur est entre lui et elle. Caché : on voit ce
	    qu'il voit depuis sa cachette (attribut VueCachette).
	  - S'il est mis en cage, on le garde Config.Spectateur.Changement s puis on passe au
	    suivant ; plus personne : on revient à sa propre vue.
	  - [Q] / [R] (LB / RB, flèches) : précédent, suivant. [V] (Y) : revenir à soi ou regarder
	    (pas E : en cage, l'invite de la serrure la garde pour elle).
	    Sur la carte (Ui/SpectateView), chaque rappel est aussi un bouton.

	Pendant qu'on regarde, la caméra a l'attribut « Spectateur » (le HUD cache son point de
	visée, la lampe ne suit plus la caméra). SpectateController.Watching() : vrai pendant ce temps.
]]

local CollectionService = game:GetService("CollectionService")
local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Spectateur = require(ReplicatedStorage.Shared.Spectateur)
local Ui = script.Parent.Parent:WaitForChild("Ui")
local Kit = require(Ui.Kit)
local Scale = require(Ui.Scale)
local SpectateView = require(Ui.SpectateView)
local MessageController = require(script.Parent.MessageController)

local SpectateController = {}

local S = Config.Spectateur
local player = Players.LocalPlayer
local view: any

local watching = false
local chosen = false -- le joueur a choisi lui-même (pas de bascule automatique)
local eligibleSince: number? = nil
local targetId: number? = nil
local lostAt: number? = nil
local followYaw, yawOffset = 0, 0
local pitch = math.rad(S.Inclinaison)
local lastInput = 0
local stick = Vector2.zero
local touchDelta = Vector2.zero
local bound = false
local shownKey = ""
local streamedAt = 0

local ACTIONS = { "SpectateurBasculer", "SpectateurPrecedent", "SpectateurSuivant" }
local RETURN_DELAY = 2 -- s sans toucher à la caméra avant qu'elle revienne dans son dos
local WALL_MARGIN = 0.4

local function eligible(): boolean
	if not S.Actif then
		return false
	end
	local state = player:GetAttribute("Etat")
	if state ~= "Prisonnier" and state ~= "Sorti" then
		return false
	end
	local phase = workspace:GetAttribute("Phase")
	if phase ~= nil and phase ~= "Partie" then
		return false
	end
	local camera = workspace.CurrentCamera
	if camera and camera:GetAttribute("Cinematique") == true then
		return false
	end
	return not MessageController.EndShown()
end

local function rootOf(other: Player): BasePart?
	local character = other.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

-- Un coéquipier qu'on peut regarder : encore dans l'internat (libre ou emporté).
local function watchable(other: Player): boolean
	if other == player then
		return false
	end
	local state = other:GetAttribute("Etat")
	return (state == nil or state == "Emporte") and rootOf(other) ~= nil
end

local function candidates(): { Player }
	local list = {}
	for _, other in Players:GetPlayers() do
		if watchable(other) then
			table.insert(list, other)
		end
	end
	table.sort(list, function(a, b)
		if a.DisplayName == b.DisplayName then
			return a.UserId < b.UserId
		end
		return a.DisplayName < b.DisplayName
	end)
	return list
end

local function ids(list: { Player }): { number }
	local out = {}
	for i, other in list do
		out[i] = other.UserId
	end
	return out
end

local function target(): Player?
	return if targetId then Players:GetPlayerByUserId(targetId) else nil
end

local function stateOf(other: Player): string
	local state = other:GetAttribute("Etat")
	if state == "Emporte" or state == "Prisonnier" or state == "Sorti" then
		return state
	elseif typeof(other:GetAttribute("Cache")) == "string" then
		return "Cache"
	end
	return "Libre"
end

-- Direction suivie : le dos du coéquipier, ou celui de Moui quand il est sur son épaule.
local function facing(other: Player, root: BasePart): number
	if other:GetAttribute("Etat") == "Emporte" then
		local moui = CollectionService:GetTagged("Moui")[1]
		local mouiRoot = moui and moui:FindFirstChild("HumanoidRootPart")
		if mouiRoot and mouiRoot:IsA("BasePart") then
			return Spectateur.yaw(mouiRoot.CFrame.LookVector)
		end
	end
	return Spectateur.yaw(root.CFrame.LookVector)
end

local function snapTo(other: Player)
	targetId = other.UserId
	lostAt = nil
	local root = rootOf(other)
	followYaw = if root then facing(other, root) else 0
	yawOffset = 0
	pitch = math.rad(S.Inclinaison)
	streamedAt = 0
end

local function start(list: { Player })
	if #list == 0 then
		return
	end
	local current = target()
	if not (current and watchable(current)) then
		local id = Spectateur.cycle(ids(list), nil, 1)
		current = if id then Players:GetPlayerByUserId(id) else nil
	end
	if not current then
		return
	end
	watching = true
	snapTo(current)
	local camera = workspace.CurrentCamera
	camera.CameraType = Enum.CameraType.Scriptable
	camera:SetAttribute("Spectateur", true)
end

local function stop()
	if not watching then
		return
	end
	watching = false
	lostAt = nil
	local camera = workspace.CurrentCamera
	camera:SetAttribute("Spectateur", nil)
	camera.CameraType = Enum.CameraType.Custom
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		camera.CameraSubject = humanoid
	end
end

local function switch(step: number)
	if not watching then
		return
	end
	local list = candidates()
	local id = Spectateur.cycle(ids(list), targetId, step)
	local other = if id then Players:GetPlayerByUserId(id) else nil
	if other and other.UserId ~= targetId then
		snapTo(other)
	end
end

local function toggle()
	chosen = true
	if watching then
		stop()
	else
		start(candidates())
	end
end

-- En cage avec une épingle à cheveux : il a mieux à faire que regarder les autres.
local function busy(): boolean
	local pins = player:GetAttribute("Epingles")
	return player:GetAttribute("Etat") == "Prisonnier" and typeof(pins) == "number" and pins > 0
end

-- Retour à sa propre vue (l'épreuve de la serrure s'ouvre).
function SpectateController.Home()
	chosen = true
	stop()
end

local function onAction(name: string, state: Enum.UserInputState, _: InputObject): Enum.ContextActionResult
	if name ~= "SpectateurBasculer" and not watching then
		return Enum.ContextActionResult.Pass -- Q et R gardent leur rôle hors du mode spectateur
	end
	if name == "SpectateurBasculer" and not watching and #candidates() == 0 then
		return Enum.ContextActionResult.Pass -- personne à regarder : Y sert à la seconde chance
	end
	if state == Enum.UserInputState.Begin then
		if name == "SpectateurBasculer" then
			toggle()
		elseif name == "SpectateurPrecedent" then
			switch(-1)
		else
			switch(1)
		end
	end
	return Enum.ContextActionResult.Sink
end

local function bind(on: boolean)
	if on == bound then
		return
	end
	bound = on
	if not on then
		for _, name in ACTIONS do
			ContextActionService:UnbindAction(name)
		end
		return
	end
	local priority = Enum.ContextActionPriority.High.Value + 5
	ContextActionService:BindActionAtPriority(
		"SpectateurBasculer",
		onAction,
		false,
		priority,
		Enum.KeyCode.V,
		Enum.KeyCode.ButtonY
	)
	ContextActionService:BindActionAtPriority(
		"SpectateurPrecedent",
		onAction,
		false,
		priority,
		Enum.KeyCode.Q,
		Enum.KeyCode.Left,
		Enum.KeyCode.ButtonL1
	)
	ContextActionService:BindActionAtPriority(
		"SpectateurSuivant",
		onAction,
		false,
		priority,
		Enum.KeyCode.R,
		Enum.KeyCode.Right,
		Enum.KeyCode.ButtonR1
	)
end

local function inputKind(): string
	local last = UserInputService:GetLastInputType()
	if last == Enum.UserInputType.Touch then
		return "Tactile"
	elseif string.find(last.Name, "Gamepad") then
		return "Manette"
	elseif UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then
		return "Tactile"
	end
	return "Clavier"
end

local function refreshCard(list: { Player })
	local other = target()
	local index = 0
	if other then
		index = table.find(list, other) or 0
	end
	local name = if watching and other then other.DisplayName else nil
	local state = if watching and other then stateOf(other) else nil
	local kind = inputKind()
	local count = math.max(#list, index)
	local key = `{watching}|{name}|{state}|{index}|{count}|{kind}`
	if key == shownKey then
		return
	end
	shownKey = key
	SpectateView.set(
		Kit,
		view,
		{ Watching = watching, Name = name, State = state, Index = math.max(index, 1), Count = math.max(count, 1) }
	)
	SpectateView.setKeys(Kit, view, kind)
end

-- Caméra : derrière le coéquipier, un peu au-dessus, sans traverser les murs.
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.RespectCanCollide = true

local function placeCamera(dt: number, other: Player, root: BasePart)
	local camera = workspace.CurrentCamera
	camera.CameraType = Enum.CameraType.Scriptable

	-- Regards de l'utilisateur : souris, doigt, joystick droit.
	local sensitivity = math.rad(S.Sensibilite)
	local mouse = UserInputService:GetMouseDelta() + touchDelta
	touchDelta = Vector2.zero
	local turn = Vector2.new(mouse.X * sensitivity, mouse.Y * sensitivity)
		+ Vector2.new(stick.X, -stick.Y) * math.rad(S.Manette) * dt
	if turn.Magnitude > 1e-4 then
		lastInput = os.clock()
	end
	yawOffset = Spectateur.wrap(yawOffset - turn.X)
	pitch = math.clamp(pitch - turn.Y, math.rad(S.PitchMin), math.rad(S.PitchMax))

	local hideView = other:GetAttribute("VueCachette")
	if typeof(other:GetAttribute("Cache")) == "string" and typeof(hideView) == "CFrame" then
		-- Dans sa cachette : sa vue, à peine tournée.
		local look = math.clamp(yawOffset, -0.8, 0.8)
		local tilt = math.clamp(pitch - math.rad(S.Inclinaison), -0.5, 0.5)
		camera.CFrame = hideView * CFrame.Angles(0, look, 0) * CFrame.Angles(tilt, 0, 0)
		return
	end

	local follow = 1 - math.exp(-dt * S.Suivi)
	followYaw = Spectateur.wrap(followYaw + Spectateur.wrap(facing(other, root) - followYaw) * follow)
	if os.clock() - lastInput > RETURN_DELAY then
		yawOffset = Spectateur.wrap(yawOffset - yawOffset * follow)
		pitch += (math.rad(S.Inclinaison) - pitch) * follow
	end

	local focus = root.Position + Vector3.new(0, S.Hauteur, 0)
	local yaw = followYaw + yawOffset
	local exclude: { Instance } = {}
	for _, someone in Players:GetPlayers() do
		if someone.Character then
			table.insert(exclude, someone.Character)
		end
	end
	for _, moui in CollectionService:GetTagged("Moui") do
		table.insert(exclude, moui)
	end
	rayParams.FilterDescendantsInstances = exclude
	local eye = Spectateur.orbit(focus, yaw, pitch, S.Distance)
	local hit = workspace:Raycast(focus, eye - focus, rayParams)
	local distance = Spectateur.pull(S.Distance, hit and hit.Distance, WALL_MARGIN)
	eye = Spectateur.orbit(focus, yaw, pitch, distance)
	camera.CFrame = CFrame.lookAt(eye, focus)

	-- Coéquipier loin de nous : on demande que l'internat autour de lui soit chargé.
	if workspace.StreamingEnabled and os.clock() - streamedAt > 2 then
		streamedAt = os.clock()
		local position = root.Position
		task.spawn(function()
			pcall(player.RequestStreamAroundAsync, player, position, 2)
		end)
	end
end

local function step(dt: number)
	if not eligible() then
		stop()
		bind(false)
		eligibleSince = nil
		chosen = false
		view.Gui.Enabled = false
		return
	end
	local now = os.clock()
	eligibleSince = eligibleSince or now
	bind(true)
	local list = candidates()

	-- Le coéquipier regardé est pris (ou parti) : on le garde un instant, puis le suivant.
	if watching then
		local other = target()
		if other and watchable(other) then
			lostAt = nil
		else
			lostAt = lostAt or now
			if now - lostAt >= S.Changement or not (other and rootOf(other)) then
				local id = Spectateur.cycle(ids(list), nil, 1)
				local nextOne = if id then Players:GetPlayerByUserId(id) else nil
				if nextOne then
					snapTo(nextOne)
				else
					stop()
				end
			end
		end
	elseif not chosen and not busy() and #list > 0 and now - (eligibleSince :: number) >= S.Delai then
		start(list)
	end

	view.Gui.Enabled = watching or #list > 0
	if view.Gui.Enabled then
		refreshCard(list)
	end
	if watching then
		UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
		local other = target()
		local root = other and rootOf(other)
		if other and root then
			placeCamera(dt, other, root)
		end
	end
end

local function onInputChanged(input: InputObject, processed: boolean)
	if not watching then
		return
	end
	if input.KeyCode == Enum.KeyCode.Thumbstick2 then
		local p = Vector2.new(input.Position.X, input.Position.Y)
		stick = if p.Magnitude > 0.15 then p else Vector2.zero
	elseif input.UserInputType == Enum.UserInputType.Touch and not processed then
		touchDelta += Vector2.new(input.Delta.X, input.Delta.Y)
	end
end

function SpectateController.Watching(): boolean
	return watching
end

function SpectateController.Start()
	view = SpectateView.build(Kit, player:WaitForChild("PlayerGui"))
	Scale.attach(view.Gui)
	view.Prev.Button.Activated:Connect(function()
		switch(-1)
	end)
	view.Next.Button.Activated:Connect(function()
		switch(1)
	end)
	view.Toggle.Button.Activated:Connect(toggle)
	UserInputService.InputChanged:Connect(onInputChanged)
	player.CharacterAdded:Connect(function()
		if watching then
			stop()
		end
	end)
	RunService:BindToRenderStep("Spectateur", Enum.RenderPriority.Camera.Value + 3, step)
end

return SpectateController
