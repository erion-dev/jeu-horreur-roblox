--[[
	Bulletin de la nuit (BulletinController) : une feuille de carnet scolaire en deux colonnes,
	dans le style des pages de l'internat (Ui/NoteView).
	  à gauche : les notes sur 20 (ou le dossier de l'élève), le cachet rouge de la mention,
	  l'appréciation tapée à la machine et sa signature ;
	  à droite : les bons points gagnés, la barre vers le grade suivant, les défis du jour ;
	  en bas : [Q] / [R] change la couleur de l'ampoule, [E] ferme (chaque rappel est aussi un
	  bouton).

	build(Kit, parent) ; set(Kit, view, données) (type Sheet) ; setProgress(view, 0..1) ;
	setLamp(Kit, view, nom, couleur, plusieurs) ; setKeys(Kit, view, tactile, manette) ;
	setFit(view, échelle). Aucun require ni service.
]]

local BulletinView = {}

export type Sheet = {
	Repere: string,
	Titre: string,
	Lignes: { { any } }, -- { intitulé, valeur }
	Cachet: string?,
	Texte: string,
	Signature: string?,
	Conseil: string?, -- sous les défis
	Gain: string?, -- « + 96 bons points »
	Detail: string?,
	Grade: string,
	Suivant: string?,
	Compte: string,
	Avance: number,
	Defis: { { Texte: string, Fait: number, But: number } },
}

local PAPER = Color3.fromRGB(214, 202, 172)
local INK = Color3.fromRGB(34, 29, 22)
local EDGE = Color3.fromRGB(120, 104, 74)
local RED = Color3.fromRGB(150, 30, 28)
local GREEN = Color3.fromRGB(74, 104, 58)
local WIDTH = 800
local COLUMN = 336

-- Rappel de touche cliquable (comme Ui/NoteView).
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
	return {
		Frame = holder,
		Button = button,
		Key = hint:FindFirstChild("Touche"),
		Label = hint:FindFirstChild("Action"),
	}
end

