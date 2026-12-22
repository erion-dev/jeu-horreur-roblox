--[[
	Messages (maquettes Figma « UI v2 — Registre ») :
	  - Alerte : un grand titre au tiers haut (« COURS ! », « LIBRE ! »…), un trait et un
	    détail tapé à la machine ;
	  - Bandeau d'état, en haut au centre, tant qu'un état dure (dans une cage, emporté,
	    dehors) ;
	  - Notes : petites lignes en bas, sur un bandeau d'encre (« C'est cadenassé »…) ;
	  - Écran de fin (« ATTRAPÉS » / « ÉCHAPPÉS ») et carte d'introduction.
	build(Kit, parent) construit tout ; note(Kit, view, texte, couleur) ajoute une note ;
	setEnd / setIntro remplissent les cartes. Les animations sont dans MessageController.
	Aucun require ni service.
]]

local MessagesView = {}

local function line(
	Kit,
	parent: Instance,
	name: string,
	width: number,
	color: Color3,
	order: number,
	alpha: number
): Frame
	return Kit.make("Frame", {
		Name = name,
		LayoutOrder = order,
		Size = UDim2.fromOffset(width, 1),
		BackgroundColor3 = color,
		BackgroundTransparency = alpha,
		BorderSizePixel = 0,
	}, parent)
end

local function centered(Kit, props: { [string]: any }, parent: Instance, parts: { any }): TextLabel
	props.AutomaticSize = Enum.AutomaticSize.None
	props.TextXAlignment = Enum.TextXAlignment.Center
	local label = Kit.label(props, parent)
	Kit.part(parts, label, "TextTransparency")
	return label
end

-- Carte centrée (fin de partie, introduction) : un voile d'encre et une colonne de textes.
local function card(Kit, parent: Instance, name: string, veil: number)
	local frame = Kit.make("Frame", {
		Name = name,
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Kit.Colors.Encre,
		BackgroundTransparency = veil,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 5,
	}, parent)
	local column = Kit.make("Frame", {
		Name = "Colonne",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, -12),
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromOffset(960, 0),
		BackgroundTransparency = 1,
		ZIndex = 6,
	}, frame)
	Kit.list(column, false, 14, { HorizontalAlignment = Enum.HorizontalAlignment.Center })
	local parts = {}
	Kit.part(parts, frame, "BackgroundTransparency")
	return frame, column, parts
end

