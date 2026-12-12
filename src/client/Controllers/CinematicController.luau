--[[
	Cinématique du réveil de Moui Barley, au début de chaque partie (Shared/Cinematique) :
	couché dans l'infirmerie, branché à un respirateur, il arrache tout et part à notre
	poursuite.

	Le serveur (MouiService) attend qu'un client soit prêt (Remotes.Cinematique : « Pret »),
	puis fixe l'heure de départ : attribut « Reveil » de workspace, en heure du serveur
	(workspace:GetServerTimeNow()), quelques secondes à l'avance. Chaque
	client la joue de son côté en se calant sur cette heure : tout le monde la voit en même
	temps, et un joueur qui arrive en retard la prend en cours.
	  - Une copie de Moui (clone de workspace.MouiBarley, sans Humanoid ni étiquette, ancrée),
	    posée à chaque image par MouiRig ; le vrai Moui est caché pendant ce temps.
	  - Une copie du matériel médical (Shared/Infirmerie), animée par Infirmerie.apply ; celui
	    de la carte (posé par MapService tel que Moui le laisse) est caché pendant ce temps.
	  - La caméra (Scriptable), des bandes noires, des fondus ; l'interface du jeu, les invites
	    et les commandes sont coupées. Maintenir E (manette : X, tactile : le bouton) pour la
	    passer.
	Ensuite : la carte d'introduction (MessageController.Intro) et l'alarme rouge de
	l'infirmerie qui clignote (lampes étiquetées « Alarme »).

	CinematicController.Playing() : vrai pendant la cinématique.
]]

local CollectionService = game:GetService("CollectionService")
local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Cinematique = require(Shared:WaitForChild("Cinematique"))
local Config = require(Shared:WaitForChild("Config"))
local Infirmerie = require(Shared:WaitForChild("Infirmerie"))
local MouiPose = require(Shared:WaitForChild("MouiPose"))
local Client = script.Parent.Parent
local MouiRig = require(Client:WaitForChild("MouiRig"))
local Ui = Client:WaitForChild("Ui")
local Kit = require(Ui:WaitForChild("Kit"))
local Scale = require(Ui:WaitForChild("Scale"))
local FlashlightController = require(script.Parent:WaitForChild("FlashlightController"))
local MessageController = require(script.Parent:WaitForChild("MessageController"))

local CinematicController = {}

local player = Players.LocalPlayer
local timeline = Cinematique.new(MouiPose, Infirmerie)
local ORIGIN = Cinematique.Origin
local ROOT_OFFSET = CFrame.new(MouiPose.RootOffset * MouiRig.Scale) -- pieds → HumanoidRootPart
local BAR = 0.1 -- hauteur de chaque bande noire (part de l'écran)
local LATE = 1.5 -- secondes : arrivé plus tard que Duration - LATE, on ne la joue pas
local SKIP_FADE = 0.35 -- noir avant de rendre la main quand on la passe
local OUT_FADE = 0.9 -- retour à la vue du joueur
local BIND = "CinematiqueReveil"
local SKIP_ACTION = "PasserCinematique"

type View = {
	gui: ScreenGui,
	top: Frame,
	bottom: Frame,
	black: Frame,
	caption: TextLabel,
	skip: TextButton,
	ring: any,
}

type Session = {
	start: number, -- heure du serveur de t = 0
	puppet: Model?,
	puppetRoot: BasePart?,
	rig: MouiRig.Rig?,
	folder: Folder,
	set: any,
	hidden: { [Instance]: any }, -- ce qu'on a caché ou coupé, et sa valeur d'avant
	guis: { ScreenGui },
	fov: number,
	skipHeld: boolean,
	skipProgress: number,
	skippedAt: number?, -- heure (os.clock) où on l'a passée : fondu au noir, puis fin
}

local view: View? = nil
local session: Session? = nil
local controls: any = nil
local alarmStarted = false

---------------------------------------------------------------------------------------
-- Interface : bandes noires, fondu, légende, « maintenir pour passer »

local function ensureView(): View
	if view then
		return view
	end
	local gui = Kit.screen("Cinematique", 30, player:WaitForChild("PlayerGui"))
	gui.Enabled = false
	local black = Color3.new(0, 0, 0)
	local top = Kit.make("Frame", {
		Name = "BandeHaut",
		BackgroundColor3 = black,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, BAR),
		Position = UDim2.fromScale(0, 0),
		ZIndex = 2,
	}, gui)
	local bottom = Kit.make("Frame", {
		Name = "BandeBas",
		BackgroundColor3 = black,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0, 1),
		Size = UDim2.fromScale(1, BAR),
		Position = UDim2.fromScale(0, 1),
		ZIndex = 2,
	}, gui)
	local fade = Kit.make("Frame", {
		Name = "Noir",
		BackgroundColor3 = black,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 5,
	}, gui)
	-- Légende de la machine à écrire, dans la bande du bas.
	local caption = Kit.label({
		Name = "Legende",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 34, 0.5, 0),
		FontFace = Kit.Fonts.Note,
		TextSize = 17,
		TextColor3 = Kit.Colors.OsPale,
		TextTransparency = 1,
		Text = "Infirmerie de l’internat — 3 h 07",
		ZIndex = 3,
	}, bottom)
	Kit.make("UIScale", { Name = "Echelle" }, caption)
	Scale.attach(caption)
	-- Maintenir pour passer (aussi un bouton pour le tactile).
	local skip = Kit.make("TextButton", {
		Name = "Passer",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -30, 0.5, 0),
		AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.fromOffset(0, 0),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
		ZIndex = 3,
	}, bottom)
	Kit.make("UIScale", { Name = "Echelle" }, skip)
	Scale.attach(skip)
	Kit.list(skip, true, 8, { VerticalAlignment = Enum.VerticalAlignment.Center })
	local ring = Kit.ring(20, 2, skip)
	ring.Frame.LayoutOrder = 1
	local hint = Kit.hint("E", "Maintenir pour passer", skip)
	hint.LayoutOrder = 2
	for _, d in skip:GetDescendants() do
		if d:IsA("GuiObject") then
			d.ZIndex = 3
		end
	end
	local built: View =
		{ gui = gui, top = top, bottom = bottom, black = fade, caption = caption, skip = skip, ring = ring }
	view = built
	return built
