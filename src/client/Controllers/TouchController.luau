--[[
	Boutons tactiles (vue Ui/TouchView, maquette Figma « Mobile — exploration ») : des
	ronds d'encre en arc autour du bouton de saut de Roblox, pleins quand l'action est en
	cours.
	  - dans l'internat : COURIR (maintenu), ACCROUPI, LAMPE, LANCER avec un réveil en main, JET
	    avec un extincteur, et
	    PILES quand on peut changer les piles, SIGNAL à plusieurs (anneau extérieur) ;
	  - dans une cachette : SOUFFLE (maintenu), SORTIR.
	Visibles seulement quand on joue au doigt (dernière entrée tactile). Le clavier et la
	manette passent toujours par ContextActionService dans chaque contrôleur.
]]

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Ui = script.Parent.Parent:WaitForChild("Ui")
local Kit = require(Ui.Kit)
local TouchView = require(Ui.TouchView)
local ExtincteurController = require(script.Parent.ExtincteurController)
local FlashlightController = require(script.Parent.FlashlightController)
local HideController = require(script.Parent.HideController)
local InventoryController = require(script.Parent.InventoryController)
local MovementController = require(script.Parent.MovementController)
local ReveilController = require(script.Parent.ReveilController)
local SignalController = require(script.Parent.SignalController)

local TouchController = {}

local player = Players.LocalPlayer
local MOVE = { "Courir", "Accroupi", "Lampe" }
local HIDE = { "Souffle", "Sortir" }
local NONE = {}

local view: any
local touching = false
local sprintHeld = false
local breathHeld = false
local placedKey = ""

-- Appuyer sur un bouton (onEnd : quand on relâche, pour les actions maintenues).
local function bind(button: TextButton, onBegin: () -> (), onEnd: (() -> ())?)
	button.InputBegan:Connect(function(input: InputObject)
		local kind = input.UserInputType
		if kind ~= Enum.UserInputType.Touch and kind ~= Enum.UserInputType.MouseButton1 then
			return
		end
		onBegin()
		if onEnd then
			local conn: RBXScriptConnection
			conn = input:GetPropertyChangedSignal("UserInputState"):Connect(function()
				local s = input.UserInputState
				if s == Enum.UserInputState.End or s == Enum.UserInputState.Cancel then
					conn:Disconnect()
					onEnd()
				end
			end)
		end
	end)
end

-- Centre et taille du bouton de saut (ou ceux que Roblox lui donne par défaut).
local function jumpButton(): (Vector2, number)
	local gui = player:FindFirstChild("PlayerGui")
	local touchGui = gui and gui:FindFirstChild("TouchGui")
	local frame = touchGui and touchGui:FindFirstChild("TouchControlFrame")
	local jump = frame and frame:FindFirstChild("JumpButton")
	if jump and jump:IsA("GuiObject") and jump.AbsoluteSize.X > 0 then
		local inset = if (touchGui :: ScreenGui).IgnoreGuiInset then Vector2.zero else GuiService:GetGuiInset()
		return jump.AbsolutePosition + jump.AbsoluteSize / 2 + Vector2.new(0, inset.Y), jump.AbsoluteSize.X
	end
	local camera = workspace.CurrentCamera
	local screen = if camera then camera.ViewportSize else Vector2.new(844, 390)
	local small = math.min(screen.X, screen.Y) <= 500
	local size = if small then 70 else 120
	local corner = if small then Vector2.new(95, 90) else Vector2.new(170, 210)
	return screen - corner + Vector2.new(size, size) / 2, size
end

local function alive(): boolean
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil and humanoid.Health > 0
end

local function update()
	local names = NONE
	if touching and alive() and player:GetAttribute("Etat") ~= "Emporte" then
		if HideController.IsHidden() then
			names = HIDE
		else
			names = table.clone(MOVE)
			if ReveilController.CanThrow() then
				table.insert(names, "Lancer")
			elseif ExtincteurController.CanSpray() then
				table.insert(names, "Vaporiser")
			end
			if InventoryController.CanChange() then
				table.insert(names, "Piles")
			end
			if SignalController.CanSignal() then
				table.insert(names, "Signal")
			end
		end
	end
	local center, size = jumpButton()
	local key = `{table.concat(names, ",")}|{math.round(center.X)},{math.round(center.Y)}|{size}`
	if key ~= placedKey then
		placedKey = key
		TouchView.place(view, center, size, names)
	end
	local B = view.Buttons
	TouchView.setActive(Kit, B.Courir, sprintHeld or MovementController.IsSprinting())
	TouchView.setActive(Kit, B.Accroupi, MovementController.IsCrouching())
	TouchView.setActive(Kit, B.Lampe, FlashlightController.IsOn())
	TouchView.setActive(Kit, B.Souffle, breathHeld)
	TouchView.setActive(Kit, B.Sortir, false)
	TouchView.setActive(Kit, B.Lancer, false)
	TouchView.setActive(Kit, B.Vaporiser, false)
	TouchView.setActive(Kit, B.Piles, false)
	TouchView.setActive(Kit, B.Signal, false)
end

local function onInputType(kind: Enum.UserInputType)
	if kind == Enum.UserInputType.Touch then
		touching = true
	elseif
		kind == Enum.UserInputType.Keyboard
		or kind == Enum.UserInputType.MouseMovement
		or string.find(kind.Name, "Gamepad")
	then
		touching = false
	end
end

function TouchController.Start()
	if not UserInputService.TouchEnabled then
		return
	end
	view = TouchView.build(Kit, player:WaitForChild("PlayerGui"))
	local B = {
		Courir = TouchView.button(Kit, view, "Courir", "COURIR"),
		Accroupi = TouchView.button(Kit, view, "Accroupi", "ACCROUPI"),
		Lampe = TouchView.button(Kit, view, "Lampe", "LAMPE"),
		Souffle = TouchView.button(Kit, view, "Souffle", "SOUFFLE"),
		Sortir = TouchView.button(Kit, view, "Sortir", "SORTIR"),
		Lancer = TouchView.button(Kit, view, "Lancer", "LANCER"),
		Vaporiser = TouchView.button(Kit, view, "Vaporiser", "JET"),
		Piles = TouchView.button(Kit, view, "Piles", "PILES"),
		Signal = TouchView.button(Kit, view, "Signal", "SIGNAL"),
	}
	bind(B.Courir, function()
		sprintHeld = true
		MovementController.SetSprint(true)
	end, function()
		sprintHeld = false
		MovementController.SetSprint(false)
	end)
	bind(B.Accroupi, MovementController.ToggleCrouch)
	bind(B.Lampe, FlashlightController.Toggle)
	bind(B.Souffle, function()
		breathHeld = true
		HideController.SetHolding(true)
	end, function()
		breathHeld = false
		HideController.SetHolding(false)
	end)
	bind(B.Sortir, HideController.Exit)
	bind(B.Lancer, ReveilController.Throw)
	bind(B.Vaporiser, ExtincteurController.Spray)
	bind(B.Piles, InventoryController.Change)
	bind(B.Signal, SignalController.Signal)

	touching = not UserInputService.KeyboardEnabled or UserInputService:GetLastInputType() == Enum.UserInputType.Touch
	UserInputService.LastInputTypeChanged:Connect(onInputType)
	RunService.RenderStepped:Connect(update)
end

return TouchController
