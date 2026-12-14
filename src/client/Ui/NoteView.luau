--[[
	Lecture d'une page de l'internat (maquette Figma « PC — lecture d'une page de l'internat »,
	page « UI v2 — Registre ») : un voile d'encre sur le jeu, la page jaunie un peu de travers
	(marge rouge, tache, texte tapé à la machine, signature), « NOUVELLE PAGE » en laiton, et
	en bas : [Q] Page précédente · PAGES TROUVÉES 5 / 8 · [R] Page suivante · [E] Fermer.
	Chaque rappel est aussi un bouton (téléphone, souris).

	build(Kit, parent) ; set(Kit, view, page, numéro, total, trouvées, nouvelle, avant, après) ;
	setKeys(Kit, view, tactile) ; setFit(view, échelle). Aucun require ni service.
]]

local NoteView = {}

export type Page = { Titre: string, Lieu: string, Texte: string, Signature: string? }

local PAPER = Color3.fromRGB(214, 202, 172)
local INK = Color3.fromRGB(34, 29, 22)
local EDGE = Color3.fromRGB(120, 104, 74)
local STAIN = Color3.fromRGB(110, 70, 40)
local WIDTH = 470
local TEXT_WIDTH = 368

-- Rappel de touche cliquable : le rappel du Kit et, par-dessus, un bouton invisible (dans
-- un cadre à part : le rappel range ses enfants en ligne).
local function action(Kit, parent: Instance, order: number, key: string, label: string): any
	local holder = Kit.make("Frame", {
		Name = "Action" .. order,
		LayoutOrder = order,
		AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.fromOffset(0, 0),
		BackgroundTransparency = 1,
	}, parent)
	local hint = Kit.hint(key, label, holder)
	local button = Kit.make("TextButton", {
		Name = "Bouton",
		BackgroundTransparency = 1,
		Text = "",
		Size = UDim2.new(1, 12, 1, 12),
		Position = UDim2.fromOffset(-6, -6),
		ZIndex = 3,
	}, holder)
	return { Frame = holder, Button = button, Key = hint:FindFirstChild("Touche"), Label = hint:FindFirstChild("Action") }
end

