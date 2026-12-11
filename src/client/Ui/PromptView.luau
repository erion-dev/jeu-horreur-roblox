--[[
	Invite d'interaction (ProximityPrompt en style Custom), posée sur l'objet
	(maquettes Figma « UI v2 — Registre ») : un anneau avec la touche au centre, qui se
	remplit quand on maintient la touche ; à droite le nom de l'objet (petit, espacé) et
	l'action, tapée à la machine. Variante « bloquée » en rouge (« Il faut la clé »).
	build(Kit, parent) ; set(...) ; setProgress(Kit, view, 0..1). Aucun require ni service.
]]

local PromptView = {}

PromptView.Width = 300
PromptView.Height = 64
PromptView.RingSize = 44
PromptView.RingThickness = 2

function PromptView.build(Kit, parent: Instance?)
	local C, F = Kit.Colors, Kit.Fonts
	local ringCenter = PromptView.RingSize / 2
	-- Le centre de l'anneau est posé sur l'objet : on décale le panneau vers la droite.
	local gui = Kit.make("BillboardGui", {
		Name = "Invite",
		Size = UDim2.fromOffset(PromptView.Width, PromptView.Height),
		SizeOffset = Vector2.new(0.5 - ringCenter / PromptView.Width, 0),
		AlwaysOnTop = true,
		LightInfluence = 0,
		ResetOnSpawn = false,
		Active = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, nil)
	Kit.make("UIScale", { Name = "Echelle" }, gui)
	local view = { Gui = gui } :: any

	-- Tout le panneau est un bouton (toucher l'écran ou cliquer, comme les invites de Roblox).
	view.Button = Kit.make("TextButton", {
		Name = "Bouton",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
		Selectable = false,
	}, gui)
	local pop = Kit.make("Frame", {
		Name = "Contenu",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
	}, view.Button)
	view.Pop = Kit.make("UIScale", { Name = "Pop" }, pop)
	view.Parts = {}

	-- Fond : encre à gauche qui s'efface vers la droite.
	view.Back = Kit.make("Frame", {
		Name = "Fond",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.new(0, 230, 0, PromptView.RingSize + 8),
		BackgroundColor3 = C.Encre,
		BackgroundTransparency = 0.3,
		BorderSizePixel = 0,
	}, pop)
	Kit.corner(view.Back)
	Kit.make("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(0.5, 0.2),
			NumberSequenceKeypoint.new(0.85, 0.85),
			NumberSequenceKeypoint.new(1, 1),
		}),
	}, view.Back)
	Kit.part(view.Parts, view.Back, "BackgroundTransparency")

	local ring = Kit.ring(PromptView.RingSize, PromptView.RingThickness, pop)
	ring.Frame.AnchorPoint = Vector2.new(0, 0.5)
	ring.Frame.Position = UDim2.new(0, 4, 0.5, 0)
	view.Ring = ring
	Kit.part(view.Parts, ring.Track, "Transparency")
	Kit.part(view.Parts, ring.Track.Parent :: Instance, "BackgroundTransparency")

	view.Key = Kit.label({
		Name = "Touche",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		AutomaticSize = Enum.AutomaticSize.None,
		Size = UDim2.fromScale(1, 1),
		FontFace = F.Gras,
		TextSize = 15,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 3,
	}, ring.Frame)
	Kit.part(view.Parts, view.Key, "TextTransparency")
	view.KeyImage = Kit.make("ImageLabel", {
		Name = "ToucheManette",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(24, 24),
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 3,
	}, ring.Frame)
	Kit.part(view.Parts, view.KeyImage, "ImageTransparency")
	-- Sur écran tactile : un point plein, « touche ici ».
	view.Tap = Kit.make("Frame", {
		Name = "Toucher",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(10, 10),
		BackgroundColor3 = C.Os,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 3,
	}, ring.Frame)
	Kit.corner(view.Tap)
	Kit.part(view.Parts, view.Tap, "BackgroundTransparency")

	local texts = Kit.make("Frame", {
		Name = "Textes",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, PromptView.RingSize + 16, 0.5, 0),
		AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.fromOffset(0, 0),
		BackgroundTransparency = 1,
	}, pop)
	Kit.list(texts, false, 1)
	view.Object = Kit.label({
		Name = "Objet",
		LayoutOrder = 1,
		FontFace = F.Gras,
		TextSize = 10,
		TextTransparency = 0.45,
	}, texts)
	Kit.part(view.Parts, view.Object, "TextTransparency")
	view.Action = Kit.label({
		Name = "Action",
		LayoutOrder = 2,
		FontFace = F.Note,
		TextSize = 18,
		TextStrokeColor3 = C.Encre,
		TextStrokeTransparency = 0.7,
	}, texts)
	Kit.part(view.Parts, view.Action, "TextTransparency")
	Kit.part(view.Parts, view.Action, "TextStrokeTransparency")

	gui.Parent = parent
	return view
end

--[[
	keyText : « E » au clavier ; keyImage : image de la touche de manette ; touch : écran
	tactile. blocked : l'action est impossible pour l'instant (rouge).
]]
function PromptView.set(
	Kit,
	view,
	objectText: string,
	actionText: string,
	keyText: string,
	keyImage: string?,
	touch: boolean,
	blocked: boolean
)
	local C = Kit.Colors
	view.Object.Text = if objectText ~= "" then Kit.track(string.upper(objectText)) else ""
	view.Object.Visible = objectText ~= ""
	view.Action.Text = actionText
	view.Action.TextColor3 = if blocked then C.SangVif else C.Os
	view.Key.Text = keyText
	view.Key.Visible = not touch and not keyImage
	view.KeyImage.Image = keyImage or ""
	view.KeyImage.Visible = not touch and keyImage ~= nil
	view.Tap.Visible = touch
	view.Key.TextColor3 = if blocked then C.SangVif else C.Os
	Kit.setRingColor(view.Ring, if blocked then C.SangVif else C.Os, if blocked then C.Sang else C.Os)
end

function PromptView.setProgress(Kit, view, value: number)
	Kit.setRing(view.Ring, value)
end

return PromptView
