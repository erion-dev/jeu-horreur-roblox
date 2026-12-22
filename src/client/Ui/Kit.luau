--[[
	Boîte à outils de l'interface « Registre de l'internat » (maquettes Figma, page
	« UI v2 — Registre ») : couleurs, polices et petits éléments communs.

	Aucun require ni service : les contrôleurs (en jeu) et dev/tests/ui.test.luau (avec
	Lune) s'en servent tels quels. Les vues (`*View.luau`) le reçoivent en argument :
	`HudView.build(Kit, parent)`.

	Principes (inspirés des grands jeux d'horreur, sans les copier) :
	  - très peu d'interface, et seulement quand elle sert ;
	  - un seul rouge, réservé au danger ;
	  - trois polices : Merriweather (titres), Special Elite (notes tapées à la machine,
	    objectifs), Roboto Condensed (petites étiquettes, touches, jauges).
	Roblox n'a pas d'espacement des lettres : Kit.track glisse des espaces fines entre
	elles (jamais en Special Elite, qui n'a pas ces caractères).
]]

local Kit = {}

Kit.Colors = {
	Os = Color3.fromRGB(232, 226, 208), -- textes
	OsPale = Color3.fromRGB(168, 162, 146), -- textes secondaires
	Encre = Color3.fromRGB(10, 10, 9), -- fonds
	Sang = Color3.fromRGB(184, 35, 27), -- danger, marge du cahier
	SangVif = Color3.fromRGB(214, 58, 46), -- « COURS ! », alertes
	Souffle = Color3.fromRGB(157, 184, 201), -- jauge de souffle, cachettes
	Laiton = Color3.fromRGB(203, 178, 122), -- objets portés, victoire
}

local MERRIWEATHER = "rbxasset://fonts/families/Merriweather.json"
local SPECIAL_ELITE = "rbxasset://fonts/families/SpecialElite.json"
local ROBOTO_CONDENSED = "rbxasset://fonts/families/RobotoCondensed.json"

Kit.Fonts = {
	Titre = Font.new(MERRIWEATHER, Enum.FontWeight.Heavy),
	Note = Font.new(SPECIAL_ELITE),
	Gras = Font.new(ROBOTO_CONDENSED, Enum.FontWeight.Bold),
	Moyen = Font.new(ROBOTO_CONDENSED, Enum.FontWeight.Medium),
	Normal = Font.new(ROBOTO_CONDENSED),
}

Kit.Thin = utf8.char(0x2009) -- espace fine : lettres bien espacées
Kit.Hair = utf8.char(0x200A) -- espace ultra-fine : lettres un peu espacées

-- Taille de référence des maquettes : 1280 × 720. L'interface grandit avec la hauteur
-- de l'écran, sans devenir illisible sur téléphone ni énorme sur grand écran.
Kit.ReferenceHeight = 720
Kit.MinScale = 0.8
Kit.MaxScale = 1.5

function Kit.scaleFor(viewport: Vector2): number
	return math.clamp(viewport.Y / Kit.ReferenceHeight, Kit.MinScale, Kit.MaxScale)
end

function Kit.make(className: string, props: { [string]: any }, parent: Instance?): any
	local instance = Instance.new(className)
	for key, value in props do
		(instance :: any)[key] = value
	end
	if parent then
		instance.Parent = parent
	end
	return instance
end

-- « OBJECTIFS » -> « O B J E C T I F S » avec des espaces fines (gap : Kit.Thin ou Kit.Hair).
-- Les mêmes textes reviennent sans cesse : on garde les derniers résultats.
local tracked: { [string]: { [string]: string } } = {}
local trackedCount = 0

function Kit.track(text: string, gap: string?): string
	local space = gap or Kit.Thin
	local known = tracked[space]
	if not known then
		known = {}
		tracked[space] = known
	end
	local result = known[text]
	if result then
		return result
	end
	local letters = {}
	for _, code in utf8.codes(text) do
		table.insert(letters, utf8.char(code))
	end
	result = table.concat(letters, space)
	if trackedCount >= 500 then -- (chronos, noms de joueurs : la mémoire reste bornée)
		table.clear(tracked)
		trackedCount = 0
		known = {}
		tracked[space] = known
	end
	known[text] = result
	trackedCount += 1
	return result
end

-- Texte pour RichText : échappe & < >.
function Kit.escape(text: string): string
	return (string.gsub(text, "[&<>]", { ["&"] = "&amp;", ["<"] = "&lt;", [">"] = "&gt;" }))
end

function Kit.corner(parent: Instance, radius: UDim?): UICorner
	return Kit.make("UICorner", { CornerRadius = radius or UDim.new(0.5, 0) }, parent)
end

function Kit.stroke(parent: Instance, color: Color3, transparency: number, thickness: number?): UIStroke
	return Kit.make("UIStroke", {
		Color = color,
		Transparency = transparency,
		Thickness = thickness or 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, parent)
end

function Kit.padding(parent: Instance, x: number, y: number): UIPadding
	return Kit.make("UIPadding", {
		PaddingLeft = UDim.new(0, x),
		PaddingRight = UDim.new(0, x),
		PaddingTop = UDim.new(0, y),
		PaddingBottom = UDim.new(0, y),
	}, parent)
end

-- Liste horizontale ou verticale, éléments dans l'ordre de LayoutOrder.
function Kit.list(parent: Instance, horizontal: boolean, gap: number, props: { [string]: any }?): UIListLayout
	local layout = Kit.make("UIListLayout", {
		FillDirection = if horizontal then Enum.FillDirection.Horizontal else Enum.FillDirection.Vertical,
		Padding = UDim.new(0, gap),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, nil)
	if props then
		for key, value in props do
			(layout :: any)[key] = value
		end
	end
	layout.Parent = parent
	return layout
end

-- Bandeau d'encre qui s'efface sur les côtés (notes, bandeau d'état).
function Kit.inkFade(parent: Instance, edge: number?)
	local e = edge or 0.2
	Kit.make("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(e, 0),
			NumberSequenceKeypoint.new(1 - e, 0),
			NumberSequenceKeypoint.new(1, 1),
		}),
	}, parent)
end

-- Écran vide (ScreenGui) avec son échelle (UIScale « Echelle », réglée par Ui/Scale).
function Kit.screen(name: string, displayOrder: number, parent: Instance?, ignoreInset: boolean?): ScreenGui
	local gui = Kit.make("ScreenGui", {
		Name = name,
		DisplayOrder = displayOrder,
		ResetOnSpawn = false,
		IgnoreGuiInset = ignoreInset ~= false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, parent)
	Kit.make("UIScale", { Name = "Echelle" }, gui)
	return gui
end

-- Étiquette de texte : props par-dessus des valeurs par défaut (taille automatique).
function Kit.label(props: { [string]: any }, parent: Instance?): TextLabel
	local label = Kit.make("TextLabel", {
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		FontFace = Kit.Fonts.Normal,
		TextColor3 = Kit.Colors.Os,
		TextSize = 14,
		TextXAlignment = Enum.TextXAlignment.Left,
		AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.fromOffset(0, 0),
		Text = "",
	}, nil)
	for key, value in props do
		(label :: any)[key] = value
	end
	label.Parent = parent
	return label
end

--[[
	Fondu d'un groupe : chaque élément garde sa transparence de base, et
	Kit.fade(parts, a) l'applique avec l'opacité a (0 = invisible, 1 = normal).
]]
export type FadePart = { Instance: Instance, Property: string, Base: number }

function Kit.part(parts: { FadePart }, instance: Instance, property: string)
	table.insert(parts, { Instance = instance, Property = property, Base = (instance :: any)[property] })
end

function Kit.fade(parts: { FadePart }, alpha: number)
	local a = math.clamp(alpha, 0, 1)
	for _, p in parts do
		(p.Instance :: any)[p.Property] = 1 - (1 - p.Base) * a
	end
end

-- Touche de clavier dessinée (« E », « MAJ », « ESPACE »).
function Kit.keycap(text: string, parent: Instance?, parts: { FadePart }?): Frame
	local C = Kit.Colors
	local cap = Kit.make("Frame", {
		Name = "Touche",
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 22),
		BackgroundColor3 = C.Encre,
		BackgroundTransparency = 0.55,
		BorderSizePixel = 0,
	}, nil)
	Kit.make("UISizeConstraint", { MinSize = Vector2.new(22, 22) }, cap)
	Kit.corner(cap, UDim.new(0, 3))
	local stroke = Kit.stroke(cap, C.Os, 0.5)
	Kit.make("UIPadding", { PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 6) }, cap)
	local label = Kit.label({
		Name = "Lettre",
		FontFace = Kit.Fonts.Gras,
		TextSize = 12,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.new(0, 0, 1, 0),
		TextXAlignment = Enum.TextXAlignment.Center,
		Text = Kit.track(text, Kit.Hair),
	}, cap)
	-- Une lettre seule reste centrée dans la touche carrée.
	Kit.list(cap, true, 0, {
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Center,
	})
	if parts then
		Kit.part(parts, cap, "BackgroundTransparency")
		Kit.part(parts, stroke, "Transparency")
		Kit.part(parts, label, "TextTransparency")
	end
	cap.Parent = parent
	return cap
end

-- Rappel de touche : [E] Sortir.
function Kit.hint(key: string, action: string, parent: Instance?, parts: { FadePart }?): Frame
	local row = Kit.make("Frame", {
		Name = "Rappel",
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 22),
		BackgroundTransparency = 1,
	}, nil)
	Kit.list(row, true, 7, { VerticalAlignment = Enum.VerticalAlignment.Center })
	local cap = Kit.keycap(key, row, parts)
	cap.LayoutOrder = 1
	local label = Kit.label({
		Name = "Action",
		LayoutOrder = 2,
		FontFace = Kit.Fonts.Moyen,
		TextSize = 13,
		TextTransparency = 0.15,
		Text = action,
	}, row)
	if parts then
		Kit.part(parts, label, "TextTransparency")
	end
	row.Parent = parent
	return row
