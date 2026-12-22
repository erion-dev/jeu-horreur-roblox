--[[
	Mode spectateur (en cage ou sorti) : une carte d'encre en bas au centre.

	  T U   R E G A R D E S   ·   1 / 2
	  [Q]   Léa   (EN CACHETTE)   [R]
	  [E] Revenir à toi   ·   souris : tourner la caméra

	Quand on a choisi sa propre vue, la carte ne garde que [E] Regarder tes coéquipiers.
	Chaque rappel est aussi un bouton (téléphone, souris) : rappel du Kit et, par-dessus,
	un bouton invisible « Bouton » (comme NoteView).

	build(Kit, parent) ; set(Kit, view, infos) ; setKeys(Kit, view, genre)
	(« Clavier », « Manette » ou « Tactile »). Aucun require ni service.
]]

local SpectateView = {}

export type Info = {
	Watching: boolean, -- on regarde un coéquipier (sinon : sa propre vue)
	Name: string?, -- nom affiché du coéquipier regardé
	State: string?, -- « Libre », « Cache », « Emporte » (puis « Prisonnier » ou « Sorti »)
	Index: number?, -- rang du coéquipier regardé
	Count: number?, -- nombre de coéquipiers à regarder
}

local function action(Kit, parent: Instance, order: number, key: string, label: string): any
	local holder = Kit.make("Frame", {
		Name = "Action" .. order,
		LayoutOrder = order,
		AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.fromOffset(0, 0),
		BackgroundTransparency = 1,
	}, parent)
	local hint = Kit.hint(key, label, holder)
	local text = hint:FindFirstChild("Action")
	if text and label == "" then
		text.Visible = false -- touche seule (‹ ›)
	end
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

function SpectateView.build(Kit, parent: Instance?)
	local C, F = Kit.Colors, Kit.Fonts
	local gui = Kit.screen("Spectateur", 5, parent, true)
	gui.Enabled = false
	local view = { Gui = gui } :: any

	-- Sous les notes de MessagesView (bas à -124) et au-dessus de la jauge du HUD.
	local card = Kit.make("Frame", {
		Name = "Carte",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -24),
		AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.fromOffset(0, 0),
		BackgroundColor3 = C.Encre,
		BackgroundTransparency = 0.3,
		BorderSizePixel = 0,
	}, gui)
	Kit.inkFade(card, 0.14)
	Kit.make("UIPadding", {
		PaddingLeft = UDim.new(0, 70),
		PaddingRight = UDim.new(0, 70),
		PaddingTop = UDim.new(0, 10),
		PaddingBottom = UDim.new(0, 10),
	}, card)
	Kit.list(card, false, 6, { HorizontalAlignment = Enum.HorizontalAlignment.Center })
	view.Card = card

	view.Top = Kit.label({
		Name = "Haut",
		LayoutOrder = 1,
		FontFace = F.Gras,
		TextSize = 11,
		TextColor3 = C.Laiton,
	}, card)

	local row = Kit.make("Frame", {
		Name = "Ligne",
		LayoutOrder = 2,
		AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.fromOffset(0, 0),
		BackgroundTransparency = 1,
	}, card)
	Kit.list(row, true, 16, { VerticalAlignment = Enum.VerticalAlignment.Center })
	view.Row = row
	view.Prev = action(Kit, row, 1, "Q", "")
	view.Name = Kit.label({
		Name = "Nom",
		LayoutOrder = 2,
		FontFace = F.Note,
		TextSize = 24,
		TextColor3 = C.Os,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, row)
	Kit.make("UISizeConstraint", { MaxSize = Vector2.new(260, 40) }, view.Name)
	local chip = Kit.chip("LIBRE", C.OsPale, row)
	chip.Name = "Etat"
	chip.LayoutOrder = 3
	view.State = chip
	view.Next = action(Kit, row, 4, "R", "")

	local foot = Kit.make("Frame", {
		Name = "Pied",
		LayoutOrder = 3,
		AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.fromOffset(0, 0),
		BackgroundTransparency = 1,
	}, card)
	Kit.list(foot, true, 14, { VerticalAlignment = Enum.VerticalAlignment.Center })
	view.Toggle = action(Kit, foot, 1, "V", "Revenir à toi")
	view.Help = Kit.label({
		Name = "Aide",
		LayoutOrder = 2,
		FontFace = F.Normal,
		TextSize = 12,
		TextColor3 = C.OsPale,
		TextTransparency = 0.2,
	}, foot)
	view.Kind = "Clavier"
	return view
end

local STATES = {
	Libre = { "LIBRE", "OsPale" },
	Cache = { "EN CACHETTE", "Souffle" },
	Emporte = { "SUR SON ÉPAULE", "Sang" },
	Prisonnier = { "EN CAGE", "SangVif" },
	Sorti = { "DEHORS", "Laiton" },
}

local HELP = {
	Clavier = "souris : tourner la caméra",
	Manette = "stick droit : tourner la caméra",
	Tactile = "glisse le doigt : tourner la caméra",
}

function SpectateView.set(Kit, view: any, info: Info)
	local C = Kit.Colors
	local watching = info.Watching and info.Name ~= nil
	view.Top.Visible = watching
	view.Row.Visible = watching
	view.Help.Visible = watching
	local label = view.Toggle.Label
	if label then
		label.Text = if watching then "Revenir à toi" else "Regarder tes coéquipiers"
	end
	if not watching then
		return
	end
	local count = info.Count or 1
	view.Top.Text = Kit.track(`TU REGARDES  ·  {info.Index or 1} / {count}`)
	view.Name.Text = info.Name :: string
	local state = STATES[info.State or "Libre"] or STATES.Libre
	Kit.setChip(view.State, state[1], C[state[2]])
	view.Prev.Frame.Visible = count > 1
	view.Next.Frame.Visible = count > 1
	view.Help.Text = HELP[view.Kind] or HELP.Clavier
end

-- Au clavier : Q, R, V ; à la manette : LB, RB, Y ; au téléphone : des flèches et une croix
-- (ou » pour se mettre à regarder).
function SpectateView.setKeys(Kit, view: any, kind: string)
	view.Kind = kind
	local watching = view.Row.Visible
	local keys = if kind == "Tactile"
		then { "‹", "›", if watching then "×" else "»" }
		elseif kind == "Manette" then { "LB", "RB", "Y" }
		else { "Q", "R", "V" }
	for i, a in { view.Prev, view.Next, view.Toggle } do
		local letter = a.Key and a.Key:FindFirstChild("Lettre")
		if letter then
			letter.Text = if kind == "Tactile" then keys[i] else Kit.track(keys[i], Kit.Hair)
		end
	end
	if view.Help.Visible then
		view.Help.Text = HELP[kind] or HELP.Clavier
	end
end

return SpectateView
