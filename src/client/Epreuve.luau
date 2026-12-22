--[[
	Épreuve d'adresse (QTE) : la jauge à zone verte de Ui/QteView, avec la logique de Shared/Qte.
	Le groupe électrogène (GeneratorController) et la serrure des cages (PrisonController) s'en
	servent ; chaque écran est construit une fois, d'avance, et ressert.

	  local e = Epreuve.new({
	    Name = "Serrure",            nom de l'écran et des actions de touches
	    Settings = Config...,        Tirages, Zones, Vitesses, Pause (Shared/Qte)
	    Text = {...}?,               textes de QteView.build
	    Lines = { ... },             message après chaque réussite
	    Miss = "...",                message après un raté
	    OnPress = fn(réussi),        à chaque essai qui compte
	    OnLeave = fn(),              le joueur abandonne (RETOUR, B, bouton)
	  })
	  e.open(échelle?) ; e.close() ; e.isOpen() ; e.sync(réussis) : le compte du serveur, quand il
	    a refusé un coup. Le serveur ferme l'épreuve réussie ; sans nouvelles de lui, on la
	    recommence plutôt que de rester bloqué dessus (Config : jamais vu en temps normal).
	E, X ou R2 (téléphone : toucher le panneau) pour agir ; prioritaires pendant l'épreuve.
]]

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Qte = require(ReplicatedStorage.Shared.Qte)
local Ui = script.Parent:WaitForChild("Ui")
local Kit = require(Ui.Kit)
local QteView = require(Ui.QteView)
local Scale = require(Ui.Scale)

local Epreuve = {}

export type Options = {
	Name: string,
	Settings: Qte.Settings,
	Text: any?,
	Lines: { string },
	Miss: string,
	OnPress: (boolean) -> (),
	OnLeave: () -> (),
}
export type Epreuve = {
	open: (number?) -> (),
	close: () -> (),
	isOpen: () -> boolean,
	sync: (number) -> (),
}

local SILENCE = 2.5 -- secondes sans réponse du serveur après la dernière réussite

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

function Epreuve.new(o: Options): Epreuve
	local G = o.Settings
	local view = QteView.build(Kit, Players.LocalPlayer:WaitForChild("PlayerGui"), o.Text)
	view.Gui.Name = o.Name
	Scale.attach(view.Gui)
	QteView.setVisible(view, false)

	local state: Qte.State? = nil
	local running: RBXScriptConnection? = nil
	local shake, messageUntil = 0, 0
	local finished: number? = nil -- os.clock de la dernière réussite : le serveur va fermer
	local ACT, LEAVE = o.Name .. "Agir", o.Name .. "Lacher"

	local function close()
		if not state then
			return
		end
		state = nil
		if running then
			running:Disconnect()
			running = nil
		end
		QteView.setVisible(view, false)
		ContextActionService:UnbindAction(ACT)
		ContextActionService:UnbindAction(LEAVE)
	end

	local function leave()
		if state then
			o.OnLeave()
			close()
		end
	end

	-- `hits` : réussites comptées par le serveur.
	local function sync(hits: number)
		local s = state
		if not s then
			return
		end
		finished = nil
		Qte.sync(s, hits)
		QteView.setHits(Kit, view, s.Hits, G.Tirages)
		QteView.setMessage(Kit, view, "Encore un coup…", Kit.Colors.Laiton)
		messageUntil = os.clock() + 1.2
	end

	local function press()
		local s = state
		local result = if s then Qte.press(s) else "Pause"
		if not s or result == "Pause" then
			return
		end
		if result == "Rate" then
			shake = 0.4
			QteView.setMessage(Kit, view, o.Miss, Kit.Colors.SangVif)
			messageUntil = os.clock() + G.Pause
		else
			QteView.setMessage(Kit, view, o.Lines[math.clamp(s.Hits, 1, #o.Lines)], Kit.Colors.Laiton)
			messageUntil = os.clock() + 1.2
		end
		QteView.setHits(Kit, view, s.Hits, G.Tirages)
		if result == "Fini" then
			finished = os.clock()
		end
		o.OnPress(result ~= "Rate")
	end

	local function onAction(name: string, input: Enum.UserInputState): Enum.ContextActionResult
		if input == Enum.UserInputState.Begin then
			if name == ACT then
				press()
			else
				leave()
			end
		end
		return Enum.ContextActionResult.Sink
	end

	local function update(dt: number)
		local s = state
		if not s then
			return
		end
		if finished and os.clock() - finished > SILENCE then
			sync(0)
		end
		Qte.step(s, dt)
		shake = math.max(0, shake - dt)
		QteView.setShake(view, if shake > 0 then math.sin(shake * 70) * 10 * shake / 0.4 else 0)
		QteView.setGauge(Kit, view, s.Needle, s.Zone, s.Width, s.Pause > 0)
		QteView.setInput(Kit, view, inputKind())
		if messageUntil > 0 and os.clock() > messageUntil then
			messageUntil = 0
			QteView.setMessage(Kit, view, "")
		end
	end

	local function open(scale: number?)
		close()
		state = Qte.new(G, if typeof(scale) == "number" then scale else 1, math.floor(os.clock() * 1000))
		shake, messageUntil, finished = 0, 0, nil
		QteView.setInput(Kit, view, inputKind())
		QteView.setHits(Kit, view, 0, G.Tirages)
		QteView.setMessage(Kit, view, "")
		QteView.setVisible(view, true)
		local priority = Enum.ContextActionPriority.High.Value + 20
		ContextActionService:BindActionAtPriority(
			ACT,
			onAction,
			false,
			priority,
			Enum.KeyCode.E,
			Enum.KeyCode.ButtonX,
			Enum.KeyCode.ButtonR2
		)
		ContextActionService:BindActionAtPriority(
			LEAVE,
			onAction,
			false,
			priority,
			Enum.KeyCode.Backspace,
			Enum.KeyCode.ButtonB
		)
		running = RunService.RenderStepped:Connect(update)
	end

	view.Pull.Activated:Connect(press)
	view.Leave.Activated:Connect(leave)
	return {
		open = open,
		close = close,
		isOpen = function()
			return state ~= nil
		end,
		sync = sync,
	}
end

return Epreuve