function NoteView.build(Kit, parent: Instance?)
	local C, F = Kit.Colors, Kit.Fonts
	local gui = Kit.screen("Page", 8, parent, true)
	gui.Enabled = false
	local view = { Gui = gui } :: any

	view.Veil = Kit.make("Frame", {
		Name = "Voile",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = C.Encre,
		BackgroundTransparency = 0.28,
		BorderSizePixel = 0,
	}, gui)

	local page = Kit.make("Frame", {
		Name = "Feuille",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, -30),
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromOffset(WIDTH, 0),
		Rotation = -1.2,
		BackgroundColor3 = PAPER,
		BorderSizePixel = 0,
	}, gui)
	Kit.stroke(page, EDGE, 0.5)
	view.Fit = Kit.make("UIScale", { Name = "Ajuste" }, page)
	view.Page = page

	Kit.make("Frame", {
		Name = "Marge",
		Position = UDim2.fromOffset(44, 0),
		Size = UDim2.new(0, 2, 1, 0),
		BackgroundColor3 = C.Sang,
		BackgroundTransparency = 0.25,
		BorderSizePixel = 0,
	}, page)
	local stain = Kit.make("Frame", {
		Name = "Tache",
		Position = UDim2.new(1, -64, 0, -18),
		Size = UDim2.fromOffset(70, 58),
		BackgroundColor3 = STAIN,
		BackgroundTransparency = 0.84,
		BorderSizePixel = 0,
	}, page)
	Kit.corner(stain, UDim.new(0.5, 0))

	local content = Kit.make("Frame", {
		Name = "Contenu",
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromOffset(WIDTH, 0),
		BackgroundTransparency = 1,
	}, page)
	Kit.make("UIPadding", {
		PaddingLeft = UDim.new(0, 62),
		PaddingRight = UDim.new(0, 40),
		PaddingTop = UDim.new(0, 34),
		PaddingBottom = UDim.new(0, 36),
	}, content)
	Kit.list(content, false, 14)

	view.Ref = Kit.label({
		Name = "Repere",
		LayoutOrder = 1,
		FontFace = F.Gras,
		TextSize = 11,
		TextColor3 = INK,
		TextTransparency = 0.45,
	}, content)
	view.Title = Kit.label({
		Name = "Titre",
		LayoutOrder = 2,
		FontFace = F.Note,
		TextSize = 24,
		TextColor3 = INK,
	}, content)
	view.Body = Kit.label({
		Name = "Texte",
		LayoutOrder = 3,
		FontFace = F.Note,
		TextSize = 16,
		LineHeight = 1.5,
		TextColor3 = INK,
		TextWrapped = true,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromOffset(TEXT_WIDTH, 0),
	}, content)
	view.Sign = Kit.label({
		Name = "Signature",
		LayoutOrder = 4,
		FontFace = F.Note,
		TextSize = 16,
		TextColor3 = INK,
		TextTransparency = 0.2,
		TextXAlignment = Enum.TextXAlignment.Right,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromOffset(TEXT_WIDTH, 0),
	}, content)

	local chip, chipLabel = Kit.chip(Kit.track("NOUVELLE PAGE"), C.Laiton, page)
	chip.Name = "Nouvelle"
	chip.AnchorPoint = Vector2.new(1, 1)
	chip.Position = UDim2.new(1, 0, 0, -10)
	view.New = chip
	view.NewLabel = chipLabel

	local foot = Kit.make("Frame", {
		Name = "Pied",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -48),
		AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.fromOffset(0, 0),
		BackgroundTransparency = 1,
	}, gui)
	Kit.list(foot, true, 26, { VerticalAlignment = Enum.VerticalAlignment.Center })
	view.Prev = action(Kit, foot, 1, "Q", "Page précédente")
	view.Count = Kit.label({
		Name = "Compte",
		LayoutOrder = 2,
		FontFace = F.Gras,
		TextSize = 12,
		TextColor3 = C.Laiton,
	}, foot)
	view.Next = action(Kit, foot, 3, "R", "Page suivante")
	view.Close = action(Kit, foot, 4, "E", "Fermer")
	return view
end

function NoteView.set(
	Kit,
	view: any,
	page: Page,
	number: number,
	total: number,
	found: number,
	new: boolean,
	hasPrev: boolean,
	hasNext: boolean
)
	view.Ref.Text = Kit.track(`PAGE {number} / {total}  ·  {string.upper(page.Lieu)}`)
	view.Title.Text = page.Titre
	view.Body.Text = page.Texte
	view.Sign.Text = page.Signature or ""
	view.Sign.Visible = page.Signature ~= nil
	view.New.Visible = new
	view.Count.Text = Kit.track(`PAGES TROUVÉES  {found} / {total}`)
	view.Prev.Frame.Visible = hasPrev
	view.Next.Frame.Visible = hasNext
end

-- Au clavier : Q, R, E ; au téléphone ou à la manette, des flèches et une croix.
function NoteView.setKeys(Kit, view: any, touch: boolean, gamepad: boolean?)
	local keys = if touch then { "‹", "›", "×" } elseif gamepad then { "LB", "RB", "B" } else { "Q", "R", "E" }
	for i, a in { view.Prev, view.Next, view.Close } do
		local letter = a.Key and a.Key:FindFirstChild("Lettre")
		if letter then
			letter.Text = if touch then keys[i] else Kit.track(keys[i], Kit.Hair)
		end
	end
end

-- Réduit la page quand elle ne tient pas en hauteur (téléphone).
function NoteView.setFit(view: any, scale: number)
	view.Fit.Scale = scale
end

return NoteView
