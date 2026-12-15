--[[
	Sols bruyants (Config.Sol) : les planches qui grincent (pièces en parquet) et les éclats
	de verre (couloirs), posés par la carte (Builder:noisyFloor) ou à chaque partie
	(VerreService) : étiquette « SolBruyant », attribut Type = « Planche » ou « Verre ». Les
	zones peuvent apparaître et disparaître pendant le jeu.

	Un joueur qui y marche fait un bruit que Moui entend (NoiseService.Emit), plus fort en
	courant ; accroupi, les planches grincent à peine (Moui n'entend rien) mais le verre
	crisse encore un peu. Chaque sol a son son en 3D (tout le monde l'entend). Moui aussi
	fait grincer les planches et crisser le verre : on l'entend passer. Avec des chaussons de
	feutre (boutique, NoiseService.Quiet), le son est celui d'un pas accroupi et Moui
	l'entend × Config.Boutique.Feutre.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Assets = require(ReplicatedStorage.Shared.Assets)
local Noise = require(ReplicatedStorage.Shared.Noise)
local NoiseService = require(script.Parent:WaitForChild("NoiseService"))

local SolService = {}

local SOL = Config.Sol
local SOUND = { Planche = "PlancheGrince", Verre = "VerreCrisse" }
local GAIT = { [1] = "Accroupi", [2] = "Marche", [3] = "Course" }
local LOUDNESS = { [1] = 0.35, [2] = 0.75, [3] = 1 } -- volume du son selon l'allure

type Zone = {
	Part: BasePart,
	Kind: string,
	Half: Vector3,
	Sound: Sound?,
	Last: { [any]: number }, -- dernier bruit, par joueur (ou Moui)
}

local zones: { Zone } = {}
local rng = Random.new()

local function makeSound(part: BasePart, kind: string): Sound?
	local key = SOUND[kind]
	local id = key and (Assets.Sons :: any)[key]
	if typeof(id) ~= "number" or id == 0 then
		return nil
	end
	local s = Instance.new("Sound")
	s.Name = key
	s.SoundId = `rbxassetid://{id}`
	s.RollOffMode = Enum.RollOffMode.InverseTapered
	s.RollOffMinDistance = 6
	s.RollOffMaxDistance = Config.Sons.SolDistance
	s.Parent = part
	return s
end

local function add(instance: Instance)
	if not instance:IsA("BasePart") then
		return
	end
	local kind = instance:GetAttribute("Type")
	if typeof(kind) ~= "string" or not SOL[kind] then
		return
	end
	table.insert(zones, {
		Part = instance,
		Kind = kind,
		Half = instance.Size / 2,
		Sound = makeSound(instance, kind),
		Last = {},
	})
end

local function remove(instance: Instance)
	for i = #zones, 1, -1 do
		if zones[i].Part == instance then
			table.remove(zones, i)
		end
	end
end

-- Les pieds (x, y, z) sont-ils sur la zone (avec la marge du corps) ?
local function onZone(zone: Zone, feet: Vector3, height: number): boolean
	local q = zone.Part.CFrame:PointToObjectSpace(feet)
	local m = SOL.Marge
	return math.abs(q.X) <= zone.Half.X + m and math.abs(q.Z) <= zone.Half.Z + m and q.Y > -1.5 and q.Y < height
end

local function play(zone: Zone, level: number)
	local s = zone.Sound
	if not s then
		return
	end
	s.Volume = Config.Sons[zone.Kind] * (LOUDNESS[level] or 1)
	s.PlaybackSpeed = rng:NextNumber(0.88, 1.12)
	s.TimePosition = 0
	s:Play()
end

local function step()
	if #zones == 0 then
		return
	end
	local now = os.clock()
	for _, player in Players:GetPlayers() do
		if player:GetAttribute("Etat") ~= nil or player:GetAttribute("Cache") ~= nil then
			continue
		end
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if not (root and root:IsA("BasePart") and humanoid and humanoid.Health > 0) then
			continue
		end
		local v = root.AssemblyLinearVelocity
		local level = Noise.fromSpeed(Vector3.new(v.X, 0, v.Z).Magnitude, Config)
		if level == 0 or math.abs(v.Y) > 30 then
			continue
		end
		local feet = root.Position - Vector3.new(0, humanoid.HipHeight + root.Size.Y / 2, 0)
		for _, zone in zones do
			if now - (zone.Last[player] or -math.huge) >= SOL.Delai and onZone(zone, feet, 1.5) then
				zone.Last[player] = now
				local quiet = NoiseService.Quiet(player)
				play(zone, if quiet then 1 else level)
				local radius = (SOL[zone.Kind][GAIT[level]] or 0) * (if quiet then Config.Boutique.Feutre else 1)
				if radius > 0 then
					NoiseService.Emit(feet + Vector3.new(0, 1.5, 0), radius, SOL.Duree)
				end
			end
		end
	end

	-- Moui sur un sol bruyant : on l'entend passer (pas de bruit pour lui-même).
	local moui = CollectionService:GetTagged("Moui")[1]
	local mouiRoot = moui and moui:FindFirstChild("HumanoidRootPart")
	if mouiRoot and mouiRoot:IsA("BasePart") and moui:IsDescendantOf(workspace) then
		local v = mouiRoot.AssemblyLinearVelocity
		if Vector3.new(v.X, 0, v.Z).Magnitude > 2 then
			for _, zone in zones do
				if now - (zone.Last.Moui or -math.huge) >= SOL.Delai and onZone(zone, mouiRoot.Position, 10) then
					zone.Last.Moui = now
					play(zone, 3)
				end
			end
		end
	end
end

function SolService.Start()
	if not SOL.Actif then
		return
	end
	CollectionService:GetInstanceAddedSignal("SolBruyant"):Connect(add)
	CollectionService:GetInstanceRemovedSignal("SolBruyant"):Connect(remove)
	for _, instance in CollectionService:GetTagged("SolBruyant") do
		add(instance)
	end
	Players.PlayerRemoving:Connect(function(player)
		for _, zone in zones do
			zone.Last[player] = nil
		end
	end)
	print(`[SolService] {#zones} sols bruyants.`)
	while true do
		task.wait(SOL.Intervalle)
		local ok, err = pcall(step)
		if not ok then
			warn(`[SolService] {err}`)
		end
	end
end

return SolService
