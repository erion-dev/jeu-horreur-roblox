--[[
	Cadran du coffre du directeur (CoffreController), sous le centre de l'écran : trois roues
	marquées I, II, III, comme les chiffres tracés à la craie dans l'internat. La roue choisie
	est cerclée de laiton ; un chiffre déjà noté par l'équipe est rappelé au-dessus de sa roue.

	build(Kit, parent) ; setWheels(Kit, view, chiffres, roue choisie, connus) ;
	setMessage(Kit, view, texte, couleur?) ; setInput(Kit, view, genre) (« Clavier »,
	« Manette », « Tactile ») ; setShake(view, décalage). Boutons : view.Wheels[i].Up / .Down /
	.Pick, view.Try, view.Leave. Aucun require ni service.
]]

local CoffreView = {}

CoffreView.Width = 330
local RANKS = { "I", "II", "III" }

function CoffreView.build(Kit, parent: Instance?)
	local C, F = Kit.Colors, Kit.Fonts
	local gui = Kit.screen("Coffre", 6, parent)
	gui.Enabled = false
	local view = { Gui = gui, Wheels = {} } :: any
	local panel = Kit.make("Frame", {
		Name = "Panneau",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.68),
		Size = UDim2.fromOffset(CoffreView.Width + 32, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = C.Encre,
		BackgroundTransparency = 0.25,
		BorderSizePixel = 0,
	}, gui)
	Kit.corner(panel, UDim.new(0, 4))
	Kit.stroke(panel, C.Laiton, 0.55, 1)
	Kit.padding(panel, 16, 12)
	Kit.list(panel, false, 9, { HorizontalAlignment = Enum.HorizontalAlignment.Center })
	view.Panel = panel
	Kit.label({
		Name = "Titre",
		LayoutOrder = 1,
		FontFace = F.Gras,
		TextSize = 11,
		TextColor3 = C.Laiton,
		Text = Kit.track("COFFRE DU DIRECTEUR"),
	}, panel)
	local row = Kit.make("Frame", {
		Name = "Roues",
		LayoutOrder = 2,
		AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.fromOffset(0, 0),
		BackgroundTransparency = 1,
	}, panel)
	Kit.list(row, true, 14)
	local function arrow(parentFrame: Instance, name: string, order: number, text: string): any
		return Kit.make("TextButton", {
			Name = name,
			LayoutOrder = order,
			Size = UDim2.fromOffset(74, 26),
			BackgroundTransparency = 1,
			AutoButtonColor = false,
			FontFace = F.Gras,
			TextSize = 22,
			TextColor3 = C.Os,
			Text = text,
		}, parentFrame)
	end
	for i, rank in RANKS do
		local column = Kit.make("Frame", {
			Name = "Roue" .. i,
			LayoutOrder = i,
			AutomaticSize = Enum.AutomaticSize.Y,
			Size = UDim2.fromOffset(74, 0),
			BackgroundTransparency = 1,
		}, row)
		Kit.list(column, false, 2, { HorizontalAlignment = Enum.HorizontalAlignment.Center })
		local label = Kit.label({
			Name = "Rang",
			LayoutOrder = 1,
			Size = UDim2.fromOffset(74, 18),
			FontFace = F.Note,
			TextSize = 15,
			TextXAlignment = Enum.TextXAlignment.Center,
			Text = rank,
		}, column)
		local up = arrow(column, "Haut", 2, "+")
		local window = Kit.make("TextButton", {
			Name = "Chiffre",
			LayoutOrder = 3,
			Size = UDim2.fromOffset(66, 62),
			BackgroundColor3 = Color3.fromRGB(26, 24, 20),
			BackgroundTransparency = 0.1,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			FontFace = F.Titre,
			TextSize = 40,
			TextColor3 = C.Os,
			Text = "0",
		}, column)
		Kit.corner(window, UDim.new(0, 4))
		local stroke = Kit.stroke(window, C.Os, 0.7, 1.5)
		local down = arrow(column, "Bas", 4, "–")
		view.Wheels[i] = { Label = label, Up = up, Down = down, Pick = window, Stroke = stroke }
	end
	view.Message = Kit.label({
		Name = "Message",
		LayoutOrder = 3,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromOffset(CoffreView.Width, 0),
		FontFace = F.Note,
		TextSize = 14,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Center,
		Text = " ",
	}, panel)
	view.Hints = Kit.make("Frame", {
		Name = "Touches",
		LayoutOrder = 4,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 22),
		BackgroundTransparency = 1,
	}, panel)
	Kit.list(view.Hints, true, 16, { VerticalAlignment = Enum.VerticalAlignment.Center })
	local buttons = Kit.make("Frame", {
		Name = "Boutons",
		LayoutOrder = 5,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 34),
		BackgroundTransparency = 1,
		Visible = false,
	}, panel)
	Kit.list(buttons, true, 14)
	view.Buttons = buttons
	local function button(name: string, order: number, text: string, color: Color3): any
		local b = Kit.make("TextButton", {
			Name = name,
			LayoutOrder = order,
			Size = UDim2.fromOffset(112, 34),
			BackgroundColor3 = C.Encre,
			BackgroundTransparency = 0.4,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			FontFace = F.Gras,
			TextSize = 12,
			TextColor3 = color,
			Text = Kit.track(text, Kit.Hair),
		}, buttons)
		Kit.corner(b, UDim.new(0, 3))
		Kit.stroke(b, color, 0.5, 1)
		return b
	end
	view.Try = button("Ouvrir", 1, "OUVRIR", C.Laiton)
	view.Leave = button("Fermer", 2, "FERMER", C.Os)
	return view
end

function CoffreView.setWheels(Kit, view: any, digits: { number }, selected: number, known: { [number]: number })
	local C = Kit.Colors
	for i, wheel in view.Wheels do
		wheel.Pick.Text = tostring(digits[i])
		wheel.Stroke.Color = if i == selected then C.Laiton else C.Os
		wheel.Stroke.Transparency = if i == selected then 0.1 else 0.7
		wheel.Up.TextTransparency = if i == selected then 0 else 0.6
		wheel.Down.TextTransparency = if i == selected then 0 else 0.6
		wheel.Label.Text = if known[i] then `{RANKS[i]} — {known[i]}` else `{RANKS[i]} — ?`
		wheel.Label.TextColor3 = if known[i] then C.Laiton else C.Os
		wheel.Label.TextTransparency = if known[i] then 0 else 0.35
	end
end

function CoffreView.setMessage(Kit, view: any, text: string, color: Color3?)
	view.Message.Text = if text ~= "" then text else " "
	view.Message.TextColor3 = color or Kit.Colors.Os
end

function CoffreView.setInput(Kit, view: any, kind: string)
	if view.InputKind == kind then
		return
	end
	view.InputKind = kind
	view.Hints:ClearAllChildren()
	Kit.list(view.Hints, true, 16, { VerticalAlignment = Enum.VerticalAlignment.Center })
	view.Buttons.Visible = kind == "Tactile"
	view.Hints.Visible = kind ~= "Tactile"
	local keys = if kind == "Manette"
		then { { "CROIX", "Tourner" }, { "X", "Ouvrir" }, { "B", "Fermer" } }
		else { { "0–9", "ou flèches" }, { "E", "Ouvrir" }, { "RETOUR", "Fermer" } }
	if kind ~= "Tactile" then
		for i, k in keys do
			Kit.hint(k[1], k[2], view.Hints).LayoutOrder = i
		end
	end
end

function CoffreView.setShake(view: any, offset: number)
	view.Panel.Position = UDim2.new(0.5, offset, 0.68, 0)
end

return CoffreView
