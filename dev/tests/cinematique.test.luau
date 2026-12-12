--[[
	Cinématique du réveil (src/shared/Cinematique.luau) et matériel médical
	(src/shared/Infirmerie.luau) : lune run dev/tests/cinematique.test.luau [dossier]

	  - squelette de Moui (MouiPose.solve) : au repos, chaque os est à sa place ;
	  - repère du lit = Plan.Infirmerie, position finale de Moui = Config.Moui.StartPosition ;
	  - caméra toujours dans l'infirmerie, jamais dans le lit ni dans un appareil ;
	  - Moui jamais sous le sol ni dans un mur ; ses mains attrapent vraiment le masque et
	    les électrodes ; rien ne saute d'une image à l'autre (hors du masque lancé) ;
	  - le matériel reste dans la pièce et au-dessus du sol, à chaque instant ;
	  - après le réveil : chariot couché, cloche brisée, électrodes et masque par terre.

	Avec un dossier en argument, exporte des images clés (pièces de l'infirmerie, matériel,
	caméra, placement et pose de Moui, lumières) pour tools/apercu_cinematique.py.
]]

local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")
local roblox = require("@lune/roblox")
local Check = require("./lib/check")
local load = require("./lib/load")

local Instance = roblox.Instance
local CFrame = roblox.CFrame
local Vector3 = roblox.Vector3
local check, near = Check.check, Check.near

local MouiPose = load("src/shared/MouiPose.luau")
local Infirmerie = load("src/shared/Infirmerie.luau")
local Cinematique = load("src/shared/Cinematique.luau")
local Config = load("src/shared/Config.luau")
local Builder = load("src/server/Map/Builder.luau")
local Plan = load("src/server/Map/Plan.luau")

local timeline = Cinematique.new(MouiPose, Infirmerie)
local O = Cinematique.Origin
local DT = 1 / 30

-- ------------------------------------------------------------------ squelette

local rest = MouiPose.solve({})
local worst = 0
for name, p in MouiPose.Rest do
	worst = math.max(worst, (rest[name].Position - p).Magnitude)
end
check("squelette au repos", worst < 1e-4, tostring(worst))
local bent = MouiPose.solve({ AvantBrasD = { r = { math.rad(90), 0, 0 } } })
local wrist = bent.MainD.Position
local elbow = MouiPose.Rest.AvantBrasD
near(
	"coude plié : la main reste à la même distance du coude",
	(wrist - elbow).Magnitude,
	(MouiPose.Rest.MainD - elbow).Magnitude,
	1e-4
)
check(
	"coude plié : la main remonte vers l'avant",
	wrist.Y > MouiPose.Rest.MainD.Y + 0.5 and wrist.Z < MouiPose.Rest.MainD.Z,
	tostring(wrist)
)

-- ------------------------------------------------------------------ repères

local inf = Plan.Infirmerie
local bedFrame = Builder.at(inf.X, inf.Z, "S")
check("repère du lit = Plan.Infirmerie", (O.Position - bedFrame.Position).Magnitude < 1e-4, tostring(O.Position))
check("lit tourné vers le sud", O.LookVector:Dot(bedFrame.LookVector) > 0.999, tostring(O.LookVector))
local finalBody = timeline.moui(Cinematique.Duration)
local feet = O * finalBody.Position
local start = Config.Moui.StartPosition
check(
	"Moui finit à sa position de départ",
	Vector3.new(feet.X - start.X, 0, feet.Z - start.Z).Magnitude < 0.05,
	`{feet} / {start}`
)
check("et debout sur le sol", math.abs(feet.Y) < 0.05, tostring(feet.Y))
check(
	"tourné vers le sud (la porte)",
	(O * finalBody).LookVector:Dot(Vector3.new(0, 0, 1)) > 0.98,
	tostring((O * finalBody).LookVector)
)
near("EndFeet", (finalBody.Position - Cinematique.EndFeet).Magnitude, 0, 0.05)
local sorted = true
for i = 2, #Cinematique.Body do
	sorted = sorted and Cinematique.Body[i].t > Cinematique.Body[i - 1].t
end
for i = 2, #Cinematique.Shots do
	sorted = sorted and Cinematique.Shots[i].t > Cinematique.Shots[i - 1].t
end
check("clés dans l'ordre", sorted)

-- ------------------------------------------------------------------ carte

local root = Instance.new("Folder")
root.Name = "Internat"
Plan.build(Builder, root)
local room = nil
for _, r in Plan.Rooms do
	if r.Name == "Infirmerie" then
		room = r.Rect
	end
