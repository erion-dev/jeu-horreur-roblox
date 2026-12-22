--[[
	Réveils mécaniques : de quoi attirer Moui ailleurs (Config.Reveil, modèle Shared/Reveil).

	À chaque partie, Config.Reveil.Nombre réveils sont posés au hasard sur les places
	« PlaceReveil » de la carte (tables de chevet, bureaux, tables...). Un joueur libre en
	ramasse un (invite « Prendre » étiquetée « ReveilInvite », E) : un seul à la fois (attribut
	du Player « ReveilEnMain »). Ses coéquipiers le voient dans sa main droite.

	Lancer (RemoteEvent Remotes.Reveil, « Lancer » + direction du regard) : le réveil part
	devant lui (Shared/Reveil.velocity), rebondit, puis sonne Config.Reveil.Sonnerie
	secondes là où il s'arrête. La sonnerie est un bruit (NoiseService.Emit) que Moui entend
	de loin : il va voir. S'il arrive pendant qu'il sonne, il l'écrase. Ensuite le ressort
	est cassé : le réveil reste par terre un moment, puis disparaît.

	Attrapé par Moui, le joueur lâche son réveil là où il a été pris (on peut le ramasser).
	Attributs du modèle (workspace.Reveils) : « Reveil » = « Pose », « Vol », « Sonne » ou
	« Casse » (le client fait trembler un réveil qui sonne).
]]

local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Difficulte = require(ReplicatedStorage.Shared.Difficulte)
local Assets = require(ReplicatedStorage.Shared.Assets)
local Reveil = require(ReplicatedStorage.Shared.Reveil)
local BulletinService = require(script.Parent:WaitForChild("BulletinService"))
local CageService = require(script.Parent:WaitForChild("CageService"))
local NoiseService = require(script.Parent:WaitForChild("NoiseService"))

local R = Config.Reveil
local S = Config.Sons
local HAND_SCALE = 0.55

type Thrown = {
	Model: Model,
	Body: BasePart,
	Player: Player,
	Started: number,
	Slow: number,
	Hit: boolean,
	Ends: number,
	NextNoise: number,
}

local ReveilService = {}

local folder: Folder
local remote: RemoteEvent
local spots: { CFrame } = {}
local flying: { Thrown } = {}
local ringing: { Thrown } = {}
local lastThrow: { [Player]: number } = {}
local lastGround: { [Player]: Vector3 } = {}
local rng = Random.new()

local function rootOf(player: Player): (BasePart?, Humanoid?)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if root and root:IsA("BasePart") and humanoid and humanoid.Health > 0 then
		return root, humanoid
	end
	return nil, nil
end

local function free(player: Player): boolean
	return player:GetAttribute("Etat") == nil and player:GetAttribute("Cache") == nil and rootOf(player) ~= nil
end

local function sound(parent: Instance, key: string, volume: number, looped: boolean?): Sound?
	local id = (Assets.Sons :: any)[key]
	if typeof(id) ~= "number" or id == 0 then
		return nil
	end
	local s = Instance.new("Sound")
	s.Name = key
	s.SoundId = `rbxassetid://{id}`
	s.Volume = volume
	s.Looped = looped == true
	s.RollOffMode = Enum.RollOffMode.InverseTapered
	s.RollOffMinDistance = 8
	s.RollOffMaxDistance = S.ReveilDistance
	s.Parent = parent
	return s
end

-- Un son ponctuel à un endroit (le réveil qui le produit peut disparaître).
local function soundAt(position: Vector3, key: string, volume: number)
	local holder = Instance.new("Part")
	holder.Name = "Bruit" .. key
	holder.Anchored = true
	holder.CanCollide = false
	holder.CanQuery = false
	holder.CanTouch = false
	holder.Transparency = 1
	holder.Size = Vector3.new(0.2, 0.2, 0.2)
	holder.CFrame = CFrame.new(position)
	holder.Parent = folder
	local s = sound(holder, key, volume)
	if s then
		s:Play()
	end
	Debris:AddItem(holder, 4)
end

---------------------------------------------------------------------------------------
-- Réveils posés (à ramasser)

local pickUp: (Model, Player) -> ()

