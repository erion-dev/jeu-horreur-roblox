--[[
	Moui Barley en jeu : un PNJ Humanoid piloté par le cerveau Moui/Brain.

	  Corps : le modèle 3D (ModelService) soudé à une HumanoidRootPart invisible ; sans
	  modèle, une silhouette de remplacement. Ses os sont animés côté client
	  (MouiAnimationController) d'après ses attributs et sa vitesse.
	  Sens (toutes les Config.Moui.ThinkInterval s) : vue (cône, portée plus grande si ta
	  lampe est allumée, plus courte si tu es accroupi, murs), il sent un joueur tout
	  proche, ouïe (NoiseService, deux fois moins loin à travers un mur).
	  Déplacements : carte de navigation Moui/NavMap (une grille Moui/NavGrid par étage,
	  construite d'après les vraies pièces de l'internat : son centre reste à NavRadius des
	  murs et des meubles, NavTight quand il se faufile jusqu'à un joueur réfugié entre deux
	  lits ; les escaliers relient les étages) : tout droit si la ligne est
	  libre, sinon un chemin (A*, ou carte des distances pour les dépôts des cages et la
	  ronde ; d'un étage à l'autre par l'escalier le plus court), suivi à chaque image par
	  Moui/Marche (jamais Humanoid:MoveTo, qui s'arrête à 1 stud du point demandé).
	  Son corps ne touche que le sol (groupe de collision « Sol » : NavMap.ground) : la carte de
	  navigation suffit à le tenir loin des murs, et rien ne peut le retenir en route (porte de
	  cage ouverte, objet posé, coéquipier dans l'encadrement). S'il n'avance pas quand même, il
	  est remis un peu plus loin sur son chemin (unblock).
	  Cachettes (HideService) : il ne voit pas un joueur caché. Il ouvre la cachette et
	  l'en tire s'il l'a vu y entrer (il suit sa piste jusqu'au meuble), ou s'il passe
	  tout près (CheckRange) alors qu'il vient d'y entendre respirer.
	  Capture : à portée pendant une poursuite, il prend le joueur sur l'épaule
	  (attribut Etat = « Emporte ») et l'emporte jusqu'à une cage (CageService). Le joueur
	  est soudé à Moui (sans masse, sans collision) : un seul assemblage, piloté par le
	  serveur, qui se déplace sans à-coups chez tout le monde. Il va jusqu'au point de dépôt
	  de la cage la plus proche à pied (posé par la carte), en enfonçant les portes d'un coup ;
	  s'il met bien plus longtemps que prévu, il enferme le joueur directement
	  (Config.Moui.Carry*).

	Début de partie : il attend à côté de son lit de l'infirmerie pendant la cinématique de
	son réveil (attribut « Reveil » de workspace = heure du serveur du départ, jouée par
	chaque client), puis il se dirige pendant Config.Moui.Traque secondes vers le joueur
	libre le plus proche, jusqu'à ce qu'il voie quelqu'un.

	Attributs du modèle workspace.MouiBarley (étiquette « Moui ») : Etat (état du cerveau,
	ou « Attente » au début) et Cible (UserId du joueur poursuivi ou emporté).
]]

local Players = game:GetService("Players")
local PhysicsService = game:GetService("PhysicsService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Cinematique = require(ReplicatedStorage.Shared.Cinematique)
local Config = require(ReplicatedStorage.Shared.Config)
local Consignes = require(ReplicatedStorage.Shared.Consignes)
local Difficulte = require(ReplicatedStorage.Shared.Difficulte)
local Extincteur = require(ReplicatedStorage.Shared.Extincteur)
local Brain = require(script.Parent.Parent:WaitForChild("Moui"):WaitForChild("Brain"))
local CageService = require(script.Parent:WaitForChild("CageService"))
local DoorService = require(script.Parent:WaitForChild("DoorService"))
local HideService = require(script.Parent:WaitForChild("HideService"))
local MapService = require(script.Parent:WaitForChild("MapService"))
local NavGrid = require(script.Parent.Parent:WaitForChild("Moui"):WaitForChild("NavGrid"))
local NavMap = require(script.Parent.Parent:WaitForChild("Moui"):WaitForChild("NavMap"))
local Marche = require(script.Parent.Parent:WaitForChild("Moui"):WaitForChild("Marche"))
local ModelService = require(script.Parent:WaitForChild("ModelService"))
local NoiseService = require(script.Parent:WaitForChild("NoiseService"))

local MouiService = {}

local C = Config.Moui
local SCALE = Config.MouiHeight / 8.2 -- le modèle a été construit pour 8,2 studs
local ROOT_SIZE = Vector3.new(3, 5, 2.6) * SCALE
local HIP = 2 * SCALE
local GROUND = HIP + ROOT_SIZE.Y / 2 -- du sol au centre de la HumanoidRootPart

-- Difficulté de la partie (attribut « Difficulte » de workspace, votée au parloir).
local function night(): Difficulte.Level
	return Difficulte.level(Config.Difficulte, workspace:GetAttribute("Difficulte"))
end
-- Joueur emporté : couché en travers de l'épaule gauche, tête dans le dos.
local CARRY = CFrame.new(-1.3 * SCALE, 2.8 * SCALE, 0.2 * SCALE) * CFrame.Angles(math.rad(90), math.pi, 0)
local LIFT = 0.45 -- secondes pour le hisser sur l'épaule
local CLEAR_RADIUS = 2 * SCALE -- demi-largeur de Moui (et du joueur sur son épaule)
local SLICE = 0.005 -- secondes de calcul par image, au plus, pour préparer la navigation
local PLAN_INTERVAL = 0.4 -- secondes minimum entre deux calculs de chemin

local model: Model
local root: BasePart
local humanoid: Humanoid
local brain: any
local nav: NavMap.Map
local march: any -- Moui/Marche : le chemin qu'il suit
local fields: { [string]: NavMap.Field } = {} -- cartes des distances (dépôts des cages, ronde)
local sightParams = RaycastParams.new()
local overlapParams = OverlapParams.new()
local rng = Random.new()

local active = false
local generation = 0
local huntUntil = 0 -- après son réveil : il se dirige vers le joueur le plus proche (Traque)
local READY_TIMEOUT = 15 -- secondes : on n'attend pas plus un client qui charge encore
local ready: { [Player]: boolean } = {} -- clients prêts à jouer la cinématique (Remotes.Cinematique)
local decision: any = { state = "Attente", speed = 0 }

local lastPlan = 0
local failedGoal: Vector3? = nil -- but sans chemin : on ne le recalcule pas tout de suite
local failedUntil = 0
local stuck = false -- pas de chemin vers son but, ou bloqué plusieurs fois : en changer
local pushes = 0 -- fois où il a été remis sur son chemin sans avoir avancé tout seul entre-temps
local pushedAt = 0
local lowest = 0 -- hauteur du sol le plus bas
local lastGood: Vector3? = nil -- dernier endroit où il était sur la carte (au sol)

-- Joueur emporté.
type Carry = {
	player: Player,
	character: Model,
	root: BasePart,
	humanoid: Humanoid,
	weld: Weld,
	massless: { [BasePart]: boolean },
	cage: any,
	started: number,
	from: CFrame, -- où il était, dans le repère de Moui
	lifted: boolean, -- arrivé sur l'épaule
	limit: number, -- secondes, au plus, pour arriver à la cage (d'après la longueur du chemin)
	lost: number, -- fois où il n'y avait pas de chemin
}
local carry: Carry? = nil
local guard: ((Player) -> boolean)? = nil -- boutique : la médaille peut empêcher une capture
-- Colère (Config.Colere) : niveau 1 à 3 selon le temps depuis son réveil.
local awakeSince = 0
local anger = 1
-- Porte fermée qu'il est en train de défoncer.
-- Porte qu'il cogne : depuis quand, dernier coup, le point de son chemin de l'autre côté et le
-- but qu'il visait (`seen` : dernière fois qu'elle lui barrait le chemin).
type Bash = { door: any, started: number, last: number, toward: Vector3, goal: Vector3, seen: number }
local bash: Bash? = nil
local seenAt: { [Player]: number } = {} -- dernière fois que Moui a vu chaque joueur
local clouds: { Extincteur.Cloud } = {} -- nuages d'extincteur : il n'y voit pas à travers
local rageUntil = 0 -- fou de rage après un jet d'extincteur : un peu plus rapide
local spared: { [Player]: number } = {} -- joueurs qu'il ne voit pas encore (il vient de s'évader)
local frozen = false -- panneau d'administration : statue jusqu'à nouvel ordre

local function groundOf(position: Vector3, height: number): Vector3
	return Vector3.new(position.X, position.Y - height, position.Z)
end

local function mouiGround(): Vector3
	return groundOf(root.Position, GROUND)
end

-- Pour Moui, ce joueur n'existe pas (panneau d'administration, ou il vient de s'évader).
local function ignored(player: Player): boolean
	return player:GetAttribute("Invisible") == true or os.clock() < (spared[player] or 0)
end

-- Personnage d'un joueur libre et vivant : (personnage, racine, humanoïde) ou nil.
local function freeCharacter(player: Player): (Model?, BasePart?, Humanoid?)
	if player:GetAttribute("Etat") ~= nil or ignored(player) then
		return nil, nil, nil
	end
	local character = player.Character
	local hrp = character and character:FindFirstChild("HumanoidRootPart")
	local hum = character and character:FindFirstChildOfClass("Humanoid")
	if not (character and hrp and hrp:IsA("BasePart") and hum and hum.Health > 0) then
		return nil, nil, nil
	end
	return character, hrp, hum
end

local function playerGround(hrp: BasePart, hum: Humanoid): Vector3
	return groundOf(hrp.Position, hum.HipHeight + hrp.Size.Y / 2)
end

local function refreshFilter()
	local list: { Instance } = { model }
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(list, player.Character)
		end
	end
	sightParams.FilterDescendantsInstances = list
	overlapParams.FilterDescendantsInstances = list
end

local function clear(from: Vector3, to: Vector3): boolean
	return workspace:Raycast(from, to - from, sightParams) == nil
end

---------------------------------------------------------------------------------------
-- Corps

local function registerGroups()
	for _, name in { "Moui", "Emporte", "Sol" } do
		if not PhysicsService:IsCollisionGroupRegistered(name) then
			PhysicsService:RegisterCollisionGroup(name)
		end
	end
	-- Un joueur emporté ne touche plus rien (il est tenu par Moui).
	for _, other in { "Default", "Moui", "Emporte", "Sol" } do
		PhysicsService:CollisionGroupSetCollidable("Emporte", other, false)
	end
	-- Moui ne touche que le sol (les planchers entrent dans le groupe « Sol » au démarrage) : ni
	-- les murs (sa carte de navigation l'en tient loin), ni rien qui puisse le coincer.
	PhysicsService:CollisionGroupSetCollidable("Moui", "Default", false)
	PhysicsService:CollisionGroupSetCollidable("Moui", "Moui", false)
	PhysicsService:CollisionGroupSetCollidable("Moui", "Sol", true)
end

-- Silhouette de remplacement si le modèle 3D n'est pas disponible.
local function placeholder(): Model
	local m = Instance.new("Model")
	local function part(name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?)
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size * SCALE
		p.CFrame = cf
		p.Color = color
		p.Material = material or Enum.Material.SmoothPlastic
		p.Parent = m
		return p
	end
	local dark = Color3.fromRGB(28, 24, 22)
	part("Corps", Vector3.new(2.6, 5.2, 1.6), CFrame.new(0, 4.2 * SCALE, 0), dark)
	part("Tete", Vector3.new(1.6, 1.8, 1.6), CFrame.new(0, 7.3 * SCALE, 0), dark)
	for _, x in { -0.35, 0.35 } do
		part(
			"Oeil",
			Vector3.new(0.25, 0.18, 0.1),
			CFrame.new(x * SCALE, 7.5 * SCALE, -0.82 * SCALE),
			Color3.fromRGB(255, 40, 30),
			Enum.Material.Neon
		)
	end
	return m
end

-- Repère de Moui d'après ses os (bras gauche → bras droit), sinon celui du modèle.
local function forwardOf(m: Model): Vector3
	local left = m:FindFirstChild("BrasG", true)
	local right = m:FindFirstChild("BrasD", true)
	if left and right and left:IsA("Bone") and right:IsA("Bone") then
		local side = right.WorldPosition - left.WorldPosition
		side = Vector3.new(side.X, 0, side.Z)
		if side.Magnitude > 0.5 then
			return Vector3.yAxis:Cross(side.Unit)
		end
	end
	local look = m:GetPivot().LookVector
	look = Vector3.new(look.X, 0, look.Z)
	return if look.Magnitude > 0.1 then look.Unit else -Vector3.zAxis
end

local function loadBody(): Model
	local m = ModelService.Get("MouiBarley")
	if m then
		-- On garde notre propre Humanoid : on retire ce que l'import aurait pu ajouter.
		for _, d in m:GetDescendants() do
			if d:IsA("Humanoid") or d:IsA("AnimationController") then
				d:Destroy()
			elseif d.Name == "HumanoidRootPart" and d:IsA("BasePart") then
				d.Name = "RacineImport"
			end
		end
		if not m:FindFirstChildWhichIsA("Bone", true) then
			warn("[MouiService] Le modèle de Moui n'a pas d'os : il se déplacera sans animation.")
		end
	else
		warn("[MouiService] Modèle de Moui indisponible : silhouette de remplacement.")
		m = placeholder()
	end
	return m :: Model
end

local function rigBody(m: Model): Model
	-- Pieds au sol, racine centrée sur le bassin.
	local cframe, size = m:GetBoundingBox()
	local bottom = cframe.Position.Y - size.Y / 2
	local center = cframe.Position
	local pelvis = m:FindFirstChild("Bassin", true)
	if pelvis and pelvis:IsA("Bone") then
		center = pelvis.WorldPosition
	end
	local base = Vector3.new(center.X, bottom, center.Z)
	local forward = forwardOf(m)

	local hrp = Instance.new("Part")
	hrp.Name = "HumanoidRootPart"
	hrp.Size = ROOT_SIZE
	hrp.Transparency = 1
	hrp.CanCollide = true
	hrp.CanTouch = false
	hrp.CanQuery = false
	hrp.CollisionGroup = "Moui"
	hrp.RootPriority = 127 -- reste la racine quand un joueur emporté lui est soudé
	hrp.CFrame = CFrame.lookAt(base + Vector3.new(0, GROUND, 0), base + Vector3.new(0, GROUND, 0) + forward)
	hrp.Parent = m

	for _, part in m:GetDescendants() do
		if part:IsA("BasePart") and part ~= hrp then
			part.Anchored = false
			part.CanCollide = false
			part.CanTouch = false
			part.CanQuery = false
			part.Massless = true
			part.CollisionGroup = "Moui"
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = hrp
			weld.Part1 = part
			weld.Parent = hrp
		end
	end
	m.PrimaryPart = hrp

	local hum = Instance.new("Humanoid")
	hum.RigType = Enum.HumanoidRigType.R15
	hum.HipHeight = HIP
	hum.RequiresNeck = false
	hum.BreakJointsOnDeath = false
	hum.AutomaticScalingEnabled = false
	hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	hum.MaxHealth = math.huge
	hum.Health = math.huge
	hum.UseJumpPower = true
	hum.JumpPower = 0
	hum.WalkSpeed = 0
	for _, state in
		{
			Enum.HumanoidStateType.FallingDown,
			Enum.HumanoidStateType.Ragdoll,
			Enum.HumanoidStateType.Climbing,
			Enum.HumanoidStateType.Swimming,
			Enum.HumanoidStateType.Seated,
			Enum.HumanoidStateType.Jumping,
			Enum.HumanoidStateType.Flying,
			Enum.HumanoidStateType.PlatformStanding,
			Enum.HumanoidStateType.Dead,
		}
	do
		hum:SetStateEnabled(state, false)
	end
	hum.Parent = m

	m.Name = "MouiBarley"
	m.ModelStreamingMode = Enum.ModelStreamingMode.Persistent -- toujours chargé chez les clients
	m:AddTag("Moui")
	return m
end

local function placeAtStart()
	local start = C.StartPosition + Vector3.new(0, GROUND, 0)
	root.AssemblyLinearVelocity = Vector3.zero
	model:PivotTo(CFrame.lookAt(start, start + Vector3.zAxis)) -- vers le sud, comme à la fin de la cinématique
	humanoid:Move(Vector3.zero)
end

---------------------------------------------------------------------------------------
-- Sens

local function sense(position: Vector3): ({ any }, Vector3?)
	local eye = position + Vector3.new(0, C.EyeHeight * SCALE, 0)
	local look = root.CFrame.LookVector
	local rule = Consignes.get(Config.Consignes, workspace:GetAttribute("Consigne")) -- règle de la nuit
	local seen = {}
	for _, player in Players:GetPlayers() do
		local character, hrp, hum = freeCharacter(player)
		if not (character and hrp and hum) or HideService.IsHidden(player) then
			continue
		end
		local head = character:FindFirstChild("Head")
		local targets = { hrp.Position }
		if head and head:IsA("BasePart") then
			table.insert(targets, head.Position)
		end
		local distance = (hrp.Position - eye).Magnitude
		local visible = false
		if Brain.flat(hrp.Position, position) <= C.SenseRange then
			-- Tout proche : il le sent, même dans son dos, s'il n'y a pas de mur entre eux.
			visible = clear(position + Vector3.new(0, GROUND, 0), hrp.Position)
		else
			local attachment = head and head:FindFirstChild("LampeTorche")
			local light = attachment and attachment:FindFirstChild("Faisceau")
			local lampOn = light ~= nil and light:IsA("SpotLight") and light.Enabled
			local range = Brain.sightRange(C, lampOn, character:GetAttribute("Accroupi") == true)
				* Config.Colere.Vue[anger]
				* night().Vue
				* rule.Vue
			if distance <= range and Brain.inCone(eye, look, hrp.Position, C.SightAngle) then
				for _, target in targets do
					if clear(eye, target) and not Extincteur.blocked(clouds, eye, target, os.clock()) then
						visible = true
						break
					end
				end
			end
		end
		if visible then
			table.insert(seen, { id = player, position = playerGround(hrp, hum) })
		end
	end

	-- Ouïe : le bruit qui dépasse le plus de son rayon (réduit par les murs).
	local ear = position + Vector3.new(0, 5 * SCALE, 0)
	local heard, best = nil, 0
	for _, source in NoiseService.GetSources() do
		if source.Player and (source.Player:GetAttribute("Etat") ~= nil or HideService.IsHidden(source.Player)) then
			continue -- un prisonnier qui s'agite ne l'attire pas
		elseif source.Player and ignored(source.Player) then
			continue
		end
		local distance = Brain.flat(source.Position, position)
		local radius = source.Radius * Config.Colere.Ouie[anger] * night().Ouie * rule.Ouie
		if distance > radius then
			continue
		end
		if not clear(ear, source.Position) then
			radius *= C.WallHearing
		end
		if distance <= radius and radius - distance > best then
			-- Là où il ira voir : au sol (celui du joueur, ou de l'étage du bruit).
			local _, hrp, hum = nil, nil, nil
			if source.Player then
				_, hrp, hum = freeCharacter(source.Player)
			end
			local ground = if hrp and hum
				then playerGround(hrp, hum)
				else Vector3.new(source.Position.X, MapService.FloorAt(source.Position.Y), source.Position.Z)
			heard, best = ground, radius - distance
		end
	end
	return seen, heard
end

---------------------------------------------------------------------------------------
-- Déplacements

local function keyOf(point: Vector3): string
	return string.format("%.1f %.1f %.1f", point.X, point.Y, point.Z)
end

local function stop()
	march:stop()
	humanoid:Move(Vector3.zero)
end

-- Un endroit dégagé à quelques pas, le plus possible du côté de `goal` : là où il laisse tomber
-- le joueur qu'il portait.
local function openSpot(position: Vector3, goal: Vector3): Vector3?
	local toGoal = Vector3.new(goal.X - position.X, 0, goal.Z - position.Z)
	local forward = if toGoal.Magnitude > 0.1 then toGoal.Unit else Vector3.xAxis
	local best, bestScore = nil, -math.huge
	for i = 0, 7 do
		local dir = CFrame.Angles(0, i * math.pi / 4, 0):VectorToWorldSpace(forward)
		for _, distance in { 4, 2.5 } do
			local spot = position + dir * distance * SCALE
			local free = NavMap.isFree(nav, spot)
			for _, height in { 2.5, 7 } do
				if not free then
					break
				end
				local up = Vector3.new(0, height * SCALE, 0)
				if
					#workspace:GetPartBoundsInRadius(spot + up, CLEAR_RADIUS, overlapParams) > 0
					or workspace:Spherecast(position + up, 1.2 * SCALE, spot - position, sightParams)
				then
					free = false
				end
			end
			if free then
				local score = dir:Dot(forward) + distance * 0.1
				if score > bestScore then
					best, bestScore = spot, score
				end
				break
			end
		end
	end
	return best
end

-- Longueur du chemin à pied jusqu'à `to` (math.huge : pas de chemin). Immédiate pour un but
-- fixe (dépôt de cage, point de ronde).
local function walkTo(from: Vector3, to: Vector3): number
	return NavMap.distance(nav, from, to, fields[keyOf(to)])
end

-- Calcule le chemin vers `goal` : carte des distances si c'est un but fixe (dépôt de cage,
-- point de ronde), sinon A*. Faux s'il n'y en a pas.
local function plan(position: Vector3, goal: Vector3): boolean
	lastPlan = os.clock()
	local field = fields[keyOf(goal)]
	local points = if field then NavMap.followField(nav, field, position) else NavMap.findPath(nav, position, goal)
	if not points then
		march:stop()
		failedGoal, failedUntil = goal, os.clock() + 2
		return false
	end
	march:follow(points, goal)
	return true
end

-- Il devrait avancer mais n'avance pas (ou tourne en rond) : on le remet un peu plus loin sur
-- son chemin, là où il devrait être. Plusieurs fois de suite pour rien : le cerveau change de but.
local function unblock(position: Vector3)
	local now = os.clock()
	pushes = if now - pushedAt < 4 then pushes + 1 else 1
	pushedAt = now
	-- (Jamais vu dans les tests : à lire dans la console du serveur, touche F9, si ça arrive.)
	warn(string.format("[MouiService] Moui bloqué en (%.0f, %.0f, %.0f) : remis.", position.X, position.Y, position.Z))
	local spot = march:ahead(position, 1.5 * pushes)
	if spot then
		root.CFrame = root.CFrame.Rotation + (spot + Vector3.new(0, GROUND + 0.1, 0))
	end
	march:rest()
	if pushes >= 4 then
		pushes = 0
		stuck = not carry
	end
end

-- À chaque image : un pas le long du chemin.
local function follow(dt: number)
	local position = mouiGround()
	local direction = march:step(position, humanoid.WalkSpeed, dt)
	humanoid:Move(direction or Vector3.zero)
	if march:lost() then
		march:stop() -- (move recalculera un chemin depuis là où il est)
	elseif humanoid.WalkSpeed > 0 and march:blocked() then
		unblock(position)
	end
end

local function move(position: Vector3, goal: Vector3?, speed: number)
	humanoid.WalkSpeed = speed
	if not goal or speed <= 0 or Brain.flat(position, goal) < 1.5 then
		stop()
		return
	end
	if march.arrived and Brain.flat(march.arrived, goal) < 1 then
		return -- il y est, ou le plus près possible (le but est contre un mur, un meuble)
	end
	local now = os.clock()
	local points = NavMap.straight(nav, position, goal)
	if points then
		march:follow(points, goal) -- tout droit, rien ne gêne
	elseif march.points == nil or Brain.flat(march.goal, goal) > 3 then
		local failed = failedGoal ~= nil and now < failedUntil and Brain.flat(failedGoal, goal) < 3
		if failed then
			stuck = true
		elseif now - lastPlan > PLAN_INTERVAL and not plan(position, goal) then
			stuck = true -- but inaccessible : le cerveau en choisira un autre
		end
	end
end

---------------------------------------------------------------------------------------
-- Capture

local function releaseCarry(imprison: boolean)
	local c = carry
	if not c then
		return
	end
	carry = nil
	c.weld:Destroy()
	if c.character.Parent and c.player.Character == c.character then
		for part, massless in c.massless do
			if part.Parent then
				part.Massless = massless
				part.CollisionGroup = "Default"
			end
		end
		c.humanoid.PlatformStand = false
		if imprison and c.player.Parent then
			-- Dans la même image que la soudure défaite : la cage l'ancre dedans, puis lui
			-- rend la main (CageService.Imprison).
			CageService.Imprison(c.player, c.cage)
		else
			CageService.Cancel(c.cage)
			if c.player.Parent then
				c.player:SetAttribute("Etat", nil)
			end
			-- Le joueur reprend la main sur son personnage.
			if c.player.Parent and c.root.Parent then
				pcall(c.root.SetNetworkOwner, c.root, c.player)
			end
		end
	else
		CageService.Cancel(c.cage)
	end
	brain:endCapture(mouiGround())
end

-- Étourdi (boutique : seconde chance, trousseau, médaille) : il n'attrape personne.
local function dazed(): boolean
	return brain ~= nil and (brain.ignore or 0) > 0
end

-- Hisse le joueur attrapé jusqu'à l'épaule, en passant devant et au-dessus.
local function hoist()
	local c = carry
	if not c or c.lifted then
		return
	end
	local s = math.clamp((os.clock() - c.started) / LIFT, 0, 1)
	s = s * s * (3 - 2 * s)
	c.lifted = s >= 1
	local arc = math.sin(math.pi * s) * SCALE
	c.weld.C0 = CFrame.new(0, 1.1 * arc, -0.7 * arc) * c.from:Lerp(CARRY, s)
end

local function capture(player: Player)
	local character, hrp, hum = freeCharacter(player)
	if not (character and hrp and hum) then
		return
	end
	if guard and guard(player) then
		return -- la médaille porte-bonheur : il glisse entre ses mains (Moui étourdi)
	end
	local ground = mouiGround()
	local cage = CageService.Reserve(player, ground, walkTo)
	if not cage then
		return -- pas de cage sur la carte
	end
	local length = walkTo(ground, cage.Drop)
	if length == math.huge then
		length = Brain.flat(ground, cage.Drop) * 1.5
	end
	player:SetAttribute("Etat", "Emporte")
	-- Sur l'épaule : sans masse ni collision, soudé à Moui, son humanoïde ne lutte plus.
	local massless = {}
	for _, part in character:GetDescendants() do
		if part:IsA("BasePart") then
			massless[part] = part.Massless
			part.Massless = true
			part.CollisionGroup = "Emporte"
		end
	end
	hum.PlatformStand = true
	hrp.Anchored = false -- (sinon Moui serait ancré avec lui)
	-- Attrapé là où il est (à portée de bras), puis hissé en un arc (hoist).
	local from = root.CFrame:ToObjectSpace(hrp.CFrame)
	if from.Position.Magnitude > 5 * SCALE then
		from = from.Rotation + from.Position.Unit * 5 * SCALE
	end
	hrp.CFrame = root.CFrame * from
	local weld = Instance.new("Weld")
	weld.Name = "PriseDeMoui"
	weld.Part0 = root
	weld.Part1 = hrp
	weld.C0 = from
	weld.Parent = root
	pcall(root.SetNetworkOwner, root, nil) -- tout l'assemblage reste au serveur
	carry = {
		player = player,
		character = character,
		root = hrp,
		humanoid = hum,
		weld = weld,
		massless = massless,
		cage = cage,
		started = os.clock(),
		from = from,
		lifted = false,
		limit = math.min(C.CarryTimeout, length / C.Speeds.Capture * 1.3 + C.CarryMargin),
		lost = 0,
	}
	brain:startCapture(player, cage.Drop)
	stop()
end

-- Vrai si Moui voyait ce joueur juste au moment où il est entré dans sa cachette.
local function sawHiding(player: Player, h: any): boolean
	return (seenAt[player] or -math.huge) >= h.EnteredAt - Config.Cachette.SeenGrace
end

-- Ouvre une cachette devant laquelle il se trouve, s'il a une raison de la fouiller.
local function checkHiding(position: Vector3)
	if dazed() then
		return
	end
	local now = os.clock()
	for player, h in HideService.GetHidden() do
		if ignored(player) or Brain.flat(position, h.Spot.Front) > Config.Cachette.CheckRange then
			continue
		end
		local heard = now - h.LastBreath <= Config.Cachette.BreathMemory
		if heard or sawHiding(player, h) then
			HideService.ForceOut(player)
			capture(player)
			return
		end
	end
end

-- Le joueur libre (et pas caché) le plus proche : là où il va juste après son réveil.
local function nearestPlayer(position: Vector3): Vector3?
	local best, bestDistance = nil, math.huge
	for _, player in Players:GetPlayers() do
		local _, hrp, hum = freeCharacter(player)
		if hrp and hum and not HideService.IsHidden(player) then
			local ground = playerGround(hrp, hum)
			local distance = Brain.flat(position, ground)
			if distance < bestDistance then
				best, bestDistance = ground, distance
			end
		end
	end
	return best
end

-- Pendant une poursuite : le joueur libre le plus proche à portée de bras.
local function tryCatch(position: Vector3, seen: { any })
	if dazed() then
		return
	end
	local best, bestDistance = nil, C.CatchRange
	for _, s in seen do
		local _, hrp = freeCharacter(s.id)
		if hrp and math.abs(hrp.Position.Y - (position.Y + GROUND)) < 6 then
			local distance = Brain.flat(position, hrp.Position)
			if distance <= bestDistance then
				best, bestDistance = s.id, distance
			end
		end
	end
	if best then
		capture(best)
	end
end

---------------------------------------------------------------------------------------
-- Boucle

-- Au plus près de son but : un but contre un mur ou un meuble n'est jamais atteint pile, et il
-- attendait devant pour rien.
local function arrived(): boolean
	local goal = decision.goal
	return march.arrived ~= nil and goal ~= nil and Brain.flat(march.arrived, goal) < 1
end

local function think(dt: number)
	if not active or frozen or CageService.IsDefeated() then
		if humanoid.WalkSpeed ~= 0 then
			humanoid.WalkSpeed = 0
			stop()
		end
		return
	end
	refreshFilter()
	local position = mouiGround()

	-- Colère : plus la partie dure, plus il est rapide et attentif.
	local elapsed = os.clock() - awakeSince
	local level = 1
	local calm = night().Colere -- les paliers arrivent plus tôt (Cauchemar) ou plus tard
	for _, threshold in Config.Colere.Paliers do
		if elapsed >= threshold * calm then
			level += 1
		end
	end
	brain.anger = level
	if level ~= anger then
		anger = level
		model:SetAttribute("Colere", anger)
	end

	if carry then
		local c = carry
		if not (c.character.Parent and c.player.Character == c.character and c.player.Parent and c.weld.Parent) then
			releaseCarry(false)
		else
			-- Arrivé devant la cage. Ou, au cas où : pas de chemin, ou bien plus long que prévu ;
			-- il enferme le joueur plutôt que de rester coincé avec lui.
			if stuck then
				c.lost += 1
			end
			local late = os.clock() - c.started > c.limit
			if Brain.flat(position, c.cage.Drop) < 3 or c.lost >= 3 or late then
				releaseCarry(true)
			end
		end
	end

	local seen, heard = sense(position)
	local now = os.clock()
	local hunting = now < huntUntil
	if hunting then
		if #seen > 0 or carry or decision.state == "Repere" or decision.state == "Poursuite" then
			huntUntil, hunting = 0, false -- il a trouvé quelqu'un : il redevient lui-même
		else
			heard = nearestPlayer(position) or heard -- comme s'il entendait le plus proche
		end
	end
	for _, s in seen do
		seenAt[s.id] = now
	end
	local targetPosition = nil
	local target = brain.target
	if typeof(target) == "Instance" and target:IsA("Player") then
		local h = HideService.Get(target)
		if h then
			-- Il l'a vu se cacher : sa piste mène droit au meuble.
			if sawHiding(target, h) then
				targetPosition = h.Spot.Front
			end
		else
			local _, hrp, hum = freeCharacter(target)
			if hrp and hum then
				targetPosition = playerGround(hrp, hum)
			end
		end
	end
	decision = brain:update(dt, {
		position = position,
		seen = if carry then {} else seen,
		heard = heard,
		targetPosition = targetPosition,
		stuck = stuck,
		arrived = arrived(),
	})
	stuck = false

	if decision.state == "Poursuite" and not carry then
		tryCatch(position, seen)
	end
	if not carry then
		checkHiding(position)
	end
	if carry then
		decision.goal = carry.cage.Drop
	end

	-- Une porte fermée lui barre le chemin : il s'arrête, la cogne, puis la défonce.
	local door = nil
	local goal = decision.goal
	if goal and decision.speed > 0 then
		-- (En cognant, il s'arrête et oublie son chemin : on garde le point qu'il visait, sinon
		-- une porte qui n'est pas en ligne droite vers le but ne céderait jamais.)
		local toward = march.target or goal
		if bash and Brain.flat(bash.goal, goal) < 12 then
			toward = bash.toward
		end
		door = DoorService.Blocking(position, toward) or DoorService.Blocking(position, goal)
		if door then
			local b = bash
			if not b or b.door ~= door then
				bash = { door = door, started = now, last = 0, toward = toward, goal = goal, seen = now }
			else
				b.toward, b.seen = toward, now
			end
		end
	end
	local b = bash
	if door and b then
		humanoid.AutoRotate = false
		humanoid.WalkSpeed = 0
		stop()
		decision.face = door.Center
		if now - b.last >= Config.Porte.Coup then
			b.last = now
			DoorService.Hit(door)
		end
		-- (Un joueur sur l'épaule : d'un coup d'épaule, sans s'attarder.)
		if now - b.started >= (if carry then Config.Porte.DefonceEmporte else Config.Porte.Defonce) then
			DoorService.Break(door, position)
			bash = nil
		end
		model:SetAttribute("Defonce", true)
		model:SetAttribute("Etat", decision.state)
		local victim = decision.target
		model:SetAttribute(
			"Cible",
			if typeof(victim) == "Instance" and victim:IsA("Player") then victim.UserId else nil
		)
		return
	end
	if b and now - b.seen > 1 then
		bash = nil -- il a changé d'avis (un instant à recalculer son chemin ne compte pas)
	end
	if model:GetAttribute("Defonce") then
		model:SetAttribute("Defonce", nil)
	end

	humanoid.AutoRotate = decision.face == nil
	local speed = decision.speed
	if hunting and decision.state == "Alerte" then
		speed = math.max(speed, C.TraqueSpeed)
	end
	if now < rageUntil then
		speed *= Config.Extincteur.Rage
	end
	move(position, decision.goal, Difficulte.speed(Config.Difficulte, speed * Config.Colere.Vitesse[anger], night()))

	model:SetAttribute("Etat", decision.state)
	local cible = decision.target
	model:SetAttribute("Cible", if typeof(cible) == "Instance" and cible:IsA("Player") then cible.UserId else nil)
end

local function onHeartbeat(dt: number)
	hoist()
	if frozen then
		return
	end
	if active then
		-- Tombé hors de la carte (jamais vu, mais il disparaîtrait) : là où il était.
		local ground = mouiGround()
		if NavMap.isFree(nav, ground) and math.abs(MapService.FloorAt(ground.Y) - ground.Y) < 0.8 then
			lastGood = ground
		elseif lastGood and ground.Y < lowest - 6 then
			root.AssemblyLinearVelocity = Vector3.zero
			root.CFrame = root.CFrame.Rotation + (lastGood + Vector3.new(0, GROUND, 0))
		end
		if march.points then
			follow(dt)
		end
	end
	-- Repéré : il se tourne vers le joueur pour crier.
	local face = decision.face
	if face and active then
		local pos = root.Position
		local to = Vector3.new(face.X - pos.X, 0, face.Z - pos.Z)
		if to.Magnitude > 0.5 then
			local goal = CFrame.lookAt(pos, pos + to)
			root.CFrame = root.CFrame:Lerp(goal, math.min(1, dt * 8))
		end
	end
end

-- Un joueur a-t-il un personnage dans l'internat (et, si demandé, son client est-il prêt) ?
local function anyCharacter(needReady: boolean): boolean
	for _, player in Players:GetPlayers() do
		local inside = player:GetAttribute("Etat") ~= "Attente" -- (pas au parloir)
		if player.Character and inside and (ready[player] or not needReady) then
			return true
		end
	end
	return false
end

-- Début de partie (ou après une défaite) : il attend dans son lit que la partie commence
-- (attribut « Phase » de workspace = « Partie », LobbyService ; sans parloir, tout de
-- suite), puis la cinématique de son réveil (chaque client la joue à partir de l'heure
-- « Reveil » de workspace), ou StartDelay secondes de calme sans elle ; puis il se met en
-- chasse (Traque) et reprend sa ronde.
local function begin()
	generation += 1
	local gen = generation
	active = false
	huntUntil = 0
	if carry then
		carry.weld:Destroy() -- les personnages sont rechargés par la nouvelle partie
		carry = nil
	end
	brain:reset()
	table.clear(seenAt)
	table.clear(clouds)
	rageUntil = 0
	MouiService.Freeze(false)
	HideService.Forget()
	stop()
	stuck = false
	failedGoal = nil
	lastGood = nil
	table.clear(spared)
	placeAtStart()
	decision = { state = "Attente", speed = 0 }
	model:SetAttribute("Etat", "Attente")
	model:SetAttribute("Cible", nil)
	anger, bash = 1, nil
	model:SetAttribute("Colere", 1)
	model:SetAttribute("Defonce", nil)
	task.spawn(function()
		local cinematic = Config.Cinematique
		local function waiting(): boolean
			local phase = workspace:GetAttribute("Phase")
			return gen == generation and ((phase ~= nil and phase ~= "Partie") or not anyCharacter(false))
		end
		while waiting() do
			task.wait(0.25)
		end
		-- Le client du joueur doit avoir chargé le jeu pour voir la cinématique dès le début.
		local waited = 0
		while cinematic.Actif and not anyCharacter(true) and waited < READY_TIMEOUT do
			waited += task.wait(0.25)
		end
		if gen ~= generation then
			return
		end
		local calm = C.StartDelay
		if cinematic.Actif then
			workspace:SetAttribute("Reveil", workspace:GetServerTimeNow() + cinematic.Avance)
			calm = cinematic.Avance + Cinematique.Duration
		end
		task.wait(calm)
		if gen == generation then
			awakeSince = os.clock()
			active = true
			if cinematic.Actif then
				huntUntil = os.clock() + C.Traque
			end
		end
	end)
end

-- Boutique (seconde chance, trousseau) : Moui ne voit ni n'entend personne pendant
-- `seconds` secondes (le temps que les prisonniers libérés s'enfuient).
function MouiService.Daze(seconds: number)
	if brain then
		brain.ignore = math.max(brain.ignore or 0, seconds)
	end
end

-- Il arrête sa traque et ne cherche personne pendant `seconds` secondes (0 : il redevient
-- lui-même tout de suite). Contrairement à Daze, remplace la durée en cours.
function MouiService.Calm(seconds: number)
	huntUntil = 0
	if brain then
		brain.ignore = math.max(seconds, 0)
	end
end

-- Pendant `seconds` secondes, il ne voit, n'entend ni n'attrape ce joueur-là (PrisonService : le
-- temps de filer après avoir crocheté sa cage). Les autres ne sont pas à l'abri.
function MouiService.Spare(player: Player, seconds: number)
	spared[player] = os.clock() + seconds
end

-- Extincteur en pleine figure (ExtincteurService) : il lâche le joueur qu'il emporte, titube
-- `seconds` secondes sans rien voir ni entendre, puis repart plus vite pendant un moment.
-- → le joueur lâché, s'il y en avait un ; faux s'il n'est pas réveillé.
function MouiService.Blind(seconds: number): (boolean, Player?)
	if not active or CageService.IsDefeated() then
		return false, nil
	end
	local c = carry
	local dropped = c and c.player
	releaseCarry(false)
	if c and c.root.Parent then
		-- Debout, à côté de lui, du côté où il y a de la place.
		local ground = mouiGround()
		local spot = openSpot(ground, ground - root.CFrame.LookVector * 4) or ground
		local up = c.humanoid.HipHeight + c.root.Size.Y / 2
		c.root.CFrame = CFrame.new(spot + Vector3.new(0, up, 0)) * root.CFrame.Rotation
		c.root.AssemblyLinearVelocity = Vector3.zero
	end
	bash = nil
	model:SetAttribute("Defonce", nil)
	brain:blind(seconds)
	stop()
	decision = brain:decide()
	model:SetAttribute("Etat", "Aveugle")
	model:SetAttribute("Cible", nil)
	rageUntil = os.clock() + seconds + Config.Extincteur.RageDuree
	return true, dropped
end

-- Nuage opaque pendant `seconds` secondes : Moui ne voit personne à travers.
function MouiService.AddCloud(position: Vector3, radius: number, seconds: number)
	local now = os.clock()
	for i = #clouds, 1, -1 do
		if now >= clouds[i].Ends then
			table.remove(clouds, i)
		end
	end
	table.insert(clouds, { Position = position, Radius = radius, Ends = now + seconds })
end

-- Panneau d'administration : il se fige (attribut « Fige » du modèle) jusqu'à la prochaine
-- demande ou la prochaine partie.
function MouiService.Freeze(on: boolean)
	if frozen == on then
		return
	end
	frozen = on
	model:SetAttribute("Fige", if on then true else nil)
	if on then
		model:SetAttribute("Etat", "Attente")
		model:SetAttribute("Cible", nil)
	elseif march then
		march:rest() -- (il n'était pas coincé)
	end
end

function MouiService.IsFrozen(): boolean
	return frozen
end

-- Longueur du chemin à pied entre deux points au sol (à vol d'oiseau tant que la carte de
-- navigation n'est pas prête ; math.huge : pas de chemin).
function MouiService.Walk(from: Vector3, to: Vector3): number
	return if nav then walkTo(from, to) else Brain.flat(from, to)
end

-- Vrai s'il est réveillé et que la partie n'est pas finie.
function MouiService.IsAwake(): boolean
	return active and not CageService.IsDefeated()
end

-- Panneau d'administration : passe tout de suite à ce niveau de colère (1 à 3), comme si la
-- partie durait depuis assez longtemps.
function MouiService.SetAnger(level: number)
	local after = if level > 1 then Config.Colere.Paliers[level - 1] else 0
	awakeSince = os.clock() - (after or 0) * night().Colere
end

-- Boutique (médaille porte-bonheur) : fn(joueur) rend vrai pour empêcher sa capture (fn
-- étourdit Moui elle-même avec MouiService.Daze).
function MouiService.SetGuard(fn: (Player) -> boolean)
	guard = fn
end

function MouiService.Init()
	registerGroups()
	-- Chaque client annonce qu'il est prêt à jouer la cinématique (CinematicController).
	local remote = Instance.new("RemoteEvent")
	remote.Name = "Cinematique"
	remote.OnServerEvent:Connect(function(player: Player, message: unknown)
		if message == "Pret" then
			ready[player] = true
		end
	end)
	remote.Parent = ReplicatedStorage:WaitForChild("Remotes")
end

function MouiService.Start()
	model = rigBody(loadBody())
	root = model.PrimaryPart :: BasePart
	humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	placeAtStart()
	model:SetAttribute("Etat", "Attente") -- il ne fait rien tant que sa navigation n'est pas prête
	model.Parent = workspace
	root:SetNetworkOwner(nil)

	-- Carte de navigation d'après les vraies pièces de l'internat : une grille par étage. Le
	-- calcul prend plus d'une seconde : par petites tranches, sinon tout le jeu se figerait.
	local slice = os.clock()
	local function breathe()
		if os.clock() - slice > SLICE then
			task.wait()
			slice = os.clock()
		end
	end
	local started = os.clock()
	local options = MapService.GetNavigation()
	options.cell = C.NavCell
	options.radius = C.NavRadius
	options.tight = C.NavTight
	options.height = C.NavHeight
	options.breathe = breathe
	local parts = workspace:WaitForChild("Internat"):GetDescendants()
	-- Les sols d'abord : lui seul en dépend, et il ne bouge pas encore.
	for _, part in NavMap.ground(parts, options) do
		part.CollisionGroup = "Sol"
	end
	for _, level in options.levels do
		lowest = math.min(lowest, level.y)
	end
	nav = NavMap.build(NavGrid, parts, options)
	march = Marche.new(NavMap, nav)
	print(
		`[MouiService] Carte de navigation : {#nav.grids} étages, {#nav.stairs} escaliers, prête en {math.round(
			(os.clock() - started) * 1000
		)} ms.`
	)
	-- Cartes des distances des buts fixes, peu à peu : d'abord les cages, puis la ronde.
	task.spawn(function()
		local goals = CageService.GetDrops()
		for _, point in MapService.GetPatrolPoints() do
			table.insert(goals, point)
		end
		for _, goal in goals do
			local field = NavMap.field(nav, goal, breathe)
			if field then
				fields[keyOf(goal)] = field
			else
				warn(`[MouiService] Aucun accès au but ({goal.X}, {goal.Y}, {goal.Z}).`)
			end
			breathe()
		end
	end)
	sightParams.FilterType = Enum.RaycastFilterType.Exclude
	sightParams.RespectCanCollide = true
	overlapParams.FilterType = Enum.RaycastFilterType.Exclude
	overlapParams.RespectCanCollide = true

	brain = Brain.new(C, MapService.GetPatrolPoints(), function()
		return rng:NextNumber()
	end)
	-- Cachettes trop connues autour de l'endroit qu'il fouille : il ira y flairer.
	-- Vraies distances à pied : sa ronde et ses fouilles ne le font pas passer par tout l'internat
	-- pour un endroit juste derrière un mur.
	brain.walk = walkTo
	brain.around = function(center: Vector3, distance: number): { Vector3 }
		return NavMap.near(nav, center, distance)
	end
	brain.suspects = function(center: Vector3): { Brain.Check }
		local list = {}
		for _, spot in HideService.Suspects(center, C.SearchRadius + 4, C.SniffMax) do
			table.insert(list, { front = spot.Front, at = spot.Part.Position })
		end
		return list
	end
	CageService.OnDefeat(begin)
	begin()

	RunService.Heartbeat:Connect(onHeartbeat)
	Players.PlayerRemoving:Connect(function(player)
		seenAt[player] = nil
		ready[player] = nil
		spared[player] = nil
	end)
	print("[MouiService] Moui Barley est dans l'internat.")
	while true do
		local dt = task.wait(C.ThinkInterval)
		local ok, err = pcall(think, dt)
		if not ok then
			warn(`[MouiService] {err}`)
		end
	end
end

return MouiService