end

---------------------------------------------------------------------------------------
-- Ce qu'on cache ou coupe pendant la cinématique (et qu'on remet ensuite)

local function hide(s: Session, instance: Instance, property: string, value: any)
	local key = instance :: any
	if s.hidden[key] == nil then
		s.hidden[key] = { property = property, value = key[property] }
	end
	key[property] = value
end

local function hideModel(s: Session, model: Instance)
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			hide(s, d, "LocalTransparencyModifier", 1)
		elseif d:IsA("Light") or d:IsA("SurfaceGui") or d:IsA("BillboardGui") then
			hide(s, d, "Enabled", false)
		end
	end
end

local function restoreAll(s: Session)
	for instance, saved in s.hidden do
		if instance.Parent then
			(instance :: any)[saved.property] = saved.value
		end
	end
	table.clear(s.hidden)
end

local function getControls(): any
	if controls == nil then
		local ok, result = pcall(function()
			local scripts = player:WaitForChild("PlayerScripts")
			local module = scripts:WaitForChild("PlayerModule", 5)
			return (require :: any)(module):GetControls()
		end)
		controls = if ok and result then result else false
	end
	return controls or nil
end

---------------------------------------------------------------------------------------
-- Copie de Moui pour la cinématique

local function makePuppet(source: Model): (Model?, BasePart?, MouiRig.Rig?)
	local wasArchivable = source.Archivable
	source.Archivable = true
	local copy = source:Clone()
	source.Archivable = wasArchivable
	if not copy then
		return nil, nil, nil
	end
	for _, tag in copy:GetTags() do
		copy:RemoveTag(tag) -- sinon les contrôleurs le prendraient pour le vrai Moui
	end
	for _, d in copy:GetDescendants() do
		if d:IsA("Humanoid") or d:IsA("Script") or d:IsA("LocalScript") then
			d:Destroy()
		elseif d:IsA("BasePart") then
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.LocalTransparencyModifier = 0
		end
	end
	local root = copy:FindFirstChild("HumanoidRootPart")
	if not (root and root:IsA("BasePart")) then
		copy:Destroy()
		return nil, nil, nil
	end
	root.Anchored = true
	copy.Name = "MouiCinematique"
	copy:SetAttribute("Etat", nil)
	copy:SetAttribute("Cible", nil)
	copy.Parent = workspace
	return copy, root, MouiRig.new(copy, root)
end

---------------------------------------------------------------------------------------
-- Alarme de l'infirmerie, après le réveil : elle clignote en rouge (chez chaque client)