end

-- Bouton plat : cadre cliquable (TextButton sans texte) et son étiquette.
function Kit.button(name: string, size: Vector2, color: Color3, filled: boolean, parent: Instance?)
	local C, F = Kit.Colors, Kit.Fonts
	local b = Kit.make("TextButton", {
		Name = name,
		Size = UDim2.fromOffset(size.X, size.Y),
		BackgroundColor3 = if filled then color else C.Encre,
		BackgroundTransparency = if filled then 0.05 else 0.35,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		FontFace = F.Gras,
		Text = "",
	}, nil)
	Kit.corner(b, UDim.new(0, 4))
	Kit.stroke(b, color, if filled then 0.4 else 0.25, 1)
	Kit.list(b, true, 6, {
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Center,
	})
	local label = Kit.label({
		Name = "Texte",
		LayoutOrder = 2,
		FontFace = F.Gras,
		TextSize = 12,
		TextColor3 = if filled then C.Encre else color,
		Text = "",
	}, b)
	b.Parent = parent
	return b, label
end

function Kit.setButton(b: TextButton, text: string, color: Color3, filled: boolean)
	local C = Kit.Colors
	local label = b:FindFirstChild("Texte") :: TextLabel
	label.Text = Kit.track(text, Kit.Hair)
	label.TextColor3 = if filled then C.Encre else color
	b.BackgroundColor3 = if filled then color else C.Encre
	b.BackgroundTransparency = if filled then 0.05 else 0.35
	local stroke = b:FindFirstChildOfClass("UIStroke")
	if stroke then
		stroke.Color = color
	end
