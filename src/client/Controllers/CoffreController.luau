--[[
	Coffre du directeur chez le joueur (serveur : CoffreService ; vue : Ui/CoffreView).
	  - Le cadran (Remotes.Coffre « Cadran ») : chiffres 0 à 9, flèches ou croix de la manette,
	    boutons au téléphone ; E / X / OUVRIR essaie le code. On peut toujours marcher : à plus
	    de Config.Coffre.Distance du coffre, caché ou pris, il se referme.
	  - Les roues partent des chiffres déjà notés par l'équipe (attribut CoffreCode).
	  - Notes : chiffre noté par un coéquipier, coffre ouvert, médaille prise.
]]

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local UserInputService = game:GetService("UserInputService")

local Coffre = require(ReplicatedStorage.Shared.Coffre)
local Config = require(ReplicatedStorage.Shared.Config)
local Son = require(ReplicatedStorage.Shared.Son)
local Ui = script.Parent.Parent:WaitForChild("Ui")
local Etiquettes = require(script.Parent.Parent:WaitForChild("Etiquettes"))
local CoffreView = require(Ui.CoffreView)
local Kit = require(Ui.Kit)
local Scale = require(Ui.Scale)
local MessageController = require(script.Parent.MessageController)

local CoffreController = {}

local K = Config.Coffre
local C = Kit.Colors
local WHEELS = #Coffre.Rangs
local HELP = "Trois chiffres, tracés à la craie quelque part dans l’internat."

local player = Players.LocalPlayer
local remote: RemoteEvent
local view: any
local digits = { 0, 0, 0 }
local selected = 1
local place: Vector3? = nil -- le coffre, tant que le cadran est ouvert
local running: RBXScriptConnection? = nil
local shake = 0
local readyAt = 0 -- fin du délai après un essai
local digitKeys: { [string]: number } = {} -- nom de la touche → chiffre

for i, name in { "Zero", "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine" } do
	digitKeys[name] = i - 1
	digitKeys["Keypad" .. name] = i - 1
end

local function known(): { [number]: number }
	return Coffre.known(workspace:GetAttribute("CoffreCode"))
end

local function draw()
	CoffreView.setWheels(Kit, view, digits, selected, known())
end

local function click()
	Son.play("CoffreCran", SoundService, Config.Sons.CoffreCran, nil, 0.94 + math.random() * 0.12)
end

local function turn(wheel: number, step: number)
	selected = wheel
	digits[wheel] = (digits[wheel] + step) % 10
	click()
	draw()
end

local function close()
	if not place then
		return
	end
	place = nil
	if running then
		running:Disconnect()
		running = nil
	end
	view.Gui.Enabled = false
	ContextActionService:UnbindAction("CoffreAgir")
end

local function try()
	if os.clock() < readyAt then
		return
	end
	readyAt = os.clock() + K.Delai + 0.1
	remote:FireServer("Essai", Coffre.value(digits))
end

local function onAction(_: string, state: Enum.UserInputState, input: InputObject): Enum.ContextActionResult
	if state ~= Enum.UserInputState.Begin then
		return Enum.ContextActionResult.Sink
	end
	local key = input.KeyCode
	local KC = Enum.KeyCode
	local digit = digitKeys[key.Name]
	if digit then
		digits[selected] = digit
		selected = math.min(selected + 1, WHEELS)
		click()
		draw()
	elseif key == KC.Left or key == KC.DPadLeft then
		selected = (selected - 2) % WHEELS + 1
		draw()
	elseif key == KC.Right or key == KC.DPadRight then
		selected = selected % WHEELS + 1
		draw()
	elseif key == KC.Up or key == KC.DPadUp then
		turn(selected, 1)
	elseif key == KC.Down or key == KC.DPadDown then
		turn(selected, -1)
	elseif key == KC.E or key == KC.Return or key == KC.KeypadEnter or key == KC.ButtonX then
		try()
	else
		close()
	end
	return Enum.ContextActionResult.Sink
end

local function inputKind(): string
	local last = UserInputService:GetLastInputType()
	if last == Enum.UserInputType.Touch then
		return "Tactile"
	end
	return if string.find(last.Name, "Gamepad") then "Manette" else "Clavier"
end

local function update(dt: number)
	local at = place
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if
		not at
		or not root
		or not root:IsA("BasePart")
		or (root.Position - at).Magnitude > K.Distance
		or player:GetAttribute("Etat") ~= nil
		or player:GetAttribute("Cache")
	then
		close()
		return
	end
	CoffreView.setInput(Kit, view, inputKind())
	if shake > 0 then
		shake = math.max(0, shake - dt)
		CoffreView.setShake(view, math.sin(shake * 70) * 10 * shake / 0.4)
	end
