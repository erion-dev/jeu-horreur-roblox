--[[
	Groupe électrogène de la chaufferie, côté joueur (le serveur décide : PowerService).

	  QTE (vue Ui/QteView, logique Shared/Qte) : ouvert par le serveur (Remotes.Generateur
	  « Ouvrir » + largeur de zone de la difficulté) quand on appuie sur « Démarrer ». E
	  (manette X, téléphone : toucher le panneau) tire le cordon : dans le vert, le moteur
	  tousse ; Config.Generateur.Tirages fois d'affilée, il démarre. À côté, il pétarade (le
	  panneau tremble) et s'étouffe Config.Generateur.Pause s. RETOUR / B / LÂCHER, ou
	  s'éloigner, lâche le cordon (« Lacher »). Le serveur ferme le QTE (« Fermer »).
	  Pendant le QTE, la poignée « Poignee » est tirée à chaque essai (chez soi seulement).
	  Moteur qui tourne (attribut « Marche » du modèle) : les pièces du modèle « Moteur »
	  vibrent (près de lui seulement) et le son « GenerateurMoteur » tourne en boucle.
	  Raté de n'importe qui (attribut « Rates » du modèle) : flamme et fumée au silencieux.
]]

local CollectionService = game:GetService("CollectionService")
local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Assets = require(ReplicatedStorage.Shared.Assets)
local Config = require(ReplicatedStorage.Shared.Config)
local Qte = require(ReplicatedStorage.Shared.Qte)
local Ui = script.Parent.Parent:WaitForChild("Ui")
local Kit = require(Ui.Kit)
local QteView = require(Ui.QteView)
local Scale = require(Ui.Scale)

local GeneratorController = {}

local G = Config.Generateur
local player = Players.LocalPlayer
local SHAKE_RANGE = 70 -- studs : plus loin, le moteur ne vibre pas (rien à voir)

local remote: RemoteEvent
local view: any
local state: Qte.State? = nil
local shake = 0 -- secousse du panneau (s)
local pullT = 0 -- poignée tirée (s)
local messageUntil = 0

type Engine = {
	Model: Model,
	Parts: { [BasePart]: CFrame },
	Sound: Sound?,
	Handle: BasePart?,
	Rest: CFrame?,
	Moved: boolean, -- il trépide : ses pièces ne sont pas à leur place
}
local engine: Engine? = nil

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

local function say(text: string, color: Color3?, seconds: number?)
	QteView.setMessage(Kit, view, text, color)
	messageUntil = os.clock() + (seconds or 1.2)
end

local function close()
	if not state then
		return
	end
	state = nil
	QteView.setVisible(view, false)
	ContextActionService:UnbindAction("GenerateurTirer")
	ContextActionService:UnbindAction("GenerateurLacher")
end

local function leave()
	if state then
		remote:FireServer("Lacher")
		close()
	end
end