end

-- Petite étiquette entourée (objets portés, état d'un coéquipier).
function Kit.chip(text: string, color: Color3, parent: Instance?): (Frame, TextLabel, UIStroke)
	local chip = Kit.make("Frame", {
		Name = "Etiquette",
		AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.fromOffset(0, 0),
		BackgroundColor3 = color,
		BackgroundTransparency = 0.92,
		BorderSizePixel = 0,
	}, nil)
	Kit.corner(chip, UDim.new(0, 3))
	local stroke = Kit.stroke(chip, color, 0.2)
	Kit.make("UIPadding", {
		PaddingLeft = UDim.new(0, 6),
		PaddingRight = UDim.new(0, 5),
		PaddingTop = UDim.new(0, 2),
		PaddingBottom = UDim.new(0, 2),
	}, chip)
	local label = Kit.label({
		Name = "Texte",
		FontFace = Kit.Fonts.Gras,
		TextSize = 10,
		TextColor3 = color,
		Text = Kit.track(text, Kit.Hair),
	}, chip)
	chip.Parent = parent
	return chip, label, stroke
end

function Kit.setChip(chip: Frame, text: string, color: Color3)
	local label = chip:FindFirstChild("Texte") :: TextLabel
	local stroke = chip:FindFirstChildOfClass("UIStroke")
	label.Text = Kit.track(text, Kit.Hair)
	label.TextColor3 = color
	chip.BackgroundColor3 = color
	if stroke then
		stroke.Color = color
	end
end

--[[
	Anneau de progression (maintenir une touche) : deux moitiés qui coupent chacune un
	cercle tracé (UIStroke) ; le dégradé de chaque moitié tourne pour la remplir.
	Kit.setRing(ring, 0..1).
]]
export type Ring = { Frame: Frame, Track: UIStroke, Left: UIGradient, Right: UIGradient, Strokes: { UIStroke } }

local HALF = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0),
	NumberSequenceKeypoint.new(0.499, 0),
	NumberSequenceKeypoint.new(0.5, 1),
	NumberSequenceKeypoint.new(1, 1),
})

