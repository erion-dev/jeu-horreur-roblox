--[[
	Fausses parties (avec le simulateur ./moteur) : les gestes qui reviennent dans les tests.

	  local jeu = Partie.new({ client = true?, avant = fn(sim, Config)? })  serveur lancé
	  jeu:entrer("Alice", "Bob")          → joueurs, dans le parloir
	  jeu:commencer({ alice, bob }, "Normal"?)   signent, partie lancée, cinématique passée,
	                                      Moui debout et calmé loin de tous (jeu.calme = false :
	                                      il garde sa traque du début)
	  jeu:invite("PorteCage", fn?)        → la première invite de cette étiquette (et de ce choix)
	  jeu:approcher(joueur, invite)       le pose devant une invite
	  jeu:faire(joueur, invite)           l'approche puis maintient la touche → vrai si déclenchée
	  jeu:attraper(joueur)                Moui l'attrape ; jeu:enCage(joueur) attend la cage
	  jeu.moui, jeu.sim, jeu:service(nom)
]]

local roblox = require("@lune/roblox")

local Moteur = require("./moteur")

local Vector3 = roblox.Vector3

local Partie = {}
Partie.__index = Partie

local function flat(v: any): any
	return Vector3.new(v.X, 0, v.Z)
end

function Partie.new(options: any?): any
	options = options or {}
	local sim = Moteur.new(options)
	local self = setmetatable({ sim = sim }, Partie) :: any
	if options.avant then
		options.avant(sim, sim:config())
	end
	sim:start()
	return self
end

function Partie:service(name: string): any
	return self.sim:get(name)
end

function Partie:entrer(...: string): ...any
	local players = {}
	for i, name in { ... } do
		players[i] = self.sim:join(name)
	end
	self.sim:run(0.5)
	return table.unpack(players)
end

function Partie:tagged(tag: string): { any }
	return self.sim.service("CollectionService"):GetTagged(tag)
end

function Partie:invite(tag: string, choose: ((any) -> any)?): any
	for _, prompt in self:tagged(tag) do
		-- (un objet ramassé attend dans ServerStorage : il n'est plus à prendre)
		if prompt:IsDescendantOf(self.sim.workspace) and (not choose or choose(prompt)) then
			return prompt
		end
	end
	return nil
end

function Partie:lieu(prompt: any): any
	local parent = prompt.Parent
	return if parent:IsA("Attachment") then parent.WorldPosition else parent:GetPivot().Position
end

-- Debout devant une invite, à deux studs, à un endroit libre s'il y en a un.
function Partie:approcher(player: any, prompt: any)
	local at = self:lieu(prompt)
	local MapService = self:service("MapService")
	local floor = MapService.FloorAt(at.Y - 0.5)
	local best = flat(at) + Vector3.new(0, floor, 0)
	for _, r in { 2, 3, 4 } do
		for a = 0, 7 do
			local dir = Vector3.new(math.cos(a * math.pi / 4), 0, math.sin(a * math.pi / 4))
			local p = flat(at) + dir * r + Vector3.new(0, floor, 0)
			local params = { __type = "OverlapParams", FilterDescendantsInstances = { player.Character } } :: any
			params.FilterType = roblox.Enum.RaycastFilterType.Exclude
			params.RespectCanCollide = true
			local near = self.sim.workspace:GetPartBoundsInRadius(p + Vector3.new(0, 2.5, 0), 1, params)
			if #near == 0 and (p + Vector3.new(0, 3, 0) - at).Magnitude <= prompt.MaxActivationDistance then
				self.sim:teleport(player, p)
				return
			end
		end
	end
	self.sim:teleport(player, best)
end

function Partie:faire(player: any, prompt: any): boolean
	self:approcher(player, prompt)
	self.sim:step(1 / 30)
	return self.sim:use(player, prompt)
end

function Partie:commencer(players: { any }, night: string?, porte: number?): boolean
	local sim = self.sim
	local n = porte or 1
	local zone
	for _, z in self:tagged("PorteZone") do
		if z:GetAttribute("Porte") == n then
			zone = z
		end
	end
	for i, player in players do
		sim:teleport(player, Vector3.new(zone.Position.X - 2 + i * 1.2, 0, zone.Position.Z))
	end
	sim:run(0.5)
	if night then
		local vote = self:invite("ChoixInvite", function(p)
			return p:GetAttribute("Porte") == n and p:GetAttribute("Niveau") == night
		end)
		for _, player in players do
			sim:teleport(player, flat(self:lieu(vote)) + Vector3.new(0, 0, -2.5))
			sim:use(player, vote)
		end
	end
	local book = self:invite("RegistreInvite", function(p)
		return p:GetAttribute("Porte") == n
	end)
	for _, player in players do
		sim:teleport(player, flat(self:lieu(book)) + Vector3.new(0, 0, -2))
		sim:use(player, book)
	end
	if not sim:untilTrue(30, function()
		return sim.workspace:GetAttribute("Phase") == "Partie"
	end) then
		return false
	end
	sim:run(0.5)
	for _, player in players do
		sim:send(player, "Cinematique", "Pret")
	end
	self.moui = sim.workspace:WaitForChild("MouiBarley", 40)
	local awake = sim:untilTrue(60, function()
		self.moui = sim.workspace:FindFirstChild("MouiBarley")
		return self.moui ~= nil and self.moui:GetAttribute("Etat") ~= "Attente"
	end)
	if awake and self.calme ~= false then
		self:service("MouiService").Calm(3600)
		self:placer(Vector3.new(68, 0, -40))
	end
	return awake
end

-- Moui à cet endroit (les pieds au sol).
function Partie:placer(point: any)
	local root = self.moui.HumanoidRootPart
	local height = self.moui.Humanoid.HipHeight + root.Size.Y / 2
	self.moui:PivotTo(roblox.CFrame.new(point + Vector3.new(0, height, 0)))
end

function Partie:pieds(): any
	local root = self.moui.HumanoidRootPart
	return root.Position - Vector3.new(0, self.moui.Humanoid.HipHeight + root.Size.Y / 2, 0)
end

function Partie:attraper(player: any): boolean
	local MouiService = self:service("MouiService")
	MouiService.Calm(0)
	for i = 1, 40 do
		if player:GetAttribute("Etat") == "Emporte" then
			break
		end
		local feet = self.sim:feet(player)
		-- (d'un côté puis de l'autre : il y a peut-être un mur)
		local angle = math.floor((i - 1) / 4) * math.pi / 2
		self:placer(feet + Vector3.new(math.cos(angle), 0, math.sin(angle)) * 2)
		self.sim:face(player, feet + Vector3.new(-5, 0, 0))
		self.sim:run(0.5)
	end
	return player:GetAttribute("Etat") == "Emporte"
end

-- Attend qu'il soit dans une cage.
function Partie:enCage(player: any): boolean
	return self.sim:untilTrue(60, function()
		return player:GetAttribute("Etat") == "Prisonnier"
	end)
end

return Partie
