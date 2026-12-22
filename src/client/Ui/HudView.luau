--[[
	HUD du joueur (maquettes Figma « UI v2 — Registre ») :
	  - le point de visée, qui devient un petit cercle devant un objet utilisable ;
	  - en bas au centre, « le corps » : la jauge (endurance, ou souffle dans une
	    cachette), le bruit (5 barres) et le rappel des touches ;
	  - en bas à gauche, la pile de la lampe torche (petite pile qui se vide).
	build(Kit, parent) construit l'écran ; les fonctions set* le mettent à jour.
	Aucun require ni service (dev/tests/ui.test.luau le construit avec Lune).
]]

local HudView = {}

HudView.GaugeWidth = 200
HudView.NoiseBottom = 24 -- bas de l'écran -> bas des barres de bruit
HudView.GaugeBottom = 50 -- bas de l'écran -> trait de la jauge
HudView.HintsLow = 60 -- rappel des touches quand la jauge est cachée...
HudView.HintsHigh = 84 -- ...et quand elle est visible
local BAR_HEIGHTS = { 5, 8, 11, 14, 17 }

function HudView.build(Kit, parent: Instance?)
	local C, F = Kit.Colors, Kit.Fonts
	local gui = Kit.screen("HUD", 0, parent)
	local view = { Gui = gui } :: any

	-- Point de visée : un point de 4 px ; un cercle de 16 px apparaît autour devant une invite.
	local aim = Kit.make("Frame", {
		Name = "Visee",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(16, 16),
		BackgroundTransparency = 1,
	}, gui)
	view.Aim = aim
	view.Dot = Kit.make("Frame", {
		Name = "Point",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(4, 4),
		BackgroundColor3 = C.Os,
		BackgroundTransparency = 0.4,
		BorderSizePixel = 0,
	}, aim)
	Kit.corner(view.Dot)
	view.Target = Kit.make("Frame", {
		Name = "Cible",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(10, 10),
		BackgroundTransparency = 1,
	}, aim)
	Kit.corner(view.Target)
	view.TargetStroke = Kit.stroke(view.Target, C.Os, 1, 1.5)

	-- Jauge : nom à gauche, état à droite, trait de 3 px, repère du seuil de récupération.
	local gauge = Kit.make("Frame", {
		Name = "Jauge",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -HudView.GaugeBottom),
		Size = UDim2.fromOffset(HudView.GaugeWidth, 20),
		BackgroundTransparency = 1,
	}, gui)
	view.Gauge = gauge
	view.GaugeName = Kit.label({
		Name = "Nom",
		AutomaticSize = Enum.AutomaticSize.None,
		Size = UDim2.fromOffset(110, 12),
		FontFace = F.Gras,
		TextSize = 10,
		TextTransparency = 0.4,
		Text = Kit.track("ENDURANCE"),
	}, gauge)
	view.GaugeState = Kit.label({
		Name = "Etat",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.None,
		Size = UDim2.fromOffset(150, 12),
		FontFace = F.Gras,
		TextSize = 10,
		TextColor3 = C.Sang,
		TextXAlignment = Enum.TextXAlignment.Right,
	}, gauge)
	view.GaugeTrack = Kit.make("Frame", {
		Name = "Fond",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, 3),
		BackgroundColor3 = C.Encre,
		BackgroundTransparency = 0.4,
		BorderSizePixel = 0,
	}, gauge)
	Kit.corner(view.GaugeTrack)
	view.GaugeFill = Kit.make("Frame", {
		Name = "Remplissage",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = C.Os,
		BorderSizePixel = 0,
	}, view.GaugeTrack)
	Kit.corner(view.GaugeFill)
	view.GaugeTick = Kit.make("Frame", {
		Name = "Seuil",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.3, 0.5),
		Size = UDim2.fromOffset(1, 7),
		BackgroundColor3 = C.Os,
		BackgroundTransparency = 0.45,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 2,
	}, view.GaugeTrack)

	-- Bruit : 5 barres de plus en plus hautes, puis le nom du niveau.
	local noise = Kit.make("Frame", {
		Name = "Bruit",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -HudView.NoiseBottom),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 17),
		BackgroundTransparency = 1,
	}, gui)
	Kit.list(noise, true, 8, { VerticalAlignment = Enum.VerticalAlignment.Bottom })
	view.Noise = noise
	local bars = Kit.make("Frame", {
		Name = "Barres",
		LayoutOrder = 1,
		Size = UDim2.fromOffset(#BAR_HEIGHTS * 6 - 3, 17),
		BackgroundTransparency = 1,
	}, noise)
	view.Bars = {}
	for i, height in BAR_HEIGHTS do
		local bar = Kit.make("Frame", {
			Name = "Barre" .. i,
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.new(0, (i - 1) * 6, 1, 0),
			Size = UDim2.fromOffset(3, height),
			BackgroundColor3 = C.Os,
			BackgroundTransparency = 0.82,
			BorderSizePixel = 0,
		}, bars)
		Kit.corner(bar, UDim.new(0, 1))
		view.Bars[i] = bar
	end
	view.NoiseLabel = Kit.label({
		Name = "Niveau",
		LayoutOrder = 2,
		FontFace = F.Gras,
		TextSize = 10,
		TextTransparency = 0.4,
		Text = Kit.track("SILENCE"),
	}, noise)

	-- Pile de la lampe : « LAMPE », une petite pile qui se vide, et l'état (VIDE, FAIBLE).
	local battery = Kit.make("Frame", {
		Name = "Pile",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 24, 1, -HudView.NoiseBottom),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 14),
		BackgroundTransparency = 1,
	}, gui)
	Kit.list(battery, true, 7, { VerticalAlignment = Enum.VerticalAlignment.Center })
	view.Battery = battery
	view.BatteryName = Kit.label({
		Name = "Nom",
		LayoutOrder = 1,
		FontFace = F.Gras,
		TextSize = 10,
		TextTransparency = 0.4,
		Text = Kit.track("LAMPE"),
	}, battery)
	local body = Kit.make("Frame", {
		Name = "Corps",
		LayoutOrder = 2,
		Size = UDim2.fromOffset(26, 11),
		BackgroundTransparency = 1,
	}, battery)
	view.BatteryStroke = Kit.stroke(body, C.Os, 0.4, 1)
	Kit.corner(body, UDim.new(0, 2))
	view.BatteryTip = Kit.make("Frame", {
		Name = "Borne",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(1, 1, 0.5, 0),
		Size = UDim2.fromOffset(2, 5),
		BackgroundColor3 = C.Os,
		BackgroundTransparency = 0.4,
		BorderSizePixel = 0,
	}, body)
	view.BatteryFill = Kit.make("Frame", {
		Name = "Charge",
		Position = UDim2.fromOffset(2, 2),
		Size = UDim2.new(1, -4, 1, -4),
		BackgroundColor3 = C.Os,
		BackgroundTransparency = 0.2,
		BorderSizePixel = 0,
	}, body)
	view.BatteryState = Kit.label({
		Name = "Etat",
		LayoutOrder = 3,
		FontFace = F.Gras,
		TextSize = 10,
		TextColor3 = C.Sang,
		Text = "",
	}, battery)

	-- Rappel des touches (rempli par setHints).
	view.Hints = Kit.make("Frame", {
		Name = "Touches",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -HudView.HintsHigh),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 22),
		BackgroundTransparency = 1,
	}, gui)
	Kit.list(view.Hints, true, 18, { VerticalAlignment = Enum.VerticalAlignment.Center })
	view.HintParts = {}
	view.HintsKey = nil

	-- Alerte de cachette : « RETIENS TON SOUFFLE », sous les fentes du casier. La moitié
	-- de la largeur au plus (les boutons tactiles sont à droite) : le texte rétrécit au besoin.
	view.Warning = Kit.label({
		Name = "AlerteCachette",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.71),
		AutomaticSize = Enum.AutomaticSize.None,
		Size = UDim2.new(0.5, 0, 0, 36),
		FontFace = F.Titre,
		TextSize = 28,
		TextScaled = true,
		TextColor3 = C.SangVif,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextTransparency = 1,
		TextStrokeColor3 = C.Encre,
		TextStrokeTransparency = 1,
	}, gui)
	Kit.make("UITextSizeConstraint", { MaxTextSize = 28, MinTextSize = 14 }, view.Warning)
	return view
