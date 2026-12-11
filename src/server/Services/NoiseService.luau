--[[
	Bruit des joueurs, pour l'IA de Moui (étape suivante).

	Toutes les Config.Noise.Interval secondes, on mesure la vitesse réelle de chaque
	personnage (pas ce que dit le client) : immobile, accroupi, marche ou course.
	Le personnage reçoit les attributs NiveauBruit (0 à 3) et Bruit (rayon en studs).

	  NoiseService.GetSources() → { { Position, Radius, Player? } } bruits du moment
	  NoiseService.Emit(position, radius, duration?) → bruit ponctuel (porte, objet...)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Noise = require(ReplicatedStorage.Shared.Noise)

export type Source = { Position: Vector3, Radius: number, Player: Player? }

local NoiseService = {}

local players: { [Player]: Source } = {}
local events: { { Position: Vector3, Radius: number, Expires: number } } = {}

function NoiseService.Emit(position: Vector3, radius: number, duration: number?)
	table.insert(events, { Position = position, Radius = radius, Expires = os.clock() + (duration or 1) })
end

function NoiseService.GetSources(): { Source }
	local list = {}
	for _, source in players do
		if source.Radius > 0 then
			table.insert(list, source)
		end
	end
	local now = os.clock()
	for i = #events, 1, -1 do
		local e = events[i]
		if e.Expires < now then
			table.remove(events, i)
		else
			table.insert(list, { Position = e.Position, Radius = e.Radius })
		end
	end
	return list
end

local function measure()
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if not (root and root:IsA("BasePart") and humanoid and humanoid.Health > 0) then
			players[player] = nil
			continue
		end
		local v = root.AssemblyLinearVelocity
		local level, radius = Noise.fromSpeed(Vector3.new(v.X, 0, v.Z).Magnitude, Config)
		players[player] = { Position = root.Position, Radius = radius, Player = player }
		if character:GetAttribute("NiveauBruit") ~= level then
			character:SetAttribute("NiveauBruit", level)
			character:SetAttribute("Bruit", radius)
		end
	end
end

function NoiseService.Start()
	Players.PlayerRemoving:Connect(function(player)
		players[player] = nil
	end)
	while true do
		measure()
		task.wait(Config.Noise.Interval)
	end
end

return NoiseService
