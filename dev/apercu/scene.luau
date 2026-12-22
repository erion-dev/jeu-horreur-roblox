--[[
	Exporte un coin de la carte en JSON pour un rendu Blender (tools/apercu_scene.py) :
	les pièces et les lampes autour d'un point, et des caméras (avec la lampe torche du
	joueur si on veut voir comme en jeu).

	  lune run dev/apercu/scene.luau <sortie.json> <preset>
	  python3 tools/apercu_scene.py --json <sortie.json> --out <dossier>

	Presets : generateur (groupe électrogène de la chaufferie), verre (bande de bouts de verre
	dans un couloir), fenetre (une fenêtre de l'ouest vue de l'intérieur, sans puis avec un
	éclair ; la façade vue du dehors), parloir (l'internat vu par une fenêtre du parloir).
	cinematique [t,t,...] (réveil de Moui à ces instants : matériel médical, pose et caméra).
	« flash » d'une caméra : l'éclair éclaire le dehors (soleil bleuté de cette direction et
	ciel plus clair dans le rendu).
	Les modèles 3D du décor (assets/models/decor) sont dessinés à leur place, comme en jeu.
]]

local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local load = require("../tests/lib/load")

local Instance, CFrame, Vector3 = roblox.Instance, roblox.CFrame, roblox.Vector3
local Builder = load("src/server/Map/Builder.luau")
local Plan = load("src/server/Map/Plan.luau")
local Cinematique = load("src/shared/Cinematique.luau")
local Config = load("src/shared/Config.luau")
local Eclats = load("src/shared/Eclats.luau")
local Exterieur = load("src/server/Map/Exterieur.luau")
local Foudre = load("src/shared/Foudre.luau")
local Habillage = load("src/server/Map/Habillage.luau")
local Infirmerie = load("src/shared/Infirmerie.luau")
local Modeles = load("src/server/Map/Modeles.luau")
local MouiPose = load("src/shared/MouiPose.luau")
local Pose3D = load("src/shared/Pose3D.luau")

local out, preset = process.args[1], process.args[2] or "generateur"
assert(out, "usage : lune run dev/apercu/scene.luau sortie.json preset")

local root = Instance.new("Folder")
root.Name = "Internat"
Plan.build(Builder, root)
Habillage.build(Builder, Plan, root)

local function lookAt(from: Vector3, to: Vector3): CFrame
	local look = (to - from).Unit
	local right = look:Cross(Vector3.yAxis).Unit
	return CFrame.fromMatrix(from, right, right:Cross(look))
end

local function cframe(cf: CFrame): any
	return {
		p = { cf.Position.X, cf.Position.Y, cf.Position.Z },
		r = { cf.RightVector.X, cf.RightVector.Y, cf.RightVector.Z },
		u = { cf.UpVector.X, cf.UpVector.Y, cf.UpVector.Z },
		l = { cf.LookVector.X, cf.LookVector.Y, cf.LookVector.Z },
	}
end

local function partEntry(p: BasePart): any
	local entry = cframe(p.CFrame)
	entry.n = p.Name
	entry.s = { p.Size.X, p.Size.Y, p.Size.Z }
	entry.c = { p.Color.R, p.Color.G, p.Color.B }
	entry.t = p.Transparency
	entry.mat = p.Material.Name
	entry.variant = if p.MaterialVariant ~= "" then p.MaterialVariant else nil
	entry.shape = if p:IsA("WedgePart") then "Wedge" elseif p:IsA("Part") then p.Shape.Name else "Block"
	-- Images collées (Decal) : face et clé de l'image (assets/decals/<clé>.png).
	local decals = {}
	for _, d in p:GetChildren() do
		if d:IsA("Decal") then
			table.insert(decals, { face = d.Face.Name, key = d:GetAttribute("Image") or d.Name, t = d.Transparency })
		end
	end
	if #decals > 0 then
		entry.decals = decals
	end
	return entry
end

local function lightEntry(d: any): any
	local part = d.Parent :: BasePart
	return {
		kind = d.ClassName,
		cf = cframe(part.CFrame),
		size = { part.Size.X, part.Size.Y, part.Size.Z },
		face = if d:IsA("SpotLight") or d:IsA("SurfaceLight") then d.Face.Name else nil,
		c = { d.Color.R, d.Color.G, d.Color.B },
		range = d.Range,
		brightness = d.Brightness,
		angle = if d:IsA("SpotLight") or d:IsA("SurfaceLight") then d.Angle else nil,
	}