function BulletinView.build(Kit, parent: Instance?)
	local C, F = Kit.Colors, Kit.Fonts
	local gui = Kit.screen("Bulletin", 8, parent, true)
	gui.Enabled = false
	local view = { Gui = gui, Rows = {}, Challenges = {} } :: any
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
		Rotation = 0.6,
		BackgroundColor3 = PAPER,
		BorderSizePixel = 0,
	}, gui)
	Kit.stroke(page, EDGE, 0.5)
	view.Fit = Kit.make("UIScale", { Name = "Ajuste" }, page)
	view.Page = page
	Kit.make("Frame", {
		Name = "Marge",
		Position = UDim2.fromOffset(34, 0),
		Size = UDim2.new(0, 2, 1, 0),
		BackgroundColor3 = C.Sang,
		BackgroundTransparency = 0.25,
		BorderSizePixel = 0,
	}, page)
	Kit.make("Frame", {
		Name = "Pli",
		Position = UDim2.fromOffset(WIDTH / 2 + 10, 26),
		Size = UDim2.new(0, 1, 1, -52),
		BackgroundColor3 = INK,
		BackgroundTransparency = 0.75,
		BorderSizePixel = 0,
	}, page)
	local columns = Kit.make("Frame", {
		Name = "Colonnes",
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromOffset(WIDTH, 0),
		BackgroundTransparency = 1,
	}, page)
	Kit.make("UIPadding", {
		PaddingLeft = UDim.new(0, 52),
		PaddingRight = UDim.new(0, 26),
		PaddingTop = UDim.new(0, 26),
		PaddingBottom = UDim.new(0, 28),
	}, columns)
	Kit.list(columns, true, 46)
	local function column(name: string, order: number): any
		local f = Kit.make("Frame", {
			Name = name,
			LayoutOrder = order,
			AutomaticSize = Enum.AutomaticSize.Y,
			Size = UDim2.fromOffset(COLUMN, 0),
			BackgroundTransparency = 1,
		}, columns)
		Kit.list(f, false, 9)
		return f
	end
	local left, right = column("Notes", 1), column("Points", 2)
	local function text(parentFrame: Instance, name: string, order: number, props: { [string]: any }): any
		local base = {
			Name = name,
			LayoutOrder = order,
			FontFace = F.Note,
			TextSize = 15,
			TextColor3 = INK,
			TextWrapped = true,
			AutomaticSize = Enum.AutomaticSize.Y,
			Size = UDim2.fromOffset(COLUMN, 0),
		}
		for k, v in props do
			base[k] = v
		end
		return Kit.label(base, parentFrame)
	end
	-- Ligne « intitulé ........ valeur » : → cadre, intitulé, valeur
	local function row(parentFrame: Instance, name: string, order: number, height: number): (any, any, any)
		local f = Kit.make("Frame", {
			Name = name,
			LayoutOrder = order,
			Size = UDim2.fromOffset(COLUMN, height),
			BackgroundTransparency = 1,
		}, parentFrame)
		Kit.make("Frame", {
			Name = "Filet",
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.fromScale(0, 1),
			Size = UDim2.new(1, 0, 0, 1),
			BackgroundColor3 = INK,
			BackgroundTransparency = 0.8,
			BorderSizePixel = 0,
		}, f)
		local label = Kit.label({
			Name = "Intitule",
			Size = UDim2.new(1, -90, 1, 0),
			FontFace = F.Note,
			TextSize = 15,
			TextColor3 = INK,
		}, f)
		local value = Kit.label({
			Name = "Valeur",
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(1, 0),
			Size = UDim2.new(0, 200, 1, 0),
			FontFace = F.Note,
			TextSize = 16,
			TextColor3 = INK,
			TextXAlignment = Enum.TextXAlignment.Right,
		}, f)
		return f, label, value
	end

	view.Ref = text(left, "Repere", 1, { FontFace = F.Gras, TextSize = 11, TextTransparency = 0.45 })
	view.Title = text(left, "Titre", 2, { TextSize = 23 })
	for i = 1, 5 do
		local f, label, value = row(left, "Ligne" .. i, 2 + i, 25)
		view.Rows[i] = { Frame = f, Label = label, Value = value }
	end
	view.Body = text(left, "Appreciation", 20, { LineHeight = 1.25 })
	view.Sign = text(left, "Signature", 21, {
		TextTransparency = 0.2,
		TextXAlignment = Enum.TextXAlignment.Right,
		TextYAlignment = Enum.TextYAlignment.Bottom,
		AutomaticSize = Enum.AutomaticSize.None,
		Size = UDim2.fromOffset(COLUMN, 34),
	})

	view.Gain = text(right, "Gain", 1, { TextSize = 23, TextColor3 = GREEN })
	view.Detail = text(right, "Detail", 2, { TextSize = 13, TextTransparency = 0.25 })
	local _, grade, count = row(right, "Grade", 3, 27)
	grade.TextSize, count.TextSize = 17, 14
	view.Grade, view.Count = grade, count
	local bar = Kit.make("Frame", {
		Name = "Barre",
		LayoutOrder = 4,
		Size = UDim2.fromOffset(COLUMN, 9),
		BackgroundColor3 = INK,
		BackgroundTransparency = 0.78,
		BorderSizePixel = 0,
	}, right)
	Kit.corner(bar, UDim.new(0, 3))
	view.Bar = Kit.make("Frame", {
		Name = "Avance",
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = RED,
		BorderSizePixel = 0,
	}, bar)
	Kit.corner(view.Bar, UDim.new(0, 3))
	view.Next = text(right, "Suivant", 5, { TextSize = 13, TextTransparency = 0.25 })
	text(right, "TitreDefis", 6, {
		FontFace = F.Gras,
		TextSize = 11,
		TextTransparency = 0.35,
		Text = Kit.track("DÉFIS DU JOUR"),
	})
	for i = 1, 3 do
		local f, label, value = row(right, "Defi" .. i, 6 + i, 25)
		label.Position = UDim2.fromOffset(24, 0)
		label.Size = UDim2.new(1, -74, 1, 0)
		label.TextSize = 14
		value.TextSize = 14
		local box = Kit.make("Frame", {
			Name = "Case",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0, 0.5),
			Size = UDim2.fromOffset(13, 13),
			BackgroundColor3 = GREEN,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
		}, f)
		Kit.stroke(box, INK, 0.35, 1.5)
		view.Challenges[i] = { Frame = f, Label = label, Value = value, Box = box }
	end

	view.TipTitle = text(right, "TitreConseil", 20, {
		FontFace = F.Gras,
		TextSize = 11,
		TextTransparency = 0.35,
		Text = Kit.track("POUR LA PROCHAINE NUIT"),
	})
	view.Tip = text(right, "Conseil", 21, { TextSize = 14, LineHeight = 1.2 })

	-- Cachet de la mention : encre rouge, de travers, à côté de la signature.
	local stamp = Kit.make("Frame", {
		Name = "Cachet",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0, 154, 1, -44),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 32),
		Rotation = -5,
		BackgroundTransparency = 1,
		ZIndex = 4,
	}, page)
	Kit.make("UIPadding", { PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12) }, stamp)
	Kit.stroke(stamp, RED, 0.15, 2)
	Kit.corner(stamp, UDim.new(0, 4))
	view.Stamp = stamp
	view.StampScale = Kit.make("UIScale", { Name = "Coup" }, stamp)
	view.StampText = Kit.label({
		Name = "Mention",
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.new(0, 0, 1, 0),
		FontFace = F.Gras,
		TextSize = 14,
		TextColor3 = RED,
		TextTransparency = 0.1,
		ZIndex = 4,
	}, stamp)

	local foot = Kit.make("Frame", {
		Name = "Pied",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -48),
		AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.fromOffset(0, 0),
		BackgroundTransparency = 1,
	}, gui)
	Kit.list(foot, true, 22, { VerticalAlignment = Enum.VerticalAlignment.Center })
	view.Prev = action(Kit, foot, 1, "Q", "")
	view.LampDot = Kit.make("Frame", {
		Name = "Ampoule",
		LayoutOrder = 2,
		Size = UDim2.fromOffset(16, 16),
		BorderSizePixel = 0,
	}, foot)
	Kit.corner(view.LampDot, UDim.new(0.5, 0))
	view.Lamp = Kit.label({ Name = "NomAmpoule", LayoutOrder = 3, FontFace = F.Moyen, TextSize = 13 }, foot)
	view.After = action(Kit, foot, 4, "R", "")
	view.Close = action(Kit, foot, 5, "E", "Fermer")
	return view
