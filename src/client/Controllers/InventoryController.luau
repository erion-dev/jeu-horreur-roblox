--[[
	Inventaire (vue Ui/InventoryView), en bas à gauche au-dessus de la lampe :
	  - piles de rechange (attribut « Piles » du Player, Config.Lampe.Reserve au plus,
	    PileService) : R (manette : croix haut, téléphone : bouton PILES de TouchController)
	    les change quand la lampe n'est plus pleine ; la case se remplit pendant le changement
	    (attribut « ChangePiles ») ;
	  - objets portés (attribut « Sac » du Player, ObjectiveService) : clé, sac de provisions,
	    conserves, pain ; on les voit en 3D (modèles de Shared/Objets) ;
	  - le réveil ou l'extincteur tenu en main (attributs « ReveilEnMain », « ExtincteurEnMain ») :
	    « EN MAIN », à usage unique (ReveilController, ExtincteurController).
	Caché quand on n'est pas libre (emporté, en cage, dehors, au parloir) et pendant la
	cinématique.
]]

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Extincteur = require(ReplicatedStorage.Shared.Extincteur)
local Objets = require(ReplicatedStorage.Shared.Objets)
local Reveil = require(ReplicatedStorage.Shared.Reveil)
local Ui = script.Parent.Parent:WaitForChild("Ui")
local Kit = require(Ui.Kit)
local InventoryView = require(Ui.InventoryView)
local Scale = require(Ui.Scale)
local MessageController = require(script.Parent.MessageController)

local InventoryController = {}

local L = Config.Lampe
local player = Players.LocalPlayer
local COMPACT_HEIGHT = 500 -- écran moins haut que ça (téléphone) : inventaire en haut
local view: any
local remote: RemoteEvent? = nil
local changeStart: number? = nil
local lastSpares = 0

local function spares(): number
	local value = player:GetAttribute("Piles")
	return if typeof(value) == "number" then value else 0
end

local function charge(): number
	local value = player:GetAttribute("Pile")
	return if typeof(value) == "number" then value else L.Max
end

local function makeModel(kind: string): Model?
	if kind == "Reveil" then
		return Reveil.build({ Scale = 1, Anchored = true, Name = "Reveil" })
	elseif kind == "Extincteur" then
		return Extincteur.build({ Anchored = true })
	end
	return Objets.build(kind, nil, true)
end

-- On peut changer les piles : libre, une réserve, et la lampe pas (presque) pleine.
function InventoryController.CanChange(): boolean
	return player:GetAttribute("Etat") == nil
		and player:GetAttribute("ChangePiles") == nil
		and spares() > 0
		and charge() < L.Max * L.Pleine
end

function InventoryController.Change()
	if not remote or player:GetAttribute("Etat") ~= nil or player:GetAttribute("ChangePiles") then
		return
	end
	if spares() <= 0 then
		MessageController.Note("Pas de piles de rechange. Il en traîne dans l’internat.")
	elseif charge() >= L.Max * L.Pleine then
		MessageController.Note("Ta lampe est encore pleine.")
	else
		remote:FireServer("Piles")
	end
end

local function onChange(_: string, state: Enum.UserInputState): Enum.ContextActionResult
	if state == Enum.UserInputState.Begin then
		InventoryController.Change()
	end
	return Enum.ContextActionResult.Sink
end

local function keyName(): string
	local last = UserInputService:GetLastInputType()
	if last == Enum.UserInputType.Touch or (UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled) then
		return "" -- bouton PILES de TouchController
	elseif string.find(last.Name, "Gamepad") then
		return "↑"
	end
	return "R"
end

local function slots(): { InventoryView.Slot }
	local list: { InventoryView.Slot } = {}
	if spares() > 0 or player:GetAttribute("ChangePiles") then
		table.insert(list, { Kind = "Piles", Count = spares() })
	end
	local carried = player:GetAttribute("Sac")
	if typeof(carried) == "string" and carried ~= "" then
		local counts: { [string]: number } = {}
		local order = {}
		for kind in string.gmatch(carried, "[^,]+") do
			if not counts[kind] then
				table.insert(order, kind)
			end
			counts[kind] = (counts[kind] or 0) + 1
		end
		for _, kind in order do
			table.insert(list, { Kind = kind, Count = counts[kind] })
		end
	end
	local pins = player:GetAttribute("Epingles")
	if typeof(pins) == "number" and pins > 0 then
		table.insert(list, { Kind = "Epingle", Count = pins })
	end
	if player:GetAttribute("ReveilEnMain") then
		table.insert(list, { Kind = "Reveil", Held = true })
	end
	if player:GetAttribute("ExtincteurEnMain") then
		table.insert(list, { Kind = "Extincteur", Held = true })
	end
	return list
end

local function camera(): Camera?
	return workspace.CurrentCamera
end

-- Dix fois par seconde suffisent, sauf pendant qu'on change les piles (la case se remplit).
local pause = 0

local function update(dt: number)
	pause -= dt
	if pause > 0 and not player:GetAttribute("ChangePiles") then
		return
	end
	pause = 0.1
	local cam = camera()
	local cinematic = cam ~= nil and cam:GetAttribute("Cinematique") == true
	local free = player:GetAttribute("Etat") == nil and not cinematic
	InventoryView.setVisible(view, free)
	if not free then
		return
	end
	InventoryView.setCompact(view, cam ~= nil and cam.ViewportSize.Y < COMPACT_HEIGHT)
	InventoryView.setSlots(Kit, view, slots(), makeModel)
	if player:GetAttribute("ChangePiles") then
		local start = changeStart or os.clock()
		changeStart = start
		InventoryView.setChange(view, (os.clock() - start) / L.Change)
		InventoryView.setHint(Kit, view, "", "Changement des piles…")
	else
		changeStart = nil
		InventoryView.setChange(view, nil)
		if InventoryController.CanChange() then
			InventoryView.setHint(Kit, view, keyName(), "Changer les piles")
		else
			InventoryView.setHint(Kit, view, "", "")
		end
	end
end

-- Une note quand on range un paquet de piles.
local function onSpares()
	local n = spares()
	if n > lastSpares and player:GetAttribute("ChangePiles") == nil then
		local full = if n >= L.Reserve then " Ton sac de piles est plein." else ""
		MessageController.Note(`Piles rangées dans ton sac ({n}/{L.Reserve}).{full}`, Kit.Colors.Laiton)
	end
	lastSpares = n
end

function InventoryController.Start()
	remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Inventaire") :: RemoteEvent
	view = InventoryView.build(Kit, player:WaitForChild("PlayerGui"))
	Scale.attach(view.Gui)
	ContextActionService:BindAction("ChangerPiles", onChange, false, Enum.KeyCode.R, Enum.KeyCode.DPadUp)
	lastSpares = spares()
	player:GetAttributeChangedSignal("Piles"):Connect(onSpares)
	RunService.RenderStepped:Connect(update)
end

return InventoryController