end

local function open(at: Vector3)
	close()
	place = at
	selected = 1
	for i, digit in known() do
		digits[i] = digit
	end
	-- La première roue dont on ne connaît pas le chiffre.
	local found = known()
	for i = WHEELS, 1, -1 do
		if not found[i] then
			selected = i
		end
	end
	shake = 0
	CoffreView.setShake(view, 0)
	CoffreView.setInput(Kit, view, inputKind())
	CoffreView.setMessage(Kit, view, HELP)
	draw()
	view.Gui.Enabled = true
	local keys: { any } = {}
	for name in digitKeys do
		table.insert(keys, (Enum.KeyCode :: any)[name])
	end
	for _, name in
		{
			"Left",
			"Right",
			"Up",
			"Down",
			"E",
			"Return",
			"KeypadEnter",
			"Backspace",
			"DPadLeft",
			"DPadRight",
			"DPadUp",
			"DPadDown",
			"ButtonX",
			"ButtonB",
		}
	do
		table.insert(keys, (Enum.KeyCode :: any)[name])
	end
	local priority = Enum.ContextActionPriority.High.Value + 20
	ContextActionService:BindActionAtPriority("CoffreAgir", onAction, false, priority, table.unpack(keys))
	running = RunService.RenderStepped:Connect(update)
end

local function onEvent(action: string, a: any, rank: any, digit: any)
	if action == "Cadran" then
		open(a)
	elseif action == "Rate" then
		shake = 0.4
		CoffreView.setMessage(Kit, view, "Ça grince… Ce n’est pas le bon code.", C.SangVif)
	elseif action == "Chiffre" then
		local who = if a == player then "Tu as noté" else `{a.DisplayName} a noté`
		MessageController.Note(`{who} un chiffre du coffre : {Coffre.Rangs[rank]} — {digit}.`, C.Laiton)
		if place then
			draw()
		end
	elseif action == "Ouvert" then
		close()
		if player:GetAttribute("Etat") ~= "Attente" then
			MessageController.Note(
				"Le coffre du directeur est ouvert ! Il y a un double de la clé du cadenas.",
				C.Laiton
			)
		end
	elseif action == "Medaille" then
		MessageController.Note("La médaille du directeur : Moui te lâchera, une seule fois.", C.Laiton)
	end
end

-- Invites : pas dans une cachette ni en cage.
local function watchPrompts()
	local prompts: { [ProximityPrompt]: string } = {}
	local function refresh()
		local free = player:GetAttribute("Etat") == nil and player:GetAttribute("Cache") == nil
		local medal = player:GetAttribute("Medaille") == true
		for prompt, tag in prompts do
			if tag == "MedailleInvite" then
				prompt:SetAttribute("Bloque", medal)
				prompt.ActionText = if medal then "Tu en as déjà une" else "Prendre"
			end
			if tag ~= "CoffreInvite" then -- (celle du coffre est fermée par le serveur)
				prompt.Enabled = free
			end
		end
	end
	for _, tag in { "CoffreInvite", "ChiffreInvite", "MedailleInvite" } do
		Etiquettes.watch(tag, function(instance)
			if instance:IsA("ProximityPrompt") then
				prompts[instance] = tag
				refresh()
			end
		end, function(instance)
			prompts[instance :: ProximityPrompt] = nil
		end)
	end
	for _, name in { "Etat", "Cache", "Medaille" } do
		player:GetAttributeChangedSignal(name):Connect(refresh)
	end
end

function CoffreController.IsOpen(): boolean
	return place ~= nil
end

function CoffreController.Start()
	if not K.Actif then
		return
	end
	view = CoffreView.build(Kit, player:WaitForChild("PlayerGui"))
	Scale.attach(view.Gui)
	for i, wheel in view.Wheels do
		wheel.Up.Activated:Connect(function()
			turn(i, 1)
		end)
		wheel.Down.Activated:Connect(function()
			turn(i, -1)
		end)
		wheel.Pick.Activated:Connect(function()
			turn(i, 1)
		end)
	end
	view.Try.Activated:Connect(try)
	view.Leave.Activated:Connect(close)
	remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Coffre") :: RemoteEvent
	remote.OnClientEvent:Connect(onEvent)
	watchPrompts()
end

return CoffreController