end

local function bounds(cf: CFrame, size: Vector3): (Vector3, Vector3)
	local b = Builder.aabb(cf, size)
	return Vector3.new(b[1], b[2], b[3]), Vector3.new(b[4], b[5], b[6])
end

-- Pièces et lampes dont la boîte touche la région (centre ± demi-taille). Les ébauches
-- étiquetées ModeleDecor sont remplacées par leur modèle, comme DecorService le fait en jeu.
local function export(containers: { Instance }, center: Vector3, half: Vector3, cameras: { any })
	local lo, hi = center - half, center + half
	local parts, lights, meshes, hidden = {}, {}, {}, {}
	for _, container in containers do
		for _, m in container:GetDescendants() do
			if not m:HasTag("ModeleDecor") then
				continue
			end
			-- Comme DecorService : un modèle par pose, l'ébauche cachée sauf ce qu'elle garde.
			local poses = {}
			for _, pose in m:GetChildren() do
				local key = pose:GetAttribute("Modele")
				if pose.Name == "Pose" and key then
					if not (Modeles[key] and fs.isFile(`assets/models/decor/{key}.fbx`)) then
						poses = {}
						break
					end
					table.insert(poses, pose)
				end
			end
			for _, pose in poses do
				local key = pose:GetAttribute("Modele")
				local p = pose.CFrame.Position
				if
					p.X <= hi.X + 6
					and p.X >= lo.X - 6
					and p.Y <= hi.Y
					and p.Y >= lo.Y - 6
					and p.Z <= hi.Z + 6
					and p.Z >= lo.Z - 6
				then
					local sheet = Modeles[key]
					local k = Pose3D.factor(sheet.Taille, pose:GetAttribute("Taille"))
					local tint = pose:GetAttribute("Teinte")
					table.insert(meshes, {
						key = key,
						cf = cframe(pose.CFrame),
						size = { sheet.Taille.X * k.X, sheet.Taille.Y * k.Y, sheet.Taille.Z * k.Z },
						center = { sheet.Centre.X * k.X, sheet.Centre.Y * k.Y, sheet.Centre.Z * k.Z },
						tint = if tint then { tint.R, tint.G, tint.B } else nil,
					})
				end
			end
			if #poses > 0 and m:GetAttribute("Cacher") then
				local function hide(at: Instance)
					for _, d in at:GetChildren() do
						if not d:HasTag("ModeleDecor") then
							if not d:GetAttribute("Garder") then
								hidden[d] = true
							end
							hide(d)
						end
					end
				end
				hide(m)
			end
		end
		for _, d in container:GetDescendants() do
			if hidden[d] and not d:IsA("Light") then
				continue
			end
			if d:IsA("BasePart") and (d.Transparency < 1 or d:FindFirstChildOfClass("Decal")) then
				local a, b = bounds(d.CFrame, d.Size)
				if a.X <= hi.X and b.X >= lo.X and a.Y <= hi.Y and b.Y >= lo.Y and a.Z <= hi.Z and b.Z >= lo.Z then
					table.insert(parts, partEntry(d))
				end
			elseif d:IsA("Light") and d.Enabled and d.Parent and d.Parent:IsA("BasePart") then
				local part = d.Parent :: BasePart
				local p = part.CFrame.Position
				local range = (d :: any).Range
				if (p - center).Magnitude <= half.Magnitude + range then
					table.insert(lights, lightEntry(d))
				end
			end
		end
	end
	local F = Config.Flashlight
	local list = {}
	for _, cam in cameras do
		table.insert(list, {
			name = cam.Name,
			cf = cframe(cam.CFrame),
			fov = cam.Fov or 70,
			lamp = if cam.Lamp
				then {
					c = { F.Color.R, F.Color.G, F.Color.B },
					range = F.Range,
					brightness = F.Brightness,
					angle = F.Angle,
				}
				else nil,
			fill = cam.Fill,
			moui = cam.Moui,
			parts = cam.Parts,
			meshes = cam.Meshes,
			lights = cam.Lights,
			fade = cam.Fade,
			flash = cam.Flash,
			flashCf = if cam.FlashFrom then cframe(lookAt(cam.FlashFrom, cam.FlashTo)) else nil,
		})
	end
	fs.writeFile(out, serde.encode("json", { parts = parts, lights = lights, meshes = meshes, cameras = list }))
	print(`{#parts} pièces, {#meshes} modèles, {#lights} lampes, {#list} caméras -> {out}`)
