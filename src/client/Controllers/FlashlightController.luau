--[[
	Lampe torche : F (bouton « Lampe » sur mobile) l'allume ou l'éteint.

	La lumière est un SpotLight dans la tête (créé par PlayerService) : le serveur
	l'allume pour que tout le monde la voie. On l'allume aussi tout de suite ici (pas
	d'attente réseau) et on la vise chaque image là où regarde la caméra. L'état réel est
	l'attribut « Lampe » du Player (posé par le serveur) : on s'y recale quand le serveur
	l'éteint (cachette, piles), et peu après chaque bascule s'il l'a refusée.

	Piles (attribut « Pile » du Player, PileService) : sans piles elle ne s'allume plus ;
	presque vide (Config.Lampe.Faible), elle grésille ; pendant qu'on change les piles
	(attribut « ChangePiles », InventoryController) elle reste éteinte. Invites « Ramasser »
	des piles (étiquette « PilesInvite ») cachées quand le sac de piles est plein
	(attribut « Piles » = Config.Lampe.Reserve).
]]

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")

local Config = require(ReplicatedStorage.Shared.Config)
local MessageController = require(script.Parent.MessageController)

local FlashlightController = {}

local player = Players.LocalPlayer
local remote: RemoteEvent? = nil
local on = false
local flicker = 1 -- intensité du grésillement (1 = normal)
local lastCharge: number? = nil
local toggles = 0 -- (numéro de la dernière bascule, pour la vérifier ensuite)

local function charge(): number
	local value = player:GetAttribute("Pile")
	return if typeof(value) == "number" then value else Config.Lampe.Max
end

local function spares(): number
	local value = player:GetAttribute("Piles")
	return if typeof(value) == "number" then value else 0
end

local function getAttachment(): Attachment?
	local character = player.Character
	local head = character and character:FindFirstChild("Head")
	local attachment = head and head:FindFirstChild("LampeTorche")
	return if attachment and attachment:IsA("Attachment") then attachment else nil
end

local function apply()
	local attachment = getAttachment()
	local light = attachment and attachment:FindFirstChild("Faisceau")
	if light and light:IsA("SpotLight") then
		light.Enabled = on
	end
end

-- Allume ou éteint (touche F, ou bouton « Lampe » de TouchController).
function FlashlightController.Toggle()
	if player:GetAttribute("ChangePiles") then
		return -- les piles sont en train d'être changées
	end
	if not on and charge() <= 0 then
		MessageController.Note(
			if spares() > 0
				then "Plus de piles dans la lampe : change-les !"
				else "Plus de piles… Il en traîne dans l’internat."
		)
		return
	end
	on = not on
	apply()
	if remote then
		remote:FireServer(on)
	end
	-- Le serveur l'a-t-il suivie ? Sinon (refus, bascule trop rapide), on se recale sur lui.
	toggles += 1
	local mine = toggles
	task.delay(0.8, function()
		local actual = player:GetAttribute("Lampe")
		if mine == toggles and typeof(actual) == "boolean" and actual ~= on then
			on = actual
			apply()
		end
	end)
end

local function onToggle(_: string, state: Enum.UserInputState): Enum.ContextActionResult
	if state == Enum.UserInputState.Begin then
		FlashlightController.Toggle()
	end
	return Enum.ContextActionResult.Sink
end

function FlashlightController.IsOn(): boolean
	return on
end

-- Charge de la lampe, entre 0 et 1.
function FlashlightController.Charge(): number
	return math.clamp(charge() / Config.Lampe.Max, 0, 1)
end

-- Invites des piles qui traînent : on ne les revoit toutes que si leur état change.
local pickable: boolean? = nil

local function refreshPilePrompts()
	local now = player:GetAttribute("Etat") == nil and spares() < Config.Lampe.Reserve
	if now == pickable then
		return
	end
	pickable = now
	for _, prompt in CollectionService:GetTagged("PilesInvite") do
		if prompt:IsA("ProximityPrompt") then
			prompt.Enabled = now
		end
	end
end

local function onCharge()
	local value = charge()
	if value <= 0 and on then
		on = false -- le serveur l'a éteinte
		apply()
		MessageController.Note(
			if spares() > 0
				then "Ta lampe s’est éteinte : change les piles !"
				else "Ta lampe s’est éteinte : plus de piles."
		)
	end
	if lastCharge and value > lastCharge + 5 then
		MessageController.Note("Piles neuves : ta lampe est pleine.")
	end
	lastCharge = value
end

function FlashlightController.Start()
	remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("LampeTorche") :: RemoteEvent
	-- Nouveau personnage : la lampe repart éteinte.
	player.CharacterAdded:Connect(function()
		on = false
	end)

	ContextActionService:BindAction("Lampe", onToggle, false, Enum.KeyCode.F, Enum.KeyCode.ButtonY)

	-- État réel de la lampe, d'après le serveur.
	player:GetAttributeChangedSignal("Lampe"):Connect(function()
		local actual = player:GetAttribute("Lampe")
		if typeof(actual) == "boolean" and actual ~= on then
			on = actual
			apply()
		end
	end)
	player:GetAttributeChangedSignal("Pile"):Connect(onCharge)
	player:GetAttributeChangedSignal("Etat"):Connect(refreshPilePrompts)
	player:GetAttributeChangedSignal("Piles"):Connect(refreshPilePrompts)
	CollectionService:GetInstanceAddedSignal("PilesInvite"):Connect(function(prompt)
		if prompt:IsA("ProximityPrompt") and pickable ~= nil then
			prompt.Enabled = pickable
		end
	end)
	refreshPilePrompts()
	lastCharge = charge()

	-- La lampe suit le regard (un peu à droite et sous les yeux, comme tenue en main).
	local rng = Random.new()
	RunService:BindToRenderStep("ViserLampe", Enum.RenderPriority.Camera.Value + 1, function(dt)
		local attachment = getAttachment()
		local camera = workspace.CurrentCamera
		-- (pas pendant le mode spectateur : la caméra est chez un coéquipier)
		if attachment and camera and camera:GetAttribute("Spectateur") ~= true then
			attachment.WorldCFrame = camera.CFrame * CFrame.new(0.6, -0.5, -0.4)
		end
		-- Presque vide : la lumière grésille et baisse par à-coups (seulement chez soi).
		local light = attachment and attachment:FindFirstChild("Faisceau")
		if light and light:IsA("SpotLight") then
			if light.Enabled ~= on then
				light.Enabled = on -- (lampe reposée par le serveur dans une nouvelle tête)
			end
			local low = FlashlightController.Charge() < Config.Lampe.Faible
			if low and rng:NextNumber() < dt * 6 then
				flicker = if rng:NextNumber() < 0.3 then 0.08 else rng:NextNumber(0.35, 0.8)
			else
				flicker += ((if low then 0.7 else 1) - flicker) * math.min(1, dt * 10)
			end
			local brightness = Config.Flashlight.Brightness * flicker
			if math.abs(light.Brightness - brightness) > 0.01 then
				light.Brightness = brightness
			end
		end
	end)
end

return FlashlightController
