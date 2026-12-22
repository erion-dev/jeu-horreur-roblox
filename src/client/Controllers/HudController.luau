--[[
	HUD en jeu (vue Ui/HudView, maquettes Figma « UI v2 — Registre ») :
	  - le point de visée, entouré d'un petit cercle devant un objet utilisable ;
	  - en bas au centre, « le corps » : la jauge (endurance ; souffle dans une cachette),
	    le bruit (5 barres : Silence, Discret, Marche, Course ; Respiration et Halètement
	    dans une cachette) et le rappel des touches en touches dessinées ;
	  - l'alerte « RETIENS TON SOUFFLE » d'une cachette (texte donné par HideController).
	Tout s'efface quand on est emporté, en cage ou dehors.
	Désactive aussi l'interface de Roblox inutile ici (liste des joueurs, sac, vie, emotes).
]]

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Noise = require(ReplicatedStorage.Shared.Noise)
local Ui = script.Parent.Parent:WaitForChild("Ui")
local HudView = require(Ui.HudView)
local Kit = require(Ui.Kit)
local Scale = require(Ui.Scale)
local FlashlightController = require(script.Parent.FlashlightController)
local HideController = require(script.Parent.HideController)
local MovementController = require(script.Parent.MovementController)
local SignalController = require(script.Parent.SignalController)

local HudController = {}

local player = Players.LocalPlayer
local C = Kit.Colors
local HINT_TIME = 12 -- secondes d'affichage du rappel des touches
local FULL_FADE_DELAY = 1.2 -- la jauge pleine s'efface après ce délai
local NOISE_HOLD = 0.12 -- un niveau de bruit doit durer ce temps pour s'afficher
local LIT = { [0] = 0, [1] = 1, [2] = 3, [3] = 5 } -- barres allumées par niveau de bruit

-- Avec un réveil en main, une touche de plus (ReveilController).
local CLOCK_HINT = { Clavier = { "CLIC", "Lancer le réveil" }, Manette = { "R2", "Lancer le réveil" } }

local SPRAY_HINT = { Clavier = { "CLIC", "Vaporiser" }, Manette = { "R2", "Vaporiser" } }

local SIGNAL_HINT = { Clavier = { "G", "Montrer à l’équipe" }, Manette = { "CROIX ‹", "Montrer à l’équipe" } }

local HINTS = {
	Clavier = {
		move = { { "MAJ", "Courir" }, { "C", "S’accroupir" }, { "F", "Lampe torche" } },
		hide = { { "E", "Sortir" }, { "ESPACE", "Retenir son souffle (maintenu)" } },
	},
	Manette = {
		move = { { "L3", "Courir" }, { "B", "S’accroupir" }, { "Y", "Lampe torche" } },
		hide = { { "X", "Sortir" }, { "A", "Retenir son souffle (maintenu)" } },
	},
	-- Sur écran tactile, les boutons portent déjà leur nom (TouchController).
	Tactile = { move = {}, hide = {} },
}

local view: any
local prompts: { [ProximityPrompt]: boolean } = {}
local target = 0
local gaugeAlpha = 0
local noiseAlpha = 1
local batteryAlpha = 0
local hintsAlpha = 0
local hintUntil = 0
local fullFor = 0
local shownLevel = 0
local pendingLevel = 0
local pendingFor = 0
local lastKind = ""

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

local function currentNoise(): number
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return 0
	end
	local v = root.AssemblyLinearVelocity
	return Noise.fromSpeed(Vector3.new(v.X, 0, v.Z).Magnitude, Config)
end

local function approach(value: number, goal: number, speed: number, dt: number): number
	return value + (goal - value) * math.min(1, dt * speed)
end