end

local function tagged(tag: string): { Instance }
	local list = {}
	for _, d in root:GetDescendants() do
		if d:HasTag(tag) then
			table.insert(list, d)
		end
	end
	return list
end

-- Matériel médical à l'instant t de la cinématique : pièces, vrais modèles et lampes.
local function infirmary(set: any, f: any): ({ any }, { any }, { any })
	Infirmerie.apply(set, f)
	local parts, meshes, lights = {}, {}, {}
	for _, d in set.model:GetDescendants() do
		if d:IsA("BasePart") and d.Transparency < 1 then
			local key = d:GetAttribute("Modele")
			if key then
				local s = d.Size
				table.insert(meshes, {
					key = key,
					cf = cframe(d.CFrame),
					size = { s.X, s.Y, s.Z },
					center = { 0, -s.Y / 2, 0 },
				})
			else
				table.insert(parts, partEntry(d))
			end
		elseif d:IsA("Light") and d.Enabled and d.Brightness > 0.01 then
			table.insert(lights, lightEntry(d))
		end
	end
	return parts, meshes, lights
end

-- Modèle chargé par ModelService : ici, une pièce à sa taille, dessinée par apercu_scene.py.
local function standIn(name: string): Instance?
	local sheet = Modeles[name]
	if not sheet then
		return nil
	end
	local source = Instance.new("Model")
	local p = Instance.new("Part")
	p.Name = name
	p.Size = sheet.Taille
	p.CFrame = CFrame.new(sheet.Centre + Vector3.new(0, sheet.Taille.Y / 2, 0))
	p:SetAttribute("Modele", name)
	p.Parent = source
	return source
end

if preset == "cinematique" then
	local origin = Cinematique.Origin
	local timeline = Cinematique.new(MouiPose, Infirmerie)
	for _, door in tagged("Porte") do -- cachées pendant la cinématique (CinematicController)
		if Cinematique.hides(door:GetAttribute("Charniere").Position) then
			door:Destroy()
		end
	end
	local set = Infirmerie.build(Instance.new("Folder"), origin, true)
	Infirmerie.dress(set, standIn)
	local cameras = {}
	local times = process.args[3]
		or "1.5,4,5.2,6.6,7.6,7.9,8.5,8.75,9.3,9.8,10.45,10.75,11.4,11.9,12.4,12.9,13.4,13.8,14.6,14.95"
	for value in times:gmatch("[^,]+") do
		local t = tonumber(value) :: number
		local f = timeline.sample(t)
		local parts, meshes, lights = infirmary(set, f)
		table.insert(cameras, {
			Name = string.format("t%05.2f", t),
			CFrame = origin * f.camera,
			Fov = f.fov,
			Fade = f.fade,
			Moui = { cf = cframe(origin * f.body), pose = f.pose },
			Parts = parts,
			Meshes = meshes,
			Lights = lights,
		})
	end
	export({ root }, origin.Position + Vector3.new(0, 5, 0), Vector3.new(14, 9, 20), cameras)
elseif preset == "generateur" then
	local gen = tagged("Generateur")[1] :: Model
	local starter = gen:FindFirstChild("Lanceur", true) :: BasePart
	local s = starter.CFrame.Position
	-- Repère du groupe : devant vers +X (il est contre le mur ouest).
	local floor = s.Y - 1.55
	local c = Vector3.new(s.X + 1.0, floor + 1.8, s.Z + 1.6)
	export({ root }, c, Vector3.new(14, 9, 14), {
		{ Name = "generateur_joueur", CFrame = lookAt(c + Vector3.new(8, 3.0, -3), c), Fov = 70, Lamp = true },
		{
			Name = "generateur_detail",
			CFrame = lookAt(c + Vector3.new(4.6, 2.4, 3.2), c + Vector3.new(0, -0.2, 0)),
			Fov = 60,
			Lamp = true,
			Fill = 0.6,
		},
		{
			Name = "generateur_tableau",
			CFrame = lookAt(c + Vector3.new(4.2, 1.8, -4.4), c + Vector3.new(0, 0.3, -1.2)),
			Fov = 55,
			Lamp = true,
			Fill = 0.6,
		},
	})