end

function HudView.setWarning(Kit, view, text: string, alpha: number)
	view.Warning.Visible = text ~= "" and alpha > 0.01
	view.Warning.Text = if text ~= "" then Kit.track(text) else ""
	view.Warning.TextTransparency = 1 - alpha
	view.Warning.TextStrokeTransparency = 1 - 0.5 * alpha
end

-- Devant une invite (t = 1), le cercle autour du point apparaît.
function HudView.setTarget(view, t: number, visible: boolean)
	view.Aim.Visible = visible
	view.Dot.BackgroundTransparency = 0.4 - 0.2 * t
	view.Target.Size = UDim2.fromOffset(10 + 6 * t, 10 + 6 * t)
	view.TargetStroke.Transparency = 1 - 0.7 * t
end

--[[
	Jauge : name (« ENDURANCE », « SOUFFLE »), ratio 0..1, couleur du trait, état à droite
	(« À BOUT DE SOUFFLE »…) et sa couleur, seuil (0..1 ou nil), alpha (0 = cachée).
]]
function HudView.setGauge(
	Kit,
	view,
	name: string,
	ratio: number,
	color: Color3,
	state: string,
	stateColor: Color3,
	tick: number?,
	alpha: number
)
	local a = math.clamp(alpha, 0, 1)
	view.Gauge.Visible = a > 0.01
	view.GaugeName.Text = Kit.track(name)
	view.GaugeName.TextColor3 = if name == "SOUFFLE" then Kit.Colors.Souffle else Kit.Colors.Os
	view.GaugeName.TextTransparency = 1 - 0.6 * a
	view.GaugeState.Text = if state ~= "" then Kit.track(state) else ""
	view.GaugeState.TextColor3 = stateColor
	view.GaugeState.TextTransparency = 1 - a
	view.GaugeTrack.BackgroundTransparency = 1 - 0.6 * a
	view.GaugeFill.Size = UDim2.fromScale(math.clamp(ratio, 0, 1), 1)
	view.GaugeFill.BackgroundColor3 = color
	view.GaugeFill.BackgroundTransparency = 1 - a
	view.GaugeTick.Visible = tick ~= nil
	if tick then
		view.GaugeTick.Position = UDim2.fromScale(tick, 0.5)
		view.GaugeTick.BackgroundTransparency = 1 - 0.55 * a
	end