function MessagesView.build(Kit, parent: Instance?)
	local C, F = Kit.Colors, Kit.Fonts
	local gui = Kit.screen("Messages", 10, parent)
	local view = { Gui = gui } :: any

	-- Alerte.
	local alert = Kit.make("Frame", {
		Name = "Alerte",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.3),
		Size = UDim2.new(1, 0, 0, 160),
		BackgroundTransparency = 1,
		Visible = false,
	}, gui)
	view.Alert = alert
	view.AlertPop = Kit.make("UIScale", { Name = "Pop" }, alert)
	view.AlertParts = {}
	view.AlertTitle = centered(Kit, {
		Name = "Titre",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, 0, 0, 80),
		FontFace = F.Titre,
		TextSize = 40,
		TextYAlignment = Enum.TextYAlignment.Bottom,
	}, alert, view.AlertParts)
	view.AlertLine = Kit.make("Frame", {
		Name = "Trait",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0.5, 4),
		Size = UDim2.fromOffset(140, 1),
		BackgroundColor3 = C.Sang,
		BorderSizePixel = 0,
	}, alert)
	Kit.part(view.AlertParts, view.AlertLine, "BackgroundTransparency")
	view.AlertDetail = centered(Kit, {
		Name = "Detail",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0.5, 22),
		Size = UDim2.new(0.9, 0, 0, 44),
		FontFace = F.Note,
		TextSize = 17,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextStrokeColor3 = C.Encre,
		TextStrokeTransparency = 0.6,
	}, alert, view.AlertParts)

	-- Notes : en bas, au-dessus du rappel des touches ; la plus récente en bas.
	view.Notes = Kit.make("Frame", {
		Name = "Notes",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -124),
		Size = UDim2.fromOffset(760, 140),
		BackgroundTransparency = 1,
	}, gui)
	Kit.list(view.Notes, false, 4, {
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Bottom,
	})
	view.NoteCount = 0

	-- Bandeau d'état : sous la barre du haut de Roblox.
	local bandGui = Kit.screen("Etat", 6, parent, false)
	view.BandGui = bandGui
	local band = Kit.make("Frame", {
		Name = "Bandeau",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 10),
		Size = UDim2.fromOffset(620, 58),
		BackgroundColor3 = C.Encre,
		BackgroundTransparency = 0.25,
		BorderSizePixel = 0,
		Visible = false,
	}, bandGui)
	Kit.inkFade(band, 0.18)
	view.Band = band
	view.BandParts = {}
	Kit.part(view.BandParts, band, "BackgroundTransparency")
	view.BandTitle = centered(Kit, {
		Name = "Titre",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 9),
		Size = UDim2.new(1, 0, 0, 22),
		FontFace = F.Titre,
		TextSize = 18,
	}, band, view.BandParts)
	view.BandDetail = centered(Kit, {
		Name = "Detail",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 34),
		Size = UDim2.new(1, -100, 0, 16),
		FontFace = F.Note,
		TextSize = 14,
		TextTransparency = 0.12,
	}, band, view.BandParts)

	-- Écran de fin.
	local final, column, parts = card(Kit, gui, "Fin", 0.06)
	view.End, view.EndParts = final, parts
	view.EndHeader = centered(Kit, {
		Name = "Registre",
		LayoutOrder = 1,
		Size = UDim2.fromOffset(960, 14),
		FontFace = F.Gras,
		TextSize = 11,
		TextTransparency = 0.5,
		Text = Kit.track("REGISTRE DE L’INTERNAT"),
		ZIndex = 6,
	}, column, parts)
	Kit.part(parts, line(Kit, column, "Trait", 220, C.Os, 2, 0.75), "BackgroundTransparency")
	view.EndTitle = centered(Kit, {
		Name = "Titre",
		LayoutOrder = 3,
		Size = UDim2.fromOffset(960, 92),
		FontFace = F.Titre,
		TextSize = 72,
		ZIndex = 6,
	}, column, parts)
	view.EndLine = centered(Kit, {
		Name = "Phrase",
		LayoutOrder = 4,
		Size = UDim2.fromOffset(960, 26),
		FontFace = F.Note,
		TextSize = 20,
		TextTransparency = 0.08,
		ZIndex = 6,
	}, column, parts)
	view.EndDetail = centered(Kit, {
		Name = "Detail",
		LayoutOrder = 5,
		Size = UDim2.fromOffset(960, 20),
		FontFace = F.Note,
		TextSize = 15,
		TextColor3 = C.OsPale,
		ZIndex = 6,
	}, column, parts)
	view.EndMark = line(Kit, column, "Repere", 60, C.Sang, 6, 0.2)
	Kit.part(parts, view.EndMark, "BackgroundTransparency")
	view.EndCount = centered(Kit, {
		Name = "Compte",
		LayoutOrder = 7,
		Size = UDim2.fromOffset(960, 16),
		FontFace = F.Moyen,
		TextSize = 12,
		TextTransparency = 0.45,
		ZIndex = 6,
	}, column, parts)

	-- Carte d'introduction.
	local intro, introColumn, introParts = card(Kit, gui, "Intro", 0.3)
	view.Intro, view.IntroParts = intro, introParts
	centered(Kit, {
		Name = "Titre",
		LayoutOrder = 1,
		Size = UDim2.fromOffset(960, 72),
		FontFace = F.Titre,
		TextSize = 56,
		Text = Kit.track("MOUI BARLEY", Kit.Hair),
		ZIndex = 6,
	}, introColumn, introParts)
	Kit.part(introParts, line(Kit, introColumn, "Trait", 80, C.Sang, 2, 0.1), "BackgroundTransparency")
	view.IntroLine = centered(Kit, {
		Name = "Phrase",
		LayoutOrder = 3,
		Size = UDim2.fromOffset(960, 26),
		FontFace = F.Note,
		TextSize = 20,
		TextTransparency = 0.08,
		Text = "L’internat — 23 h 47. Tu meurs de faim.",
		ZIndex = 6,
	}, introColumn, introParts)
	view.IntroDetail = centered(Kit, {
		Name = "Detail",
		LayoutOrder = 4,
		Size = UDim2.fromOffset(960, 20),
		FontFace = F.Note,
		TextSize = 15,
		TextColor3 = C.OsPale,
		Text = "Vole la nourriture et sors sans te faire attraper.",
		ZIndex = 6,
	}, introColumn, introParts)
	view.IntroNight = centered(Kit, {
		Name = "Nuit",
		LayoutOrder = 5,
		Size = UDim2.fromOffset(960, 18),
		FontFace = F.Gras,
		TextSize = 12,
		TextColor3 = C.OsPale,
		TextTransparency = 0.1,
		Text = "",
		ZIndex = 6,
	}, introColumn, introParts)
	-- Consigne de la nuit (Config.Consignes) : son nom, puis sa règle.
	view.IntroRule = centered(Kit, {
		Name = "Consigne",
		LayoutOrder = 6,
		Size = UDim2.fromOffset(960, 34),
		FontFace = F.Titre,
		TextSize = 26,
		TextColor3 = C.Laiton,
		Text = "",
		Visible = false,
		ZIndex = 6,
	}, introColumn, introParts)
	view.IntroRuleText = centered(Kit, {
		Name = "ConsigneTexte",
		LayoutOrder = 7,
		Size = UDim2.fromOffset(960, 20),
		FontFace = F.Note,
		TextSize = 16,
		Text = "",
		Visible = false,
		ZIndex = 6,
	}, introColumn, introParts)
	return view
