--[[
	Inventaire du joueur, en bas à gauche au-dessus de la pile de la lampe (sur téléphone : en
	haut à gauche, sous l'objectif en cours, loin du pouce) :
	  « INVENTAIRE » et, à côté, le rappel « [R] Changer les piles » quand on peut le faire ;
	  une rangée de cases (au moins Slots), chacune avec l'objet en 3D (ViewportFrame), le
	  nombre (« ×2 ») et, pour le réveil tenu en main, « EN MAIN » en laiton.
	  Pendant le changement des piles, la case des piles se remplit.

	build(Kit, parent) ; setSlots(Kit, view, slots, makeModel) ; setHint(Kit, view, touche, texte)
	; setChange(view, 0..1 ou nil) ; setCompact(view, compact) ; setVisible(view, visible).
	makeModel(genre) → Model : le contrôleur donne Shared/Objets (et Shared/Reveil).
	Aucun require ni service (dev/tests/ui.test.luau la construit avec Lune).
]]

local InventoryView = {}

InventoryView.Slots = 4 -- cases affichées même vides
InventoryView.Size = 48 -- côté d'une case
InventoryView.Gap = 6
InventoryView.Bottom = 50 -- bas de l'écran -> bas des cases (la pile de la lampe est dessous)
InventoryView.CompactTop = 70 -- sur téléphone : haut de l'écran (sous la barre de Roblox) -> haut

export type Slot = { Kind: string, Count: number?, Held: boolean? }

-- Orientation de la caméra (sans CFrame.lookAt, qui diffère dans Lune).
local function lookAt(from: Vector3, to: Vector3): CFrame
	local back = (from - to).Unit
	local right = Vector3.new(0, 1, 0):Cross(back).Unit
	local up = back:Cross(right)
	return CFrame.fromMatrix(from, right, up, back)
end

-- Centre et rayon d'un modèle (pièces seulement), pour cadrer la caméra.
local function bounds(model: Instance): (Vector3, number)
	local lo, hi = Vector3.new(math.huge, math.huge, math.huge), Vector3.new(-math.huge, -math.huge, -math.huge)
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") and part.Transparency < 1 then
			local p, h = part.CFrame.Position, part.Size / 2
			local r = h.Magnitude
			lo = Vector3.new(math.min(lo.X, p.X - r), math.min(lo.Y, p.Y - h.Y), math.min(lo.Z, p.Z - r))
			hi = Vector3.new(math.max(hi.X, p.X + r), math.max(hi.Y, p.Y + h.Y), math.max(hi.Z, p.Z + r))
		end
	end
	if lo.X == math.huge then
		return Vector3.zero, 1
	end
	local center = (lo + hi) / 2
	local size = hi - lo
	return center, math.max(size.X, size.Z) * 0.42 + size.Y * 0.3
end

function InventoryView.build(Kit, parent: Instance?)
	local F = Kit.Fonts
	-- Sous la barre du haut de Roblox (comme les objectifs), sous les messages.
	local gui = Kit.screen("Inventaire", 4, parent, false)
	local view = { Gui = gui, Cells = {}, Key = nil, HintKey = nil, HintParts = {} } :: any

	local root = Kit.make("Frame", {
		Name = "Sac",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 24, 1, -InventoryView.Bottom),
		AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.fromOffset(0, 0),
		BackgroundTransparency = 1,
	}, gui)
	Kit.list(root, false, 6)
	view.Root = root

	local head = Kit.make("Frame", {
		Name = "Titre",
		LayoutOrder = 1,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 18),
		BackgroundTransparency = 1,
	}, root)
	Kit.list(head, true, 12, { VerticalAlignment = Enum.VerticalAlignment.Center })
	Kit.label({
		Name = "Nom",
		LayoutOrder = 1,
		FontFace = F.Gras,
		TextSize = 10,
		TextTransparency = 0.4,
		Text = Kit.track("INVENTAIRE"),
	}, head)
	view.Hint = Kit.make("Frame", {
		Name = "Rappel",
		LayoutOrder = 2,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 18),
		BackgroundTransparency = 1,
		Visible = false,
	}, head)

	view.Row = Kit.make("Frame", {
		Name = "Cases",
		LayoutOrder = 2,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, InventoryView.Size),
		BackgroundTransparency = 1,
	}, root)
	Kit.list(view.Row, true, InventoryView.Gap)
	return view
end

