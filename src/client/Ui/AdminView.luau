--[[
	Panneau d'administration (style « Registre de l'internat »), réservé au créateur :
	  - un petit bouton « ADMIN » tout en haut de l'écran (dans la barre de Roblox, là où le jeu
	    n'affiche rien), avec sa touche ;
	  - la fenêtre : POUR [MOI] [TOUT LE MONDE] [‹ un joueur ›], les onglets, une grille de
	    boutons (nom, détail ou état actuel, bord doré quand c'est allumé), et en bas le résultat
	    du dernier bouton.

	build(Kit, parent) ; setChip(Kit, view, visible, touche) ; setOpen(view, ouvert) ;
	setKeys(Kit, view, fermer, précédent, suivant) ; setTabs(Kit, view, onglets, choisi) ;
	setTarget(Kit, view, choix, joueur ou nil) (choix : « Moi », « Tous », « Autre » ; nil :
	l'onglet agit sur toute la partie) ; setCells(Kit, view, cases) ; setNote(Kit, view, texte,
	réussi) ; setTest(view, partie de test).
	Boutons à brancher : view.Chip, view.Close, view.Me, view.All, view.Prev, view.Other,
	view.Next, view.Tabs[clé], view.Cells[n].Button (la clé du moment : view.Cells[n].Cle).
	Aucun require ni service (dev/tests/ui.test.luau la construit avec Lune).
]]

local AdminView = {}

AdminView.Width = 720
AdminView.Height = 446
AdminView.Margin = 64 -- bord gauche -> texte (la marge rouge est à 46)
AdminView.Columns = 3
AdminView.Rows = 4
AdminView.CellHeight = 52
AdminView.Gap = 8

export type Cell = { Cle: string, Nom: string, Detail: string, Actif: boolean? }

local function put(instance: any, property: string, value: any)
	if instance[property] ~= value then
		instance[property] = value
	end
end

local function line(Kit, parent: Instance, y: number)
	Kit.make("Frame", {
		Name = "Trait",
		Position = UDim2.fromOffset(AdminView.Margin, y),
		Size = UDim2.new(1, -AdminView.Margin - 18, 0, 1),
		BackgroundColor3 = Kit.Colors.Os,
		BackgroundTransparency = 0.8,
		BorderSizePixel = 0,
	}, parent)
end

