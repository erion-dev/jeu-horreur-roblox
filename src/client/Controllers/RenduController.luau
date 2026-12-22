--[[
	Filtre « vieille pellicule » du jeu, dans l'esprit des jeux d'horreur rétro (Roblox n'a pas de
	shaders : des calques sur l'écran, sous le HUD et la vignette de danger, et des étalonnages
	locaux ajoutés à celui de Lighting) :
	  - lignes de balayage et points de couleur d'un vieil écran (image Trame, pixels nets,
	    agrandis d'un nombre entier selon l'écran, plus discrets sur un téléphone) ;
	  - grain de pellicule qui bouge 24 fois par seconde (image Grain) ;
	  - bande de parasites qui descend l'écran de temps en temps (image Bande) ;
	  - coins assombris qui tremblent à peine, comme la lampe d'un projecteur (image Vignette) ;
	  - « EtalonnageLieu » : une nuance de couleur par étage (Config.Rendu.Ambiances) ;
	  - « EtalonnageDanger » : pendant une poursuite (ou quand Moui t'emporte), le grain et les
	    coins s'épaississent, l'image se durcit, la bande revient sans arrêt et des lignes sautent.
	Le reste du filtre (couleurs ternes, halo, flou lointain) est dans default.project.json ; les
	lumières ajoutées dans LumiereController, les calculs dans Shared/Lumiere. Une image pas encore
	envoyée (id 0) est simplement ignorée.
]]

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Assets = require(Shared:WaitForChild("Assets"))
local Config = require(Shared:WaitForChild("Config"))
local Lumiere = require(Shared:WaitForChild("Lumiere"))
local Etiquettes = require(script.Parent.Parent:WaitForChild("Etiquettes"))

local RenduController = {}

local player = Players.LocalPlayer
local settings = Config.Rendu

local GRAIN = 512 -- côté de l'image Grain (pixels)
local TRAME = 48 -- côté de l'image Trame
local SMALL = 500 -- hauteur d'un écran de téléphone (pixels)

local trame: ImageLabel? = nil
local grain: ImageLabel? = nil
local bande: ImageLabel? = nil
local saut: ImageLabel? = nil
local vignette: ImageLabel? = nil
local danger: ColorCorrectionEffect
local place: ColorCorrectionEffect
local mood: Lumiere.Mood = settings.Ambiances.Rez
local level = 0 -- 0 = calme, 1 = poursuite
local nextGrain = 0
local grainSize = GRAIN
local phase = 1 -- place de la bande de parasites (Lumiere.band), d'abord une pause

local function image(name: string): string?
	local id = (Assets.Images :: { [string]: number })[name]
	if id and id ~= 0 then
		return "rbxassetid://" .. id
	end
	return nil
end

local function layer(name: string, content: string, props: { [string]: any }, parent: Instance): ImageLabel
	local label = Instance.new("ImageLabel")
	label.Name = name
	label.Image = content
	label.BackgroundTransparency = 1
	label.BorderSizePixel = 0
	label.Size = UDim2.fromScale(1, 1)
	for key, value in props do
		(label :: any)[key] = value
	end
	label.Parent = parent
	return label
end

local function build(parent: Instance)
	local gui = Instance.new("ScreenGui")
	gui.Name = "Rendu"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = -2 -- sous la vignette de danger (-1) et le HUD (0)
	gui.Parent = parent

	local bandImage = image("Bande")
	if bandImage then
		local props = { ScaleType = Enum.ScaleType.Stretch, Visible = false }
		bande = layer("Bande", bandImage, props, gui)
		saut = layer("Saut", bandImage, props, gui)
	end

	local grainImage = image("Grain")
	if grainImage then
		grain = layer("Grain", grainImage, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			ScaleType = Enum.ScaleType.Tile,
			ResampleMode = Enum.ResamplerMode.Pixelated,
			ImageTransparency = settings.Grain,
		}, gui)
	end

	local trameImage = image("Trame")
	if trameImage then
		trame = layer("Trame", trameImage, {
			ScaleType = Enum.ScaleType.Tile,
			ResampleMode = Enum.ResamplerMode.Pixelated,
		}, gui)
	end

	local corners = image("Vignette")
	if corners then
		vignette = layer("Vignette", corners, {
			ScaleType = Enum.ScaleType.Stretch,
			ImageTransparency = settings.Vignette,
		}, gui)
	end

	-- Trame et grain à la taille de l'écran (fenêtre agrandie, téléphone tourné).
	local function fit()
		local height = gui.AbsoluteSize.Y
		local texel = Lumiere.texel(height)
		if trame then
			trame.TileSize = UDim2.fromOffset(TRAME * texel, TRAME * texel)
			trame.ImageTransparency = if height < SMALL then settings.TramePetit else settings.Trame
		end
		if grain then
			grainSize = GRAIN * texel
			grain.TileSize = UDim2.fromOffset(grainSize, grainSize)
			-- Plus grand que l'écran d'une tuile de chaque côté : on peut le décaler sans trou.
			grain.Size = UDim2.new(1, grainSize * 2, 1, grainSize * 2)
		end
	end
	fit()
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
end