elseif preset == "verre" then
	-- Une bande de verre du rez-de-chaussée, vue du couloir comme un joueur qui arrive.
	local spot: BasePart? = nil
	for _, d in tagged("PlaceVerre") do
		if d:IsA("BasePart") and d.CFrame.Position.Y < 1 then
			spot = d
			break
		end
	end
	assert(spot, "pas de place de verre au rez-de-chaussée")
	local size = spot.Size
	local alongX = size.X >= size.Z
	local p = spot.CFrame.Position
	local cf = CFrame.new(p.X, p.Y - size.Y / 2, p.Z)
		* (if alongX then CFrame.identity else CFrame.Angles(0, math.pi / 2, 0))
	local glass = Instance.new("Model")
	Eclats.build(glass, cf, (if alongX then size.X else size.Z) - 0.6, if alongX then size.Z else size.X, 4242)
	local across = if alongX then Vector3.new(0, 0, 1) else Vector3.new(1, 0, 0)
	local c = Vector3.new(p.X, 0, p.Z)
	export({ root, glass }, c, Vector3.new(16, 8, 16), {
		{ Name = "verre_joueur", CFrame = lookAt(c + across * 9 + Vector3.new(0, 4.6, 0), c), Fov = 70, Lamp = true },
		{
			Name = "verre_detail",
			CFrame = lookAt(c + across * 2.5 + Vector3.new(1.5, 2.2, 0), c),
			Fov = 60,
			Lamp = true,
			Fill = 0.5,
		},
	})
elseif preset == "salon" then
	-- Le parloir vu de l'intérieur, avec son habillage (vues larges).
	local lobby = Instance.new("Folder")
	lobby.Name = "Parloir"
	Plan.buildLobby(Builder, lobby)
	local P = Plan.Parloir
	Habillage.build(Builder, Plan, lobby, nil, { { Name = "Parloir", Rect = P.Hall, Y = 0, Height = P.Height } })
	export({ lobby }, Vector3.new(0, 6, -135), Vector3.new(80, 16, 70), {
		{
			Name = "salon_a",
			CFrame = lookAt(Vector3.new(-6, 5.4, -161), Vector3.new(3, 4, -116)),
			Fov = 75,
			Lamp = true,
		},
		{
			Name = "salon_b",
			CFrame = lookAt(Vector3.new(-5, 5.2, -114.5), Vector3.new(-14, 3.6, -107)),
			Fov = 75,
			Lamp = true,
		},
		{
			Name = "salon_c",
			CFrame = lookAt(Vector3.new(31, 5.5, -119), Vector3.new(-12, 3, -156)),
			Fov = 75,
			Lamp = true,
		},
		{ -- le tableau d'honneur
			Name = "salon_d",
			CFrame = lookAt(Vector3.new(25, 5.5, -136), Vector3.new(36, 4.6, -132)),
			Fov = 70,
			Lamp = true,
		},
	})