local function makeCell(Kit, parent: Instance, index: number, width: number)
	local C, F = Kit.Colors, Kit.Fonts
	local column = (index - 1) % AdminView.Columns
	local row = (index - 1) // AdminView.Columns
	local b = Kit.make("TextButton", {
		Name = `Case{index}`,
		Position = UDim2.fromOffset(column * (width + AdminView.Gap), row * (AdminView.CellHeight + AdminView.Gap)),
		Size = UDim2.fromOffset(width, AdminView.CellHeight),
		BackgroundColor3 = C.Encre,
		BackgroundTransparency = 0.35,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		FontFace = F.Gras,
		Text = "",
		Visible = false,
	}, nil)
	Kit.corner(b, UDim.new(0, 4))
	local stroke = Kit.stroke(b, C.Os, 0.7, 1)
	local name = Kit.label({
		Name = "Nom",
		Position = UDim2.fromOffset(12, 9),
		AutomaticSize = Enum.AutomaticSize.None,
		Size = UDim2.new(1, -20, 0, 18),
		FontFace = F.Gras,
		TextSize = 15,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, b)
	local detail = Kit.label({
		Name = "Detail",
		Position = UDim2.fromOffset(12, 28),
		AutomaticSize = Enum.AutomaticSize.None,
		Size = UDim2.new(1, -20, 0, 16),
		FontFace = F.Normal,
		TextSize = 12,
		TextColor3 = C.OsPale,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, b)
	b.Parent = parent
	return { Button = b, Name = name, Detail = detail, Stroke = stroke, Cle = "" }
end

function AdminView.build(Kit, parent: Instance?)
	local C, F = Kit.Colors, Kit.Fonts
	local W, H, M = AdminView.Width, AdminView.Height, AdminView.Margin
	local gui = Kit.screen("Administration", 12, parent, true)
	local view = { Gui = gui, Tabs = {}, Cells = {} } :: any

	local chip = Kit.make("TextButton", {
		Name = "Admin",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 6),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 26),
		BackgroundColor3 = C.Encre,
		BackgroundTransparency = 0.3,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		FontFace = F.Gras,
		Text = "",
		Visible = false,
	}, gui)
	Kit.corner(chip, UDim.new(0, 4))
	Kit.stroke(chip, C.Souffle, 0.45, 1)
	Kit.padding(chip, 8, 0)
	Kit.list(chip, true, 7, { VerticalAlignment = Enum.VerticalAlignment.Center })
	view.ChipKey = Kit.keycap("P", chip)
	view.ChipKey.LayoutOrder = 1
	Kit.label({
		Name = "Nom",
		LayoutOrder = 2,
		FontFace = F.Gras,
		TextSize = 11,
		TextColor3 = C.Souffle,
		Text = Kit.track("ADMIN"),
	}, chip)
	view.Chip = chip

	view.Shade = Kit.make("Frame", {
		Name = "Voile",
		Size = UDim2.new(1, 0, 1, 200),
		Position = UDim2.fromOffset(0, -100),
		BackgroundColor3 = C.Encre,
		BackgroundTransparency = 0.55,
		BorderSizePixel = 0,
		Visible = false,
	}, gui)
	local panel = Kit.make("Frame", {
		Name = "Panneau",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(W, H),
		BackgroundColor3 = C.Encre,
		BackgroundTransparency = 0.06,
		BorderSizePixel = 0,
		Visible = false,
	}, gui)
	Kit.corner(panel, UDim.new(0, 6))
	Kit.stroke(panel, C.Os, 0.78, 1)
	view.Panel = panel
	Kit.make("Frame", {
		Name = "Marge",
		Position = UDim2.fromOffset(46, 0),
		Size = UDim2.new(0, 1, 1, 0),
		BackgroundColor3 = C.Sang,
		BackgroundTransparency = 0.25,
		BorderSizePixel = 0,
	}, panel)
	Kit.label({
		Name = "Titre",
		Position = UDim2.fromOffset(M, 12),
		FontFace = F.Titre,
		TextSize = 24,
		Text = "Administration",
	}, panel)
	view.Version = Kit.label({
		Name = "Version",
		Position = UDim2.fromOffset(M + 196, 22),
		FontFace = F.Normal,
		TextSize = 13,
		TextColor3 = C.OsPale,
		Text = "",
	}, panel)
	local close = Kit.button("Fermer", Vector2.new(104, 28), C.Os, false, panel)
	close.AnchorPoint = Vector2.new(1, 0)
	close.Position = UDim2.new(1, -18, 0, 14)
	close.Modal = true -- libère la souris (première personne) tant que la fenêtre est ouverte
	view.CloseKey = Kit.keycap("P", close)
	view.CloseKey.LayoutOrder = 1
	Kit.setButton(close, "FERMER", C.Os, false)
	view.Close = close

	-- POUR : à qui servent les boutons.
	local who = Kit.make("Frame", {
		Name = "Pour",
		Position = UDim2.fromOffset(M, 52),
		Size = UDim2.new(1, -M - 18, 0, 28),
		BackgroundTransparency = 1,
	}, panel)
	Kit.list(who, true, 6, { VerticalAlignment = Enum.VerticalAlignment.Center })
	Kit.label({
		Name = "Etiquette",
		LayoutOrder = 1,
		FontFace = F.Gras,
		TextSize = 11,
		TextColor3 = C.OsPale,
		Text = Kit.track("POUR"),
	}, who)
	local function choice(name: string, order: number, width: number, text: string): any
		local b = Kit.button(name, Vector2.new(width, 28), C.Os, false, who)
		b.LayoutOrder = order
		Kit.setButton(b, text, C.Os, false)
		return b
	end
	view.Who = who
	view.Me = choice("Moi", 2, 64, "MOI")
	view.All = choice("Tous", 3, 136, "TOUT LE MONDE")
	view.Prev = choice("Precedent", 4, 30, "‹")
	view.Other = choice("Autre", 5, 250, "")
	view.Next = choice("Suivant", 6, 30, "›")
	view.Everyone = Kit.label({
		Name = "TouteLaPartie",
		Position = UDim2.fromOffset(M, 58),
		FontFace = F.Note,
		TextSize = 14,
		TextColor3 = C.OsPale,
		Text = "Ces boutons agissent sur toute la partie.",
		Visible = false,
	}, panel)
	line(Kit, panel, 88)

	local tabs = Kit.make("Frame", {
		Name = "Onglets",
		Position = UDim2.fromOffset(M, 96),
		Size = UDim2.new(1, -M - 18, 0, 26),
		BackgroundTransparency = 1,
	}, panel)
	Kit.list(tabs, true, 5, { VerticalAlignment = Enum.VerticalAlignment.Center })
	view.TabsFrame = tabs
	view.PrevKey = Kit.keycap("Q", tabs)
	view.PrevKey.LayoutOrder = 0
	view.NextKey = Kit.keycap("R", tabs)
	view.NextKey.LayoutOrder = 99

	local grid = Kit.make("Frame", {
		Name = "Boutons",
		Position = UDim2.fromOffset(M, 132),
		Size = UDim2.new(1, -M - 18, 0, AdminView.Rows * AdminView.CellHeight + (AdminView.Rows - 1) * AdminView.Gap),
		BackgroundTransparency = 1,
	}, panel)
	local width = math.floor((W - M - 18 - (AdminView.Columns - 1) * AdminView.Gap) / AdminView.Columns)
	for i = 1, AdminView.Columns * AdminView.Rows do
		view.Cells[i] = makeCell(Kit, grid, i, width)
	end

	line(Kit, panel, 376)
	view.Note = Kit.label({
		Name = "Resultat",
		Position = UDim2.fromOffset(M, 386),
		AutomaticSize = Enum.AutomaticSize.None,
		Size = UDim2.new(1, -M - 18, 0, 18),
		FontFace = F.Note,
		TextSize = 14,
		TextColor3 = C.OsPale,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Text = "",
	}, panel)
	view.Test = Kit.label({
		Name = "Test",
		Position = UDim2.fromOffset(M, 412),
		FontFace = F.Normal,
		TextSize = 12,
		TextColor3 = C.OsPale,
		Text = "",
	}, panel)
	return view
