--[[
	Invites d'interaction dessinées par le jeu (vue Ui/PromptView) : les ProximityPrompt
	sont en style Custom (posé par les services du serveur), Roblox n'affiche donc rien.
	  - le panneau apparaît sur l'objet (anneau + touche, nom de l'objet, action) ;
	  - l'anneau se remplit pendant qu'on maintient la touche (HoldDuration) ;
	  - sur écran tactile, on touche le panneau (et on garde le doigt dessus pour maintenir) ;
	  - en rouge si l'invite a l'attribut local « Bloque » (cadenas sans la clé).
	Les autres contrôleurs décident déjà quelles invites sont actives (Enabled).

	Les panneaux resservent (une réserve de quelques-uns, prête au démarrage) : en marchant dans
	un couloir, des dizaines d'invites se montrent et se cachent.
]]

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Ui = script.Parent.Parent:WaitForChild("Ui")
local Fade = require(Ui.Fade)
local Kit = require(Ui.Kit)
local PromptView = require(Ui.PromptView)
local Scale = require(Ui.Scale)

local PromptController = {}

local player = Players.LocalPlayer

type State = {
	View: any,
	Group: Fade.Group,
	Input: Enum.ProximityPromptInputType,
	Holding: boolean,
	Start: number,
	Progress: number,
	Drawn: number?, -- progression déjà dessinée
	FlashUntil: number,
	Conns: { RBXScriptConnection },
}

local shown: { [ProximityPrompt]: State } = {}
local READY = 3 -- panneaux prêts dès le début
local SPARES = 8 -- panneaux gardés en réserve au plus
local reserve: { State } = {}

-- Un panneau neuf, caché.
local function newState(): State
	local view = PromptView.build(Kit, nil)
	view.Gui.Enabled = false
	view.Gui.Parent = player:WaitForChild("PlayerGui")
	return {
		View = view,
		Group = Fade.group(view.Parts, 0),
		Input = Enum.ProximityPromptInputType.Keyboard,
		Holding = false,
		Start = 0,
		Progress = 0,
		FlashUntil = 0,
		Conns = {},
	}
end

local function release(state: State)
	local gui = state.View.Gui
	gui.Enabled = false
	gui.Adornee = nil
	if #reserve < SPARES then
		table.insert(reserve, state)
	else
		gui:Destroy()
	end
end

-- Ce qu'on affiche dans l'anneau : la lettre au clavier, l'image à la manette, un point
-- sur écran tactile.
local function keyFor(prompt: ProximityPrompt, input: Enum.ProximityPromptInputType): (string, string?, boolean)
	if input == Enum.ProximityPromptInputType.Touch then
		return "", nil, true
	elseif input == Enum.ProximityPromptInputType.Gamepad then
		local ok, image = pcall(function()
			return UserInputService:GetImageForKeyCode(prompt.GamepadKeyCode)
		end)
		if ok and typeof(image) == "string" and image ~= "" then
			return "", image, false
		end
		return (string.gsub(prompt.GamepadKeyCode.Name, "Button", "")), nil, false
	end
	local ok, text = pcall(function()
		return UserInputService:GetStringForKeyCode(prompt.KeyboardKeyCode)
	end)
	if not ok or typeof(text) ~= "string" or text == "" then
		text = prompt.KeyboardKeyCode.Name
	end
	return string.upper(text), nil, false
end

local function refresh(prompt: ProximityPrompt, state: State)
	local key, image, touch = keyFor(prompt, state.Input)
	PromptView.set(
		Kit,
		state.View,
		prompt.ObjectText,
		prompt.ActionText,
		key,
		image,
		touch,
		prompt:GetAttribute("Bloque") == true
	)
end

local function destroy(prompt: ProximityPrompt, instant: boolean)
	local state = shown[prompt]
	if not state then
		return
	end
	shown[prompt] = nil
	for _, conn in state.Conns do
		conn:Disconnect()
	end
	table.clear(state.Conns)
	if instant then
		Fade.set(state.Group, 0)
		release(state)
	else
		Fade.to(state.Group, 0, 0.12, function()
			release(state)
		end)
	end
end