elseif preset == "fenetre" or preset == "parloir" then
	local outside = Instance.new("Folder")
	outside.Name = "Exterieur"
	Exterieur.build(Builder, Plan, outside, true)
	local lobby = Instance.new("Folder")
	lobby.Name = "Parloir"
	Plan.buildLobby(Builder, lobby)
	-- Éclair en néon (comme OrageController) derrière la vitre, dans l'axe du regard de `eye`,
	-- à `distance` studs.
	local function strike(glass: BasePart, eye: Vector3, distance: number, seed: number): (Folder, Vector3)
		local g = glass.CFrame.Position
		local out = Vector3.new(g.X - eye.X, 0, g.Z - eye.Z).Unit
		local foot = g + out * distance
		foot = Vector3.new(foot.X, 0, foot.Z)
		local folder = Instance.new("Folder")
		for _, s in Foudre.bolt(foot, Config.Orage.Hauteur, seed) do
			local p = Instance.new("Part")
			p.Name = "Eclair"
			p.Material = roblox.Enum.Material.Neon
			p.Color = roblox.Color3.fromRGB(205, 218, 255)
			p.Size = Vector3.new(s.w, s.w, (s.b - s.a).Magnitude + s.w * 0.5)
			p.CFrame = lookAt((s.a + s.b) / 2, s.b)
			p.Parent = folder
		end
		return folder, foot
	end
	local function glassAt(container: Instance, x: number, z: number, y: number): BasePart
		for _, d in container:GetDescendants() do
			if d.Name == "Vitre" and d:IsA("BasePart") then
				local p = d.CFrame.Position
				if math.abs(p.X - x) < 1 and math.abs(p.Z - z) < 1 and math.abs(p.Y - y) < 2 then
					return d
				end
			end
		end
		error(`pas de vitre en ({x}, {z})`)
	end
	if preset == "fenetre" then
		local glass = glassAt(root, -84, 0, 7)
		local eye = Vector3.new(-77.5, 5, 2.2)
		local bolt, foot = strike(glass, eye, 95, 5150)
		local target = Vector3.new(-84, 6.9, 0)
		export({ root, outside, bolt }, Vector3.new(-125, 60, 0), Vector3.new(80, 120, 90), {
			{ Name = "fenetre_nuit", CFrame = lookAt(eye, target), Fov = 70, Lamp = true },
			{
				Name = "fenetre_eclair",
				CFrame = lookAt(eye, target),
				Fov = 70,
				Lamp = true,
				Flash = 1,
				FlashFrom = foot + Vector3.new(0, 120, 0),
				FlashTo = Vector3.new(-84, 0, 0),
			},
			{
				Name = "fenetre_dehors",
				CFrame = lookAt(Vector3.new(-122, 16, 34), Vector3.new(-84, 9, -2)),
				Fov = 60,
				Flash = 1,
				FlashFrom = Vector3.new(-200, 160, 60),
				FlashTo = Vector3.new(-84, 0, 0),
			},
		})
	else
		local glass = glassAt(lobby, -36, -124, 7)
		local eye = Vector3.new(-32.5, 5, -121.5)
		local bolt, foot = strike(glass, eye, 100, 777)
		export({ root, lobby, outside, bolt }, Vector3.new(0, 60, -70), Vector3.new(95, 120, 70), {
			{
				Name = "parloir_eclair",
				CFrame = lookAt(eye, Vector3.new(-36.5, 6.7, -124)),
				Fov = 70,
				Lamp = true,
				Flash = 1,
				FlashFrom = foot + Vector3.new(0, 120, 0),
				FlashTo = Vector3.new(0, 0, -100),
			},
			{
				Name = "parloir_dehors",
				CFrame = lookAt(Vector3.new(36, 18, -150), Vector3.new(0, 8, -96)),
				Fov = 65,
				Flash = 1,
				FlashFrom = Vector3.new(120, 160, -200),
				FlashTo = Vector3.new(0, 0, -100),
			},
		})
	end
elseif preset == "piece" then
	-- Une pièce vue par un joueur (lampe torche et appoint) depuis deux coins opposés, et
	-- d'en haut depuis un troisième : `lune run dev/apercu/scene.luau sortie.json piece Nom`.
	local name = process.args[3]
	local room: any = nil
	for _, r in Plan.Rooms do
		if r.Name == name then
			room = r
		end
	end
	assert(room, "pièce inconnue : " .. tostring(name))
	local x1, z1, x2, z2 = table.unpack(room.Rect)
	local level = Plan.Levels[room.Level]
	local y = level.Y
	local h = level.Height or Plan.Height
	local c = Vector3.new((x1 + x2) / 2, y + h / 2, (z1 + z2) / 2)
	local inset = 2.2
	local a = Vector3.new(x1 + inset, y + 5, z1 + inset)
	local b = Vector3.new(x2 - inset, y + 5, z2 - inset)
	local d = Vector3.new(x2 - inset, y + h - 1.5, z1 + inset)
	local fill = tonumber(process.args[4]) or 0.8
	export({ root }, c, Vector3.new((x2 - x1) / 2 + 3, h / 2 + 2, (z2 - z1) / 2 + 3), {
		{ Name = name .. "_a", CFrame = lookAt(a, Vector3.new(c.X, y + 3.5, c.Z)), Fov = 75, Lamp = true, Fill = fill },
		{ Name = name .. "_b", CFrame = lookAt(b, Vector3.new(c.X, y + 3.5, c.Z)), Fov = 75, Lamp = true, Fill = fill },
		{ Name = name .. "_haut", CFrame = lookAt(d, Vector3.new(c.X, y, c.Z)), Fov = 80, Fill = fill * 1.5 },
	})