end

function AdminView.setChip(Kit, view, visible: boolean, keyName: string)
	put(view.Chip, "Visible", visible)
	put(view.ChipKey, "Visible", keyName ~= "")
	if keyName ~= "" then
		put(view.ChipKey.Lettre, "Text", Kit.track(keyName, Kit.Hair))
	end
end

function AdminView.setOpen(view, open: boolean)
	put(view.Panel, "Visible", open)
	put(view.Shade, "Visible", open)
end

function AdminView.setKeys(Kit, view, close: string, previous: string, following: string)
	for cap, text in { [view.CloseKey] = close, [view.PrevKey] = previous, [view.NextKey] = following } do
		put(cap, "Visible", text ~= "")
		if text ~= "" then
			put(cap.Lettre, "Text", Kit.track(text, Kit.Hair))
		end
	end
end

-- Un bouton choisi est plein ; ne redessine que s'il change.
local function mark(Kit, view, b: any, text: string, chosen: boolean)
	view.Drawn = view.Drawn or {}
	local state = `{text}|{chosen}`
	if view.Drawn[b] ~= state then
		view.Drawn[b] = state
		Kit.setButton(b, text, Kit.Colors.Os, chosen)
	end
end

function AdminView.setTabs(Kit, view, tabs: { any }, chosen: string)
	for i, tab in tabs do
		local b = view.Tabs[tab.Cle]
		if not b then
			b = Kit.button(tab.Cle, Vector2.new(0, 26), Kit.Colors.Os, false, view.TabsFrame)
			b.AutomaticSize = Enum.AutomaticSize.X
			b.LayoutOrder = i
			Kit.padding(b, 10, 0)
			view.Tabs[tab.Cle] = b
		end
		mark(Kit, view, b, tab.Nom, tab.Cle == chosen)
	end
end

function AdminView.setTarget(Kit, view, choice: string?, other: string?)
	put(view.Who, "Visible", choice ~= nil)
	put(view.Everyone, "Visible", choice == nil)
	mark(Kit, view, view.Me, "MOI", choice == "Moi")
	mark(Kit, view, view.All, "TOUT LE MONDE", choice == "Tous")
	for _, b in { view.Prev, view.Other, view.Next } do
		put(b, "Visible", other ~= nil)
	end
	if other then
		mark(Kit, view, view.Other, other, choice == "Autre")
	end
end

function AdminView.setCells(Kit, view, cells: { Cell })
	local C = Kit.Colors
	for i, c in view.Cells do
		local data = cells[i]
		put(c.Button, "Visible", data ~= nil)
		c.Cle = if data then data.Cle else ""
		if data then
			local on = data.Actif == true
			put(c.Name, "Text", data.Nom)
			put(c.Name, "TextColor3", if on then C.Laiton else C.Os)
			put(c.Detail, "Text", data.Detail)
			put(c.Stroke, "Color", if on then C.Laiton else C.Os)
			put(c.Stroke, "Transparency", if on then 0.1 else 0.7)
		end
	end
end

function AdminView.setNote(Kit, view, text: string, ok: boolean)
	put(view.Note, "Text", text)
	put(view.Note, "TextColor3", if ok then Kit.Colors.Laiton else Kit.Colors.SangVif)
end

-- Version du jeu qui tourne sur ce serveur (un serveur déjà ouvert garde l'ancienne).
function AdminView.setVersion(view: any, n: number)
	view.Version.Text = if n > 0 then `version {n}` else "Studio"
end

function AdminView.setTest(view, test: boolean)
	put(
		view.Test,
		"Text",
		if test
			then "Partie de test : elle ne donnera ni bons points ni badges."
			else "Dès qu’un essai change la partie, elle ne donne plus ni bons points ni badges."
	)
end

return AdminView