end

function MessagesView.setIntroRule(Kit, view, name: string?, text: string?)
	view.IntroRule.Visible = name ~= nil
	view.IntroRuleText.Visible = name ~= nil and text ~= nil
	if name then
		view.IntroRule.Text = `Cette nuit : {name}`
		view.IntroRuleText.Text = text or ""
	end
end

-- Difficulté de la partie sous la carte d'introduction (nil : rien).
function MessagesView.setIntroNight(Kit, view, level: string?)
	local C = Kit.Colors
	view.IntroNight.Visible = level ~= nil
	if level then
		view.IntroNight.Text = Kit.track(`DIFFICULTÉ · {string.upper(level)}`)
		view.IntroNight.TextColor3 = if level == "Cauchemar"
			then C.SangVif
			elseif level == "Facile" then C.Souffle
			else C.OsPale
	end
end

-- Alerte : big = « COURS ! » (64, rouge vif), sinon titre de 40.
function MessagesView.setAlert(Kit, view, title: string, detail: string, color: Color3, big: boolean)
	view.AlertTitle.Text = if big then title else Kit.track(title, Kit.Hair)
	view.AlertTitle.TextSize = if big then 64 else 40
	view.AlertTitle.TextColor3 = color
	view.AlertLine.BackgroundColor3 = if color == Kit.Colors.Os then Kit.Colors.OsPale else Kit.Colors.Sang
	view.AlertLine.Size = UDim2.fromOffset(if big then 140 else 90, 1)
	view.AlertDetail.Text = detail
	view.AlertDetail.Visible = detail ~= ""
end

function MessagesView.setBand(Kit, view, title: string, detail: string, color: Color3)
	view.BandTitle.Text = Kit.track(title)
	view.BandTitle.TextColor3 = color
	view.BandDetail.Text = detail
end

-- Ajoute une note en bas ; renvoie le cadre et ses éléments à faire disparaître.
function MessagesView.note(Kit, view, text: string, color: Color3?)
	view.NoteCount += 1
	local frame = Kit.make("Frame", {
		Name = "Note",
		LayoutOrder = view.NoteCount,
		AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.fromOffset(0, 0),
		BackgroundColor3 = Kit.Colors.Encre,
		BackgroundTransparency = 0.3,
		BorderSizePixel = 0,
	}, nil)
	Kit.inkFade(frame, 0.22)
	Kit.make("UIPadding", {
		PaddingLeft = UDim.new(0, 44),
		PaddingRight = UDim.new(0, 44),
		PaddingTop = UDim.new(0, 6),
		PaddingBottom = UDim.new(0, 6),
	}, frame)
	local label = Kit.label({
		Name = "Texte",
		FontFace = Kit.Fonts.Note,
		TextSize = 16,
		TextColor3 = color or Kit.Colors.Os,
		Text = text,
	}, frame)
	local parts = {}
	Kit.part(parts, frame, "BackgroundTransparency")
	Kit.part(parts, label, "TextTransparency")
	frame.Parent = view.Notes
	return frame, parts
end

-- Écran de fin : victory, la phrase, le détail du serveur et le compte à rebours.
function MessagesView.setEnd(Kit, view, victory: boolean, sentence: string, detail: string, seconds: number)
	local C = Kit.Colors
	view.EndTitle.Text = Kit.track(if victory then "ÉCHAPPÉS" else "ATTRAPÉS", Kit.Hair)
	view.EndTitle.TextColor3 = if victory then C.Laiton else C.Sang
	view.EndMark.BackgroundColor3 = if victory then C.Laiton else C.Sang
	view.EndLine.Text = sentence
	view.EndDetail.Text = detail
	MessagesView.setCount(Kit, view, seconds)
end

function MessagesView.setCount(Kit, view, seconds: number)
	view.EndCount.Text = if seconds > 0 then Kit.track(`LA PARTIE RECOMMENCE DANS {seconds}`) else ""
end

return MessagesView
