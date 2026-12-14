--[[
	Apparition des joueurs et lampe torche.

	L'apparition automatique est coupée (Players.CharacterAutoLoads = false dans
	default.project.json) : on fait apparaître les joueurs dans Start, donc après la
	construction de la carte, puis à nouveau Config.RespawnDelay secondes après une mort.

	Lampe torche : un SpotLight dans la tête de chaque personnage, allumé ou éteint par le
	RemoteEvent ReplicatedStorage.Remotes.LampeTorche (true / false). Tout le monde voit la
	lampe des autres ; le propriétaire la vise lui-même avec la caméra (FlashlightController).

	Accroupi : le RemoteEvent Remotes.Accroupi (true / false) donne au personnage l'attribut
	« Accroupi », que Moui lit pour voir de moins loin (MouiService).

	  PlayerService.SetSpawnRule(fn) → fn(player) donne la SpawnLocation où il apparaît
	    (Player.RespawnLocation), appelé juste avant chaque apparition (LobbyService : le
	    parloir ou le dortoir A).
	  PlayerService.Spawn(player) → (ré)apparition à l'endroit donné par la règle.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local PlayerService = {}

local remotes: Folder
local lastToggle: { [Player]: number } = {}
local lastCrouch: { [Player]: number } = {}
local spawnRule: ((Player) -> SpawnLocation?)? = nil

function PlayerService.SetSpawnRule(fn: (Player) -> SpawnLocation?)
	spawnRule = fn
end

function PlayerService.Spawn(player: Player)
	if player.Parent ~= Players then
		return
	end
	if spawnRule then
		-- nil = point d'apparition par défaut (le type Roblox ne l'indique pas).
		player.RespawnLocation = spawnRule(player) :: any
	end
	player:LoadCharacterAsync()
end

local function addFlashlight(character: Model)
	local head = character:WaitForChild("Head", 10)
	if not head or not head:IsA("BasePart") then
		return
	end
	local attachment = Instance.new("Attachment")
	attachment.Name = "LampeTorche"
	attachment.CFrame = CFrame.new(0.45, -0.25, -0.6)
	local light = Instance.new("SpotLight")
	light.Name = "Faisceau"
	light.Face = Enum.NormalId.Front
	light.Range = Config.Flashlight.Range
	light.Angle = Config.Flashlight.Angle
	light.Brightness = Config.Flashlight.Brightness
	light.Color = Config.Flashlight.Color
	light.Shadows = true
	light.Enabled = false
	light.Parent = attachment
	attachment.Parent = head
end

local function onCharacter(player: Player, character: Model)
	addFlashlight(character)
	local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
	if not humanoid then
		return
	end
	humanoid.Died:Connect(function()
		task.wait(Config.RespawnDelay)
		if player.Parent == Players and player.Character == character then
			PlayerService.Spawn(player)
		end
	end)
end

local function onPlayer(player: Player)
	player.CharacterAdded:Connect(function(character)
		onCharacter(player, character)
	end)
	if player.Character then
		onCharacter(player, player.Character)
	else
		PlayerService.Spawn(player)
	end
end

local function onFlashlight(player: Player, on: unknown)
	if typeof(on) ~= "boolean" then
		return
	end
	-- Pas plus de 10 bascules par seconde.
	local now = os.clock()
	if now - (lastToggle[player] or 0) < 0.1 then
		return
	end
	lastToggle[player] = now
	local character = player.Character
	local head = character and character:FindFirstChild("Head")
	local attachment = head and head:FindFirstChild("LampeTorche")
	local light = attachment and attachment:FindFirstChild("Faisceau")
	if light and light:IsA("SpotLight") then
		-- Pas de lampe dans une cachette, ni sans piles, ni pendant qu'on les change (PileService).
		local pile = player:GetAttribute("Pile")
		local charged = typeof(pile) ~= "number" or pile > 0
		light.Enabled = on
			and charged
			and player:GetAttribute("Cache") == nil
			and player:GetAttribute("ChangePiles") == nil
	end
end

local function onCrouch(player: Player, on: unknown)
	if typeof(on) ~= "boolean" then
		return
	end
	local now = os.clock()
	if now - (lastCrouch[player] or 0) < 0.05 then
		return
	end
	lastCrouch[player] = now
	if player.Character then
		player.Character:SetAttribute("Accroupi", on)
	end
end

function PlayerService.Init()
	Players.CharacterAutoLoads = false
	local existing = ReplicatedStorage:FindFirstChild("Remotes")
	if existing and existing:IsA("Folder") then
		remotes = existing
	else
		remotes = Instance.new("Folder")
		remotes.Name = "Remotes"
		remotes.Parent = ReplicatedStorage
	end
	local flashlight = Instance.new("RemoteEvent")
	flashlight.Name = "LampeTorche"
	flashlight.Parent = remotes
	flashlight.OnServerEvent:Connect(onFlashlight)
	local crouch = Instance.new("RemoteEvent")
	crouch.Name = "Accroupi"
	crouch.Parent = remotes
	crouch.OnServerEvent:Connect(onCrouch)
end

function PlayerService.Start()
	Players.PlayerAdded:Connect(onPlayer)
	Players.PlayerRemoving:Connect(function(player)
		lastToggle[player] = nil
		lastCrouch[player] = nil
	end)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayer, player)
	end
end

return PlayerService
