--[[
	Apparition des joueurs et lampe torche.

	L'apparition automatique est coupée (Players.CharacterAutoLoads = false dans
	default.project.json) : on fait apparaître les joueurs dans Start, donc après la
	construction de la carte, puis à nouveau Config.RespawnDelay secondes après une mort.

	Lampe torche : un SpotLight dans la tête de chaque personnage, allumé ou éteint par le
	RemoteEvent ReplicatedStorage.Remotes.LampeTorche (true / false). Tout le monde voit la
	lampe des autres ; le propriétaire la vise lui-même avec la caméra (FlashlightController).
	L'attribut « Lampe » du Player suit l'état réel de la lampe (le serveur peut l'éteindre :
	cachette, piles vides ou changées) : le client s'y recale. Le chargement de l'avatar peut
	remplacer la tête (têtes animées…) et emporter la lampe : elle est alors reposée dans la
	nouvelle tête (et aussi à la demande, si elle manque quand on l'allume).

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

-- Couleur de son ampoule (attribut « LampeCouleur », BulletinService).
local function lampColor(player: Player): Color3
	local key = player:GetAttribute("LampeCouleur")
	for _, lamp in Config.Bulletin.Lampes do
		if lamp.Cle == key then
			return lamp.Couleur
		end
	end
	return Config.Flashlight.Color
end

-- La lampe de ce personnage (posée dans sa tête si elle n'y est pas). `on` : son état si elle
-- doit être (re)posée ; `newHead` : la tête qui vient remplacer l'ancienne.
local function ensureFlashlight(player: Player, character: Model, on: boolean?, newHead: Instance?): SpotLight?
	local head = newHead or character:FindFirstChild("Head")
	if not (head and head:IsA("BasePart")) then
		return nil
	end
	local existing = head:FindFirstChild("LampeTorche")
	local found = existing and existing:FindFirstChild("Faisceau")
	if found and found:IsA("SpotLight") then
		return found
	end
	if existing then
		existing:Destroy()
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
	light.Color = lampColor(player)
	light.Shadows = true
	light.Enabled = on == true
	light.Parent = attachment
	attachment.Parent = head
	-- L'attribut « Lampe » du joueur suit l'état réel de la lampe (FlashlightController s'y recale).
	light:GetPropertyChangedSignal("Enabled"):Connect(function()
		if player.Character == character then
			player:SetAttribute("Lampe", light.Enabled)
		end
	end)
	if player.Character == character then
		player:SetAttribute("Lampe", light.Enabled)
	end
	return light
end

local function onCharacter(player: Player, character: Model)
	character:WaitForChild("Head", 10)
	ensureFlashlight(player, character, false)
	-- L'avatar chargé peut remplacer la tête (et la lampe avec) : on la repose dans la nouvelle.
	character.ChildAdded:Connect(function(child)
		if child.Name == "Head" and child:IsA("BasePart") then
			task.defer(function()
				if player.Character == character and child.Parent == character then
					ensureFlashlight(player, character, player:GetAttribute("Lampe") == true, child)
				end
			end)
		end
	end)
	character.ChildRemoved:Connect(function(child)
		if child.Name == "Head" and player.Character == character and character.Parent then
			task.defer(ensureFlashlight, player, character, player:GetAttribute("Lampe") == true)
		end
	end)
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
	player:GetAttributeChangedSignal("LampeCouleur"):Connect(function()
		local character = player.Character
		local head = character and character:FindFirstChild("Head")
		local attachment = head and head:FindFirstChild("LampeTorche")
		local light = attachment and attachment:FindFirstChild("Faisceau")
		if light and light:IsA("SpotLight") then
			light.Color = lampColor(player)
		end
	end)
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
	-- (reposée si elle a disparu avec une tête remplacée)
	local light = if character then ensureFlashlight(player, character, false) else nil
	if light then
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
	-- Avatar entièrement chargé : la lampe est-elle toujours dans la tête ?
	local function watchAppearance(player: Player)
		player.CharacterAppearanceLoaded:Connect(function(character)
			if player.Character == character then
				ensureFlashlight(player, character, player:GetAttribute("Lampe") == true)
			end
		end)
	end
	Players.PlayerAdded:Connect(watchAppearance)
	for _, player in Players:GetPlayers() do
		watchAppearance(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		lastToggle[player] = nil
		lastCrouch[player] = nil
	end)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayer, player)
	end
end

return PlayerService
