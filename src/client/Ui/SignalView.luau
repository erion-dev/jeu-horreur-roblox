--[[
	Signal d'un coéquipier (SignalController), à l'endroit qu'il montre : un losange, ce que
	c'est, puis son nom et la distance. Visible à travers les murs.

	build(Kit, parent) → vue { Root, Parts } ; set(vue, texte, couleur) ;
	setDetail(vue, « Lucas · 12 m »). Aucun require ni service.
]]

local SignalView = {}

SignalView.Size = Vector2.new(240, 64)

function SignalView.build(Kit, parent: Instance?)
	local root = Kit.make("Frame", {
		Name = "Signal",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
	}, parent)
	local view = { Root = root } :: any
	view.Label = Kit.label({
		Name = "Quoi",
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.new(1, 0, 0, 18),
		FontFace = Kit.Fonts.Gras,
		TextSize = 15,
		TextStrokeTransparency = 0.5,
		TextXAlignment = Enum.TextXAlignment.Center,
	}, root)
	view.Detail = Kit.label({
		Name = "Qui",
		Position = UDim2.fromOffset(0, 18),
		Size = UDim2.new(1, 0, 0, 16),
		FontFace = Kit.Fonts.Moyen,
		TextSize = 12,
		TextColor3 = Kit.Colors.Os,
		TextStrokeTransparency = 0.6,
		TextXAlignment = Enum.TextXAlignment.Center,
	}, root)
	view.Diamond = Kit.make("Frame", {
		Name = "Losange",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0, 49),
		Size = UDim2.fromOffset(13, 13),
		Rotation = 45,
		BorderSizePixel = 0,
	}, root)
	Kit.stroke(view.Diamond, Kit.Colors.Encre, 0.2, 1.5)
	return view
end

function SignalView.set(Kit, view: any, text: string, color: Color3)
	view.Label.Text = Kit.track(text, Kit.Hair)
	view.Label.TextColor3 = color
	view.Diamond.BackgroundColor3 = color
end

function SignalView.setDetail(view: any, text: string)
	if view.Detail.Text ~= text then
		view.Detail.Text = text
	end
end

return SignalView
