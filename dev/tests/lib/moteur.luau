--[[
	Simulateur : un petit moteur Roblox en Luau pur, pour faire tourner dans Lune les VRAIS
	services du serveur (src/server) et les VRAIS contrôleurs du client (src/client), et jouer
	de fausses parties sans Studio.

	  local Moteur = require("./lib/moteur")
	  local sim = Moteur.new({ client = true? })   place vide, horloge à zéro
	  sim:start()                                  lance Main.server (et Main.client)
	  local joueur = sim:join("Alice")             un joueur arrive (personnage compris)
	  sim:run(12)                                  12 secondes de jeu (temps simulé)
	  sim:untilTrue(60, function() ... end)        avance jusqu'à ce que ce soit vrai
	  sim:walk(joueur, point)                      il marche vers ce point (tout droit)
	  sim:teleport(joueur, point)                  il y est tout de suite (pieds au sol)
	  sim:use(joueur, invite)                      il maintient E (distance vérifiée) → vrai
	  sim:press(Enum.KeyCode.E), sim:release(...)  touche du joueur local (ContextActionService)
	  sim.errors, sim.warnings, sim.mail[joueur]   erreurs, avertissements, messages reçus

	Ce qui est vrai : l'arbre des instances, les attributs, étiquettes, signaux, fils (task),
	les noms et les types des propriétés (base de données de Roblox fournie par Lune : une
	propriété qui n'existe pas ou du mauvais type est une erreur, comme dans Studio), les
	rayons contre les pièces (boîtes), la marche des humanoïdes sur le sol.
	Ce qui est simplifié : la physique (pas de vraies collisions), les sons, les images,
	l'interface (aucune mise en page), les tweens (valeur finale à la fin). Les modèles 3D ne se
	chargent pas : le jeu se sert de ses formes simples.
]]

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")

local Vector3, Vector2, Color3 = roblox.Vector3, roblox.Vector2, roblox.Color3
local Enum = roblox.Enum
local realClock = os.clock
local db = roblox.getReflectionDatabase()

local Moteur = {}

-- CFrame.lookAt et lookAlong de Lune ne regardent pas dans la même direction que Roblox.
local CFrame = setmetatable({}, { __index = roblox.CFrame }) :: any
local function look(at: any, forward: any, up: any): any
	local z = -forward.Unit
	local y = up or Vector3.yAxis
	local x = y:Cross(z)
	if x.Magnitude < 1e-4 then
		x = Vector3.xAxis
	end
	x = x.Unit
	return roblox.CFrame.fromMatrix(at, x, z:Cross(x).Unit, z)
end
CFrame.lookAt = function(at, target, up)
	return look(at, target - at, up)
end
CFrame.lookAlong = look

---------------------------------------------------------------------------------------
-- Classes : propriétés et valeurs par défaut d'après la base de données de Roblox

type Info = { Chain: { [string]: boolean }, Props: { [string]: any }, Defaults: { [string]: any } }
local infos: { [string]: Info } = {}

local ZERO: { [string]: any } = {
	Bool = false,
	Float32 = 0,
	Float64 = 0,
	Int32 = 0,
	Int64 = 0,
	String = "",
	Vector3 = Vector3.zero,
	Vector2 = Vector2.zero,
	CFrame = roblox.CFrame.new(),
	UDim2 = roblox.UDim2.new(),
	Color3 = Color3.new(),
}
-- Propriétés absentes de la base (ou que le simulateur calcule).
local EXTRA: { [string]: { [string]: string } } = {
	DataModel = {
		PlaceId = "Int64",
		PrivateServerId = "String",
		PrivateServerOwnerId = "Int64",
		JobId = "String",
		CreatorId = "Int64",
	},
	Players = { LocalPlayer = "Ref", CharacterAutoLoads = "Bool" },
	Workspace = { CurrentCamera = "Ref", Terrain = "Ref" },
}
local TYPES: { [string]: string } = {
	Bool = "boolean",
	Float32 = "number",
	Float64 = "number",
	Int32 = "number",
	Int64 = "number",
	String = "string",
	Content = "string",
	ContentId = "string",
	Color3uint8 = "Color3",
	OptionalCFrame = "CFrame",
}

local function info(class: string): Info
	local found = infos[class]
	if found then
		return found
	end
	local entry = db:GetClass(class)
	if not entry then
		error(`Classe inconnue : {class}`, 3)
	end
	local chain, props, defaults = {}, {}, {}
	local own = entry.DefaultProperties
	local current = entry
	while current do
		chain[current.Name] = true
		for name, prop in current.Properties do
			props[name] =
				{ Type = prop.Datatype, Write = prop.Scriptability ~= "Read" and prop.Scriptability ~= "None" }
		end
		for name, kind in EXTRA[current.Name] or {} do
			props[name] = { Type = kind, Write = true }
		end
		local super = current.Superclass
		current = if super then db:GetClass(super) else nil
	end
	for name, prop in props do
		local value = own[name]
		if value == nil then
			value = ZERO[prop.Type]
		end
		defaults[name] = value
	end
	local result = { Chain = chain, Props = props, Defaults = defaults }
	infos[class] = result
	return result
end

---------------------------------------------------------------------------------------

function Moteur.new(options: any?): any
	options = options or {}
	local sim = {
		prompts = {}, -- toutes les invites créées (touches du joueur local)
		now = 0,
		errors = {},
		warnings = {},
		prints = {},
		mail = {},
		fired = {}, -- FireAllClients
		purchases = {},
		stores = {}, -- DataStores en mémoire
		verbose = options.verbose == true,
	} :: any

	-------------------------------------------------------------------------- fils (task)
	local sleeping: { { At: number, Order: number, Thread: thread, Args: { any } } } = {}
	local deferred: { () -> () } = {}
	local order = 0

	local function report(thread: thread, err: any)
		local text = `{err}\n{debug.traceback(thread)}`
		table.insert(sim.errors, text)
		if sim.verbose then
			print("ERREUR", text)
		end
	end
	local function resume(thread: thread, ...)
		if coroutine.status(thread) ~= "suspended" then
			return
		end
		local ok, err = coroutine.resume(thread, ...)
		if not ok then
			report(thread, err)
		end
	end
	local cancelled: { [thread]: boolean } = {}
	local function toThread(fn: any): thread
		return if type(fn) == "thread" then fn else coroutine.create(fn)
	end
	local task = {}
	function task.spawn(fn: any, ...): thread
		local thread = toThread(fn)
		resume(thread, ...)
		return thread
	end
	function task.defer(fn: any, ...): thread
		local thread = toThread(fn)
		local args = table.pack(...)
		table.insert(deferred, function()
			if not cancelled[thread] then
				resume(thread, table.unpack(args, 1, args.n))
			end
		end)
		return thread
	end
	function task.delay(seconds: number?, fn: any, ...): thread
		local thread = toThread(fn)
		order += 1
		table.insert(
			sleeping,
			{ At = sim.now + (seconds or 0), Order = order, Thread = thread, Args = table.pack(...) }
		)
		return thread
	end
	function task.wait(seconds: number?): number
		local started = sim.now
		order += 1
		table.insert(sleeping, {
			At = sim.now + math.max(seconds or 0, 1e-4),
			Order = order,
			Thread = coroutine.running(),
			Args = { n = 0 },
		})
		coroutine.yield()
		return sim.now - started
	end
	function task.cancel(thread: thread)
		cancelled[thread] = true
		pcall(coroutine.close, thread)
	end
	local function wake()
		local list = deferred
		deferred = {}
		for _, fn in list do
			fn()
		end
		local due = {}
		for i = #sleeping, 1, -1 do
			if sleeping[i].At <= sim.now + 1e-9 then
				table.insert(due, sleeping[i])
				sleeping[i] = sleeping[#sleeping]
				table.remove(sleeping)
			end
		end
		table.sort(due, function(a, b)
			return if a.At ~= b.At then a.At < b.At else a.Order < b.Order
		end)
		for _, entry in due do
			if not cancelled[entry.Thread] then
				resume(entry.Thread, table.unpack(entry.Args, 1, (entry.Args :: any).n))
			end
		end
	end

	-------------------------------------------------------------------------- signaux
	local Signal = {}
	Signal.__index = Signal
	local function newSignal(): any
		return setmetatable({ list = {} }, Signal)
	end
	function Signal:Connect(fn)
		if type(fn) ~= "function" then
			error("Connect attend une fonction", 2)
		end
		local signal = self
		local connection = { Connected = true, fn = fn }
		function connection:Disconnect()
			self.Connected = false
			local i = table.find(signal.list, self)
			if i then
				table.remove(signal.list, i)
			end
		end
		table.insert(signal.list, connection)
		return connection
	end
	function Signal:Once(fn)
		local connection
		connection = self:Connect(function(...)
			connection:Disconnect()
			fn(...)
		end)
		return connection
	end
	function Signal:Wait()
		local thread = coroutine.running()
		self:Once(function(...)
			resume(thread, ...)
		end)
		return coroutine.yield()
	end
	function Signal:fire(...)
		if #self.list == 0 then
			return
		end
		for _, connection in table.clone(self.list) do
			if connection.Connected then
				task.spawn(connection.fn, ...)
			end
		end
	end

	-------------------------------------------------------------------------- instances
	local Meta = {}
	local methods: { [string]: any } = {}
	local getters: { [string]: (any) -> any } = {}
	local setters: { [string]: (any, any) -> () } = {}
	local tagged: { [string]: { [any]: boolean } } = {}
	local tagOrder: { [string]: { any } } = {}
	local tagSignals: { [string]: any } = {}
	local EVENTS: { [string]: boolean } = {}
	for name in
		string.gmatch(
			[[ChildAdded ChildRemoved DescendantAdded DescendantRemoving AncestryChanged AttributeChanged Changed
			Destroying Touched TouchEnded Triggered TriggerEnded PromptButtonHoldBegan PromptButtonHoldEnded Died
			MoveToFinished Running StateChanged CharacterAdded CharacterRemoving CharacterAppearanceLoaded Chatted
			PlayerAdded PlayerRemoving OnServerEvent OnClientEvent Heartbeat RenderStepped Stepped PreRender
			PreSimulation PostSimulation Ended Played Loaded Activated MouseButton1Click MouseEnter MouseLeave
			InputBegan InputChanged InputEnded LastInputTypeChanged PromptShown PromptHidden TeleportInitFailed
			PromptProductPurchaseFinished PromptGamePassPurchaseFinished Completed PreloadAsyncProgress
			GameInvitePromptClosed PromptSetFavoriteCompleted TouchStarted TouchMoved JumpRequest WindowFocused
			WindowFocusReleased FocusLost Focused]],
			"%a+"
		)
	do
		EVENTS[name] = true
	end

	local function isInstance(v: any): boolean
		return type(v) == "table" and getmetatable(v) == Meta
	end
	local function typeOf(v: any): string
		if type(v) == "table" then
			local meta = getmetatable(v)
			if meta == Meta then
				return "Instance"
			elseif meta == Signal then
				return "RBXScriptSignal"
			end
			return rawget(v, "__type") or "table"
		end
		return (typeof :: any)(v)
	end
	local function signalOf(self: any, name: string): any
		local list = rawget(self, "_s")
		if not list then
			list = {}
			rawset(self, "_s", list)
		end
		local s = list[name]
		if not s then
			s = newSignal()
			list[name] = s
		end
		return s
	end
	local function emit(self: any, name: string, ...)
		local list = rawget(self, "_s")
		local s = list and list[name]
		if s then
			s:fire(...)
		end
	end
	local function fullName(self: any): string
		local names = {}
		local at = self
		while at do
			table.insert(names, 1, rawget(at, "_p").Name or rawget(at, "_c"))
			at = rawget(at, "_par")
		end
		return table.concat(names, ".")
	end

	-- Pièces solides : index des boîtes, pour les rayons (cases de 12 studs, à plat).
	local CELL = 12
	local grid: { [number]: { [any]: boolean } } = {}
	local placed: { [any]: any } = {} -- pièce → { cases, CFrame, demi-taille }
	local dirty: { [any]: boolean } = {}
	local function cellKey(x: number, z: number): number
		return (x + 4096) * 16384 + (z + 4096)
	end
	local function unindex(part: any)
		local at = placed[part]
		if at then
			for _, key in at.Cells do
				local cell = grid[key]
				if cell then
					cell[part] = nil
				end
			end
			placed[part] = nil
		end
	end
	local function inWorld(self: any): boolean
		local at = self
		while at do
			if at == sim.workspace then
				return true
			end
			at = rawget(at, "_par")
		end
		return false
	end
	local function index(part: any)
		unindex(part)
		if not inWorld(part) then
			return
		end
		local cf, half = part.CFrame, part.Size / 2
		local x, y, z = cf.RightVector, cf.UpVector, cf.LookVector
		local ex = math.abs(x.X) * half.X + math.abs(y.X) * half.Y + math.abs(z.X) * half.Z
		local ez = math.abs(x.Z) * half.X + math.abs(y.Z) * half.Y + math.abs(z.Z) * half.Z
		local ey = math.abs(x.Y) * half.X + math.abs(y.Y) * half.Y + math.abs(z.Y) * half.Z
		local p = cf.Position
		if ex > 900 or ez > 900 then
			return
		end
		local cells = {}
		for i = math.floor((p.X - ex) / CELL), math.floor((p.X + ex) / CELL) do
			for j = math.floor((p.Z - ez) / CELL), math.floor((p.Z + ez) / CELL) do
				local key = cellKey(i, j)
				local cell = grid[key]
				if not cell then
					cell = {}
					grid[key] = cell
				end
				cell[part] = true
				table.insert(cells, key)
			end
		end
		placed[part] = { Cells = cells, CFrame = cf, Half = half, Y1 = p.Y - ey, Y2 = p.Y + ey }
	end
	local function refreshIndex()
		if next(dirty) then
			local list = dirty
			dirty = {}
			for part in list do
				index(part)
			end
		end
	end
	local SPATIAL = { CFrame = true, Size = true }

	local function setProperty(self: any, key: string, value: any)
		local props = rawget(self, "_p")
		local before = props[key]
		if before == nil then
			before = rawget(self, "_i").Defaults[key]
		end
		if before == value and type(before) == type(value) then
			props[key] = value
			return
		end
		props[key] = value
		if SPATIAL[key] and rawget(self, "_i").Chain.BasePart then
			dirty[self] = true
		end
		local signals = rawget(self, "_s")
		if signals then
			local s = signals["prop:" .. key]
			if s then
				s:fire()
			end
			if signals.Changed then
				signals.Changed:fire(key)
			end
		end
	end

	local function descend(self: any, fn: (any) -> ())
		for _, child in rawget(self, "_ch") do
			fn(child)
			descend(child, fn)
		end
	end
	local function changeTagWorld(self: any, inside: boolean)
		local tags = rawget(self, "_t")
		if tags then
			for tag in tags do
				local s = tagSignals[tag .. if inside then "+" else "-"]
				if inside then
					tagged[tag] = tagged[tag] or {}
					if not tagged[tag][self] then
						tagged[tag][self] = true
						tagOrder[tag] = tagOrder[tag] or {}
						table.insert(tagOrder[tag], self)
						if s then
							s:fire(self)
						end
					end
				elseif tagged[tag] and tagged[tag][self] then
					tagged[tag][self] = nil
					local i = table.find(tagOrder[tag], self)
					if i then
						table.remove(tagOrder[tag], i)
					end
					if s then
						s:fire(self)
					end
				end
			end
		end
	end
	local function inGame(self: any): boolean
		local at = self
		while at do
			if at == sim.game then
				return true
			end
			at = rawget(at, "_par")
		end
		return false
	end
	local function setParent(self: any, parent: any)
		local old = rawget(self, "_par")
		if old == parent then
			return
		end
		if rawget(self, "_dead") then
			if parent == nil then
				return
			end
			error(`The Parent property of {fullName(self)} is locked`, 3)
		end
		if parent ~= nil and not isInstance(parent) then
			error(`Parent doit être une Instance (reçu {typeOf(parent)})`, 3)
		end
		local before = inGame(self)
		if old then
			local list = rawget(old, "_ch")
			local i = table.find(list, self)
			if i then
				table.remove(list, i)
			end
		end
		rawset(self, "_par", parent)
		if parent then
			table.insert(rawget(parent, "_ch"), self)
		end
		local after = inGame(self)
		local function touch(d: any)
			if rawget(d, "_i").Chain.BasePart then
				dirty[d] = true
			end
			if before ~= after then
				changeTagWorld(d, after)
			end
		end
		touch(self)
		descend(self, touch)
		if old then
			emit(old, "ChildRemoved", self)
		end
		if parent then
			emit(parent, "ChildAdded", self)
			local at = parent
			while at do
				emit(at, "DescendantAdded", self)
				at = rawget(at, "_par")
			end
		end
		emit(self, "AncestryChanged", self, parent)
		descend(self, function(d)
			emit(d, "AncestryChanged", self, parent)
		end)
		local s = rawget(self, "_s")
		if s and s["prop:Parent"] then
			s["prop:Parent"]:fire()
		end
	end

	Meta.__index = function(self: any, key: any): any
		if key == "Parent" then
			return rawget(self, "_par")
		end
		local props = rawget(self, "_p")
		local value = props[key]
		local getter = getters[key]
		if getter then
			local ok, result = getter(self)
			if ok then
				return result
			end
		end
		if value ~= nil then
			return value
		end
		if key == "ClassName" then
			return rawget(self, "_c")
		elseif key == "Name" then
			return rawget(self, "_c")
		end
		local method = methods[key]
		if method then
			return method
		end
		if EVENTS[key] then
			return signalOf(self, key)
		end
		local i = rawget(self, "_i")
		if i.Props[key] then
			return i.Defaults[key]
		end
		for _, child in rawget(self, "_ch") do
			if child.Name == key then
				return child
			end
		end
		error(`{key} is not a valid member of {rawget(self, "_c")} "{fullName(self)}"`, 2)
	end
	Meta.__newindex = function(self: any, key: any, value: any)
		if key == "Parent" then
			setParent(self, value)
			return
		end
		local setter = setters[key]
		if setter and setter(self, value) then
			return
		end
		local prop = rawget(self, "_i").Props[key]
		if not prop then
			local callbacks = rawget(self, "_i").Callbacks
			if type(value) == "function" or (callbacks and callbacks[key]) then
				rawget(self, "_p")[key] = value
				return
			end
			error(`{key} is not a valid member of {rawget(self, "_c")} "{fullName(self)}"`, 2)
		end
		if not prop.Write then
			error(`{rawget(self, "_c")}.{key} ne se modifie pas par script`, 2)
		end
		-- Type de la valeur.
		local kind = prop.Type
		local got = typeOf(value)
		local bad = false
		if kind == "Ref" then
			bad = value ~= nil and got ~= "Instance"
		elseif string.sub(kind, 1, 5) == "Enum." then
			bad = got ~= "EnumItem"
				or tostring(value.EnumType) ~= string.sub(kind, 6) and tostring(value.EnumType) ~= kind
		else
			local want = TYPES[kind] or kind
			bad = got ~= want
				and not (want == "string" and got == "number")
				and not (kind == "OptionalCFrame" and value == nil)
			if want == "number" and got == "number" and value ~= value then
				error(`{rawget(self, "_c")}.{key} : NaN`, 2)
			end
		end
		if bad then
			error(`{rawget(self, "_c")}.{key} attend {kind}, reçu {got}`, 2)
		end
		setProperty(self, key, value)
	end
	Meta.__tostring = function(self: any): string
		return self.Name
	end

	local function create(class: string, parent: any?): any
		local self = setmetatable({ _c = class, _i = info(class), _p = {}, _ch = {}, _par = nil }, Meta)
		if class == "ProximityPrompt" then
			table.insert(sim.prompts, self)
		end
		if parent then
			setParent(self, parent)
		end
		return self
	end
	sim.create = create

	-- Propriétés calculées.
	local function isPart(self: any): boolean
		return rawget(self, "_i").Chain.BasePart == true
	end
	local function isAttachment(self: any): boolean
		return rawget(self, "_i").Chain.Attachment == true
	end
	local function partCFrame(self: any): any
		return rawget(self, "_p").CFrame or ZERO.CFrame
	end
	getters.Position = function(self)
		if isPart(self) or isAttachment(self) then
			return true, partCFrame(self).Position
		end
		return false
	end
	setters.Position = function(self, value)
		if isPart(self) or isAttachment(self) then
			if typeOf(value) ~= "Vector3" then
				error("Position attend un Vector3", 3)
			end
			self.CFrame = partCFrame(self).Rotation + value
			return true
		end
		return false
	end
	local function setOrientation(self, value)
		if isPart(self) or isAttachment(self) then
			self.CFrame = roblox.CFrame.new(partCFrame(self).Position)
				* roblox.CFrame.fromOrientation(math.rad(value.X), math.rad(value.Y), math.rad(value.Z))
			return true
		end
		return false
	end
	setters.Orientation = setOrientation
	setters.Rotation = setOrientation
	local function world(self: any): any
		local parent = rawget(self, "_par")
		return if parent and isPart(parent) then partCFrame(parent) * partCFrame(self) else partCFrame(self)
	end
	getters.WorldCFrame = function(self)
		return isAttachment(self), world(self)
	end
	getters.WorldPosition = function(self)
		if isAttachment(self) then
			return true, world(self).Position
		end
		return false
	end
	setters.WorldPosition = function(self, value)
		local parent = rawget(self, "_par")
		if isAttachment(self) and parent and isPart(parent) then
			self.CFrame = partCFrame(self).Rotation + partCFrame(parent):PointToObjectSpace(value)
			return true
		end
		return false
	end
	setters.WorldCFrame = function(self, value)
		local parent = rawget(self, "_par")
		if isAttachment(self) and parent and isPart(parent) then
			self.CFrame = partCFrame(parent):Inverse() * value
			return true
		end
		return false
	end
	getters.RootPart = function(self)
		local parent = rawget(self, "_par")
		return rawget(self, "_c") == "Humanoid", parent and parent:FindFirstChild("HumanoidRootPart")
	end
	getters.MoveDirection = function(self)
		return rawget(self, "_c") == "Humanoid", rawget(self, "_dir") or Vector3.zero
	end
	getters.IsPlaying = function(self)
		return rawget(self, "_c") == "Sound", rawget(self, "_playing") == true
	end
	getters.IsLoaded = function(self)
		return rawget(self, "_c") == "Sound", true
	end
	getters.TimeLength = function(self)
		return rawget(self, "_c") == "Sound", 2
	end
	getters.AbsoluteSize = function(self)
		return rawget(self, "_i").Chain.GuiBase2d == true, Vector2.new(1280, 720)
	end
	getters.AbsolutePosition = function(self)
		return rawget(self, "_i").Chain.GuiBase2d == true, Vector2.zero
	end
	getters.TextBounds = function(self)
		return rawget(self, "_i").Chain.TextLabel == true or rawget(self, "_i").Chain.TextButton == true,
			Vector2.new(#(self.Text or "") * 8, 16)
	end
	getters.ViewportSize = function(self)
		return rawget(self, "_c") == "Camera", Vector2.new(1280, 720)
	end
	getters.DisplayName = function(self)
		return rawget(self, "_c") == "Player", rawget(self, "_p").Name
	end
	local function velocity(self: any): any
		return rawget(self, "_v") or Vector3.zero
	end
	getters.AssemblyLinearVelocity = function(self)
		return isPart(self), velocity(self)
	end
	local flying: { [any]: boolean } = {}
	setters.AssemblyLinearVelocity = function(self, value)
		if isPart(self) then
			rawset(self, "_v", value)
			local parent = rawget(self, "_par")
			if value.Magnitude > 0.01 and parent and not parent:FindFirstChildOfClass("Humanoid") then
				flying[self] = true
			end
			return true
		end
		return false
	end
	setters.AssemblyAngularVelocity = function(self, _value)
		return isPart(self)
	end
	getters.Mass = function(self)
		local s = self.Size
		return isPart(self), s.X * s.Y * s.Z * 0.7
	end

	-------------------------------------------------------------------------- méthodes
	function methods.IsA(self, class)
		return rawget(self, "_i").Chain[class] == true
	end
	function methods.GetFullName(self)
		return fullName(self)
	end
	function methods.GetChildren(self)
		return table.clone(rawget(self, "_ch"))
	end
	function methods.GetDescendants(self)
		local list = {}
		descend(self, function(d)
			table.insert(list, d)
		end)
		return list
	end
	function methods.FindFirstChild(self, name, recursive)
		if type(name) ~= "string" then
			error("FindFirstChild attend un nom", 2)
		end
		for _, child in rawget(self, "_ch") do
			if child.Name == name then
				return child
			end
		end
		if recursive then
			for _, child in rawget(self, "_ch") do
				local found = child:FindFirstChild(name, true)
				if found then
					return found
				end
			end
		end
		return nil
	end
	function methods.FindFirstChildOfClass(self, class)
		for _, child in rawget(self, "_ch") do
			if rawget(child, "_c") == class then
				return child
			end
		end
		return nil
	end
	function methods.FindFirstChildWhichIsA(self, class, recursive)
		for _, child in if recursive then self:GetDescendants() else rawget(self, "_ch") do
			if child:IsA(class) then
				return child
			end
		end
		return nil
	end
	function methods.FindFirstAncestor(self, name)
		local at = rawget(self, "_par")
		while at do
			if at.Name == name then
				return at
			end
			at = rawget(at, "_par")
		end
		return nil
	end
	function methods.FindFirstAncestorOfClass(self, class)
		local at = rawget(self, "_par")
		while at do
			if rawget(at, "_c") == class then
				return at
			end
			at = rawget(at, "_par")
		end
		return nil
	end
	methods.FindFirstAncestorWhichIsA = function(self, class)
		local at = rawget(self, "_par")
		while at do
			if at:IsA(class) then
				return at
			end
			at = rawget(at, "_par")
		end
		return nil
	end
	function methods.WaitForChild(self, name, timeout)
		local started = sim.now
		while true do
			local child = self:FindFirstChild(name)
			if child then
				return child
			end
			if timeout and sim.now - started >= timeout then
				return nil
			elseif not timeout and sim.now - started > 30 and not rawget(self, "_warned" .. name) then
				rawset(self, "_warned" .. name, true)
				table.insert(sim.warnings, `Infinite yield possible on '{fullName(self)}:WaitForChild("{name}")'`)
			end
			task.wait()
		end
	end
	function methods.IsDescendantOf(self, other)
		local at = rawget(self, "_par")
		while at do
			if at == other then
				return true
			end
			at = rawget(at, "_par")
		end
		return false
	end
	function methods.IsAncestorOf(self, other)
		return other:IsDescendantOf(self)
	end
	function methods.Destroy(self)
		if rawget(self, "_dead") then
			return
		end
		emit(self, "Destroying")
		setParent(self, nil)
		rawset(self, "_dead", true)
		for _, child in table.clone(rawget(self, "_ch")) do
			child:Destroy()
		end
		unindex(self)
		flying[self] = nil
		local signals = rawget(self, "_s")
		if signals then
			for _, s in signals do
				for _, connection in s.list do
					connection.Connected = false
				end
				s.list = {}
			end
		end
	end
	function methods.ClearAllChildren(self)
		for _, child in table.clone(rawget(self, "_ch")) do
			child:Destroy()
		end
	end
	function methods.Clone(self)
		local map = {}
		local function copy(source: any): any
			local c = create(rawget(source, "_c"))
			map[source] = c
			for key, value in rawget(source, "_p") do
				rawget(c, "_p")[key] = value
			end
			local attributes = rawget(source, "_a")
			if attributes then
				rawset(c, "_a", table.clone(attributes))
			end
			local tags = rawget(source, "_t")
			if tags then
				rawset(c, "_t", table.clone(tags))
			end
			if rawget(source, "_file") then
				rawset(c, "_file", rawget(source, "_file"))
			end
			for _, child in rawget(source, "_ch") do
				setParent(copy(child), c)
			end
			return c
		end
		local result = copy(self)
		for _, c in map do
			for key, value in rawget(c, "_p") do
				if isInstance(value) and map[value] then
					rawget(c, "_p")[key] = map[value]
				end
			end
		end
		return result
	end
	local ATTRIBUTE = {
		string = true,
		boolean = true,
		number = true,
		Vector3 = true,
		Vector2 = true,
		CFrame = true,
		Color3 = true,
		UDim = true,
		UDim2 = true,
		BrickColor = true,
		NumberRange = true,
		NumberSequence = true,
		ColorSequence = true,
		Rect = true,
		Font = true,
		EnumItem = true,
	}
	function methods.SetAttribute(self, name, value)
		if type(name) ~= "string" or not string.match(name, "^[%w_%-%./]+$") then
			error(`Nom d'attribut invalide : {name}`, 2)
		end
		if value ~= nil and not ATTRIBUTE[typeOf(value)] then
			error(`{typeOf(value)} is not a supported attribute type`, 2)
		end
		local attributes = rawget(self, "_a")
		if not attributes then
			attributes = {}
			rawset(self, "_a", attributes)
		end
		if attributes[name] == value then
			return
		end
		attributes[name] = value
		emit(self, "attr:" .. name)
		emit(self, "AttributeChanged", name)
	end
	function methods.GetAttribute(self, name)
		local attributes = rawget(self, "_a")
		return attributes and attributes[name]
	end
	function methods.GetAttributes(self)
		return table.clone(rawget(self, "_a") or {})
	end
	function methods.GetAttributeChangedSignal(self, name)
		return signalOf(self, "attr:" .. name)
	end
	function methods.GetPropertyChangedSignal(self, name)
		if name ~= "Parent" and not rawget(self, "_i").Props[name] then
			error(`{name} is not a valid property name.`, 2)
		end
		return signalOf(self, "prop:" .. name)
	end
	function methods.AddTag(self, tag)
		local tags = rawget(self, "_t")
		if not tags then
			tags = {}
			rawset(self, "_t", tags)
		end
		tags[tag] = true
		if inGame(self) then
			changeTagWorld(self, true)
		end
	end
	function methods.RemoveTag(self, tag)
		local tags = rawget(self, "_t")
		if tags and tags[tag] then
			local others = table.clone(tags)
			rawset(self, "_t", { [tag] = true })
			changeTagWorld(self, false)
			others[tag] = nil
			rawset(self, "_t", others)
		end
	end
	function methods.HasTag(self, tag)
		local tags = rawget(self, "_t")
		return tags ~= nil and tags[tag] == true
	end
	-- (CollectionService:GetTags(instance) passe par le service, plus bas)
	function methods.GetTags(self)
		local list = {}
		for tag in rawget(self, "_t") or {} do
			table.insert(list, tag)
		end
		return list
	end

	-- Modèles et pièces.
	local function bounds(self: any): (any, any)
		local lo, hi = nil, nil
		descend(self, function(d)
			if isPart(d) then
				local cf, half = partCFrame(d), d.Size / 2
				local x, y, z = cf.RightVector, cf.UpVector, cf.LookVector
				local e = Vector3.new(
					math.abs(x.X) * half.X + math.abs(y.X) * half.Y + math.abs(z.X) * half.Z,
					math.abs(x.Y) * half.X + math.abs(y.Y) * half.Y + math.abs(z.Y) * half.Z,
					math.abs(x.Z) * half.X + math.abs(y.Z) * half.Y + math.abs(z.Z) * half.Z
				)
				local p = cf.Position
				lo = if lo then lo:Min(p - e) else p - e
				hi = if hi then hi:Max(p + e) else p + e
			end
		end)
		lo, hi = lo or Vector3.zero, hi or Vector3.zero
		return roblox.CFrame.new((lo + hi) / 2), hi - lo
	end
	function methods.GetBoundingBox(self)
		return bounds(self)
	end
	function methods.GetExtentsSize(self)
		local _, size = bounds(self)
		return size
	end
	function methods.GetPivot(self)
		if isPart(self) then
			return partCFrame(self) * (rawget(self, "_p").PivotOffset or ZERO.CFrame)
		end
		local primary = rawget(self, "_p").PrimaryPart
		if primary then
			return primary:GetPivot()
		end
		return rawget(self, "_p").WorldPivot or (bounds(self))
	end
	function methods.PivotTo(self, target)
		if typeOf(target) ~= "CFrame" then
			error("PivotTo attend un CFrame", 2)
		end
		if isPart(self) then
			self.CFrame = target * (rawget(self, "_p").PivotOffset or ZERO.CFrame):Inverse()
			return
		end
		local move = target * self:GetPivot():Inverse()
		descend(self, function(d)
			if isPart(d) then
				setProperty(d, "CFrame", move * partCFrame(d))
			elseif rawget(d, "_c") == "Model" and rawget(d, "_p").WorldPivot then
				rawget(d, "_p").WorldPivot = move * rawget(d, "_p").WorldPivot
			end
		end)
		rawget(self, "_p").WorldPivot = target
	end
	function methods.GetScale()
		return 1
	end
	function methods.ScaleTo() end
	function methods.SetNetworkOwner(self, _owner)
		if self.Anchored then
			error("Network Ownership API cannot be called on Anchored parts", 2)
		elseif not inWorld(self) then
			error("Can only call Network Ownership API on a part that is descendent of Workspace", 2)
		end
	end
	function methods.MoveTo(self, target)
		if rawget(self, "_c") == "Humanoid" then
			rawset(self, "_goal", target)
			rawset(self, "_dir", nil)
		else
			self:PivotTo(self:GetPivot().Rotation + target)
		end
	end
	function methods.Move(self, direction)
		if rawget(self, "_c") == "Humanoid" then
			rawset(self, "_goal", nil)
			rawset(self, "_dir", direction)
		end
	end
	function methods.SetStateEnabled() end
	function methods.ChangeState() end
	function methods.GetState()
		return Enum.HumanoidStateType.Running
	end
	function methods.Emit() end
	function methods.SetTextureOffset() end
	function methods.Play(self)
		rawset(self, "_playing", true)
		if rawget(self, "_c") == "Sound" and not self.Looped then
			task.delay(2, function()
				if rawget(self, "_playing") and not rawget(self, "_dead") then
					rawset(self, "_playing", false)
					emit(self, "Ended", self.SoundId)
				end
			end)
		end
	end
	function methods.Stop(self)
		rawset(self, "_playing", false)
	end
	methods.Pause = methods.Stop
	function methods.InputHoldBegin() end
	function methods.InputHoldEnd() end

	-- Joueurs.
	function methods.GetPlayers()
		local list = {}
		for _, child in rawget(sim.players, "_ch") do
			if rawget(child, "_c") == "Player" then
				table.insert(list, child)
			end
		end
		return list
	end
	function methods.GetPlayerByUserId(_, id)
		for _, player in methods.GetPlayers() do
			if player.UserId == id then
				return player
			end
		end
		return nil
	end
	function methods.GetPlayerFromCharacter(_, character)
		for _, player in methods.GetPlayers() do
			if player.Character == character then
				return player
			end
		end
		return nil
	end
	function methods.GetJoinData(self)
		return rawget(self, "_join") or {}
	end
	function methods.Kick(self)
		sim:leave(self)
	end
	local function limb(character: any, root: any, name: string, size: any, offset: any): any
		local part = create("Part")
		part.Name = name
		part.Size = size
		part.CanCollide = false
		part.CFrame = root.CFrame * offset
		part.Parent = character
		local weld = create("Weld")
		weld.Name = "Os" .. name
		weld.Part0 = root
		weld.Part1 = part
		weld.C0 = offset
		weld.Parent = part
		return part
	end
	function methods.LoadCharacterAsync(self)
		local old = self.Character
		if old then
			emit(self, "CharacterRemoving", old)
			old:Destroy()
		end
		local spawnAt = rawget(self, "_p").RespawnLocation
		local at = (if spawnAt then spawnAt.CFrame else CFrame.new(0, 3, 0)) * CFrame.new(0, 3.5, 0)
		local character = create("Model")
		character.Name = self.Name
		local root = create("Part")
		root.Name = "HumanoidRootPart"
		root.Size = Vector3.new(2, 2, 1)
		root.Transparency = 1
		root.CFrame = at
		root.CanCollide = false
		root.Parent = character
		limb(character, root, "Head", Vector3.new(1.2, 1.2, 1.2), CFrame.new(0, 1.6, 0))
		limb(character, root, "UpperTorso", Vector3.new(2, 1.6, 1), CFrame.new(0, 0.2, 0))
		limb(character, root, "RightHand", Vector3.new(0.5, 0.5, 0.5), CFrame.new(1.4, -0.6, 0))
		local humanoid = create("Humanoid")
		humanoid.HipHeight = 2
		humanoid.WalkSpeed = 12
		humanoid.MaxHealth = 100
		humanoid.Health = 100
		humanoid.Parent = character
		character.PrimaryPart = root
		character.Parent = sim.workspace
		self.Character = character
		emit(self, "CharacterAdded", character)
		emit(self, "CharacterAppearanceLoaded", character)
	end
	methods.LoadCharacter = methods.LoadCharacterAsync

	-- Messages entre serveur et clients.
	local function deliver(remote: any, player: any, ...)
		sim.mail[player] = sim.mail[player] or {}
		table.insert(sim.mail[player], { remote.Name, ... })
		if player == sim.localPlayer then
			emit(remote, "OnClientEvent", ...)
		end
	end
	function methods.FireClient(self, player, ...)
		if not isInstance(player) or player.ClassName ~= "Player" then
			error("FireClient: player argument must be a Player object", 2)
		end
		deliver(self, player, ...)
	end
	function methods.FireAllClients(self, ...)
		for _, player in methods.GetPlayers() do
			deliver(self, player, ...)
		end
	end
	function methods.FireServer(self, ...)
		emit(self, "OnServerEvent", sim.localPlayer, ...)
	end

	-------------------------------------------------------------------------- monde
	-- Groupes de collision (PhysicsService) : paires qui ne se touchent pas, « A|B ».
	local apart: { [string]: boolean } = {}
	local function collidable(a: string?, b: string?): boolean
		return not apart[`{a or "Default"}|{b or "Default"}`]
	end
	local function newParams(kind: string)
		return function()
			return {
				__type = kind,
				FilterDescendantsInstances = {},
				FilterType = Enum.RaycastFilterType.Exclude,
				RespectCanCollide = false,
				IgnoreWater = false,
				CollisionGroup = "Default",
				MaxParts = 0,
				BruteForceAllSlow = false,
			}
		end
	end
	local function allowed(part: any, params: any): boolean
		if rawget(part, "_dead") then
			return false
		end
		if params and params.RespectCanCollide then
			if not part.CanCollide then
				return false
			end
		elseif not part.CanQuery then
			return false
		end
		if params then
			if params.CollisionGroup ~= "Default" and not collidable(part.CollisionGroup, params.CollisionGroup) then
				return false
			end
			local inList = false
			for _, root in params.FilterDescendantsInstances do
				if part == root or part:IsDescendantOf(root) then
					inList = true
					break
				end
			end
			if inList == (params.FilterType == Enum.RaycastFilterType.Exclude) then
				return false
			end
		end
		return true
	end
	-- Rayon contre une boîte orientée : distance (0 à 1 du rayon) et face, ou nil.
	local function hitBox(at: any, from: any, dir: any): (number?, any)
		local cf, half = at.CFrame, at.Half
		local o, d = cf:PointToObjectSpace(from), cf:VectorToObjectSpace(dir)
		local t0, t1, axis = 0, 1, nil
		for _, k in { "X", "Y", "Z" } do
			local ok, dk, hk = (o :: any)[k], (d :: any)[k], (half :: any)[k]
			if math.abs(dk) < 1e-9 then
				if math.abs(ok) > hk then
					return nil, nil
				end
			else
				local a, b = (-hk - ok) / dk, (hk - ok) / dk
				if a > b then
					a, b = b, a
				end
				if a > t0 then
					t0, axis = a, k
				end
				t1 = math.min(t1, b)
				if t0 > t1 then
					return nil, nil
				end
			end
		end
		if not axis then
			return nil, nil -- (le départ est dans la pièce : Roblox ne la touche pas)
		end
		local s = if (d :: any)[axis] > 0 then -1 else 1
		local normal = if axis == "X"
			then Vector3.new(s, 0, 0)
			elseif axis == "Y" then Vector3.new(0, s, 0)
			else Vector3.new(0, 0, s)
		return t0, cf:VectorToWorldSpace(normal)
	end
	function methods.Raycast(_, from, dir, params)
		if typeOf(from) ~= "Vector3" or typeOf(dir) ~= "Vector3" then
			error("Raycast attend deux Vector3", 2)
		end
		refreshIndex()
		local best, bestPart, bestNormal = nil, nil, nil
		local tested = {}
		local steps = math.max(1, math.ceil(Vector3.new(dir.X, 0, dir.Z).Magnitude / (CELL / 2)))
		local seen = {}
		local yLo, yHi = math.min(from.Y, from.Y + dir.Y), math.max(from.Y, from.Y + dir.Y)
		for i = 0, steps do
			if best and i / steps > best + 1.5 / steps then
				break
			end
			local p = from + dir * (i / steps)
			local cx, cz = math.floor(p.X / CELL), math.floor(p.Z / CELL)
			for ox = -1, 1 do
				for oz = -1, 1 do
					local key = cellKey(cx + ox, cz + oz)
					if seen[key] then
						continue
					end
					seen[key] = true
					for part in grid[key] or {} do
						local at = placed[part]
						if tested[part] or at.Y1 > yHi or at.Y2 < yLo then
							continue
						end
						tested[part] = true
						local t, normal = hitBox(at, from, dir)
						if t and (not best or t < best) and allowed(part, params) then
							best, bestPart, bestNormal = t, part, normal
						end
					end
				end
			end
		end
		if not best then
			return nil
		end
		return {
			__type = "RaycastResult",
			Instance = bestPart,
			Position = from + dir * best,
			Normal = bestNormal,
			Distance = dir.Magnitude * best,
			Material = bestPart.Material,
		}
	end
	function methods.Spherecast(self, from, _radius, dir, params)
		return methods.Raycast(self, from, dir, params)
	end
	function methods.GetPartBoundsInRadius(_, at, radius, params)
		refreshIndex()
		local list, seen = {}, {}
		for ox = -1, 1 do
			for oz = -1, 1 do
				for part in grid[cellKey(math.floor(at.X / CELL) + ox, math.floor(at.Z / CELL) + oz)] or {} do
					if seen[part] then
						continue
					end
					seen[part] = true
					local box = placed[part]
					local p, h = box.CFrame:PointToObjectSpace(at), box.Half
					local near =
						Vector3.new(math.clamp(p.X, -h.X, h.X), math.clamp(p.Y, -h.Y, h.Y), math.clamp(p.Z, -h.Z, h.Z))
					if (near - p).Magnitude <= radius and allowed(part, params) then
						table.insert(list, part)
					end
				end
			end
		end
		return list
	end
	-- Boîte orientée contre les pièces (axes séparateurs).
	function methods.GetPartBoundsInBox(_, cf, size, params)
		refreshIndex()
		local list, seen = {}, {}
		local h = size / 2
		local axes = { cf.RightVector, cf.UpVector, cf.ZVector }
		local function overlap(box: any): boolean
			local others = { box.CFrame.RightVector, box.CFrame.UpVector, box.CFrame.ZVector }
			local tests = { axes[1], axes[2], axes[3], others[1], others[2], others[3] }
			for _, u in axes do
				for _, v in others do
					local w = u:Cross(v)
					if w.Magnitude > 1e-4 then
						table.insert(tests, w.Unit)
					end
				end
			end
			local d = box.CFrame.Position - cf.Position
			for _, n in tests do
				local reach = math.abs(n:Dot(axes[1])) * h.X + math.abs(n:Dot(axes[2])) * h.Y
				reach += math.abs(n:Dot(axes[3])) * h.Z + math.abs(n:Dot(others[1])) * box.Half.X
				reach += math.abs(n:Dot(others[2])) * box.Half.Y + math.abs(n:Dot(others[3])) * box.Half.Z
				if math.abs(d:Dot(n)) >= reach then
					return false
				end
			end
			return true
		end
		for ox = -1, 1 do
			for oz = -1, 1 do
				local x, z = math.floor(cf.X / CELL) + ox, math.floor(cf.Z / CELL) + oz
				for part in grid[cellKey(x, z)] or {} do
					if not seen[part] then
						seen[part] = true
						if overlap(placed[part]) and allowed(part, params) then
							table.insert(list, part)
						end
					end
				end
			end
		end
		return list
	end
	function methods.GetServerTimeNow()
		return 1_790_000_000 + sim.now
	end
	function methods.WorldToViewportPoint(self, point)
		local p = self.CFrame:PointToObjectSpace(point)
		local d = -p.Z
		local k = 720 / (2 * math.tan(math.rad(self.FieldOfView / 2)))
		local x = 640 + p.X / math.max(d, 0.01) * k
		local y = 360 - p.Y / math.max(d, 0.01) * k
		return Vector3.new(x, y, d), d > 0 and x >= 0 and x <= 1280 and y >= 0 and y <= 720
	end
	methods.WorldToScreenPoint = methods.WorldToViewportPoint

	-------------------------------------------------------------------------- services
	local services: { [string]: any } = {}
	local game = create("DataModel")
	sim.game = game
	rawget(game, "_p").PlaceId = 123
	rawget(game, "_p").GameId = 456
	rawget(game, "_p").PrivateServerId = options.privateServer or ""
	rawget(game, "_p").PrivateServerOwnerId = 0
	rawget(game, "_p").CreatorType = Enum.CreatorType.User
	rawget(game, "_p").CreatorId = options.creator or 0 -- (les joueurs ont les UserId 1001, 1002…)
	sim.closing = {}
	function methods.BindToClose(_, fn)
		table.insert(sim.closing, fn)
	end
	local function service(name: string): any
		if not services[name] then
			local s = create(name)
			rawget(s, "_p").Name = name
			services[name] = s
			setParent(s, game)
		end
		return services[name]
	end
	function methods.GetService(_, name)
		return service(name)
	end
	sim.service = service
	sim.workspace = service("Workspace")
	sim.players = service("Players")
	local terrain = create("Terrain")
	setParent(terrain, sim.workspace)
	rawget(sim.workspace, "_p").Terrain = terrain
	local camera = create("Camera")
	camera.FieldOfView = 70
	setParent(camera, sim.workspace)
	rawget(sim.workspace, "_p").CurrentCamera = camera

	-- Méthodes de services : chacune vérifie juste ce dont le jeu a besoin.
	function methods.GetTagged(_, tag)
		return table.clone(tagOrder[tag] or {})
	end
	function methods.GetInstanceAddedSignal(_, tag)
		tagSignals[tag .. "+"] = tagSignals[tag .. "+"] or newSignal()
		return tagSignals[tag .. "+"]
	end
	function methods.GetInstanceRemovedSignal(_, tag)
		tagSignals[tag .. "-"] = tagSignals[tag .. "-"] or newSignal()
		return tagSignals[tag .. "-"]
	end
	function methods.AddItem(_, instance, seconds)
		task.delay(seconds or 10, function()
			instance:Destroy()
		end)
	end
	local groups = { Default = true }
	function methods.IsCollisionGroupRegistered(_, name)
		return groups[name] == true
	end
	function methods.RegisterCollisionGroup(_, name)
		groups[name] = true
	end
	function methods.CollisionGroupSetCollidable(_, a, b, on)
		if not (groups[a] and groups[b]) then
			error(`Groupe de collision inconnu : {a} / {b}`, 2)
		end
		apart[`{a}|{b}`] = not on or nil
		apart[`{b}|{a}`] = not on or nil
	end
	function methods.IsStudio()
		return options.studio ~= false
	end
	function methods.IsServer()
		return true
	end
	function methods.IsClient()
		return options.client == true
	end
	local render: { [string]: (number) -> () } = {}
	function methods.BindToRenderStep(_, name, _priority, fn)
		render[name] = fn
	end
	function methods.UnbindFromRenderStep(_, name)
		render[name] = nil
	end
	function methods.LoadAsset()
		task.wait(0.1)
		error("pas de modèles 3D dans le simulateur")
	end
	function methods.PreloadAsync()
		task.wait(0.05)
	end
	function methods.Create(_, instance, tweenInfo, goals)
		if typeOf(instance) ~= "Instance" or typeOf(tweenInfo) ~= "TweenInfo" then
			error("TweenService:Create : arguments", 2)
		end
		for key in goals do
			local _ = instance[key] -- (la propriété doit exister)
		end
		local tween = { __type = "Instance", Completed = newSignal(), PlaybackState = Enum.PlaybackState.Begin }
		local token = 0
		function tween:Play()
			token += 1
			local mine = token
			task.delay(tweenInfo.Time + tweenInfo.DelayTime, function()
				if mine == token and not rawget(instance, "_dead") then
					for key, value in goals do
						instance[key] = value
					end
					tween.Completed:fire(Enum.PlaybackState.Completed)
				end
			end)
		end
		function tween:Cancel()
			token += 1
		end
		tween.Pause = tween.Cancel
		function tween:Destroy()
			token += 1
		end
		return tween
	end
	-- DataStores en mémoire (sim.stores[nom][clé]) ; sim.storeDown = true : tout échoue.
	local function checkStore()
		if sim.storeDown then
			error("502: API Services rejected request")
		end
		task.wait(0.05)
	end
	local function deepCopy(v: any): any
		if type(v) == "table" then
			local c = {}
			for k, x in v do
				c[k] = deepCopy(x)
			end
			return c
		elseif type(v) == "userdata" or type(v) == "vector" then
			error("DataStore : seules des valeurs simples se gardent")
		end
		return v
	end
	local function openStore(name: string): any
		sim.stores[name] = sim.stores[name] or {}
		local data = sim.stores[name]
		local store = { __type = "Instance" }
		-- lihfolk-ignore: datastore-no-pcall (faux DataStore en mémoire, pour les tests)
		function store:GetAsync(key)
			checkStore()
			return deepCopy(data[key])
		end
		-- lihfolk-ignore: datastore-no-pcall (faux DataStore en mémoire, pour les tests)
		function store:SetAsync(key, value)
			checkStore()
			data[key] = deepCopy(value)
		end
		-- lihfolk-ignore: datastore-no-pcall (faux DataStore en mémoire, pour les tests)
		function store:UpdateAsync(key, fn)
			checkStore()
			local value = fn(deepCopy(data[key]))
			if value ~= nil then
				data[key] = deepCopy(value)
			end
			return deepCopy(data[key])
		end
		-- lihfolk-ignore: datastore-no-pcall (faux DataStore en mémoire, pour les tests)
		function store:IncrementAsync(key, delta)
			checkStore()
			data[key] = (data[key] or 0) + (delta or 1)
			return data[key]
		end
		function store:GetSortedAsync(ascending, size)
			checkStore()
			local list = {}
			for key, value in data do
				if type(value) ~= "number" or value % 1 ~= 0 then
					error("OrderedDataStore : des entiers seulement")
				end
				table.insert(list, { key = key, value = value })
			end
			table.sort(list, function(a, b)
				return if ascending then a.value < b.value else a.value > b.value
			end)
			local page = {}
			for i = 1, math.min(size, #list) do
				page[i] = list[i]
			end
			return {
				__type = "Instance",
				IsFinished = true,
				GetCurrentPage = function()
					return page
				end,
			}
		end
		return store
	end
	function methods.GetDataStore(_, name)
		return openStore(name)
	end
	function methods.GetOrderedDataStore(_, name)
		return openStore("ordre:" .. name)
	end
	function methods.UserHasBadgeAsync()
		return false
	end
	sim.badges = {}
	function methods.AwardBadge(_, id, badge)
		table.insert(sim.badges, { id, badge })
		return true
	end
	function methods.GetDeveloperProductsAsync()
		return {
			__type = "Instance",
			IsFinished = true,
			GetCurrentPage = function()
				return sim.products or {}
			end,
		}
	end
	function methods.PromptProductPurchase(_, player, id)
		table.insert(sim.purchases, { player, id })
	end
	function methods.ReserveServer()
		return "code"
	end
	sim.teleports = {}
	function methods.TeleportAsync(_, place, list, teleportOptions)
		table.insert(sim.teleports, { place, list, teleportOptions })
	end
	function methods.SetTeleportData(self, data)
		rawset(self, "_data", data)
	end
	function methods.GetNameFromUserIdAsync(_, id)
		return `Joueur{id}`
	end
	-- Entrées du joueur local.
	local lastInput = Enum.UserInputType.Keyboard
	function methods.GetLastInputType()
		return lastInput
	end
	function methods.GetFocusedTextBox()
		return nil
	end
	function methods.GetMouseDelta()
		return Vector2.zero
	end
	function methods.GetMouseLocation()
		return Vector2.new(640, 360)
	end
	function methods.IsKeyDown(_, key)
		return (sim.down or {})[key] == true
	end
	function methods.IsMouseButtonPressed()
		return false
	end
	function methods.GetStringForKeyCode(_, key)
		return key.Name
	end
	function methods.GetImageForKeyCode()
		return ""
	end
	function methods.GetGuiInset()
		return Vector2.new(0, 36), Vector2.zero
	end
	function methods.SetCoreGuiEnabled() end
	function methods.SetCore() end
	function methods.CanSendGameInviteAsync()
		return true
	end
	function methods.PromptGameInvite() end
	function methods.PromptSetFavorite() end
	function methods.GetPlatform()
		return Enum.Platform.Windows
	end
	rawget(service("UserInputService"), "_p").KeyboardEnabled = true
	rawget(service("UserInputService"), "_p").MouseEnabled = true
	rawget(service("UserInputService"), "_p").TouchEnabled = options.touch == true
	local actions: { any } = {}
	local actionOrder = 0
	function methods.BindActionAtPriority(_, name, fn, _touch, priority, ...)
		methods.UnbindAction(nil, name)
		actionOrder += 1
		table.insert(actions, { Name = name, Fn = fn, Priority = priority, Order = actionOrder, Keys = { ... } })
		table.sort(actions, function(a, b)
			return if a.Priority ~= b.Priority then a.Priority > b.Priority else a.Order > b.Order
		end)
	end
	function methods.BindAction(self, name, fn, touch, ...)
		methods.BindActionAtPriority(self, name, fn, touch, 2000, ...)
	end
	function methods.UnbindAction(_, name)
		for i = #actions, 1, -1 do
			if actions[i].Name == name then
				table.remove(actions, i)
			end
		end
	end
	-- Les invites (ProximityPrompt) que le joueur local voit pour cette touche : toutes celles
	-- « AlwaysShow » à portée, sinon la plus proche.
	local held: { any } = {}
	local function promptShown(prompt: any): number?
		local root = sim.localPlayer and sim:root(sim.localPlayer)
		local parent = prompt.Parent
		if
			not (root and parent)
			or not prompt.Enabled
			or service("ProximityPromptService").Enabled == false
			or not prompt:IsDescendantOf(sim.workspace)
		then
			return nil
		end
		local at = if parent:IsA("Attachment") then parent.WorldPosition else parent:GetPivot().Position
		local distance = (root.Position - at).Magnitude
		return if distance <= prompt.MaxActivationDistance then distance else nil
	end
	local function holdPrompt(key: any, state: any): any
		if state ~= Enum.UserInputState.Begin then
			for i = #held, 1, -1 do
				local h = held[i]
				if h.Key == key then
					table.remove(held, i)
					emit(h.Prompt, "PromptButtonHoldEnded", sim.localPlayer)
				end
			end
			return nil -- (le relâchement passe : une action peut l'attendre)
		end
		local always, nearest, best = {}, nil, math.huge
		for _, prompt in sim.prompts do
			if prompt.KeyboardKeyCode == key or prompt.GamepadKeyCode == key then
				local distance = promptShown(prompt)
				if distance and prompt.Exclusivity == Enum.ProximityPromptExclusivity.AlwaysShow then
					table.insert(always, prompt)
				elseif distance and distance < best then
					nearest, best = prompt, distance
				end
			end
		end
		if nearest then
			table.insert(always, nearest)
		end
		for _, prompt in always do
			emit(prompt, "PromptButtonHoldBegan", sim.localPlayer)
			if prompt.HoldDuration <= 0 then
				emit(prompt, "Triggered", sim.localPlayer)
			else
				table.insert(held, { Prompt = prompt, Key = key, Since = sim.now })
			end
		end
		return always[1]
	end
	-- Invites maintenues : elles se déclenchent au bout de HoldDuration, ou se perdent.
	function sim:holdPrompts()
		for i = #held, 1, -1 do
			local h = held[i]
			local shown = promptShown(h.Prompt) ~= nil
			if not shown or sim.now - h.Since >= h.Prompt.HoldDuration then
				table.remove(held, i)
				emit(h.Prompt, "PromptButtonHoldEnded", sim.localPlayer)
				if shown then
					emit(h.Prompt, "Triggered", sim.localPlayer)
				end
			end
		end
	end
	local function sendInput(key: any, state: any)
		local isKey = string.find(tostring(key), "KeyCode", 1, true) ~= nil
		local input = {
			__type = "InputObject",
			KeyCode = if isKey then key else Enum.KeyCode.Unknown,
			UserInputType = if isKey then Enum.UserInputType.Keyboard else key,
			UserInputState = state,
			Position = Vector3.new(640, 360, 0),
			Delta = Vector3.zero,
		}
		local uis = service("UserInputService")
		local event = if state == Enum.UserInputState.Begin then "InputBegan" else "InputEnded"
		-- Comme le vrai Roblox : une invite affichée garde sa touche pour elle. Aucune action de
		-- ContextActionService ne la reçoit, même prioritaire (UserInputService si, « processed »).
		local prompt = holdPrompt(key, state)
		if prompt then
			emit(uis, event, input, true)
			return `Invite {prompt.Name}`
		end
		for _, action in table.clone(actions) do
			if table.find(action.Keys, key) then
				local result
				task.spawn(function()
					result = action.Fn(action.Name, state, input)
				end)
				if result ~= Enum.ContextActionResult.Pass then
					emit(uis, event, input, true)
					return action.Name
				end
			end
		end
		emit(uis, event, input, false)
		return nil
	end
	-- Clic (ou toucher) sur un bouton de l'interface, s'il est visible.
	function sim:click(button: any): boolean
		local at = button
		while at and at:IsA("GuiObject") do
			if not at.Visible then
				return false
			end
			at = at.Parent
		end
		emit(button, "Activated")
		return true
	end
	function sim:press(key: any): string?
		self.down = self.down or {}
		self.down[key] = true
		return sendInput(key, Enum.UserInputState.Begin)
	end
	function sim:release(key: any): string?
		if self.down then
			self.down[key] = nil
		end
		return sendInput(key, Enum.UserInputState.End)
	end

	-------------------------------------------------------------------------- globales
	local randomSeed = options.seed or 1963
	local Random = {
		new = function(seed: number?)
			randomSeed += 7919
			local state = (seed or randomSeed) % 2147483646 + 1
			local r = {}
			local function nextNumber(): number
				state = state * 48271 % 2147483647
				return state / 2147483647
			end
			for _ = 1, 3 do
				nextNumber()
			end
			function r:NextNumber(a, b)
				local x = nextNumber()
				return if a then a + (b - a) * x else x
			end
			function r:NextInteger(a, b)
				if a > b then
					error("invalid argument #2 to 'NextInteger' (interval is empty)", 2)
				end
				return a + math.floor(nextNumber() * (b - a + 1))
			end
			function r:NextUnitVector()
				return Vector3.new(nextNumber() - 0.5, nextNumber() - 0.5, nextNumber() - 0.5).Unit
			end
			function r:Shuffle(list)
				for i = #list, 2, -1 do
					local j = r:NextInteger(1, i)
					list[i], list[j] = list[j], list[i]
				end
			end
			return r
		end,
	}
	local mathRandom = Random.new(randomSeed)
	local fakeMath = setmetatable({
		random = function(a: number?, b: number?)
			if a and b then
				return mathRandom:NextInteger(a, b)
			elseif a then
				return mathRandom:NextInteger(1, a)
			end
			return mathRandom:NextNumber()
		end,
	}, { __index = math })
	local globals = {
		game = game,
		workspace = sim.workspace,
		task = task,
		wait = task.wait,
		typeof = typeOf,
		math = fakeMath,
		Random = Random,
		CFrame = CFrame,
		Instance = {
			new = function(class: string, parent: any?)
				return create(class, parent)
			end,
		},
		RaycastParams = { new = newParams("RaycastParams") },
		OverlapParams = { new = newParams("OverlapParams") },
		TweenInfo = {
			new = function(time, style, direction, repeatCount, reverses, delayTime)
				return {
					__type = "TweenInfo",
					Time = time or 1,
					EasingStyle = style,
					EasingDirection = direction,
					RepeatCount = repeatCount or 0,
					Reverses = reverses == true,
					DelayTime = delayTime or 0,
				}
			end,
		},
		os = {
			clock = function()
				return sim.now
			end,
			time = function(t: any?)
				if t then
					return os.time(t)
				end
				return math.floor(1_790_000_000 + sim.now + (sim.shift or 0))
			end,
			date = os.date,
		},
		tick = function()
			return 1_790_000_000 + sim.now
		end,
		print = function(...)
			local text = table.concat({ ... }, " ")
			table.insert(sim.prints, text)
			if sim.verbose then
				print(string.format("%7.1f  %s", sim.now, text))
			end
		end,
		warn = function(...)
			local parts = {}
			for i = 1, select("#", ...) do
				parts[i] = tostring((select(i, ...)))
			end
			local text = table.concat(parts, " ")
			table.insert(sim.warnings, text)
			if sim.verbose then
				print(string.format("%7.1f  ⚠ %s", sim.now, text))
			end
		end,
	} :: any
	for _, name in
		{
			"Vector3",
			"Vector2",
			"Color3",
			"BrickColor",
			"UDim",
			"UDim2",
			"NumberRange",
			"NumberSequence",
			"NumberSequenceKeypoint",
			"ColorSequence",
			"ColorSequenceKeypoint",
			"Font",
			"Enum",
			"PhysicalProperties",
			"Rect",
			"Region3",
			"Ray",
		}
	do
		globals[name] = (roblox :: any)[name]
	end

	-------------------------------------------------------------------------- scripts
	local function container(parent: any, name: string, class: string?): any
		local existing = parent:FindFirstChild(name)
		if existing then
			return existing
		end
		local folder = create(class or "Folder")
		folder.Name = name
		setParent(folder, parent)
		return folder
	end
	local mains = {}
	local sources: { [string]: string } = {}
	sources["dev/tests/lib/sonde.luau"] = fs.readFile("dev/tests/lib/sonde.luau")
	local function mount(dir: string, parent: any)
		for _, entry in fs.readDir(dir) do
			local path = `{dir}/{entry}`
			if fs.isDir(path) then
				mount(path, container(parent, entry))
			else
				local name = entry:match("^(.*)%.luau$")
				if name then
					local script = create("ModuleScript")
					script.Name = (name:gsub("%.%a+$", ""))
					rawset(script, "_file", path)
					-- (lu d'avance : fs.readFile rend la main à Lune, pas au simulateur)
					sources[path] = fs.readFile(path)
					setParent(script, parent)
					if name:find("%.") then
						mains[path] = script
					end
				end
			end
		end
	end
	local function runner(): (any) -> any
		local cache: { [any]: any } = {}
		local loading: { [any]: boolean } = {}
		local function run(script: any): any
			local environment = table.clone(globals)
			environment.script = script
			environment.require = function(module: any): any
				if not isInstance(module) or not rawget(module, "_file") then
					if isInstance(module) and rawget(module, "_module") then
						return rawget(module, "_module")
					end
					error("Attempted to call require with invalid argument(s).", 2)
				end
				if cache[module] == nil then
					if loading[module] then
						error(`require en boucle : {fullName(module)}`, 2)
					end
					loading[module] = true
					cache[module] = run(module)
					loading[module] = nil
				end
				return cache[module]
			end
			local file = rawget(script, "_file")
			local fn = luau.load(luau.compile(sources[file], { debugLevel = 2 }), {
				debugName = file,
				environment = environment,
				injectGlobals = true,
				codegenEnabled = true,
			})
			return fn()
		end
		return function(script: any): any
			if script.ClassName == "ModuleScript" and cache[script] ~= nil then
				return cache[script]
			end
			local result = run(script)
			cache[script] = result
			return result
		end
	end
	sim.runServer = runner()
	sim.runClient = runner()
	mount("src/shared", container(service("ReplicatedStorage"), "Shared"))
	mount("src/server", container(service("ServerScriptService"), "Server"))
	local starter = container(service("StarterPlayer"), "StarterPlayerScripts", "StarterPlayerScripts")
	mount("src/client", container(starter, "Client"))

	-- Un module du serveur (ou partagé), le même exemplaire que le jeu.
	local requireServer
	function sim:get(name: string): any
		if not requireServer then
			-- (un petit script qui sert juste de porte d'entrée au même cache)
			error("sim:start() d'abord")
		end
		return requireServer(name)
	end

	-- Config du jeu, à retoucher avant sim:start() (réglages propres à un test).
	function sim:config(): any
		return self.runServer(service("ReplicatedStorage").Shared.Config)
	end

	function sim:start()
		-- Lumière du projet (étalonnage…), comme default.project.json.
		local lighting = service("Lighting")
		for class, name in
			{ Atmosphere = "Atmosphere", ColorCorrectionEffect = "Etalonnage", BloomEffect = "Bloom", Sky = "Ciel" }
		do
			local effect = create(class)
			effect.Name = name
			setParent(effect, lighting)
		end
		local server = service("ServerScriptService"):FindFirstChild("Server")
		local shared = service("ReplicatedStorage"):FindFirstChild("Shared")
		-- Même cache que Main : un faux script dont le require est celui du serveur.
		task.spawn(function()
			-- Pas de modèles 3D ici : le jeu garde ses formes simples (et n'attend rien).
			table.clear(self.runServer(shared.Assets).Models)
			self.runServer(mains["src/server/Main.server.luau"])
		end)
		local loaded = self.runServer
		requireServer = function(name: string): any
			local module = server.Services:FindFirstChild(name)
				or shared:FindFirstChild(name)
				or server:FindFirstChild(name, true)
			local probe = create("ModuleScript")
			rawset(probe, "_file", "dev/tests/lib/sonde.luau")
			rawset(probe, "_module", nil)
			sim.probe = module
			globals.SONDE = module
			return loaded(probe)
		end
		self:step(1 / 30)
	end

	---------------------------------------------------------------------- joueurs du test
	local nextId = 1000
	function sim:join(name: string, joinData: any?): any
		nextId += 1
		local player = create("Player")
		player.Name = name
		rawget(player, "_p").UserId = nextId
		rawset(player, "_join", joinData)
		self.mail[player] = {}
		for class, folder in { PlayerGui = "PlayerGui", Backpack = "Backpack", PlayerScripts = "PlayerScripts" } do
			local child = create(class)
			child.Name = folder
			setParent(child, player)
		end
		if options.client and not self.localPlayer then
			self.localPlayer = player
			rawget(self.players, "_p").LocalPlayer = player
			local module = create("ModuleScript")
			module.Name = "PlayerModule"
			rawset(module, "_module", {
				GetControls = function()
					return {
						Enable = function() end,
						Disable = function() end,
					}
				end,
			})
			setParent(module, player.PlayerScripts)
		end
		setParent(player, self.players)
		emit(self.players, "PlayerAdded", player)
		if player == self.localPlayer then
			task.spawn(function()
				self.runClient(mains["src/client/Main.client.luau"])
			end)
		end
		return player
	end
	function sim:leave(player: any)
		emit(self.players, "PlayerRemoving", player)
		local character = player.Character
		setParent(player, nil)
		if character then
			character:Destroy()
		end
	end
	function sim:root(player: any): any
		return player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	end
	local HIP = 3 -- du sol au centre de la racine d'un joueur
	function sim:feet(player: any): any
		return self:root(player).Position - Vector3.new(0, HIP, 0)
	end
	function sim:teleport(player: any, point: any)
		local root = self:root(player)
		local character = player.Character
		character:PivotTo(root.CFrame.Rotation + (point + Vector3.new(0, HIP, 0)))
		rawset(character.Humanoid, "_goal", nil)
		rawset(root, "_v", Vector3.zero)
		rawset(root, "_walk", nil)
	end
	function sim:face(player: any, point: any)
		local root = self:root(player)
		local to = Vector3.new(point.X - root.Position.X, 0, point.Z - root.Position.Z)
		if to.Magnitude > 0.01 then
			player.Character:PivotTo(CFrame.lookAlong(root.Position, to))
		end
	end
	function sim:walk(player: any, point: any, speed: number?)
		local humanoid = player.Character.Humanoid
		humanoid.WalkSpeed = speed or 12
		humanoid:MoveTo(point)
	end
	-- Il maintient la touche devant l'invite. Vrai si elle s'est déclenchée.
	function sim:use(player: any, prompt: any, force: boolean?): boolean
		local parent = prompt.Parent
		local root = self:root(player)
		if not (parent and root) or not (prompt.Enabled or force) then
			return false
		end
		local at = if parent:IsA("Attachment") then parent.WorldPosition else parent:GetPivot().Position
		if (root.Position - at).Magnitude > prompt.MaxActivationDistance + 0.5 then
			return false
		end
		emit(prompt, "PromptButtonHoldBegan", player)
		if prompt.HoldDuration > 0 then
			self:run(prompt.HoldDuration)
			emit(prompt, "PromptButtonHoldEnded", player)
		end
		emit(prompt, "Triggered", player)
		return true
	end
	-- Message d'un joueur vers le serveur (comme FireServer chez lui).
	function sim:send(player: any, remote: string, ...)
		local r = service("ReplicatedStorage").Remotes:FindFirstChild(remote)
		if not r then
			error(`RemoteEvent inconnu : {remote}`, 2)
		end
		emit(r, "OnServerEvent", player, ...)
	end
	-- Derniers messages reçus par ce joueur : vrai s'il a reçu (remote, action).
	function sim:received(player: any, remote: string, action: any): any
		for i = #self.mail[player], 1, -1 do
			local m = self.mail[player][i]
			if m[1] == remote and m[2] == action then
				return m
			end
		end
		return nil
	end
	sim.fire = emit

	---------------------------------------------------------------------- pas de temps
	local groundParams = newParams("RaycastParams")()
	groundParams.RespectCanCollide = true
	-- Le vrai Humanoid:MoveTo s'arrête à environ 1 stud du point demandé (doc de Roblox) : un
	-- code qui attend qu'on arrive pile dessus reste planté.
	local MOVE_TO = 1
	local function moveHumanoid(character: any, humanoid: any, root: any, dt: number)
		if root.Anchored or humanoid.PlatformStand or humanoid.Health <= 0 then
			return
		end
		groundParams.FilterDescendantsInstances = { character }
		groundParams.CollisionGroup = root.CollisionGroup or "Default"
		local at = root.Position
		local goal = rawget(humanoid, "_goal")
		local dir = rawget(humanoid, "_dir")
		if goal then
			local to = Vector3.new(goal.X - at.X, 0, goal.Z - at.Z)
			if to.Magnitude < MOVE_TO then
				rawset(humanoid, "_goal", nil)
				emit(humanoid, "MoveToFinished", true)
				dir = nil
			else
				dir = to.Unit
			end
		end
		-- Élan : il lui faut un dixième de seconde pour tourner ou s'arrêter.
		local want = if dir and dir.Magnitude > 0.01 then dir.Unit * humanoid.WalkSpeed else Vector3.zero
		local velocity = rawget(root, "_walk") or Vector3.zero
		velocity += (want - velocity) * (1 - math.exp(-dt * 12))
		if velocity.Magnitude < 0.2 then
			velocity = Vector3.zero
		end
		rawset(root, "_walk", velocity)
		local step = velocity * dt
		if velocity.Magnitude > 0 then
			dir = velocity
			-- Un mur devant (à hauteur de poitrine) l'arrête.
			local hit = methods.Raycast(nil, at, dir.Unit * 1.2, groundParams)
			if hit and math.abs(hit.Normal.Y) < 0.5 then
				step = Vector3.zero
			end
		end
		rawset(root, "_v", step / dt)
		local base = humanoid.HipHeight + root.Size.Y / 2
		local next = at + step
		local below = methods.Raycast(nil, next, Vector3.new(0, -(base + 2.5), 0), groundParams)
		local y
		if below then
			y = below.Position.Y + base
		else
			y = next.Y - 40 * dt
		end
		if step.Magnitude < 1e-6 and math.abs(y - at.Y) < 1e-4 then
			return
		end
		local cf = root.CFrame.Rotation
		if humanoid.AutoRotate and step.Magnitude > 1e-6 then
			cf = CFrame.lookAlong(Vector3.zero, step)
		end
		setProperty(root, "CFrame", cf + Vector3.new(next.X, y, next.Z))
	end
	local function moveFlying(dt: number)
		for part in flying do
			if rawget(part, "_dead") or part.Anchored or not inWorld(part) then
				flying[part] = nil
				continue
			end
			local v = velocity(part) - Vector3.new(0, 196.2 * dt, 0)
			local params = newParams("RaycastParams")()
			params.RespectCanCollide = true
			params.FilterDescendantsInstances = { rawget(part, "_par") }
			local hit = methods.Raycast(nil, part.Position, v * dt, params)
			if hit then
				emit(part, "Touched", hit.Instance)
				v = (v - hit.Normal * v:Dot(hit.Normal) * 1.2) * 0.4
				if v.Magnitude < 4 then
					v = Vector3.zero
				end
				if not rawget(part, "_dead") then
					part.CFrame = part.CFrame.Rotation + (hit.Position + hit.Normal * 0.3)
				end
			else
				part.CFrame = part.CFrame + v * dt
			end
			rawset(part, "_v", v)
			if v.Magnitude < 0.01 then
				flying[part] = nil
			end
		end
	end
	local function solveWelds()
		for _, model in rawget(sim.workspace, "_ch") do
			if rawget(model, "_c") == "Model" and model:FindFirstChildOfClass("Humanoid") then
				descend(model, function(d)
					if rawget(d, "_c") == "Weld" then
						local a, b = d.Part0, d.Part1
						if a and b and not b.Anchored then
							local goal = a.CFrame * d.C0 * d.C1:Inverse()
							if (goal.Position - b.Position).Magnitude > 1e-3 then
								setProperty(b, "CFrame", goal)
							end
						end
					end
				end)
			end
		end
	end
	function sim:step(dt: number)
		self.now += dt
		wake()
		for _, model in table.clone(rawget(self.workspace, "_ch")) do
			if rawget(model, "_c") == "Model" then
				local humanoid = model:FindFirstChildOfClass("Humanoid")
				local root = model:FindFirstChild("HumanoidRootPart")
				if humanoid and root then
					moveHumanoid(model, humanoid, root, dt)
				end
			end
		end
		moveFlying(dt)
		solveWelds()
		if options.client and self.localPlayer then
			self:holdPrompts()
			local head = self.localPlayer.Character and self.localPlayer.Character:FindFirstChild("Head")
			if head and camera.CameraType ~= Enum.CameraType.Scriptable then
				setProperty(camera, "CFrame", self.lookAt and CFrame.lookAt(head.Position, self.lookAt) or head.CFrame)
			end
			for _, fn in render do
				task.spawn(fn, dt)
			end
			emit(service("RunService"), "RenderStepped", dt)
		end
		emit(service("RunService"), "Stepped", self.now, dt)
		emit(service("RunService"), "Heartbeat", dt)
	end
	function sim:run(seconds: number)
		local stop = self.now + seconds
		while self.now < stop - 1e-9 do
			self:step(math.min(1 / 30, math.max(stop - self.now, 1e-3)))
		end
	end
	function sim:untilTrue(limit: number, fn: () -> any): boolean
		local stop = self.now + limit
		while self.now < stop do
			if fn() then
				return true
			end
			self:step(1 / 30)
		end
		return fn() and true or false
	end
	sim.realClock = realClock
	return sim
end

return Moteur
