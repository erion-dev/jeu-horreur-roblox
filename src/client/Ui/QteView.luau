--[[
	Épreuve d'adresse (src/client/Epreuve : groupe électrogène, serrure d'une cage), sous le
	centre de l'écran :
	  son titre (« GROUPE ÉLECTROGÈNE ») et un voyant par essai à réussir (laiton une fois fait) ;
	  la consigne tapée à la machine ;
	  la jauge (fond d'encre, graduations, zone verte, aiguille d'os) ;
	  un message (« Le moteur tousse… », « Raté ! Il pétarade… ») ;
	  les touches : [E] Tirer, [RETOUR] Lâcher (manette : X, B ; téléphone : toucher le
	  panneau, bouton LÂCHER).

	build(Kit, parent, textes?) (QteView.Text par défaut) ; setGauge(Kit, view, aiguille, zone, largeur, pause) ; setHits(Kit,
	view, réussis, total) ; setMessage(Kit, view, texte, couleur) ; setInput(Kit, view, genre)
	(« Clavier », « Manette », « Tactile ») ; setShake(view, décalage) ; setVisible(view, v).
	view.Pull (le panneau entier : le toucher tire) et view.Leave (LÂCHER) sont des boutons.
	Aucun require ni service (dev/tests/ui.test.luau la construit avec Lune).
]]

local QteView = {}

QteView.Width = 360
QteView.Green = Color3.fromRGB(112, 164, 88)

-- Textes du groupe électrogène ; une autre épreuve donne les siens (mêmes clés).
QteView.Text = {
	Title = "GROUPE ÉLECTROGÈNE",
	Keys = "Tire quand l’aiguille est dans le vert.",
	Touch = "Touche quand l’aiguille est dans le vert.",
	Action = "Tirer",
	Leave = "Lâcher",
	LeaveButton = "LÂCHER",
}

function QteView.build(Kit, parent: Instance?, text: any?)
	local C, F = Kit.Colors, Kit.Fonts
	local T = text or QteView.Text
	local gui = Kit.screen("Generateur", 6, parent)
	local view = { Gui = gui, Dots = {}, InputKind = nil, HintParts = {}, Text = T } :: any

	-- Tout le panneau est un bouton : sur téléphone, le toucher tire le cordon.
	local panel = Kit.make("TextButton", {
		Name = "Panneau",
		AutoButtonColor = false,
		FontFace = F.Gras,
		Text = "",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.72),
		Size = UDim2.fromOffset(QteView.Width + 32, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = C.Encre,
		BackgroundTransparency = 0.3,
		BorderSizePixel = 0,
	}, gui)
	Kit.corner(panel, UDim.new(0, 4))
	Kit.stroke(panel, C.Laiton, 0.55, 1)
	Kit.padding(panel, 16, 12)
	Kit.list(panel, false, 9, { HorizontalAlignment = Enum.HorizontalAlignment.Center })
	view.Panel = panel
	view.Pull = panel

	-- Titre et voyants de tirage.
	local head = Kit.make("Frame", {
		Name = "Titre",
		LayoutOrder = 1,
		Size = UDim2.fromOffset(QteView.Width, 14),
		BackgroundTransparency = 1,
	}, panel)
	Kit.label({
		Name = "Nom",
		FontFace = F.Gras,
		TextSize = 11,
		TextColor3 = C.Laiton,
		Text = Kit.track(T.Title),
	}, head)
	local dots = Kit.make("Frame", {
		Name = "Tirages",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(1, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 10),
		BackgroundTransparency = 1,
	}, head)
	Kit.list(dots, true, 6, { VerticalAlignment = Enum.VerticalAlignment.Center })
	view.DotRow = dots

	view.Instruction = Kit.label({
		Name = "Consigne",
		LayoutOrder = 2,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromOffset(QteView.Width, 0),
		FontFace = F.Note,
		TextSize = 14,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Center,
		Text = T.Keys,
	}, panel)

	-- Jauge : fond, graduations, zone verte, aiguille.
	local gauge = Kit.make("Frame", {
		Name = "Jauge",
		LayoutOrder = 3,
		Size = UDim2.fromOffset(QteView.Width, 26),
		BackgroundColor3 = Color3.fromRGB(26, 24, 20),
		BackgroundTransparency = 0.1,
		BorderSizePixel = 0,
	}, panel)
	Kit.corner(gauge, UDim.new(0, 3))
	Kit.stroke(gauge, C.Laiton, 0.35, 1.5)
	view.Zone = Kit.make("Frame", {
		Name = "Zone",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0),
		Size = UDim2.fromScale(0.2, 1),
		BackgroundColor3 = QteView.Green,
		BackgroundTransparency = 0.2,
		BorderSizePixel = 0,
	}, gauge)
	Kit.corner(view.Zone, UDim.new(0, 2))
	for i = 1, 9 do
		Kit.make("Frame", {
			Name = "Graduation",
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(i / 10, 0),
			Size = UDim2.fromOffset(1, if i == 5 then 8 else 5),
			BackgroundColor3 = C.Os,
			BackgroundTransparency = 0.55,
			BorderSizePixel = 0,
			ZIndex = 2,
		}, gauge)
	end
	view.Needle = Kit.make("Frame", {
		Name = "Aiguille",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.new(0, 4, 1, 12),
		BackgroundColor3 = C.Os,
		BorderSizePixel = 0,
		ZIndex = 3,
	}, gauge)
	Kit.corner(view.Needle, UDim.new(0, 2))
	Kit.stroke(view.Needle, C.Encre, 0.2, 1)

	view.Message = Kit.label({
		Name = "Message",
		LayoutOrder = 4,
		FontFace = F.Moyen,
		TextSize = 14,
		TextColor3 = C.Laiton,
		Text = " ",
	}, panel)

	view.Hints = Kit.make("Frame", {
		Name = "Touches",
		LayoutOrder = 5,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 22),
		BackgroundTransparency = 1,
	}, panel)
	Kit.list(view.Hints, true, 18, { VerticalAlignment = Enum.VerticalAlignment.Center })
	view.Leave = Kit.make("TextButton", {
		Name = "Lacher",
		LayoutOrder = 6,
		Size = UDim2.fromOffset(96, 30),
		BackgroundColor3 = C.Encre,
		BackgroundTransparency = 0.4,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		FontFace = F.Gras,
		TextSize = 11,
		TextColor3 = C.Os,
		Text = Kit.track(T.LeaveButton, Kit.Hair),
		Visible = false,
	}, panel)
	Kit.corner(view.Leave, UDim.new(0, 3))
	Kit.stroke(view.Leave, C.Os, 0.5, 1)
	return view
