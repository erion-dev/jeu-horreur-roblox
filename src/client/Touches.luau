--[[
	Touches d'un écran qui prend la main (épreuve d'adresse, page, bulletin, coffre, cachette).

	Dans Roblox, une invite (ProximityPrompt) affichée garde sa touche pour elle : tant que
	« Crocheter » est à l'écran, E n'arrive à AUCUNE action de ContextActionService, même
	prioritaire (choix de Roblox). L'aiguille de la serrure ne s'arrêtait donc jamais.
	Règle : un écran qui se sert d'une touche d'invite (E, X à la manette) passe par ici, jamais
	directement par ContextActionService.

	  Touches.bind(nom, priorité, fn(entrée) → (), touches...)
	    Les invites s'effacent tant qu'un écran est ouvert, et fn est appelée à chaque appui.
	    Par sécurité, les touches sont aussi écoutées par UserInputService, que les invites ne
	    bloquent pas : un appui compte une seule fois, par l'un ou par l'autre.
	  Touches.unbind(nom)
	  Touches.quiet(nom, vrai / faux) : efface les invites, sans prendre de touche (cinématique)
]]

local ContextActionService = game:GetService("ContextActionService")
local ProximityPromptService = game:GetService("ProximityPromptService")
local UserInputService = game:GetService("UserInputService")

local Touches = {}

local BACK = 0.25 -- s avant le retour des invites : l'appui qui ferme l'écran n'en relance pas une
local SAME = 0.05 -- s : le même appui, reçu par les deux chemins

-- Since : os.clock de l'ouverture (l'appui qui a ouvert l'écran ne s'en sert pas aussi).
type Screen = { Name: string, Priority: number, Fn: (InputObject) -> (), Keys: { any }, Since: number }

local screens: { Screen } = {} -- le plus prioritaire (puis le plus récent) d'abord
local quiet: { [string]: boolean } = {}
local token = 0
local lastKey: Enum.KeyCode? = nil
local lastAt = -math.huge
local listening = false

local function refresh()
	token += 1
	if next(quiet) then
		ProximityPromptService.Enabled = false
		return
	end
	local mine = token
	task.delay(BACK, function()
		if mine == token then
			ProximityPromptService.Enabled = true
		end
	end)
end

function Touches.quiet(name: string, on: boolean)
	if (quiet[name] ~= nil) == on then
		return
	end
	quiet[name] = if on then true else nil :: any
	refresh()
end

-- Un appui : une seule fois, même s'il arrive par les deux chemins.
local function pressed(screen: Screen, input: InputObject)
	if input.UserInputType ~= Enum.UserInputType.MouseButton1 then
		local key = input.KeyCode
		if key == lastKey and os.clock() - lastAt < SAME then
			return
		end
		lastKey, lastAt = key, os.clock()
	end
	screen.Fn(input)
end

local function listen()
	if listening then
		return
	end
	listening = true
	UserInputService.InputBegan:Connect(function(input: InputObject)
		if #screens == 0 or UserInputService:GetFocusedTextBox() then
			return
		end
		for _, screen in screens do
			if table.find(screen.Keys, input.KeyCode) then
				if os.clock() - screen.Since > SAME then
					pressed(screen, input)
				end
				return
			end
		end
	end)
end

function Touches.unbind(name: string)
	for i, screen in screens do
		if screen.Name == name then
			table.remove(screens, i)
			ContextActionService:UnbindAction(name)
			break
		end
	end
	Touches.quiet(name, false)
end

function Touches.bind(name: string, priority: number, fn: (InputObject) -> (), ...: any)
	listen()
	for i, screen in screens do
		if screen.Name == name then
			table.remove(screens, i)
			break
		end
	end
	local screen: Screen = { Name = name, Priority = priority, Fn = fn, Keys = { ... }, Since = os.clock() }
	local at = 1
	while screens[at] and screens[at].Priority > priority do
		at += 1
	end
	table.insert(screens, at, screen)
	Touches.quiet(name, true)
	ContextActionService:BindActionAtPriority(
		name,
		function(_: string, state: Enum.UserInputState, input: InputObject): Enum.ContextActionResult
			if state == Enum.UserInputState.Begin then
				pressed(screen, input)
			end
			return Enum.ContextActionResult.Sink
		end,
		false,
		priority,
		...
	)
end

return Touches