local function startAlarm()
	if alarmStarted then
		return
	end
	alarmStarted = true
	RunService.Heartbeat:Connect(function()
		if session then
			return -- la copie de la cinématique a sa propre alarme
		end
		local internat = workspace:FindFirstChild("Internat")
		if not internat then
			return
		end
		local on = (os.clock() * 2) % 1 < 0.5
		local level = math.clamp(0.5 + 0.7 * math.sin(os.clock() * 4 * math.pi), 0, 1)
		for _, dome in CollectionService:GetTagged("Alarme") do
			if dome:IsA("BasePart") and dome:IsDescendantOf(internat) then
				dome.Material = if on then Enum.Material.Neon else Enum.Material.Glass
				local light = dome:FindFirstChildOfClass("PointLight")
				if light then
					light.Enabled = true
					light.Brightness = 3 * level
				end
			end
		end
	end)
end

---------------------------------------------------------------------------------------
-- Lecture

local function serverTime(): number
	return workspace:GetServerTimeNow()
end

local function onSkip(_: string, state: Enum.UserInputState): Enum.ContextActionResult
	local s = session
	if not s then
		return Enum.ContextActionResult.Pass
	end
	if state == Enum.UserInputState.Begin then
		s.skipHeld = true
	elseif state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
		s.skipHeld = false
	end
	return Enum.ContextActionResult.Sink
end

local function finish(s: Session)
	if session ~= s then
		return
	end
	session = nil
	RunService:UnbindFromRenderStep(BIND)
	ContextActionService:UnbindAction(SKIP_ACTION)
	if s.puppet then
		s.puppet:Destroy()
	end
	s.folder:Destroy()
	restoreAll(s)
	for _, gui in s.guis do
		if gui.Parent then
			gui.Enabled = true
		end
	end
	ProximityPromptService.Enabled = true
	local c = getControls()
	if c then
		c:Enable()
	end
	local camera = workspace.CurrentCamera
	if camera then
		camera:SetAttribute("Cinematique", nil)
		camera.FieldOfView = s.fov
		camera.CameraType = Enum.CameraType.Custom
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			camera.CameraSubject = humanoid
		end
	end
	-- Retour à la vue du joueur : on sort du noir.
	local v = ensureView()
	v.top.Visible = false
	v.bottom.Visible = false
	v.black.BackgroundTransparency = 0
	local started = os.clock()
	local connection: RBXScriptConnection? = nil
	connection = RunService.RenderStepped:Connect(function()
		local a = math.clamp((os.clock() - started) / OUT_FADE, 0, 1)
		v.black.BackgroundTransparency = a
		if a >= 1 then
			if connection then
				connection:Disconnect()
			end
			if not session then
				v.gui.Enabled = false
			end
		end
	end)
	startAlarm()
	MessageController.Intro()
end

local function step(dt: number)
	local s = session
	if not s then
		return
	end
	local v = ensureView()
	local t = serverTime() - s.start

	-- Maintenir pour passer : fondu au noir, puis on rend la main.
	if s.skipHeld and not s.skippedAt then
		s.skipProgress = math.min(1, s.skipProgress + dt / Config.Cinematique.PasserDuree)
	else
		s.skipProgress = math.max(0, s.skipProgress - dt * 2)
	end
	Kit.setRing(v.ring, s.skipProgress)
	if s.skipProgress >= 1 and not s.skippedAt then
		s.skippedAt = os.clock()
	end
	local skipped = if s.skippedAt then math.clamp((os.clock() - s.skippedAt) / SKIP_FADE, 0, 1) else 0
	if t >= Cinematique.Duration or skipped >= 1 then
		finish(s)
		return
	end

	local f = timeline.sample(math.max(t, 0))
	local camera = workspace.CurrentCamera
	if camera then
		camera.CameraType = Enum.CameraType.Scriptable
		camera.CFrame = ORIGIN * f.camera
		camera.FieldOfView = f.fov
	end
	if s.puppetRoot and s.rig then
		s.puppetRoot.CFrame = ORIGIN * f.body * ROOT_OFFSET
		MouiRig.apply(s.rig, f.pose)
	end
	Infirmerie.apply(s.set, f)

	-- Fondus : noir avant le départ, puis celui de la cinématique (et vers le noir si on passe).
	local fade = math.max(if t < 0 then 1 else f.fade, skipped)
	v.black.BackgroundTransparency = 1 - fade
	local caption = math.clamp(math.min((t - 1) / 0.8, (4 - t) / 0.8), 0, 1)
	v.caption.TextTransparency = 1 - caption * 0.85
	v.skip.Visible = t < Cinematique.Black - 0.2 and not s.skippedAt