local function inDanger(): boolean
	if player:GetAttribute("Etat") == "Emporte" then
		return true
	end
	local moui = Etiquettes.first("Moui")
	if not moui then
		return false
	end
	local state = moui:GetAttribute("Etat")
	return moui:GetAttribute("Cible") == player.UserId and (state == "Poursuite" or state == "Repere")
end

local function update(dt: number)
	local target = if inDanger() then 1 else 0
	if level ~= target then
		level += (target - level) * (1 - math.exp(-dt * 3))
		if math.abs(target - level) < 0.002 then
			level = target
		end
		local tint = settings.Danger
		danger.Contrast = tint.Contrast * level
		danger.Saturation = tint.Saturation * level
		danger.TintColor = Color3.new(1, 1, 1):Lerp(tint.TintColor, level)
	end

	-- Couleur du lieu où est la caméra (en spectateur : là où est le coéquipier).
	local camera = workspace.CurrentCamera
	if camera then
		local lobby = player:GetAttribute("Etat") == "Attente"
		local goal = Lumiere.mood(settings.Ambiances, camera.CFrame.Position.Y, lobby)
		if goal then
			mood = Lumiere.toward(mood, goal, 1 - math.exp(-dt * settings.Glisse))
			place.TintColor = mood.Tint
			place.Saturation = mood.Saturation
			place.Contrast = mood.Contrast
			place.Brightness = mood.Brightness
		end
	end

	if bande then
		local B = settings.Bande
		local top: number?
		phase, top = Lumiere.band(phase, dt, level, B)
		bande.Visible = top ~= nil
		if top then
			bande.Position = UDim2.fromScale(0, top)
			bande.Size = UDim2.fromScale(1, B.Haut)
			bande.ImageTransparency = B.Calme + (B.Danger - B.Calme) * level
		end
	end

	local now = os.clock()
	if now < nextGrain then
		return
	end
	nextGrain = now + 1 / settings.GrainFps
	if grain then
		grain.Position = UDim2.new(0.5, math.random(-grainSize, grainSize), 0.5, math.random(-grainSize, grainSize))
		grain.Rotation = if math.random() < 0.5 then 0 else 180
		grain.ImageTransparency = settings.Grain + (settings.GrainDanger - settings.Grain) * level
	end
	if vignette then
		local base = settings.Vignette + (settings.VignetteDanger - settings.Vignette) * level
		vignette.ImageTransparency = base + (math.random() - 0.5) * 2 * settings.Tremblement
	end
	if saut then
		saut.Visible = level > 0.3 and math.random() < settings.Bande.Saut
		if saut.Visible then
			saut.Position = UDim2.fromScale(0, math.random())
			saut.Size = UDim2.new(1, 0, 0, math.random(2, 9))
			saut.ImageTransparency = 0.72
		end
	end
end

function RenduController.Start()
	if not settings.Actif then
		return
	end
	place = Instance.new("ColorCorrectionEffect")
	place.Name = "EtalonnageLieu"
	place.Parent = Lighting
	danger = Instance.new("ColorCorrectionEffect")
	danger.Name = "EtalonnageDanger"
	danger.Parent = Lighting

	build(player:WaitForChild("PlayerGui"))
	RunService.RenderStepped:Connect(update)
end

return RenduController
