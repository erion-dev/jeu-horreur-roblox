--[[
	Liste des objectifs, en haut à gauche, comme une page de cahier (maquettes Figma
	« UI v2 — Registre ») : « OBJECTIFS 1/4 », une marge rouge, les lignes tapées à la
	machine (barrées une fois faites, l'objectif en cours avec son lieu), puis les objets
	portés dans des étiquettes laiton.
	Sur petit écran (compact), seul l'objectif en cours reste affiché.
	build(Kit, parent) ; set(Kit, view, steps, carried, compact). Aucun require ni service.
]]

local ObjectivesView = {}

function ObjectivesView.build(Kit, parent: Instance?)
	local C, F = Kit.Colors, Kit.Fonts
	-- Sous la barre du haut de Roblox (IgnoreGuiInset = false).
	local gui = Kit.screen("Objectifs", 4, parent, false)
	local view = { Gui = gui, Lines = {}, CarriedKey = nil } :: any

	local root = Kit.make("Frame", {
		Name = "Cahier",
		Position = UDim2.fromOffset(28, 14),
		AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.fromOffset(0, 0),
		BackgroundTransparency = 1,
	}, gui)
	Kit.list(root, false, 8)
	view.Root = root

	local head = Kit.make("Frame", {
		Name = "Titre",
		LayoutOrder = 1,
		AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.fromOffset(0, 0),
		BackgroundTransparency = 1,
	}, root)
	Kit.list(head, true, 8)
	Kit.label({
		Name = "Nom",
		LayoutOrder = 1,
		FontFace = F.Gras,
		TextSize = 11,
		TextTransparency = 0.45,
		Text = Kit.track("OBJECTIFS"),
	}, head)
	view.Count = Kit.label({
		Name = "Compte",
		LayoutOrder = 2,
		FontFace = F.Gras,
		TextSize = 11,
		TextColor3 = C.Sang,
		Text = Kit.track("0/4", Kit.Hair),
	}, head)

	local page = Kit.make("Frame", {
		Name = "Page",
		LayoutOrder = 2,
		AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.fromOffset(0, 0),
		BackgroundTransparency = 1,
	}, root)
	Kit.make("Frame", {
		Name = "Marge",
		Size = UDim2.new(0, 1, 1, 0),
		BackgroundColor3 = C.Sang,
		BackgroundTransparency = 0.25,
		BorderSizePixel = 0,
	}, page)
	view.List = Kit.make("Frame", {
		Name = "Lignes",
		Position = UDim2.fromOffset(12, 0),
		AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.fromOffset(0, 0),
		BackgroundTransparency = 1,
	}, page)
	Kit.list(view.List, false, 5)

	view.Carried = Kit.make("Frame", {
		Name = "Porte",
		LayoutOrder = 3,
		AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.fromOffset(0, 0),
		BackgroundTransparency = 1,
	}, root)
	Kit.list(view.Carried, true, 6)
	return view
end

export type Step = { Text: string, Where: string?, State: string } -- State : "fait", "actuel", "afaire"

local ALPHA = { fait = 0.62, actuel = 0, afaire = 0.5 }

function ObjectivesView.set(Kit, view, steps: { Step }, carried: { string }, compact: boolean?)
	local done = 0
	for i, step in steps do
		local line = view.Lines[i]
		if not line then
			line = Kit.label({
				Name = "Ligne" .. i,
				LayoutOrder = i,
				FontFace = Kit.Fonts.Note,
				TextSize = 15,
				RichText = true,
				TextStrokeColor3 = Kit.Colors.Encre,
				TextStrokeTransparency = 0.8,
			}, view.List)
			view.Lines[i] = line
		end
		local text = Kit.escape(step.Text)
		if step.State == "fait" then
			done += 1
			text = `<s>{text}</s>`
		elseif step.State == "actuel" and step.Where then
			text = `{text} — {Kit.escape(step.Where)}`
		end
		line.Text = text
		line.TextTransparency = ALPHA[step.State] or 0
		line.TextSize = if compact then 14 else 15
		line.Visible = not compact or step.State == "actuel"
	end
	view.Count.Text = Kit.track(`{done}/{#steps}`, Kit.Hair)

	local key = table.concat(carried, "|")
	if key ~= view.CarriedKey then
		view.CarriedKey = key
		for _, child in view.Carried:GetChildren() do
			if child:IsA("GuiObject") then
				child:Destroy()
			end
		end
		for i, name in carried do
			local chip = Kit.chip(name, Kit.Colors.Laiton, view.Carried)
			chip.LayoutOrder = i
		end
	end
	view.Carried.Visible = #carried > 0
end

return ObjectivesView