-- Un réveil posé (sur une place de la carte, ou par terre là où un joueur l'a lâché).
local function place(cf: CFrame): Model
	local model = Reveil.build({ Anchored = true })
	local body = model.PrimaryPart :: BasePart
	body.CanCollide = false
	body.CanQuery = false
	body.CanTouch = false
	model:PivotTo(cf)
	model:SetAttribute("Reveil", "Pose")
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "PrendreReveil"
	prompt.ActionText = "Prendre"
	prompt.ObjectText = "Réveil"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	prompt.HoldDuration = 0.25
	prompt.MaxActivationDistance = 8 -- par-dessus une table et ses bancs
	prompt.RequiresLineOfSight = false
	prompt.Style = Enum.ProximityPromptStyle.Custom -- dessinée par PromptController
	prompt:AddTag("ReveilInvite")
	prompt.Parent = body
	prompt.Triggered:Connect(function(player)
		pickUp(model, player)
	end)
	model.Parent = folder
	return model
end

-- Le réveil dans la main droite du porteur (vu par les autres ; le porteur, en première
-- personne, voit la copie de ReveilController).
local function giveHand(player: Player)
	local character = player.Character
	local hand = character and (character:FindFirstChild("RightHand") or character:FindFirstChild("Right Arm"))
	if not (character and hand and hand:IsA("BasePart")) then
		return
	end
	local old = character:FindFirstChild("ReveilEnMain")
	if old then
		old:Destroy()
	end
	local model = Reveil.build({ Scale = HAND_SCALE, Name = "ReveilEnMain" })
	local body = model.PrimaryPart :: BasePart
	body.CanCollide = false
	body.CanQuery = false
	body.CanTouch = false
	body.Massless = true
	local weld = Instance.new("Weld")
	weld.Part0 = hand
	weld.Part1 = body
	weld.C0 = CFrame.new(0, -hand.Size.Y / 2 - 0.15, -0.3)
	weld.Parent = body
	model.Parent = character
end

local function removeHand(player: Player)
	local character = player.Character
	local model = character and character:FindFirstChild("ReveilEnMain")
	if model then
		model:Destroy()
	end
end

function pickUp(model: Model, player: Player)
	if model.Parent ~= folder or model:GetAttribute("Reveil") ~= "Pose" then
		return
	end
	if not free(player) or player:GetAttribute("ReveilEnMain") or player:GetAttribute("ExtincteurEnMain") then
		return
	end
	local root = rootOf(player)
	local body = model.PrimaryPart
	if not (root and body) or (root.Position - body.Position).Magnitude > 12 then
		return
	end
	model:SetAttribute("Reveil", nil)
	model:Destroy()
	player:SetAttribute("ReveilEnMain", true)
	giveHand(player)
end

-- Boutique (« Réveil remonté ») : un réveil dans la main d'un joueur libre qui n'en tient pas.
function ReveilService.Give(player: Player): boolean
	if not free(player) or player:GetAttribute("ReveilEnMain") or player:GetAttribute("ExtincteurEnMain") then
		return false
	end
	player:SetAttribute("ReveilEnMain", true)
	giveHand(player)
	return true
end

-- Le porteur est pris (ou s'en va) : le réveil tombe là où il était.
local function drop(player: Player)
	if not player:GetAttribute("ReveilEnMain") then
		return
	end
	if player.Parent then
		player:SetAttribute("ReveilEnMain", nil)
	end
	removeHand(player)
	local ground = lastGround[player]
	if ground then
		place(
			CFrame.new(ground) * CFrame.Angles(0, rng:NextNumber(0, 2 * math.pi), 0) * CFrame.new(0, Reveil.Bottom, 0)
		)
	end
end

---------------------------------------------------------------------------------------
-- Lancer, sonnerie, écrasement

local function throw(player: Player, look: unknown)
	if typeof(look) ~= "Vector3" or look.Magnitude < 0.1 or look.Magnitude ~= look.Magnitude then
		return
	end
	local now = os.clock()
	if now - (lastThrow[player] or 0) < R.Delai then
		return
	end
	if not (free(player) and player:GetAttribute("ReveilEnMain")) then
		return
	end
	local root = rootOf(player)
	local character = player.Character
	local head = character and character:FindFirstChild("Head")
	if not (root and character and head and head:IsA("BasePart")) then
		return
	end
	lastThrow[player] = now
	player:SetAttribute("ReveilEnMain", nil)
	removeHand(player)

	-- Départ devant les yeux, sans traverser un mur tout proche.
	local dir = (look :: Vector3).Unit
	local eye = head.Position
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character, folder }
	local hit = workspace:Raycast(eye, dir * 1.8, params)
	local origin = if hit then hit.Position - dir * 0.7 else eye + dir * 1.8

	local model = Reveil.build({ Name = "ReveilLance" })
	local body = model.PrimaryPart :: BasePart
	body.CanQuery = false
	body.CustomPhysicalProperties = PhysicalProperties.new(1.4, 0.6, 0.12, 1, 1)
	model:PivotTo(CFrame.lookAlong(origin, Vector3.new(dir.X, 0, dir.Z) + Vector3.new(0, 0, 1e-3)))
	model:SetAttribute("Reveil", "Vol")
	model.Parent = folder
	body:SetNetworkOwner(nil) -- le serveur calcule le vol (même trajectoire pour tous)
	local carry = root.AssemblyLinearVelocity
	body.AssemblyLinearVelocity = Reveil.velocity(dir, R) + Vector3.new(carry.X, 0, carry.Z) * 0.5
	body.AssemblyAngularVelocity = Vector3.new(rng:NextNumber(-8, 8), rng:NextNumber(-4, 4), rng:NextNumber(-8, 8))
	local whoosh = sound(body, "ReveilLance", S.ReveilLance)
	if whoosh then
		whoosh:Play()
	end
	local thrown: Thrown = {
		Model = model,
		Body = body,
		Player = player,
		Started = now,
		Slow = 0,
		Hit = false,
		Ends = 0,
		NextNoise = 0,
	}
	body.Touched:Connect(function(other: BasePart)
		if thrown.Hit or other:IsDescendantOf(character) or other:IsDescendantOf(model) then
			return
		end
		thrown.Hit = true -- premier choc : il claque contre le sol ou un mur
		local s = sound(body, "ReveilChoc", S.ReveilChoc)
		if s then
			s:Play()
		end
		NoiseService.Emit(body.Position, R.BruitChute, 0.4)
	end)
	table.insert(flying, thrown)
end

local function startRinging(t: Thrown)
	local body = t.Body
	body.AssemblyLinearVelocity = Vector3.zero
	body.AssemblyAngularVelocity = Vector3.zero
	body.Anchored = true
	t.Model:SetAttribute("Reveil", "Sonne")
	t.Ends = os.clock() + R.Sonnerie
	local s = sound(body, "ReveilSonnerie", S.Reveil, true)
	if s then
		s:Play()
	end
	table.insert(ringing, t)
	BulletinService.Count(t.Player, "Reveil")
end

local function stopSound(t: Thrown)
	local s = t.Body:FindFirstChild("ReveilSonnerie")
	if s and s:IsA("Sound") then
		s:Stop()
		s:Destroy()
	end
end

-- Fin de la sonnerie : le ressort est cassé ; il reste par terre, puis disparaît.
local function wornOut(t: Thrown)
	stopSound(t)
	t.Model:SetAttribute("Reveil", "Casse")
	Debris:AddItem(t.Model, R.Reste)
end

-- Moui l'écrase : il éclate (cloches, marteau et clé partent dans tous les sens).
local function crush(t: Thrown)
	stopSound(t)
	local model = t.Model
	model:SetAttribute("Reveil", "Casse")
	soundAt(t.Body.Position, "ReveilEcrase", S.ReveilEcrase)
	NoiseService.Emit(t.Body.Position, R.BruitChute, 0.4)
	local center = t.Body.Position
	for _, part in model:GetDescendants() do
		if part:IsA("WeldConstraint") then
			part:Destroy()
		end
	end
	for _, part in model:GetChildren() do
		if part:IsA("BasePart") and part ~= t.Body then
			part.Anchored = false
			part.Massless = false
			part.CanCollide = part.Size.Magnitude > 0.2
			local out = part.Position - center
			local flat = Vector3.new(out.X, 0, out.Z)
			local away = if flat.Magnitude > 1e-3 then flat.Unit else Vector3.new(rng:NextNumber(-1, 1), 0, 1).Unit
			part.AssemblyLinearVelocity = away * rng:NextNumber(6, 16) + Vector3.new(0, rng:NextNumber(8, 18), 0)
		end
	end
	t.Body:Destroy()
	Debris:AddItem(model, 6)
end

local function moui(): Vector3?
	local m = CollectionService:GetTagged("Moui")[1]
	if m and m:IsA("Model") and m.Parent == workspace then
		return m:GetPivot().Position
	end
	return nil
end

local function step(dt: number)
	local now = os.clock()
	for i = #flying, 1, -1 do
		local t = flying[i]
		local body = t.Body
		if not body.Parent then
			table.remove(flying, i)
			continue
		end
		if body.Position.Y < -60 then
			t.Model:Destroy()
			table.remove(flying, i)
			continue
		end
		if body.AssemblyLinearVelocity.Magnitude < 2.5 then
			t.Slow += dt
		else
			t.Slow = 0
		end
		if t.Slow >= 0.25 or now - t.Started > R.VolMax then
			table.remove(flying, i)
			startRinging(t)
		end
	end

	local mouiAt = moui()
	for i = #ringing, 1, -1 do
		local t = ringing[i]
		if not t.Body.Parent then
			table.remove(ringing, i)
			continue
		end
		local p = t.Body.Position
		if
			mouiAt
			and Vector3.new(mouiAt.X - p.X, 0, mouiAt.Z - p.Z).Magnitude <= R.Ecrase
			and math.abs(mouiAt.Y - p.Y) < 9
		then
			table.remove(ringing, i)
			crush(t)
		elseif now >= t.Ends then
			table.remove(ringing, i)
			wornOut(t)
		elseif now >= t.NextNoise then
			t.NextNoise = now + 0.3
			NoiseService.Emit(p + Vector3.new(0, 1.5, 0), R.Bruit, 0.45)
		end
	end
end

---------------------------------------------------------------------------------------
-- Partie

-- Nouvelle partie : plus aucun réveil en main ni par terre, et de nouveaux sur des places
-- tirées au hasard.
function ReveilService.Reset()
	for _, player in Players:GetPlayers() do
		player:SetAttribute("ReveilEnMain", nil)
		removeHand(player)
	end
	table.clear(flying)
	table.clear(ringing)
	folder:ClearAllChildren()
	local order = {}
	for i = 1, #spots do
		order[i] = i
	end
	for i = #order, 2, -1 do
		local j = rng:NextInteger(1, i)
		order[i], order[j] = order[j], order[i]
	end
	-- Plus ou moins de réveils selon la difficulté (attribut « Difficulte » de workspace).
	local count =
		Difficulte.count(R.Nombre, Difficulte.level(Config.Difficulte, workspace:GetAttribute("Difficulte")), "Reveils")
	for i = 1, math.min(count, #order) do
		place(Reveil.restOn(spots[order[i]]))
	end
end

local function watch()
	for _, player in Players:GetPlayers() do
		local root, humanoid = rootOf(player)
		if root and humanoid and player:GetAttribute("Etat") == nil and not player:GetAttribute("Cache") then
			lastGround[player] = root.Position - Vector3.new(0, humanoid.HipHeight + root.Size.Y / 2, 0)
		end
	end
end

function ReveilService.Init()
	remote = Instance.new("RemoteEvent")
	remote.Name = "Reveil"
	remote.Parent = ReplicatedStorage:WaitForChild("Remotes")
	folder = Instance.new("Folder")
	folder.Name = "Reveils"
	folder.Parent = workspace
end

function ReveilService.Start()
	if not R.Actif then
		return
	end
	for _, spot in CollectionService:GetTagged("PlaceReveil") do
		if spot:IsA("BasePart") then
			table.insert(spots, spot.CFrame)
		end
	end
	remote.OnServerEvent:Connect(function(player: Player, action: unknown, look: unknown)
		if action == "Lancer" then
			throw(player, look)
		end
	end)

	local function onPlayer(player: Player)
		player:GetAttributeChangedSignal("Etat"):Connect(function()
			local state = player:GetAttribute("Etat")
			if state == "Emporte" or state == "Prisonnier" then
				drop(player) -- là où Moui l'a attrapé
			elseif state ~= nil and player:GetAttribute("ReveilEnMain") then
				player:SetAttribute("ReveilEnMain", nil) -- sorti, ou de retour au parloir
				removeHand(player)
			end
		end)
		player.CharacterAdded:Connect(function()
			-- Nouveau personnage : le réveil (s'il en avait un) est déjà tombé.
			player:SetAttribute("ReveilEnMain", nil)
		end)
		player.CharacterRemoving:Connect(function()
			if player:GetAttribute("Etat") == nil then
				drop(player)
			end
		end)
	end
	Players.PlayerAdded:Connect(onPlayer)
	for _, player in Players:GetPlayers() do
		onPlayer(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		drop(player)
		lastGround[player] = nil
		lastThrow[player] = nil
	end)

	ReveilService.Reset()
	CageService.OnDefeat(ReveilService.Reset)
	-- La difficulté est choisie au départ de la partie (LobbyService) : réveils remis.
	workspace:GetAttributeChangedSignal("Difficulte"):Connect(ReveilService.Reset)
	print(`[ReveilService] {math.min(R.Nombre, #spots)} réveils posés ({#spots} places).`)

	RunService.Heartbeat:Connect(function(dt)
		local ok, err = pcall(step, dt)
		if not ok then
			warn(`[ReveilService] {err}`)
		end
	end)
	while true do
		task.wait(0.2)
		watch()
	end
end

return ReveilService