end

-- Aiguille (0..1), zone verte (centre et largeur), pause : jauge assombrie, aiguille rouge.
function QteView.setGauge(Kit, view, needle: number, zone: number, width: number, paused: boolean)
	local C = Kit.Colors
	view.Needle.Position = UDim2.fromScale(math.clamp(needle, 0, 1), 0.5)
	view.Needle.BackgroundColor3 = if paused then C.SangVif else C.Os
	view.Zone.Position = UDim2.fromScale(zone, 0)
	view.Zone.Size = UDim2.fromScale(width, 1)
	view.Zone.BackgroundTransparency = if paused then 0.75 else 0.2
end

function QteView.setHits(Kit, view, hits: number, total: number)
	local C = Kit.Colors
	for i = 1, math.max(total, #view.Dots) do
		local dot = view.Dots[i]
		if not dot then
			dot = Kit.make("Frame", {
				Name = "Tirage" .. i,
				LayoutOrder = i,
				Size = UDim2.fromOffset(9, 9),
				BorderSizePixel = 0,
			}, view.DotRow)
			Kit.corner(dot)
			Kit.stroke(dot, C.Laiton, 0.2, 1)
			view.Dots[i] = dot
		end
		dot.Visible = i <= total
		dot.BackgroundColor3 = C.Laiton
		dot.BackgroundTransparency = if i <= hits then 0 else 1
	end
end

function QteView.setMessage(Kit, view, text: string, color: Color3?)
	view.Message.Text = if text ~= "" then text else " "
	view.Message.TextColor3 = color or Kit.Colors.Laiton
end

-- Touches selon l'entrée : « Clavier », « Manette » ou « Tactile ».
function QteView.setInput(Kit, view, kind: string)
	if view.InputKind == kind then
		return
	end
	view.InputKind = kind
	local T = view.Text
	for _, child in view.Hints:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	view.HintParts = {}
	local pairs = if kind == "Manette"
		then { { "X", T.Action }, { "B", T.Leave } }
		elseif kind == "Tactile" then {}
		else { { "E", T.Action }, { "RETOUR", T.Leave } }
	for i, pair in pairs do
		Kit.hint(pair[1], pair[2], view.Hints, view.HintParts).LayoutOrder = i
	end
	view.Hints.Visible = #pairs > 0
	view.Leave.Visible = kind == "Tactile"
	view.Instruction.Text = if kind == "Tactile" then T.Touch else T.Keys
end

-- Secousse du panneau après un raté (décalage horizontal en pixels).
function QteView.setShake(view, dx: number)
	view.Panel.Position = UDim2.new(0.5, math.round(dx), 0.72, 0)
end

function QteView.setVisible(view, visible: boolean)
	view.Gui.Enabled = visible
end

return QteView