local function onShown(prompt: ProximityPrompt, input: Enum.ProximityPromptInputType)
	if prompt.Style ~= Enum.ProximityPromptStyle.Custom then
		return -- Roblox dessine déjà les invites de style Default
	end
	destroy(prompt, true)
	local state = table.remove(reserve) or newState()
	local view = state.View
	-- Le panneau garde ses proportions : taille et échelle suivent la hauteur de l'écran.
	local scale = Scale.get()
	view.Gui.Size = UDim2.fromOffset(PromptView.Width * scale, PromptView.Height * scale)
	local echelle = view.Gui:FindFirstChild("Echelle") :: UIScale
	echelle.Scale = scale
	view.Gui.Adornee = prompt.Parent
	state.Input = input
	state.Holding = false
	state.Progress = 0
	state.FlashUntil = 0
	shown[prompt] = state
	refresh(prompt, state)
	PromptView.setProgress(Kit, view, 0)
	state.Drawn = 0

	local function update()
		refresh(prompt, state)
	end
	table.insert(state.Conns, prompt:GetAttributeChangedSignal("Bloque"):Connect(update))
	table.insert(state.Conns, prompt:GetPropertyChangedSignal("ActionText"):Connect(update))
	table.insert(state.Conns, prompt:GetPropertyChangedSignal("ObjectText"):Connect(update))
	table.insert(
		state.Conns,
		prompt.PromptButtonHoldBegan:Connect(function()
			state.Holding = true
			state.Start = os.clock()
		end)
	)
	table.insert(
		state.Conns,
		prompt.PromptButtonHoldEnded:Connect(function()
			state.Holding = false
		end)
	)
	table.insert(
		state.Conns,
		prompt.Triggered:Connect(function()
			state.Holding = false
			state.Progress = 1
			state.FlashUntil = os.clock() + 0.25
			view.Pop.Scale = 1.08
			TweenService:Create(view.Pop, TweenInfo.new(0.2), { Scale = 1 }):Play()
		end)
	)
	-- Toucher (ou cliquer) le panneau : comme maintenir la touche.
	table.insert(
		state.Conns,
		view.Button.InputBegan:Connect(function(inputObject: InputObject)
			local kind = inputObject.UserInputType
			if kind ~= Enum.UserInputType.Touch and kind ~= Enum.UserInputType.MouseButton1 then
				return
			end
			if kind == Enum.UserInputType.MouseButton1 and not prompt.ClickablePrompt then
				return
			end
			prompt:InputHoldBegin()
			local conn: RBXScriptConnection
			conn = inputObject:GetPropertyChangedSignal("UserInputState"):Connect(function()
				local s = inputObject.UserInputState
				if s == Enum.UserInputState.End or s == Enum.UserInputState.Cancel then
					conn:Disconnect()
					prompt:InputHoldEnd()
				end
			end)
			table.insert(state.Conns, conn)
		end)
	)

	view.Gui.Enabled = true
	view.Pop.Scale = 0.92
	TweenService:Create(view.Pop, TweenInfo.new(0.15, Enum.EasingStyle.Quad), { Scale = 1 }):Play()
	Fade.to(state.Group, 1, 0.15)
end

local function step(dt: number)
	local now = os.clock()
	for prompt, state in shown do
		if not prompt.Parent then
			destroy(prompt, true) -- objet ramassé, invite supprimée
			continue
		end
		if state.Holding and prompt.HoldDuration > 0 then
			state.Progress = math.clamp((now - state.Start) / prompt.HoldDuration, 0, 1)
		elseif now > state.FlashUntil then
			state.Progress = math.max(0, state.Progress - dt * 4)
		end
		if state.Progress ~= state.Drawn then
			state.Drawn = state.Progress
			PromptView.setProgress(Kit, state.View, state.Progress)
		end
	end
end

function PromptController.Start()
	task.spawn(function()
		for _ = 1, READY do
			task.wait(0.3)
			table.insert(reserve, newState())
		end
	end)
	ProximityPromptService.PromptShown:Connect(onShown)
	ProximityPromptService.PromptHidden:Connect(function(prompt)
		destroy(prompt, false)
	end)
	RunService.RenderStepped:Connect(step)
end

return PromptController
