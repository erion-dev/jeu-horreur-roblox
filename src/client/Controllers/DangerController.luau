--[[
	Signaux de danger et messages de la partie (maquettes Figma « UI v2 — Registre ») :
	  - vignette sur les 4 bords de l'écran : noire quand Moui est proche, rouge sombre qui
	    pulse quand il te poursuit ou t'emporte (sous le HUD) ;
	  - battements de cœur (son « Coeur », 2D) dès que Moui est proche, de plus en plus
	    rapides, à fond quand il te poursuit ou t'emporte (la vignette rouge bat avec eux) ;
	  - « COURS ! » (et rien d'autre) quand il te repère : grand, rouge, il tremble ;
	  - bandeau d'état tant qu'on est emporté, en cage ou dehors ;
	  - les événements de la partie (RemoteEvent Remotes.Partie) : libéré, cadenas, sortie
	    ouverte, un joueur dehors, objet lâché, puis l'écran de fin (défaite ou victoire)
	    et la carte d'introduction à la partie suivante.
	  L'affichage est fait par MessageController.
	  - l'invite « Libérer » des cages n'apparaît que pour un joueur libre, devant une cage
	    occupée (le serveur vérifie aussi) ;
	  - emporté sur l'épaule de Moui, ta caméra ne passe pas à travers les murs.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Assets = require(ReplicatedStorage.Shared.Assets)
local Kit = require(script.Parent.Parent:WaitForChild("Ui"):WaitForChild("Kit"))
local Etiquettes = require(script.Parent.Parent:WaitForChild("Etiquettes"))
local MessageController = require(script.Parent.MessageController)

local DangerController = {}

local player = Players.LocalPlayer

local C = Kit.Colors
local DARK_RED = Color3.fromRGB(107, 5, 5)
local BLACK = Color3.new(0, 0, 0)
local NEAR_START = 50 -- studs : la vignette noire commence à apparaître
local NEAR_FULL = 12 -- studs : vignette noire au maximum

local edges: { Frame } = {}
local cameraParams = RaycastParams.new()
cameraParams.FilterType = Enum.RaycastFilterType.Exclude
cameraParams.RespectCanCollide = true
local intensity = 0
local redness = 0
local lastMouiState: string? = nil
-- Battements de cœur (son 2D « Coeur ») : de plus en plus rapides quand Moui approche ; la
-- vignette rouge bat avec eux.
local heart: Sound? = nil
local lastBeat = -math.huge
local nextBeat = 0
local SLOW_BEAT, FAST_BEAT = 1.1, 0.42 -- secondes entre deux battements (55 → 143 par minute)

local function make(className: string, props: { [string]: any }, parent: Instance): any
	local instance = Instance.new(className)
	for key, value in props do
		(instance :: any)[key] = value
	end
	instance.Parent = parent
	return instance
end

local function build(parent: Instance)
	-- Vignette : sous le HUD (DisplayOrder plus bas).
	local back = make("ScreenGui", {
		Name = "Danger",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = -1,
	}, parent)
	local specs = {
		{ Size = UDim2.fromScale(1, 0.28), Position = UDim2.fromScale(0, 0), Rotation = 90 },
		{ Size = UDim2.fromScale(1, 0.28), Position = UDim2.fromScale(0, 0.72), Rotation = -90 },
		{ Size = UDim2.fromScale(0.2, 1), Position = UDim2.fromScale(0, 0), Rotation = 0 },
		{ Size = UDim2.fromScale(0.2, 1), Position = UDim2.fromScale(0.8, 0), Rotation = 180 },
	}
	for i, spec in specs do
		local edge = make("Frame", {
			Name = "Bord" .. i,
			Size = spec.Size,
			Position = spec.Position,
			BackgroundColor3 = BLACK,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
		}, back)
		make("UIGradient", {
			Rotation = spec.Rotation,
			Transparency = NumberSequence.new(0, 1),
		}, edge)
		table.insert(edges, edge)
	end
end

local function getMoui(): (Model?, BasePart?)
	local model = Etiquettes.first("Moui")
	if not (model and model:IsA("Model")) then
		return nil, nil
	end
	local root = model:FindFirstChild("HumanoidRootPart")
	return model, if root and root:IsA("BasePart") then root else nil
end

-- Sur l'épaule de Moui, ta tête dépasse dans son dos : si elle passe dans un mur, la caméra
-- reste de ce côté-ci (rayon depuis le torse de Moui jusqu'à ta tête).
local function keepCameraOut()
	if player:GetAttribute("Etat") ~= "Emporte" then
		return
	end
	local camera = workspace.CurrentCamera
	local model, mouiRoot = getMoui()
	if not (camera and model and mouiRoot) then
		return
	end
	local ignore: { Instance } = { model }
	for _, other in Players:GetPlayers() do
		if other.Character then
			table.insert(ignore, other.Character)
		end
	end
	cameraParams.FilterDescendantsInstances = ignore
	local view = camera.CFrame
	local from = mouiRoot.Position + Vector3.new(0, 2, 0)
	local offset = view.Position - from
	if offset.Magnitude < 0.05 then
		return
	end
	local margin = 0.6 -- pour que le bord de l'image ne morde pas dans le mur
	local hit = workspace:Raycast(from, offset + offset.Unit * margin, cameraParams)
	if hit then
		local safe = from + offset.Unit * math.max(0, hit.Distance - margin)
		camera.CFrame = view.Rotation + safe
	end
end

-- L'invite « Libérer » : seulement pour un joueur libre, devant une cage occupée.
local function refreshPrompt(prompt: Instance)
	if prompt:IsA("ProximityPrompt") then
		prompt.Enabled = prompt:GetAttribute("Active") == true and player:GetAttribute("Etat") == nil
	end
end

local function refreshPrompts()
	for _, prompt in CollectionService:GetTagged("PorteCage") do
		refreshPrompt(prompt)
	end
end

-- Bandeau d'état : il reste tant que l'état dure.
local function onState()
	local state = player:GetAttribute("Etat")
	if state == "Emporte" then
		MessageController.Band(
			"IL T’EMPORTE",
			"Il t’emmène vers une cage. Tes coéquipiers pourront te libérer.",
			C.SangVif
		)
	elseif state == "Prisonnier" then
		MessageController.Band(
			"DANS UNE CAGE",
			"Un coéquipier peut t’ouvrir. En attendant, fais du bruit pour attirer Moui.",
			C.SangVif
		)
	elseif state == "Sorti" then
		MessageController.Band("DEHORS", "Tu as quitté l’internat. Attends tes coéquipiers…", C.Laiton)
	else
		MessageController.ClearBand()
	end
	refreshPrompts()
end

local shownIntensity = -1 -- vignette déjà dessinée

local function update(dt: number)
	local state = player:GetAttribute("Etat")
	local model, mouiRoot = getMoui()
	local mouiState = model and model:GetAttribute("Etat")
	local targetsMe = model ~= nil and model:GetAttribute("Cible") == player.UserId

	-- Il vient de te repérer : message court.
	if mouiState ~= lastMouiState then
		if mouiState == "Repere" and targetsMe and state == nil then
			MessageController.Alert("COURS" .. Kit.Thin .. "!", "", C.SangVif, 2.5, true)
		end
		lastMouiState = mouiState
	end

	local near = 0
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if mouiRoot and root and root:IsA("BasePart") then
		local distance = (mouiRoot.Position - root.Position).Magnitude
		near = math.clamp((NEAR_START - distance) / (NEAR_START - NEAR_FULL), 0, 1)
	end
	local chased = targetsMe and (mouiState == "Poursuite" or mouiState == "Repere")
	local red = chased or state == "Emporte"

	-- Le cœur : il bat dès que Moui est assez proche, à fond s'il te poursuit ou t'emporte.
	local now = os.clock()
	local camera = workspace.CurrentCamera
	local cinematic = camera ~= nil and camera:GetAttribute("Cinematique") == true
	local danger = if red then 1 elseif state == nil or state == "Prisonnier" then near else 0
	if cinematic then
		danger = 0
	end
	if danger > 0.2 and now >= nextBeat then
		lastBeat = now
		nextBeat = now + SLOW_BEAT + (FAST_BEAT - SLOW_BEAT) * danger
		if heart then
			heart.Volume = Config.Sons.Coeur * math.clamp((danger - 0.2) / 0.5, 0.35, 1)
			heart.PlaybackSpeed = 0.95 + 0.1 * danger
			heart.TimePosition = 0
			heart:Play()
		end
	end

	local target = near * 0.6
	if red then
		target = 0.72 + 0.23 * math.exp(-(now - lastBeat) * 7) -- la vignette bat avec le cœur
	elseif state == "Prisonnier" then
		target = math.max(target, 0.5)
	end
	local k = 1 - math.exp(-dt * 5)
	intensity += (target - intensity) * k
	redness += ((if red then 1 else 0) - redness) * k
	if intensity < 0.002 and shownIntensity == 0 then
		return -- tout va bien : rien à dessiner
	end
	shownIntensity = if intensity < 0.002 then 0 else intensity
	local color = BLACK:Lerp(DARK_RED, redness)
	for _, edge in edges do
		edge.Visible = shownIntensity > 0
		edge.BackgroundColor3 = color
		edge.BackgroundTransparency = 1 - math.clamp(shownIntensity, 0, 1) * 0.92
	end
end

function DangerController.Start()
	build(player:WaitForChild("PlayerGui"))
	local id = (Assets.Sons :: any).Coeur
	if typeof(id) == "number" and id ~= 0 then
		local s = Instance.new("Sound")
		s.Name = "Coeur"
		s.SoundId = `rbxassetid://{id}`
		s.Parent = game:GetService("SoundService") -- 2D : dans la tête du joueur
		heart = s
	end

	player:GetAttributeChangedSignal("Etat"):Connect(onState)
	CollectionService:GetInstanceAddedSignal("PorteCage"):Connect(function(prompt)
		refreshPrompt(prompt)
		prompt:GetAttributeChangedSignal("Active"):Connect(function()
			refreshPrompt(prompt)
		end)
	end)
	for _, prompt in CollectionService:GetTagged("PorteCage") do
		refreshPrompt(prompt)
		prompt:GetAttributeChangedSignal("Active"):Connect(function()
			refreshPrompt(prompt)
		end)
	end

	RunService.RenderStepped:Connect(update)
	RunService:BindToRenderStep("CameraEmporte", Enum.RenderPriority.Camera.Value + 1, keepCameraOut)

	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Partie") :: RemoteEvent
	remote.OnClientEvent:Connect(function(event: string, a: any, b: any)
		local detail = if typeof(a) == "string" then a else nil
		if event == "Victoire" then
			MessageController.ShowEnd(
				true,
				"Vous avez quitté l’internat.",
				detail or "Avec la nourriture.",
				Config.VictoryDelay
			)
		elseif event == "Defaite" then
			MessageController.ShowEnd(
				false,
				"Moui Barley garde l’internat.",
				detail or "Tout le monde a été attrapé.",
				Config.DefeatDelay
			)
		elseif event == "Recommence" then
			MessageController.HideEnd()
			if not Config.Cinematique.Actif and not Config.Attente.Actif then
				-- sinon, à la fin de la cinématique (CinematicController) ou en quittant le
				-- parloir (MessageController)
				MessageController.Intro()
			end
		elseif event == "Libere" then
			MessageController.Alert("LIBRE" .. Kit.Thin .. "!", "Fuis avant qu’il revienne.", C.Os, 3)
		elseif event == "PasDeCle" then
			MessageController.Note("C’est cadenassé. Il faut la clé du cadenas.")
		elseif event == "SortieOuverte" then
			MessageController.Alert("LA SORTIE EST OUVERTE", "La grande porte du hall.", C.Laiton, 4)
		elseif event == "Sorti" and player:GetAttribute("Etat") == nil then
			MessageController.Note(
				if b
					then `{tostring(a)} est dehors — avec la nourriture ! Sortez vite.`
					else `{tostring(a)} est dehors, sans la nourriture…`,
				if b then C.Laiton else nil
			)
		elseif event == "Lache" then
			MessageController.Note(
				if a == "Cle"
					then "La clé du cadenas est tombée par terre."
					else "La nourriture est tombée par terre."
			)
		end
	end)
end

return DangerController