function Kit.ring(size: number, thickness: number, parent: Instance?): Ring
	local C = Kit.Colors
	local frame = Kit.make("Frame", {
		Name = "Anneau",
		Size = UDim2.fromOffset(size, size),
		BackgroundTransparency = 1,
	}, nil)
	-- UIStroke se trace à l'extérieur du cadre : chaque cercle est réduit de son épaisseur.
	local track = Kit.make("Frame", {
		Name = "Piste",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, -2 * thickness, 1, -2 * thickness),
		BackgroundColor3 = C.Encre,
		BackgroundTransparency = 0.45,
	}, frame)
	Kit.corner(track)
	local trackStroke = Kit.stroke(track, C.Os, 0.75, thickness)
	local ring = { Frame = frame, Track = trackStroke, Strokes = {} } :: any
	for _, side in { "Left", "Right" } do
		local half = Kit.make("Frame", {
			Name = if side == "Left" then "Gauche" else "Droite",
			Position = UDim2.fromScale(if side == "Left" then 0 else 0.5, 0),
			Size = UDim2.fromScale(0.5, 1),
			BackgroundTransparency = 1,
			ClipsDescendants = true,
			ZIndex = 2,
		}, frame)
		local circle = Kit.make("Frame", {
			Name = "Cercle",
			Position = UDim2.new(if side == "Left" then 0 else -1, thickness, 0, thickness),
			Size = UDim2.new(2, -2 * thickness, 1, -2 * thickness),
			BackgroundTransparency = 1,
		}, half)
		Kit.corner(circle)
		local stroke = Kit.stroke(circle, C.Os, 0, thickness)
		table.insert(ring.Strokes, stroke)
		ring[side] = Kit.make("UIGradient", { Transparency = HALF }, stroke)
	end
	Kit.setRing(ring, 0)
	frame.Parent = parent
	return ring
end

function Kit.setRing(ring: Ring, value: number)
	local v = math.clamp(value, 0, 1)
	ring.Right.Rotation = math.clamp(v, 0, 0.5) * 360
	ring.Left.Rotation = math.clamp(v, 0.5, 1) * 360
	-- À 0, rien ne doit dépasser (le bord des dégradés laisse sinon un point).
	for _, stroke in ring.Strokes do
		stroke.Enabled = v > 0.002
	end
end

function Kit.setRingColor(ring: Ring, color: Color3, trackColor: Color3?)
	for _, stroke in ring.Strokes do
		stroke.Color = color
	end
	ring.Track.Color = trackColor or Kit.Colors.Os
end

return Kit