local function pull()
	local s = state
	if not s then
		return
	end
	local result = Qte.press(s)
	if result == "Pause" then
		return
	end
	pullT = 0.35
	if result == "Rate" then
		remote:FireServer("Tirer", false)
		shake = 0.4
		say("Raté ! Le moteur pétarade et s’étouffe…", Kit.Colors.SangVif, G.Pause)
	else
		remote:FireServer("Tirer", true)
		local lines = { "Le moteur tousse…", "Il crachote… encore une fois !", "Il démarre !" }
		say(lines[math.clamp(s.Hits, 1, #lines)], Kit.Colors.Laiton)
	end
	QteView.setHits(Kit, view, s.Hits, G.Tirages)
end

local function onAction(name: string, input: Enum.UserInputState): Enum.ContextActionResult
	if input ~= Enum.UserInputState.Begin then
		return Enum.ContextActionResult.Sink
	end
	if name == "GenerateurTirer" then
		pull()
	else
		leave()
	end
	return Enum.ContextActionResult.Sink
end

local function open(scale: number?)
	state = Qte.new(G, if typeof(scale) == "number" then scale else 1, math.floor(os.clock() * 1000))
	shake = 0
	QteView.setInput(Kit, view, inputKind())
	QteView.setHits(Kit, view, 0, G.Tirages)
	QteView.setMessage(Kit, view, "")
	QteView.setVisible(view, true)
	local priority = Enum.ContextActionPriority.High.Value + 20
	ContextActionService:BindActionAtPriority(
		"GenerateurTirer",
		onAction,
		false,
		priority,
		Enum.KeyCode.E,
		Enum.KeyCode.ButtonX,
		Enum.KeyCode.ButtonR2
	)
	ContextActionService:BindActionAtPriority(
		"GenerateurLacher",
		onAction,
		false,
		priority,
		Enum.KeyCode.Backspace,
		Enum.KeyCode.ButtonB
	)
end

---------------------------------------------------------------------------------------
-- Le moteur (vibrations, son, poignée, pétarades)

local function soundFor(part: BasePart): Sound?
	local id = (Assets.Sons :: any).GenerateurMoteur
	if typeof(id) ~= "number" or id == 0 then
		return nil
	end
	local s = Instance.new("Sound")
	s.Name = "SonGenerateurMoteur"
	s.SoundId = `rbxassetid://{id}`
	s.Volume = Config.Sons.GenerateurMoteur
	s.Looped = true
	s.RollOffMode = Enum.RollOffMode.InverseTapered
	s.RollOffMinDistance = 8
	s.RollOffMaxDistance = Config.Sons.GenerateurDistance
	s.Parent = part
	return s
end

-- Flamme et fumée au silencieux après un raté.
local function backfire(model: Model)
	local muffler = model:FindFirstChild("Silencieux", true)
	if not (muffler and muffler:IsA("BasePart")) then
		return
	end
	local flash = Instance.new("Part")
	flash.Name = "Petarade"
	flash.Anchored = true
	flash.CanCollide = false
	flash.CanQuery = false
	flash.CanTouch = false
	flash.CastShadow = false
	flash.Material = Enum.Material.Neon
	flash.Color = Color3.fromRGB(255, 150, 60)
	flash.Shape = Enum.PartType.Ball
	flash.Size = Vector3.new(0.9, 0.9, 0.9)
	flash.CFrame = muffler.CFrame * CFrame.new(-muffler.Size.X / 2 - 0.3, 0, 0)
	local light = Instance.new("PointLight")
	light.Color = flash.Color
	light.Range = 16
	light.Brightness = 3
	light.Parent = flash
	local smoke = Instance.new("ParticleEmitter")
	smoke.Texture = "rbxasset://textures/particles/smoke_main.dds"
	smoke.Color = ColorSequence.new(Color3.fromRGB(40, 38, 36))
	smoke.Transparency = NumberSequence.new(0.35, 1)
	smoke.Size = NumberSequence.new(0.8, 3)
	smoke.Lifetime = NumberRange.new(1.2, 2)
	smoke.Speed = NumberRange.new(2, 4)
	smoke.SpreadAngle = Vector2.new(35, 35)
	smoke.Rate = 0
	smoke.Parent = flash
	flash.Parent = workspace
	smoke:Emit(14)
	task.delay(0.12, function()
		flash.Transparency = 1
		light.Enabled = false
	end)
	task.delay(2.5, function()
		flash:Destroy()
	end)
end

local function attach(model: Instance)
	if not model:IsA("Model") or (engine and engine.Model == model) then
		return
	end
	local parts = {}
	local moving = model:FindFirstChild("Moteur")
	local block: BasePart? = nil
	if moving then
		for _, part in moving:GetDescendants() do
			if part:IsA("BasePart") then
				parts[part] = part.CFrame
				if part.Name == "Bloc" then
					block = part
				end
			end
		end
	end
	local handle = model:FindFirstChild("Poignee", true)
	local e: Engine = {
		Model = model,
		Parts = parts,
		Sound = if block then soundFor(block) else nil,
		Handle = if handle and handle:IsA("BasePart") then handle else nil,
		Rest = if handle and handle:IsA("BasePart") then handle.CFrame else nil,
		Moved = false,
	}
	engine = e
	if moving then
		-- Le modèle 3D du moteur (DecorService) arrive un peu après : il vibre aussi.
		moving:GetAttributeChangedSignal("Habille"):Connect(function()
			for part in parts do
				if not part.Parent then
					parts[part] = nil -- pièce de l'ébauche retirée
				end
			end
			for _, part in moving:GetDescendants() do
				if part:IsA("BasePart") and not parts[part] then
					parts[part] = part.CFrame
				end
			end
		end)
	end
	model:GetAttributeChangedSignal("Rates"):Connect(function()
		backfire(model)
	end)
end

local function updateEngine(dt: number)
	local e = engine
	if not e then
		return
	end
	local running = e.Model:GetAttribute("Marche") == true
	if e.Sound then
		if running and not e.Sound.IsPlaying then
			e.Sound:Play()
		elseif not running and e.Sound.IsPlaying then
			e.Sound:Stop()
		end
	end
	local camera = workspace.CurrentCamera
	local nearby = camera ~= nil
		and e.Handle ~= nil
		and (camera.CFrame.Position - e.Handle.Position).Magnitude < SHAKE_RANGE
	if running and nearby then
		-- Le moteur trépide (deux fréquences : il cogne et il ronronne).
		local t = os.clock()
		local y = math.sin(t * 92) * 0.012 + math.sin(t * 37) * 0.006
		local x = math.sin(t * 71 + 1.3) * 0.008
		local shift = CFrame.new(x, y, 0)
		for part, rest in e.Parts do
			if part ~= e.Handle and part.Transparency < 1 then -- (l'ébauche cachée ne bouge pas)
				part.CFrame = rest * shift
			end
		end
		e.Moved = true
	elseif e.Moved then
		e.Moved = false
		for part, rest in e.Parts do
			if part ~= e.Handle then
				part.CFrame = rest
			end
		end
	end
	-- La poignée : tirée vers soi pendant un essai, puis le cordon la ramène.
	if e.Handle and e.Rest and pullT > 0 then
		pullT = math.max(0, pullT - dt)
		local out = if pullT > 0 then math.sin((1 - pullT / 0.35) * math.pi) * 1.6 else 0
		e.Handle.CFrame = e.Rest * CFrame.new(0, 0, -out)
	end
end

---------------------------------------------------------------------------------------

local function update(dt: number)
	updateEngine(dt)
	local s = state
	if not s then
		return
	end
	Qte.step(s, dt)
	shake = math.max(0, shake - dt)
	QteView.setShake(view, if shake > 0 then math.sin(shake * 70) * 10 * shake / 0.4 else 0)
	QteView.setGauge(Kit, view, s.Needle, s.Zone, s.Width, s.Pause > 0)
	QteView.setInput(Kit, view, inputKind())
	if os.clock() > messageUntil then
		QteView.setMessage(Kit, view, "")
	end
end

function GeneratorController.Start()
	remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Generateur") :: RemoteEvent
	view = QteView.build(Kit, player:WaitForChild("PlayerGui"))
	Scale.attach(view.Gui)
	QteView.setVisible(view, false)
	view.Pull.Activated:Connect(pull)
	view.Leave.Activated:Connect(leave)
	remote.OnClientEvent:Connect(function(action, value)
		if action == "Ouvrir" then
			open(value)
		elseif action == "Fermer" then
			close()
		end
	end)
	CollectionService:GetInstanceAddedSignal("Generateur"):Connect(attach)
	for _, model in CollectionService:GetTagged("Generateur") do
		attach(model)
	end
	for _, name in { "Etat", "Cache" } do
		player:GetAttributeChangedSignal(name):Connect(function()
			if state and (player:GetAttribute("Etat") ~= nil or player:GetAttribute("Cache")) then
				close() -- le serveur lâche aussi le cordon
			end
		end)
	end
	workspace:GetAttributeChangedSignal("Courant"):Connect(function()
		if workspace:GetAttribute("Courant") ~= false then
			close()
		end
	end)
	RunService.RenderStepped:Connect(update)
end

return GeneratorController