local function cell(Kit, view, i: number)
	local C, F = Kit.Colors, Kit.Fonts
	local s = InventoryView.Size
	local frame = Kit.make("Frame", {
		Name = "Case" .. i,
		LayoutOrder = i,
		Size = UDim2.fromOffset(s, s),
		BackgroundColor3 = C.Encre,
		BackgroundTransparency = 0.45,
		BorderSizePixel = 0,
		ClipsDescendants = true,
	}, view.Row)
	Kit.corner(frame, UDim.new(0, 4))
	local stroke = Kit.stroke(frame, C.Os, 0.78, 1)
	local viewport = Kit.make("ViewportFrame", {
		Name = "Objet",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Ambient = Color3.fromRGB(150, 140, 125),
		LightColor = Color3.fromRGB(255, 236, 205),
		LightDirection = Vector3.new(-0.5, -1, -0.7),
	}, frame)
	local camera = Kit.make("Camera", { Name = "Camera", FieldOfView = 32 }, viewport)
	viewport.CurrentCamera = camera
	-- Remplissage du changement des piles (monte du bas de la case).
	local fill = Kit.make("Frame", {
		Name = "Changement",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.fromScale(1, 0),
		BackgroundColor3 = C.Laiton,
		BackgroundTransparency = 0.72,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 2,
	}, frame)
	local count = Kit.label({
		Name = "Nombre",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -4, 1, -2),
		FontFace = F.Gras,
		TextSize = 12,
		TextStrokeColor3 = C.Encre,
		TextStrokeTransparency = 0.4,
		Text = "",
		ZIndex = 3,
	}, frame)
	local tag = Kit.label({
		Name = "EnMain",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 2),
		FontFace = F.Gras,
		TextSize = 8,
		TextColor3 = C.Laiton,
		TextStrokeColor3 = C.Encre,
		TextStrokeTransparency = 0.3,
		Text = Kit.track("EN MAIN", Kit.Hair),
		Visible = false,
		ZIndex = 3,
	}, frame)
	local c = {
		Frame = frame,
		Stroke = stroke,
		Viewport = viewport,
		Camera = camera,
		Fill = fill,
		Count = count,
		Tag = tag,
		Kind = nil :: string?,
	}
	view.Cells[i] = c
	return c
end

local function show(c, model: Model?)
	for _, child in c.Viewport:GetChildren() do
		if child:IsA("Model") then
			child:Destroy()
		end
	end
	if not model then
		return
	end
	model.Parent = c.Viewport
	local center, radius = bounds(model)
	local dist = radius / math.tan(math.rad(c.Camera.FieldOfView / 2))
	local from = center + Vector3.new(0.55, 0.62, 1).Unit * dist
	c.Camera.CFrame = lookAt(from, center)
end

-- Cases : { { Kind = "Piles", Count = 2 }, { Kind = "Cle" }, { Kind = "Reveil", Held = true } }.
function InventoryView.setSlots(Kit, view, slots: { Slot }, makeModel: (string) -> Model?)
	local C = Kit.Colors
	local parts = {}
	for _, slot in slots do
		table.insert(parts, `{slot.Kind}{slot.Count or 1}{if slot.Held then "!" else ""}`)
	end
	local key = table.concat(parts, ",")
	if key == view.Key then
		return
	end
	view.Key = key
	local total = math.max(InventoryView.Slots, #slots)
	for i = 1, math.max(total, #view.Cells) do
		local c = view.Cells[i] or cell(Kit, view, i)
		local slot = slots[i]
		c.Frame.Visible = i <= total
		local kind = slot and slot.Kind or nil
		if kind ~= c.Kind then
			c.Kind = kind
			show(c, if kind then makeModel(kind) else nil)
		end
		local n = slot and slot.Count or 1
		c.Count.Text = if slot and n > 1 then `×{n}` else ""
		c.Tag.Visible = slot ~= nil and slot.Held == true
		c.Stroke.Color = if slot and slot.Held then C.Laiton else C.Os
		c.Stroke.Transparency = if slot == nil then 0.86 elseif slot.Held then 0.25 else 0.6
		c.Frame.BackgroundTransparency = if slot then 0.4 else 0.62
	end
end

-- Rappel à côté du titre : touche (« R ») et action, ou "" pour le cacher.
function InventoryView.setHint(Kit, view, keyName: string, action: string)
	local key = keyName .. "|" .. action
	if key == view.HintKey then
		return
	end
	view.HintKey = key
	for _, child in view.Hint:GetChildren() do
		child:Destroy()
	end
	view.Hint.Visible = action ~= ""
	if action == "" then
		return
	end
	if keyName == "" then
		Kit.label({
			Name = "Action",
			FontFace = Kit.Fonts.Moyen,
			TextSize = 12,
			TextColor3 = Kit.Colors.Laiton,
			Text = action,
		}, view.Hint)
	else
		local hint = Kit.hint(keyName, action, view.Hint)
		hint.Size = UDim2.fromOffset(0, 18)
		local cap = hint:FindFirstChild("Touche") :: Frame
		cap.Size = UDim2.fromOffset(0, 18)
		local limit = cap:FindFirstChildOfClass("UISizeConstraint")
		if limit then
			limit.MinSize = Vector2.new(18, 18)
		end
		local label = hint:FindFirstChild("Action") :: TextLabel
		label.TextSize = 12
	end
end

-- Changement des piles en cours (0..1) dans la case des piles, ou nil.
function InventoryView.setChange(view, progress: number?)
	for _, c in view.Cells do
		local on = progress ~= nil and c.Kind == "Piles"
		c.Fill.Visible = on
		if on then
			c.Fill.Size = UDim2.fromScale(1, math.clamp(progress :: number, 0, 1))
		end
	end
end

-- Téléphone : en haut à gauche, sous l'objectif en cours (le pouce est en bas à gauche).
function InventoryView.setCompact(view, compact: boolean)
	if compact then
		view.Root.AnchorPoint = Vector2.new(0, 0)
		view.Root.Position = UDim2.fromOffset(28, InventoryView.CompactTop)
	else
		view.Root.AnchorPoint = Vector2.new(0, 1)
		view.Root.Position = UDim2.new(0, 24, 1, -InventoryView.Bottom)
	end
end

function InventoryView.setVisible(view, visible: boolean)
	view.Root.Visible = visible
end

return InventoryView