elseif preset == "meuble" then
	-- Un meuble remplacé par un modèle 3D, vu de trois quarts : `... meuble Nom [distance] [n]`
	-- (le n-ième meuble de ce nom).
	local name, dist, rank = process.args[3], tonumber(process.args[4]) or 7, tonumber(process.args[5]) or 1
	local found = {}
	for _, m in tagged("ModeleDecor") do
		if m.Name == name then
			table.insert(found, m)
		end
	end
	assert(found[rank], "meuble introuvable : " .. tostring(name))
	local pose = (found[rank]:FindFirstChild("Pose") :: BasePart).CFrame
	local p = pose.Position + Vector3.new(0, 2, 0)
	local eye = p + (pose.LookVector + pose.RightVector * 0.6).Unit * dist + Vector3.new(0, 2.6, 0)
	export({ root }, p, Vector3.new(14, 9, 14), {
		{ Name = name, CFrame = lookAt(eye, p), Fov = 65, Lamp = true, Fill = 0.6 },
	})
elseif preset == "coffre" then
	-- Coffre du directeur ouvert, avec ce qu'il contient (`... coffre [angle]`), et un chiffre.
	local Objets = load("src/shared/Objets.luau")
	local safe = tagged("Coffre")[1]
	local hinge = safe:GetAttribute("Charniere")
	local turn = math.rad(tonumber(process.args[3]) or 112)
	for _, part in safe:GetDescendants() do
		if part:IsA("BasePart") and part:GetAttribute("Battant") then
			part.CFrame = hinge * CFrame.Angles(0, -turn, 0) * hinge:Inverse() * part.CFrame
		end
	end
	local shelf = safe:FindFirstChild("Tablette")
	local top = shelf.CFrame * CFrame.new(0, shelf.Size.Y / 2, 0)
	Objets.build("Cle", top * CFrame.new(0.55, 0.05, 0) * CFrame.Angles(math.rad(90), 0, 0)).Parent = root
	Objets.build("Medaille", top * CFrame.new(-0.45, 0.06, 0.6) * CFrame.Angles(math.rad(-90), 0, 0)).Parent = root
	local socle = safe:FindFirstChild("Socle").CFrame
	local p = socle.Position + Vector3.new(0, 1.9, 0)
	local eye = p + (socle.LookVector - socle.RightVector * 0.25).Unit * 5.5 + Vector3.new(0, 2.4, 0)
	export({ root }, p, Vector3.new(14, 9, 14), {
		{ Name = "coffre", CFrame = lookAt(eye, p), Fov = 60, Lamp = true, Fill = 0.6 },
	})
elseif preset == "decor" then
	-- Gros plan sur un objet de l'habillage : `... decor Piece Nom [distance]` (le premier
	-- objet de ce nom dans Decor/Piece, vu de face à `distance` studs).
	local room, name = process.args[3], process.args[4]
	local dist = tonumber(process.args[5]) or 7
	local folder = (root:FindFirstChild("Decor") :: Instance):FindFirstChild(room)
	assert(folder, "pièce sans habillage : " .. tostring(room))
	local target = folder:FindFirstChild(name) :: BasePart
	assert(target, "objet introuvable : " .. tostring(name))
	local p = target.CFrame.Position
	local out = -target.CFrame.LookVector
	local rise = 0.5
	local info = nil
	for _, rm in Plan.Rooms do
		if rm.Name == room then
			info = rm
		end
	end
	local level = Plan.Levels[Plan.levelAt(p.Y)]
	if info and level and p.Y - level.Y < 3 then
		-- Objet posé au sol : vu depuis le milieu de la pièce, d'un peu plus haut.
		local r = info.Rect
		local c = Vector3.new((r[1] + r[3]) / 2 - p.X, 0, (r[2] + r[4]) / 2 - p.Z)
		out = if c.Magnitude > 0.1 then c.Unit else Vector3.new(0.6, 0, 0.8)
		rise = 2.5
	elseif math.abs(out.Y) > 0.9 then
		out = Vector3.new(0.6, 0, 0.8)
	end
	local eye = p + out * dist + Vector3.new(0, rise, 0)
	export({ root }, p, Vector3.new(dist + 4, 7, dist + 4), {
		{ Name = room .. "_" .. name, CFrame = lookAt(eye, p), Fov = 60, Lamp = true, Fill = 0.8 },
	})
else
	error("preset inconnu : " .. tostring(preset))
end