end
check("pièce Infirmerie", room ~= nil)
local x1, z1, x2, z2 = room[1] + 0.5, room[2] + 0.5, room[3] - 0.5, room[4] - 0.5 -- faces des murs
local function inRoom(p: Vector3, margin: number): boolean
	return p.X > x1 + margin and p.X < x2 - margin and p.Z > z1 + margin and p.Z < z2 - margin
end

-- Boîte englobante (axes du monde) des pièces d'un modèle.
local function bounds(m: Instance): (CFrame, Vector3)
	local lo, hi = Vector3.new(math.huge, math.huge, math.huge), Vector3.new(-math.huge, -math.huge, -math.huge)
	for _, p in m:GetDescendants() do
		if p:IsA("BasePart") then
			local h = p.Size / 2
			for _, sx in { -1, 1 } do
				for _, sy in { -1, 1 } do
					for _, sz in { -1, 1 } do
						local w = p.CFrame * Vector3.new(h.X * sx, h.Y * sy, h.Z * sz)
						lo = lo:Min(w)
						hi = hi:Max(w)
					end
				end
			end
		end
	end
	return CFrame.new((lo + hi) / 2), hi - lo
end

-- Boîtes à éviter pour la caméra : chaque pièce du lit, et les appareils debout.
local avoid = {}
for _, d in root:GetDescendants() do
	if d:IsA("BasePart") and d.Parent and d.Parent.Name == "LitInfirmerie" then
		table.insert(
			avoid,
			{ cf = d.CFrame, size = d.Size + Vector3.new(0.6, 0.6, 0.6), name = "le lit (" .. d.Name .. ")" }
		)
	end
