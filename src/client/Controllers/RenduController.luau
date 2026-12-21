--[[
	Image du jeu (Roblox n'a pas de shaders : des calques sur l'écran, sous le HUD et la vignette
	de danger, et des étalonnages locaux ajoutés à celui de Lighting) :
	  - grain de pellicule très fin qui bouge (image Grain) ;
	  - coins assombris (image Vignette) ;
	  - « EtalonnageLieu » : chaque étage a sa couleur (cave froide et verdâtre, dortoirs plus
	    chauds, grenier bleu, parloir doré : Config.Rendu.Ambiances, Shared/Lumiere) ;
	  - « EtalonnageDanger » : pendant une poursuite (ou quand Moui t'emporte), le grain et les
	    coins s'épaississent et l'image se durcit.
	Le reste du rendu (étalonnage général, halo, flou lointain, matériaux) est dans
	default.project.json ; les lumières ajoutées dans LumiereController. Une image pas encore
	envoyée (id 0) est simplement ignorée.
]]

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Assets = require(Shared:WaitForChild("Assets"))
local Config = require(Shared:WaitForChild("Config"))
local Lumiere = require(Shared:WaitForChild("Lumiere"))

local RenduController = {}

local player = Players.LocalPlayer
local settings = Config.Rendu

local grain: ImageLabel? = nil
local vignette: ImageLabel? = nil
local danger: ColorCorrectionEffect
local place: ColorCorrectionEffect
local mood: Lumiere.Mood = settings.Ambiances.Rez
local level = 0 -- 0 = calme, 1 = poursuite
local nextGrain = 0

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

	local grainImage = image("Grain")
	if grainImage then
		local size = settings.GrainTaille
		-- Plus grand que l'écran d'une tuile de chaque côté : on peut le décaler sans trou.
		grain = layer("Grain", grainImage, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.new(1, size * 2, 1, size * 2),
			ScaleType = Enum.ScaleType.Tile,
			TileSize = UDim2.fromOffset(size, size),
			ImageTransparency = settings.Grain,
		}, gui)
	end

	local corners = image("Vignette")
	if corners then
		vignette = layer("Vignette", corners, {
			ScaleType = Enum.ScaleType.Stretch,
			ImageTransparency = settings.Vignette,
		}, gui)
	end
end

local function inDanger(): boolean
	if player:GetAttribute("Etat") == "Emporte" then
		return true
	end
	local moui = CollectionService:GetTagged("Moui")[1]
	if not moui then
		return false
	end
	local state = moui:GetAttribute("Etat")
	return moui:GetAttribute("Cible") == player.UserId and (state == "Poursuite" or state == "Repere")
end

local function update(dt: number)
	local target = if inDanger() then 1 else 0
	level += (target - level) * (1 - math.exp(-dt * 3))

	local tint = settings.Danger
	danger.Contrast = tint.Contrast * level
	danger.Saturation = tint.Saturation * level
	danger.TintColor = Color3.new(1, 1, 1):Lerp(tint.TintColor, level)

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

	if vignette then
		vignette.ImageTransparency = settings.Vignette + (settings.VignetteDanger - settings.Vignette) * level
	end
	if grain then
		local now = os.clock()
		if now >= nextGrain then
			nextGrain = now + 1 / settings.GrainFps
			local size = settings.GrainTaille
			grain.Position = UDim2.new(0.5, math.random(-size, size), 0.5, math.random(-size, size))
			grain.Rotation = if math.random() < 0.5 then 0 else 180
		end
		grain.ImageTransparency = settings.Grain + (settings.GrainDanger - settings.Grain) * level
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