local function update(dt: number)
	local etat = player:GetAttribute("Etat")
	local hidden = HideController.IsHidden()
	local free = etat == nil

	-- Point de visée.
	for prompt in prompts do
		if not prompt.Parent then
			prompts[prompt] = nil -- invite supprimée sans avoir été cachée
		end
	end
	target = approach(target, if next(prompts) then 1 else 0, 14, dt)
	local camera = workspace.CurrentCamera
	local spectating = camera ~= nil and camera:GetAttribute("Spectateur") == true -- SpectateController
	HudView.setTarget(view, target, not hidden and etat ~= "Emporte" and not spectating)

	-- Jauge : souffle dans une cachette, sinon endurance (effacée quand elle reste pleine).
	if hidden then
		local B = Config.Cachette
		local mode = player:GetAttribute("Respiration")
		local value = player:GetAttribute("Souffle")
		local ratio = if typeof(value) == "number" then math.clamp(value / B.BreathMax, 0, 1) else 1
		local recover = B.BreathRecover / B.BreathMax
		local color = if mode == "Halete" then C.Sang elseif mode == "Retient" then C.Os else C.Souffle
		local state, stateColor = "", C.OsPale
		if mode == "Retient" then
			state, stateColor = "RETENU", C.Os
		elseif mode == "Halete" then
			state, stateColor = "TU HALÈTES", C.Sang
		end
		gaugeAlpha = approach(gaugeAlpha, 1, 8, dt)
		local tick = if mode ~= "Retient" and ratio < recover then recover else nil
		HudView.setGauge(Kit, view, "SOUFFLE", ratio, color, state, stateColor, tick, gaugeAlpha)
	else
		local ratio, exhausted = MovementController.GetStamina()
		if ratio >= 1 and not MovementController.IsSprinting() then
			fullFor += dt
		else
			fullFor = 0
		end
		local goal = if free and fullFor <= FULL_FADE_DELAY then 1 else 0
		gaugeAlpha = approach(gaugeAlpha, goal, 5, dt)
		local S = Config.Stamina
		HudView.setGauge(
			Kit,
			view,
			"ENDURANCE",
			ratio,
			if exhausted then C.Sang else C.Os,
			if exhausted then "À BOUT DE SOUFFLE" else "",
			C.Sang,
			if exhausted then S.Recover / S.Max else nil,
			gaugeAlpha
		)
	end

	-- Bruit : un niveau ne s'affiche que s'il dure un peu (pas de clignotement).
	noiseAlpha = approach(noiseAlpha, if free then 1 else 0, 5, dt)
	if hidden then
		local mode = player:GetAttribute("Respiration")
		if mode == "Retient" then
			HudView.setNoise(Kit, view, 0, "SILENCE", false, noiseAlpha)
		elseif mode == "Halete" then
			HudView.setNoise(Kit, view, 4, "HALÈTEMENT", true, noiseAlpha)
		else
			HudView.setNoise(Kit, view, 1, "RESPIRATION", false, noiseAlpha)
		end
	else
		local level = currentNoise()
		if level ~= pendingLevel then
			pendingLevel = level
			pendingFor = 0
		else
			pendingFor += dt
		end
		if pendingFor >= NOISE_HOLD then
			shownLevel = pendingLevel
		end
		HudView.setNoise(Kit, view, LIT[shownLevel], string.upper(Noise.Names[shownLevel]), shownLevel == 3, noiseAlpha)
	end

	-- Pile de la lampe torche.
	batteryAlpha = approach(batteryAlpha, if free and not hidden then 1 else 0, 5, dt)
	HudView.setBattery(Kit, view, FlashlightController.Charge(), FlashlightController.IsOn(), batteryAlpha)

	-- Rappel des touches : 12 s après l'apparition, et tant qu'on est caché.
	local kind = inputKind()
	if kind ~= lastKind then
		lastKind = kind
		hintUntil = os.clock() + HINT_TIME
	end
	local context = if hidden then "hide" else "move"
	local list = HINTS[kind][context]
	local key = kind .. context
	local clock = CLOCK_HINT[kind]
	if not hidden and clock and player:GetAttribute("ReveilEnMain") then
		list = table.clone(list)
		table.insert(list, clock)
		key ..= "+reveil"
	elseif not hidden and SPRAY_HINT[kind] and player:GetAttribute("ExtincteurEnMain") then
		list = table.clone(list)
		table.insert(list, SPRAY_HINT[kind])
		key ..= "+extincteur"
	end
	if not hidden and SIGNAL_HINT[kind] and SignalController.CanSignal() then
		list = table.clone(list)
		table.insert(list, SIGNAL_HINT[kind])
		key ..= "+signal"
	end
	HudView.setHints(Kit, view, key, list)
	local hintGoal = if not free then 0 elseif hidden then 0.9 elseif os.clock() < hintUntil then 1 else 0
	hintsAlpha = approach(hintsAlpha, hintGoal, if hintGoal > hintsAlpha then 6 else 1.5, dt)
	HudView.setHintsAlpha(Kit, view, hintsAlpha, gaugeAlpha)

	-- Alerte de cachette.
	local text, alpha = HideController.Warning()
	HudView.setWarning(Kit, view, text, alpha)
end

function HudController.Start()
	-- L'équipe remplace la liste des joueurs ; pas d'outils, pas de dégâts, pas d'emotes.
	for _, kind in
		{ Enum.CoreGuiType.PlayerList, Enum.CoreGuiType.Backpack, Enum.CoreGuiType.Health, Enum.CoreGuiType.EmotesMenu }
	do
		pcall(function()
			StarterGui:SetCoreGuiEnabled(kind, false)
		end)
	end

	view = HudView.build(Kit, player:WaitForChild("PlayerGui"))
	Scale.attach(view.Gui)

	ProximityPromptService.PromptShown:Connect(function(prompt)
		prompts[prompt] = true
	end)
	ProximityPromptService.PromptHidden:Connect(function(prompt)
		prompts[prompt] = nil
	end)
	player.CharacterAdded:Connect(function()
		hintUntil = os.clock() + HINT_TIME
	end)
	-- Un réveil ou un extincteur en main : le rappel des touches revient (« Lancer le réveil »).
	for _, name in { "ReveilEnMain", "ExtincteurEnMain" } do
		player:GetAttributeChangedSignal(name):Connect(function()
			if player:GetAttribute(name) then
				hintUntil = os.clock() + HINT_TIME
			end
		end)
	end
	hintUntil = os.clock() + HINT_TIME

	RunService.RenderStepped:Connect(update)
end

return HudController