end
check("lit d'hôpital construit", #avoid > 20)
local folder = Instance.new("Folder")
local set = Infirmerie.build(folder, O, true)
Infirmerie.apply(set, timeline.sample(0))
for _, name in { "Respirateur", "Moniteur", "PiedPerfusion" } do
	local m = set.model:FindFirstChild(name) :: Model
	local cf, size = bounds(m)
	table.insert(avoid, { cf = cf, size = size + Vector3.new(0.5, 0.5, 0.5), name = name })
end
local function inside(p: Vector3, box: any): boolean
	local q = box.cf:PointToObjectSpace(p)
	local h = box.size / 2
	return math.abs(q.X) < h.X and math.abs(q.Y) < h.Y and math.abs(q.Z) < h.Z
end

-- ------------------------------------------------------------------ caméra et Moui

local cameraOk, cameraWhy = true, ""
local mouiOk, mouiWhy = true, ""
local jumpOk, jumpWhy = true, ""
local previous: any = nil
local t = 0
while t <= Cinematique.Duration + 1e-6 do
	local f = timeline.sample(t)
	local cam = (O * f.camera).Position
	if not inRoom(cam, 0.4) or cam.Y < 0.4 or cam.Y > Plan.Height - 0.4 then
		cameraOk, cameraWhy = false, `hors de la pièce à {t} s : {cam}`
	end
	for _, box in avoid do
		if inside(cam, box) then
			cameraOk, cameraWhy = false, `dans {box.name} à {t} s`
		end
	end
	local frames = MouiPose.solve(f.pose)
	for name in MouiPose.Rest do
		local p = O * (f.body * frames[name].Position)
		if p.Y < -0.05 or not inRoom(p, 0.3) then
			mouiOk, mouiWhy = false, `{name} à {t} s : {p}`
		end
	end
	for _, side in { "G", "D" } do
		local tip = O * (f.body * MouiPose.point(frames, "Main" .. side, MouiPose.Fingertips[side]))
		if tip.Y < 0.1 or not inRoom(tip, 0.15) then
			mouiOk, mouiWhy = false, `bout des doigts {side} à {t} s : {tip}`
		end
	end
	if previous then
		local moved = (f.mask.Position - previous.mask.Position).Magnitude
		local limit = 1.2 -- sur son visage (comme sa tête), arraché puis lancé
		if moved > limit then
			jumpOk, jumpWhy = false, `masque : {moved} studs à {t} s`
		end
		for i, pad in f.pads do
			local d = (pad.Position - previous.pads[i].Position).Magnitude
			if d > 1.2 then -- sur lui ou dans sa main, puis lâchées
				jumpOk, jumpWhy = false, `électrode {i} : {d} studs à {t} s`
			end
		end
		local step = (f.body * MouiPose.Hip - previous.body * MouiPose.Hip).Magnitude -- son bassin
		if step > 0.8 then
			jumpOk, jumpWhy = false, `Moui : {step} studs à {t} s`
		end
		local before = MouiPose.solve(previous.pose)
		for name in MouiPose.Rest do
			local d = (f.body * frames[name].Position - previous.body * before[name].Position).Magnitude
			if d > 1.2 then
				jumpOk, jumpWhy = false, `os {name} : {d} studs à {t} s`
			end
		end
	end
	previous = f
	t += DT
end
check("caméra toujours dans l'infirmerie, hors du lit et des appareils", cameraOk, cameraWhy)
check("Moui jamais sous le sol ni dans un mur", mouiOk, mouiWhy)
check("rien ne saute d'une image à l'autre", jumpOk, jumpWhy)

-- Les mains attrapent vraiment le masque et les électrodes.
local grab = timeline.sample(8.54)
local frames = MouiPose.solve(grab.pose)
local tipD = grab.body * MouiPose.point(frames, "MainD", MouiPose.Fingertips.D)
local palmD = (grab.body * frames.MainD.Position + tipD) / 2
check(
	"main droite sur le masque",
	(palmD - grab.mask.Position).Magnitude < 0.6,
	tostring((palmD - grab.mask.Position).Magnitude)
)
local chest = timeline.sample(10.49)
frames = MouiPose.solve(chest.pose)
local tipG = chest.body * MouiPose.point(frames, "MainG", MouiPose.Fingertips.G)
local palmG = (chest.body * frames.MainG.Position + tipG) / 2
local padsCenter = (chest.pads[1].Position + chest.pads[2].Position) / 2
check("main gauche sur les électrodes", (palmG - padsCenter).Magnitude < 0.7, tostring((palmG - padsCenter).Magnitude))
local lying = timeline.sample(2)
near(
	"couché : son masque est sur son visage",
	(lying.mask.Position - timeline.bone(2, "Tete", Vector3.new(0, 7.48, -0.8)).Position).Magnitude,
	0,
	1e-3
)
check(
	"couché : son dos est sur le matelas",
	(lying.body * MouiPose.Rest.Poitrine).Y > 2.9 and (lying.body * MouiPose.Rest.Poitrine).Y < 3.6
)

-- ------------------------------------------------------------------ matériel

local propsOk, propsWhy = true, ""
t = 0
while t <= Cinematique.Duration + 1e-6 do
	Infirmerie.apply(set, timeline.sample(t))
	for _, p in set.model:GetDescendants() do
		if p:IsA("BasePart") and p.Transparency < 1 and p.Name ~= "LumiereCinema" and p.Name ~= "LueurOeil" then
			local h = p.Size / 2
			for _, corner in
				{
					Vector3.new(h.X, h.Y, h.Z),
					Vector3.new(-h.X, -h.Y, -h.Z),
					Vector3.new(h.X, -h.Y, -h.Z),
					Vector3.new(-h.X, h.Y, h.Z),
				}
			do
				local w = p.CFrame * corner
				if w.Y < -0.08 or not inRoom(w, -0.05) then
					propsOk, propsWhy = false, `{p.Name} à {t} s : {w}`
				end
			end
		end
	end
	t += 0.1
end
check("matériel dans la pièce et au-dessus du sol", propsOk, propsWhy)

local final = timeline.final()
Infirmerie.apply(set, final)
check("chariot couché", math.abs((O * final.cart).UpVector.Y) < 0.15, tostring((O * final.cart).UpVector))
check("cloche brisée, éclats par terre", final.glass == false and final.shards ~= nil and #final.shards == 10)
local floorOk = true
for _, pad in final.pads do
	floorOk = floorOk and pad.Position.Y < 0.2
end
check("électrodes par terre", floorOk)
check("masque par terre", final.mask.Position.Y < 0.6, tostring(final.mask.Position))
check("moniteur : électrodes débranchées", final.warn and final.rate == "---")
check("alarme allumée", final.alarm == 1)
local samples = 300
local started = os.clock()
for i = 1, samples do
	Infirmerie.apply(set, timeline.sample(i * Cinematique.Duration / samples))
end
local ms = (os.clock() - started) / samples * 1000
check("une image coûte moins de 4 ms", ms < 4, tostring(ms))
print(string.format("Image de cinématique (calcul + pose du matériel) : %.2f ms.", ms))

-- ------------------------------------------------------------------ bande-son

-- Pas de Moui : un pied qui redescend jusqu'au sol (minimum de sa hauteur).
local function footsteps(): { any }
	local list = {}
	local dt = 0.01
	local history: { [string]: { number } } = { PiedG = {}, PiedD = {} }
	local times = {}
	local time = 11.5
	while time <= Cinematique.Duration + 1e-6 do
		local f = timeline.sample(time)
		local fr = MouiPose.solve(f.pose)
		table.insert(times, time)
		for name, h in history do
			table.insert(h, (f.body * fr[name].Position).Y)
		end
		time += dt
	end
	local floorY = MouiPose.Rest.PiedG.Y
	for name, h in history do
		for i = 2, #h - 1 do
			local y = h[i]
			if y < floorY + 0.25 and y <= h[i - 1] and y < h[i + 1] - 1e-5 then
				-- hauteur d'où il redescend (sur 0,3 s) : force du pas
				local peak = y
				for k = math.max(1, i - 30), i do
					peak = math.max(peak, h[k])
				end
				if peak - y > 0.12 then
					table.insert(list, { t = times[i], pied = name, chute = peak - y })
				end
			end
		end
	end
	table.sort(list, function(a, b)
		return a.t < b.t
	end)
	return list
end

local beats = timeline.beats()
check(
	"bips du cœur avant le débranchement",
	#beats > 10 and beats[#beats] < Cinematique.Moments.Debranche,
	`{#beats}`
)
local steps = footsteps()
check("pas de Moui trouvés (descente du lit, marche, élan)", #steps >= 3, `{#steps}`)

-- La bande-son (assets/sounds/CinematiqueReveil.ogg) a été calée sur ces instants :
-- tools/gen_sons.py écrit ceux qu'il a utilisés dans assets/sounds/CinematiqueReveil.json.
local function soundCues(): any
	local moments = {}
	for name, value in Cinematique.Moments do
		moments[name] = math.round(value * 1000) / 1000
	end
	local b = {}
	for i, value in beats do
		b[i] = math.round(value * 1000) / 1000
	end
	local s = {}
	for i, step in steps do
		s[i] = { t = math.round(step.t * 1000) / 1000, pied = step.pied, chute = math.round(step.chute * 100) / 100 }
	end
	return { duree = Cinematique.Duration, moments = moments, bips = b, pas = s }
end
local cuesPath = "assets/sounds/CinematiqueReveil.json"
if fs.isFile(cuesPath) then
	local used = serde.decode("json", fs.readFile(cuesPath))
	local now = soundCues()
	local same = used.duree == now.duree and #used.bips == #now.bips and #used.pas == #now.pas
	for name, value in now.moments do
		same = same and used.moments[name] ~= nil and math.abs(used.moments[name] - value) < 0.002
	end
	for i, value in now.bips do
		same = same and math.abs(used.bips[i] - value) < 0.002
	end
	for i, step in now.pas do
		same = same and math.abs(used.pas[i].t - step.t) < 0.002
	end
	check(
		"bande-son calée sur la chronologie (sinon : python3 tools/gen_sons.py)",
		same,
		"la chronologie a changé depuis la génération des sons"
	)
end

-- lune run dev/tests/cinematique.test.luau --sons fichier.json : instants et positions pour
-- tools/gen_sons.py (caméra, sources des sons dans le repère du lit, 50 images par seconde).
if process.args[1] == "--sons" then
	local function vec(v: Vector3): { number }
		return { math.round(v.X * 1000) / 1000, math.round(v.Y * 1000) / 1000, math.round(v.Z * 1000) / 1000 }
	end
	local track = {}
	local alarmAt = Infirmerie.Layout.Alarm.Position
	local monitorAt = (Infirmerie.Layout.Monitor * CFrame.new(0, 4, 0)).Position
	local n = math.ceil(Cinematique.Duration * 50)
	for i = 0, n do
		local time = i / 50
		local f = timeline.sample(time)
		local fr = MouiPose.solve(f.pose)
		local feetAt = (f.body * fr.PiedG.Position + f.body * fr.PiedD.Position) / 2
		table.insert(track, {
			t = time,
			camera = vec(f.camera.Position),
			droite = vec(f.camera.RightVector),
			regard = vec(f.camera.LookVector),
			tete = vec(f.body * fr.Tete.Position),
			poitrine = vec(f.body * fr.Poitrine.Position),
			pieds = vec(feetAt),
			chariot = vec((f.cart * CFrame.new(Infirmerie.Cart.Glass)).Position),
			perfusion = vec((f.pole * CFrame.new(0, 3, 0)).Position),
			moniteur = vec(monitorAt),
			alarme = vec(alarmAt),
			lampe = vec(Infirmerie.Layout.Key.Position),
			masque = vec(f.mask.Position),
			lumiere = f.key,
			alarmeNiveau = f.alarm,
			spo2 = tonumber(f.spo2),
		})
	end
	local cuts = {}
	for i, shot in Cinematique.Shots do
		cuts[i] = shot.t
	end
	local data = soundCues()
	data.plans = cuts
	data.images = track
	local path = process.args[2] or "sons.json"
	fs.writeFile(path, serde.encode("json", data))
	print(`Export de la bande-son : {path} ({#track} images, {#beats} bips, {#steps} pas)`)
end

-- ------------------------------------------------------------------ export

local out = if process.args[1] == "--sons" then nil else process.args[1]
if out then
	local function partEntry(p: BasePart): any
		local cf = p.CFrame
		return {
			n = p.Name,
			p = { cf.Position.X, cf.Position.Y, cf.Position.Z },
			r = { cf.RightVector.X, cf.RightVector.Y, cf.RightVector.Z },
			u = { cf.UpVector.X, cf.UpVector.Y, cf.UpVector.Z },
			l = { cf.LookVector.X, cf.LookVector.Y, cf.LookVector.Z },
			s = { p.Size.X, p.Size.Y, p.Size.Z },
			c = { p.Color.R, p.Color.G, p.Color.B },
			t = p.Transparency,
			mat = p.Material.Name,
			shape = if p:IsA("Part") then p.Shape.Name else "Block",
		}
	end
	local function cframe(cf: CFrame): any
		return {
			p = { cf.Position.X, cf.Position.Y, cf.Position.Z },
			r = { cf.RightVector.X, cf.RightVector.Y, cf.RightVector.Z },
			u = { cf.UpVector.X, cf.UpVector.Y, cf.UpVector.Z },
			l = { cf.LookVector.X, cf.LookVector.Y, cf.LookVector.Z },
		}
	end
	local function lights(container: Instance, list: { any })
		for _, l in container:GetDescendants() do
			if l:IsA("Light") and l.Enabled and l.Brightness > 0.01 and l.Parent and l.Parent:IsA("BasePart") then
				local part = l.Parent :: BasePart
				local face = if l:IsA("SpotLight") or l:IsA("SurfaceLight") then (l :: any).Face.Name else nil
				table.insert(list, {
					kind = l.ClassName,
					cf = cframe(part.CFrame),
					size = { part.Size.X, part.Size.Y, part.Size.Z },
					face = face,
					c = { l.Color.R, l.Color.G, l.Color.B },
					range = (l :: any).Range,
					brightness = l.Brightness,
					angle = if l:IsA("SpotLight") or l:IsA("SurfaceLight") then (l :: any).Angle else nil,
				})
			end
		end
	end
	local static = {}
	local staticLights = {}
	for _, p in root:GetDescendants() do
		if p:IsA("BasePart") and p.Transparency < 1 then
			local q = p.CFrame.Position
			if
				p.Name == "Plafond"
				or (q.X > room[1] - 3 and q.X < room[3] + 3 and q.Z > room[2] - 3 and q.Z < room[4] + 3)
			then
				table.insert(static, partEntry(p))
			end
		end
	end
	lights(root, staticLights)
	local filtered = {}
	for _, l in staticLights do
		local q = l.cf.p
		if q[1] > room[1] - 1 and q[1] < room[3] + 1 and q[3] > room[2] - 1 and q[3] < room[4] + 1 then
			table.insert(filtered, l)
		end
	end
	local times = {
		1.5,
		4,
		5.8,
		7.0,
		7.7,
		8.15,
		8.52,
		8.75,
		9.2,
		9.7,
		10.1,
		10.5,
		10.9,
		11.5,
		12.2,
		12.6,
		13.0,
		13.8,
		14.6,
		14.95,
	}
	if process.args[2] then
		times = {}
		for value in string.gmatch(process.args[2], "[^,]+") do
			table.insert(times, tonumber(value))
		end
	end
	local exported = {}
	for _, time in times do
		local f = timeline.sample(time)
		Infirmerie.apply(set, f)
		local props = {}
		for _, p in set.model:GetDescendants() do
			if p:IsA("BasePart") and p.Transparency < 1 then
				table.insert(props, partEntry(p))
			end
		end
		local propLights = {}
		lights(set.model, propLights)
		local pose = {}
		for name, bp in f.pose do
			pose[name] = { r = bp.r, o = bp.o }
		end
		table.insert(exported, {
			t = time,
			camera = cframe(O * f.camera),
			fov = f.fov,
			fade = f.fade,
			moui = cframe(O * f.body),
			pose = pose,
			parts = props,
			lights = propLights,
		})
	end
	fs.writeDir(out)
	fs.writeFile(
		out .. "/cinematique.json",
		serde.encode("json", { parts = static, lights = filtered, frames = exported })
	)
	print(`Export : {out}/cinematique.json ({#exported} images)`)
end

Check.finish("Cinématique")