end

local function play(start: number)
	if session then
		if math.abs(session.start - start) < 0.05 then
			return
		end
		finish(session) -- une nouvelle partie recommence pendant la précédente
	end
	local camera = workspace.CurrentCamera
	local s: Session = {
		start = start,
		puppet = nil,
		puppetRoot = nil,
		rig = nil,
		folder = Instance.new("Folder"),
		set = nil,
		hidden = {},
		guis = {},
		fov = if camera then camera.FieldOfView else Config.Fov,
		skipHeld = false,
		skipProgress = 0,
		skippedAt = nil,
	}
	session = s

	-- La pièce doit être chargée chez nous, même loin du joueur.
	if workspace.StreamingEnabled then
		task.spawn(function()
			pcall(player.RequestStreamAroundAsync, player, ORIGIN.Position, 5)
		end)
	end

	-- Copies de Moui et du matériel ; les originaux sont cachés.
	local real = workspace:FindFirstChild("MouiBarley")
	if real and real:IsA("Model") then
		s.puppet, s.puppetRoot, s.rig = makePuppet(real)
		hideModel(s, real)
	end
	local internat = workspace:FindFirstChild("Internat")
	local gear = internat and internat:FindFirstChild("MaterielMedical")
	if gear then
		hideModel(s, gear)
	end
	s.folder.Name = "CinematiqueInfirmerie"
	s.folder.Parent = workspace
	s.set = Infirmerie.build(s.folder, ORIGIN, true)

	-- Interface, invites, commandes, lampe : coupées.
	local v = ensureView()
	for _, gui in player:WaitForChild("PlayerGui"):GetChildren() do
		if gui:IsA("ScreenGui") and gui ~= v.gui and gui.Name ~= "Rendu" and gui.Enabled then
			gui.Enabled = false
			table.insert(s.guis, gui)
		end
	end
	ProximityPromptService.Enabled = false
	local c = getControls()
	if c then
		c:Disable()
	end
	if FlashlightController.IsOn() then
		FlashlightController.Toggle()
	end
	if camera then
		camera:SetAttribute("Cinematique", true) -- MovementController ne touche plus au champ de vision
	end

	v.top.Visible = true
	v.bottom.Visible = true
	v.black.BackgroundTransparency = 0
	v.gui.Enabled = true
	ContextActionService:BindActionAtPriority(
		SKIP_ACTION,
		onSkip,
		false,
		Enum.ContextActionPriority.High.Value + 10,
		Enum.KeyCode.E,
		Enum.KeyCode.ButtonX
	)
	RunService:BindToRenderStep(BIND, Enum.RenderPriority.Last.Value, step)
end

-- Heure de départ annoncée par le serveur : on la joue, ou on arrive trop tard.
local function onReveil()
	local start = workspace:GetAttribute("Reveil")
	if typeof(start) ~= "number" then
		return
	end
	if serverTime() - start > Cinematique.Duration - LATE then
		startAlarm()
		MessageController.Intro()
		return
	end
	play(start)
end

function CinematicController.Playing(): boolean
	return session ~= nil
end

function CinematicController.Start()
	if not Config.Cinematique.Actif then
		return
	end
	local v = ensureView()
	local function touch(held: boolean)
		return function(input: InputObject)
			local s = session
			if s and input.UserInputType == Enum.UserInputType.Touch then
				s.skipHeld = held
			end
		end
	end
	v.skip.InputBegan:Connect(touch(true))
	v.skip.InputEnded:Connect(touch(false))
	-- Nouveau personnage pendant la cinématique (nouvelle partie) : commandes toujours coupées.
	player.CharacterAdded:Connect(function()
		local c = getControls()
		if session and c then
			task.defer(function()
				if session then
					c:Disable()
				end
			end)
		end
	end)
	workspace:GetAttributeChangedSignal("Reveil"):Connect(onReveil)
	if workspace:GetAttribute("Reveil") ~= nil then
		onReveil()
	end
	-- Prêt : le serveur peut lancer la cinématique (il attend le premier client chargé).
	workspace:WaitForChild("Internat")
	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Cinematique") :: RemoteEvent
	remote:FireServer("Pret")
end

return CinematicController
