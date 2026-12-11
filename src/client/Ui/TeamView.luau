--[[
	Équipe, en haut à droite (remplace la liste des joueurs de Roblox) : le nom de chaque
	coéquipier, ce qu'il porte (en laiton) et son état dans une étiquette :
	LIBRE, EN CACHETTE, SUR SON ÉPAULE (rouge qui pulse), EN CAGE (rouge), DEHORS (laiton).
	Caché quand on joue seul.
	build(Kit, parent) ; setRow(Kit, view, key, order, name, state, color, items) ;
	removeRow(view, key). Aucun require ni service.
]]

local TeamView = {}

function TeamView.build(Kit, parent: Instance?)
	local gui = Kit.screen("Equipe", 4, parent, false)
	local view = { Gui = gui, Rows = {} } :: any
	local root = Kit.make("Frame", {
		Name = "Equipe",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -28, 0, 14),
		AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.fromOffset(0, 0),
		BackgroundTransparency = 1,
		Visible = false,
	}, gui)
	Kit.list(root, false, 6, { HorizontalAlignment = Enum.HorizontalAlignment.Right })
	view.Root = root
	Kit.label({
		Name = "Titre",
		LayoutOrder = 0,
		FontFace = Kit.Fonts.Gras,
		TextSize = 11,
		TextTransparency = 0.45,
		Text = Kit.track("ÉQUIPE"),
	}, root)
	return view
end

function TeamView.setRow(
	Kit,
	view,
	key: string,
	order: number,
	name: string,
	state: string,
	color: Color3,
	items: string
)
	local row = view.Rows[key]
	if not row then
		local frame = Kit.make("Frame", {
			Name = "Coequipier",
			AutomaticSize = Enum.AutomaticSize.XY,
			Size = UDim2.fromOffset(0, 0),
			BackgroundTransparency = 1,
		}, view.Root)
		Kit.list(frame, true, 8, { VerticalAlignment = Enum.VerticalAlignment.Center })
		local nameLabel = Kit.label({
			Name = "Nom",
			LayoutOrder = 1,
			FontFace = Kit.Fonts.Moyen,
			TextSize = 13,
			TextStrokeColor3 = Kit.Colors.Encre,
			TextStrokeTransparency = 0.8,
		}, frame)
		local itemsLabel = Kit.label({
			Name = "Objets",
			LayoutOrder = 2,
			FontFace = Kit.Fonts.Gras,
			TextSize = 9,
			TextColor3 = Kit.Colors.Laiton,
		}, frame)
		local chip, _, stroke = Kit.chip(state, color, frame)
		chip.LayoutOrder = 3
		row = { Frame = frame, Name = nameLabel, Items = itemsLabel, Chip = chip, Stroke = stroke }
		view.Rows[key] = row
	end
	row.Frame.LayoutOrder = order
	row.Name.Text = name
	row.Items.Text = if items ~= "" then Kit.track(items, Kit.Hair) else ""
	row.Items.Visible = items ~= ""
	Kit.setChip(row.Chip, state, color)
	row.State = state
	view.Root.Visible = next(view.Rows) ~= nil
	return row
end

function TeamView.removeRow(view, key: string)
	local row = view.Rows[key]
	if row then
		row.Frame:Destroy()
		view.Rows[key] = nil
	end
	view.Root.Visible = next(view.Rows) ~= nil
end

return TeamView
