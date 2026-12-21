--[[
	Portes battantes (modèles « Porte » posés ouverts par Map/Builder:hangDoors, Config.Porte).

	  Invite « Fermer » / « Ouvrir » (E, étiquette « PorteInvite », style Custom) sur le
	  battant. Fermer debout claque la porte (bruit de Config.Porte.Claque studs : Moui
	  l'entend), accroupi on la referme doucement. On ne peut pas fermer sur quelqu'un.
	  Fermée, la porte arrête les joueurs, Moui, sa vue et (à moitié) son ouïe.
	  Moui devant une porte fermée la cogne (Hit) puis la défonce (Break) : le battant tombe
	  à plat de l'autre côté et reste par terre jusqu'à la partie suivante.

	Attributs du modèle : Fermee, Cassee, Coups (nombre de coups reçus). Chaque pièce garde
	sa CFrame porte fermée (attribut « Ferme ») ; la position suit l'angle autour de l'axe
	(attribut « Charniere » du modèle).

	  DoorService.Blocking(position, vers) → la porte fermée que Moui doit traverser, ou nil
	  DoorService.Hit(porte), DoorService.Break(porte, depuis), DoorService.Reset()
	  DoorService.Ahead(position, regard, min, max) → une porte ouverte devant quelqu'un
	  DoorService.Slam(porte) → elle claque toute seule (FrissonService ; Moui ne l'entend pas)
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Son = require(ReplicatedStorage.Shared.Son)
local CageService = require(script.Parent:WaitForChild("CageService"))
local NoiseService = require(script.Parent:WaitForChild("NoiseService"))

local P = Config.Porte

export type Door = {
	Model: Model,
	Leaf: BasePart,
	Parts: { BasePart },
	Closed: { [BasePart]: CFrame },
	Transparency: { [BasePart]: number },
	Mesh: BasePart?, -- modèle 3D du battant (DecorService)
	Hinge: CFrame,
	OpenAngle: number,
	Angle: number,
	Target: number,
	Speed: number,
	Fermee: boolean,
	Cassee: boolean,
	Center: Vector3, -- centre du battant fermé
	Along: Vector3, -- le long du mur
	Normal: Vector3, -- perpendiculaire au mur
	Width: number,
	Height: number,
	Floor: number,
	Prompt: ProximityPrompt,
	Last: number,
}

local DoorService = {}

local doors: { Door } = {}
local moving: { [Door]: boolean } = {}

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function pose(door: Door, angle: number)
	door.Angle = angle
	local turn = door.Hinge * CFrame.Angles(0, angle, 0) * door.Hinge:Inverse()
	for _, part in door.Parts do
		part.CFrame = turn * door.Closed[part]
	end
end

local function setSolid(door: Door, solid: boolean)
	for _, part in door.Parts do
		part.CanCollide = solid and part == door.Leaf
		part.CanQuery = solid and part ~= door.Mesh
	end
end

local function refreshPrompt(door: Door)
	door.Prompt.ActionText = if door.Fermee then "Ouvrir" else "Fermer"
	door.Prompt.Enabled = not door.Cassee
end

local function animate(door: Door, target: number, duration: number)
	door.Target = target
	door.Speed = math.abs(door.OpenAngle) / math.max(duration, 0.05)
	moving[door] = true
end

-- Quelqu'un (joueur ou Moui) se tient dans l'encadrement : on ne ferme pas sur lui.
local function doorwayBusy(door: Door): boolean
	local roots = {}
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			table.insert(roots, root)
		end
	end
	for _, moui in CollectionService:GetTagged("Moui") do
		local root = moui:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			table.insert(roots, root)
		end
	end
	for _, root in roots do
		local offset = root.Position - door.Center
		if
			math.abs(offset:Dot(door.Along)) < door.Width / 2 + 0.6
			and math.abs(offset:Dot(door.Normal)) < 1.7
			and math.abs(offset.Y) < door.Height
		then
			return true
		end
	end
	return false
end

local function setClosed(door: Door, closed: boolean, quiet: boolean)
	door.Fermee = closed
	door.Model:SetAttribute("Fermee", closed)
	if closed then
		setSolid(door, true)
		animate(door, 0, P.Fermeture)
		NoiseService.Emit(door.Center, if quiet then P.Doux else P.Claque, 0.6)
		Son.play(
			"PorteClaque",
			door.Leaf,
			Config.Sons.Porte * (if quiet then 0.25 else 1),
			Config.Sons.PorteDistance,
			if quiet then 1.15 else 1
		)
	else
		setSolid(door, false)
		animate(door, door.OpenAngle, P.Ouverture)
	end
	refreshPrompt(door)
end

local function onTriggered(door: Door, player: Player)
	if door.Cassee or player:GetAttribute("Etat") ~= nil or player:GetAttribute("Cache") then
		return
	end
	local now = os.clock()
	if now - door.Last < P.Delai then
		return
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not (root and root:IsA("BasePart")) or (root.Position - door.Center).Magnitude > door.Width + 8 then
		return
	end
	if not door.Fermee and doorwayBusy(door) then
		return
	end
	door.Last = now
	local quiet = character ~= nil and character:GetAttribute("Accroupi") == true
	setClosed(door, not door.Fermee, quiet)
end

-- Pièces qui tournent avec la porte (attribut Ferme), modèle 3D compris (DecorService).
local function adopt(door: Door)
	table.clear(door.Parts)
	local turn = door.Hinge * CFrame.Angles(0, door.Angle, 0) * door.Hinge:Inverse()
	for _, part in door.Model:GetDescendants() do
		if part:IsA("BasePart") then
			local closed = part:GetAttribute("Ferme")
			if typeof(closed) == "CFrame" then
				table.insert(door.Parts, part)
				door.Closed[part] = closed
				if part.Parent and part.Parent.Name == "Modele" then
					door.Mesh = part
					if not door.Cassee then
						part.CFrame = turn * closed
					end
				end
				if not door.Cassee then
					door.Transparency[part] = part.Transparency
				end
			end
		end
	end
end

local function setup(model: Model)
	local hinge = model:GetAttribute("Charniere")
	local angle = model:GetAttribute("Angle")
	local leaf = model:FindFirstChild("Battant")
	if typeof(hinge) ~= "CFrame" or typeof(angle) ~= "number" or not (leaf and leaf:IsA("BasePart")) then
		return
	end
	local closedLeaf = leaf:GetAttribute("Ferme")
	if typeof(closedLeaf) ~= "CFrame" then
		return
	end
	local door: Door = {
		Model = model,
		Leaf = leaf,
		Parts = {},
		Closed = {},
		Transparency = {},
		Hinge = hinge,
		OpenAngle = angle,
		Angle = angle,
		Target = angle,
		Speed = 1,
		Fermee = false,
		Cassee = false,
		Center = closedLeaf.Position,
		Along = flat(closedLeaf.RightVector).Unit,
		Normal = flat(closedLeaf.LookVector).Unit,
		Width = leaf.Size.X,
		Height = leaf.Size.Y,
		Floor = closedLeaf.Position.Y - leaf.Size.Y / 2,
		Prompt = nil :: any,
		Last = 0,
	}
	adopt(door)
	-- Le modèle 3D du battant peut arriver après nous.
	model:GetAttributeChangedSignal("Habille"):Connect(function()
		adopt(door)
	end)
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "Porte"
	prompt.Style = Enum.ProximityPromptStyle.Custom
	prompt.ObjectText = "Porte"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 6
	prompt.RequiresLineOfSight = false
	prompt.Parent = leaf
	prompt:AddTag("PorteInvite")
	door.Prompt = prompt
	prompt.Triggered:Connect(function(player)
		onTriggered(door, player)
	end)
	model:SetAttribute("Fermee", false)
	model:SetAttribute("Cassee", false)
	model:SetAttribute("Coups", 0)
	refreshPrompt(door)
	table.insert(doors, door)
end

-- La porte fermée que Moui (au sol en `position`) doit traverser pour aller vers `toward` :
-- le segment passe par le plan de la porte, dans son encadrement, à moins de Portee.
function DoorService.Blocking(position: Vector3, toward: Vector3): Door?
	local best, bestDistance = nil, P.Portee
	for _, door in doors do
		if not door.Fermee or door.Cassee or math.abs(door.Floor - position.Y) > 4 then
			continue
		end
		local distance = flat(door.Center - position).Magnitude
		if distance > bestDistance then
			continue
		end
		local s0 = flat(position - door.Center):Dot(door.Normal)
		local s1 = flat(toward - door.Center):Dot(door.Normal)
		if s0 * s1 > 0 or s0 == s1 then
			continue -- le chemin ne traverse pas cette porte
		end
		local crossing = position + (toward - position) * (s0 / (s0 - s1))
		if math.abs(flat(crossing - door.Center):Dot(door.Along)) > door.Width / 2 + 1 then
			continue -- il passe à côté de l'encadrement
		end
		best, bestDistance = door, distance
	end
	return best
end

-- Coup d'épaule : gros bruit, le battant tremble dans l'encadrement.
function DoorService.Hit(door: Door)
	if door.Cassee then
		return
	end
	local hits = door.Model:GetAttribute("Coups")
	door.Model:SetAttribute("Coups", (if typeof(hits) == "number" then hits else 0) + 1)
	NoiseService.Emit(door.Center, P.BruitCoup, 0.4)
	Son.play("PorteCogne", door.Leaf, Config.Sons.Porte, Config.Sons.PorteDistance)
	moving[door] = nil
	pose(door, (if math.random() < 0.5 then -1 else 1) * math.rad(3))
	task.delay(0.08, function()
		if door.Fermee and not door.Cassee and not moving[door] then
			pose(door, 0)
		end
	end)
end

-- La porte cède : le battant tombe à plat du côté opposé à `from`, le reste disparaît.
function DoorService.Break(door: Door, from: Vector3)
	if door.Cassee then
		return
	end
	door.Cassee, door.Fermee = true, false
	door.Model:SetAttribute("Cassee", true)
	door.Model:SetAttribute("Fermee", false)
	moving[door] = nil
	local side = if (door.Center - from):Dot(door.Normal) >= 0 then 1 else -1
	local closed = door.Closed[door.Leaf]
	local ground = Vector3.new(door.Center.X, door.Floor + door.Leaf.Size.Z / 2 + 0.02, door.Center.Z)
		+ door.Normal * side * (door.Height / 2 + 0.4)
	door.Leaf.CFrame = CFrame.new(ground) * closed.Rotation * CFrame.Angles(math.rad(90) * side, 0, 0)
	for _, part in door.Parts do
		part.CanCollide = false
		part.CanQuery = false
		if part ~= door.Leaf and part ~= door.Mesh then
			part.Transparency = 1
		end
	end
	if door.Mesh then
		door.Mesh.CFrame = door.Leaf.CFrame * closed:Inverse() * door.Closed[door.Mesh]
	end
	NoiseService.Emit(door.Center, P.BruitCasse, 0.8)
	Son.play("PorteCasse", door.Leaf, Config.Sons.Porte, Config.Sons.PorteDistance)
	refreshPrompt(door)
end

-- Une porte ouverte devant quelqu'un (en `position`, regard `look`) : même étage, à une
-- distance entre minD et maxD, dans un cône de 40° autour du regard, encadrement libre.
function DoorService.Ahead(position: Vector3, look: Vector3, minD: number, maxD: number): Door?
	local forward = flat(look)
	if forward.Magnitude < 0.1 then
		return nil
	end
	forward = forward.Unit
	local best, bestDistance = nil, math.huge
	for _, door in doors do
		if door.Fermee or door.Cassee or moving[door] or math.abs(door.Floor - position.Y) > 6 then
			continue
		end
		local offset = flat(door.Center - position)
		local distance = offset.Magnitude
		if distance < minD or distance > maxD or offset.Unit:Dot(forward) < math.cos(math.rad(40)) then
			continue
		end
		if distance < bestDistance and not doorwayBusy(door) then
			best, bestDistance = door, distance
		end
	end
	return best
end

-- La porte claque toute seule (FrissonService) : un courant d'air, puis elle se ferme d'un
-- coup. Elle se rouvre normalement. Moui ne l'entend pas (ce n'est la faute de personne).
function DoorService.Slam(door: Door)
	if door.Fermee or door.Cassee then
		return
	end
	Son.play("Rafale", door.Leaf, Config.Sons.Rafale, Config.Sons.PorteDistance)
	task.delay(0.35, function()
		if door.Fermee or door.Cassee or doorwayBusy(door) then
			return
		end
		door.Fermee = true
		door.Last = os.clock()
		door.Model:SetAttribute("Fermee", true)
		setSolid(door, true)
		animate(door, 0, 0.16)
		Son.play("PorteClaque", door.Leaf, Config.Sons.Porte * 1.25, Config.Sons.PorteDistance, 0.92)
		refreshPrompt(door)
	end)
end

-- Nouvelle partie : toutes les portes ouvertes et entières.
function DoorService.Reset()
	for _, door in doors do
		door.Fermee, door.Cassee = false, false
		moving[door] = nil
		for part, t in door.Transparency do
			part.Transparency = t
		end
		pose(door, door.OpenAngle)
		setSolid(door, false)
		door.Model:SetAttribute("Fermee", false)
		door.Model:SetAttribute("Cassee", false)
		door.Model:SetAttribute("Coups", 0)
		refreshPrompt(door)
	end
end

function DoorService.Start()
	for _, model in CollectionService:GetTagged("Porte") do
		if model:IsA("Model") then
			setup(model)
		end
	end
	CageService.OnDefeat(DoorService.Reset)
	print(`[DoorService] {#doors} portes.`)

	RunService.Heartbeat:Connect(function(dt)
		for door in moving do
			local diff = door.Target - door.Angle
			local step = door.Speed * dt
			if math.abs(diff) <= step then
				pose(door, door.Target)
				moving[door] = nil
			else
				pose(door, door.Angle + math.sign(diff) * step)
			end
		end
	end)
end

return DoorService
