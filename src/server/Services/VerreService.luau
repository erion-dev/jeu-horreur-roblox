--[[
	Bouts de verre (Config.Verre) : à chaque partie, des bandes d'éclats de verre et de
	bouteilles cassées sont posées en travers de quelques couloirs, tirées au hasard parmi
	les places « PlaceVerre » (Plan.Verres, Builder:glassSpot). Le nombre dépend de la
	difficulté (Config.Difficulte, clé « Verres »), deux bandes jamais trop proches.

	Chaque bande a une zone invisible étiquetée « SolBruyant » (attribut Type = « Verre ») :
	SolService fait crisser le verre et prévient Moui quand on marche dessus (moins fort
	accroupi). Dossier workspace.Verres, vidé et reposé à chaque nouvelle partie.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Difficulte = require(ReplicatedStorage.Shared.Difficulte)
local Eclats = require(ReplicatedStorage.Shared.Eclats)
local CageService = require(script.Parent:WaitForChild("CageService"))

local V = Config.Verre

local VerreService = {}

local folder: Folder
local rng = Random.new()

local function night(): Difficulte.Level
	return Difficulte.level(Config.Difficulte, workspace:GetAttribute("Difficulte"))
end

-- Bande d'éclats sur une place : (largeur, profondeur) de la place, au ras de son sol.
local function lay(spot: BasePart): Model
	local size = spot.Size
	local alongX = size.X >= size.Z
	local width = if alongX then size.X else size.Z
	local depth = if alongX then size.Z else size.X
	local p = spot.Position
	local cf = CFrame.new(p.X, p.Y - size.Y / 2, p.Z)
		* (if alongX then CFrame.identity else CFrame.Angles(0, math.pi / 2, 0))
	local model = Instance.new("Model")
	model.Name = "BoutsDeVerre"
	Eclats.build(model, cf, width - 0.6, depth, rng:NextInteger(1, 2 ^ 30))
	local zone = Instance.new("Part")
	zone.Name = "Zone"
	zone.Size = Vector3.new(width - 1, 0.2, depth)
	zone.CFrame = cf * CFrame.new(0, 0.1, 0)
	zone.Anchored = true
	zone.CanCollide = false
	zone.CanQuery = false
	zone.CanTouch = false
	zone.Transparency = 1
	zone:SetAttribute("Type", "Verre")
	zone.Parent = model
	model.PrimaryPart = zone
	model.Parent = folder
	zone:AddTag("SolBruyant") -- une fois en place : SolService le prend tout de suite
	return model
end

function VerreService.Reset()
	folder:ClearAllChildren()
	if not V.Actif then
		return
	end
	local spots = {}
	for _, spot in CollectionService:GetTagged("PlaceVerre") do
		if spot:IsA("BasePart") then
			table.insert(spots, spot)
		end
	end
	for i = #spots, 2, -1 do -- tirage sans remise
		local j = rng:NextInteger(1, i)
		spots[i], spots[j] = spots[j], spots[i]
	end
	local wanted = math.min(Difficulte.count(V.Nombre, night(), "Verres"), #spots)
	local placed: { Vector3 } = {}
	for _, spot in spots do
		if #placed >= wanted then
			break
		end
		local near = false
		for _, other in placed do
			if (other - spot.Position).Magnitude < V.Ecart then
				near = true
				break
			end
		end
		if not near then
			lay(spot)
			table.insert(placed, spot.Position)
		end
	end
end

function VerreService.Start()
	folder = Instance.new("Folder")
	folder.Name = "Verres"
	folder.Parent = workspace
	VerreService.Reset()
	CageService.OnDefeat(VerreService.Reset)
	-- La difficulté est choisie au départ de la partie (LobbyService) : verre reposé.
	workspace:GetAttributeChangedSignal("Difficulte"):Connect(VerreService.Reset)
	print(`[VerreService] {#folder:GetChildren()} bandes de verre.`)
end

return VerreService