end

-- Bruit : lit barres allumées (0 à 5), nom du niveau, rouge quand on fait trop de bruit.
function HudView.setNoise(Kit, view, lit: number, label: string, red: boolean, alpha: number)
	local C = Kit.Colors
	view.Noise.Visible = alpha > 0.01
	for i, bar in view.Bars do
		bar.BackgroundColor3 = if red and i <= lit then C.Sang else C.Os
		bar.BackgroundTransparency = 1 - (if i <= lit then 0.9 else 0.18) * alpha
	end
	view.NoiseLabel.Text = Kit.track(label)
	view.NoiseLabel.TextColor3 = if red then C.Sang else C.Os
	view.NoiseLabel.TextTransparency = 1 - (if red then 1 else 0.6) * alpha
end

-- Pile de la lampe : ratio 0..1, lampe allumée ou non, alpha (0 = cachée).
function HudView.setBattery(Kit, view, ratio: number, lit: boolean, alpha: number)
	local C = Kit.Colors
	local r = math.clamp(ratio, 0, 1)
	local low = r < 0.2
	local a = math.clamp(alpha, 0, 1) * (if lit or low then 1 else 0.6)
	view.Battery.Visible = a > 0.01
	view.BatteryName.TextTransparency = 1 - 0.6 * a
	view.BatteryStroke.Transparency = 1 - 0.6 * a
	view.BatteryTip.BackgroundTransparency = 1 - 0.6 * a
	view.BatteryFill.Size = UDim2.new(r, -4 * r, 1, -4)
	view.BatteryFill.BackgroundColor3 = if low then C.Sang else C.Os
	view.BatteryFill.BackgroundTransparency = if r <= 0 then 1 else 1 - 0.8 * a
	local state = if r <= 0 then "VIDE" elseif low then "FAIBLE" else ""
	view.BatteryState.Text = if state ~= "" then Kit.track(state) else ""
	view.BatteryState.TextTransparency = 1 - a
end

-- Rappel des touches : pairs = { { "MAJ", "Courir" }, ... } ; key évite de tout refaire.
function HudView.setHints(Kit, view, key: string, pairs: { { string } })
	if view.HintsKey == key then
		return
	end
	view.HintsKey = key
	for _, child in view.Hints:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	view.HintParts = {}
	view.HintsAlpha = nil
	for i, pair in pairs do
		local hint = Kit.hint(pair[1], pair[2], view.Hints, view.HintParts)
		hint.LayoutOrder = i
	end
end

-- Opacité du rappel des touches et hauteur (plus bas quand la jauge est cachée).
function HudView.setHintsAlpha(Kit, view, alpha: number, gaugeAlpha: number)
	if view.HintsAlpha ~= alpha then
		view.HintsAlpha = alpha
		Kit.fade(view.HintParts, alpha)
	end
	view.Hints.Visible = alpha > 0.01 and #view.HintParts > 0
	local y = HudView.HintsLow + (HudView.HintsHigh - HudView.HintsLow) * math.clamp(gaugeAlpha, 0, 1)
	view.Hints.Position = UDim2.new(0.5, 0, 1, -math.round(y))
end

return HudView