end

function BulletinView.set(Kit, view: any, sheet: Sheet)
	view.Ref.Text = Kit.track(sheet.Repere)
	view.Title.Text = sheet.Titre
	for i, r in view.Rows do
		local line = sheet.Lignes[i]
		r.Frame.Visible = line ~= nil
		if line then
			r.Label.Text = line[1]
			r.Value.Text = tostring(line[2])
		end
	end
	view.Body.Text = sheet.Texte
	view.Sign.Text = sheet.Signature or ""
	view.Sign.Visible = sheet.Signature ~= nil
	view.Gain.Text = sheet.Gain or "Mes bons points"
	view.Gain.TextColor3 = if sheet.Gain then GREEN else INK
	view.Detail.Text = sheet.Detail or ""
	view.Detail.Visible = sheet.Detail ~= nil
	view.Grade.Text = sheet.Grade
	view.Count.Text = sheet.Compte
	view.Next.Text = if sheet.Suivant then `Grade suivant : {sheet.Suivant}` else "Plus rien à prouver."
	BulletinView.setProgress(view, sheet.Avance)
	for i, c in view.Challenges do
		local d = sheet.Defis[i]
		c.Frame.Visible = d ~= nil
		if d then
			local done = d.Fait >= d.But
			c.Label.Text = d.Texte
			c.Label.TextTransparency = if done then 0.35 else 0
			c.Value.Text = if done then "fait" else `{d.Fait} / {d.But}`
			c.Value.TextColor3 = if done then GREEN else INK
			c.Box.BackgroundTransparency = if done then 0.1 else 1
		end
	end
	view.Tip.Text = sheet.Conseil or ""
	view.Tip.Visible = sheet.Conseil ~= nil
	view.TipTitle.Visible = sheet.Conseil ~= nil
	view.Stamp.Visible = sheet.Cachet ~= nil
	view.StampText.Text = if sheet.Cachet then Kit.track(sheet.Cachet, Kit.Hair) else ""
end

function BulletinView.setProgress(view: any, value: number)
	view.Bar.Size = UDim2.fromScale(math.clamp(value, 0, 1), 1)
end

-- L'ampoule choisie ; `several` : il y en a d'autres à essayer.
function BulletinView.setLamp(_, view: any, name: string, color: Color3, several: boolean)
	view.LampDot.BackgroundColor3 = color
	view.Lamp.Text = `Ampoule {name}`
	view.Prev.Frame.Visible = several
	view.After.Frame.Visible = several
end

function BulletinView.setKeys(Kit, view: any, touch: boolean, gamepad: boolean?)
	local keys = if touch then { "‹", "›", "×" } elseif gamepad then { "LB", "RB", "B" } else { "Q", "R", "E" }
	for i, a in { view.Prev, view.After, view.Close } do
		local letter = a.Key and a.Key:FindFirstChild("Lettre")
		if letter then
			letter.Text = if touch then keys[i] else Kit.track(keys[i], Kit.Hair)
		end
	end
end

function BulletinView.setFit(view: any, scale: number)
	view.Fit.Scale = scale
end

return BulletinView
