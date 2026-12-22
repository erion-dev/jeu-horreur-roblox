--[[
	Boutique de l'internat, « l'économat » (style « Registre de l'internat ») :
	  - un bouton « ÉCONOMAT » en haut au centre (sous le bandeau d'état quand il est là),
	    avec la touche [B] ;
	  - la fenêtre du comptoir : page d'encre à marge rouge, « ÉCONOMAT », les rayons en
	    onglets ([Q] ÉVASION · DISCRÉTION · OUTILS [R], avec le nombre d'objets qu'on y a), une
	    ligne par fourniture du rayon (icône du produit, ou l'objet en 3D, nom, description,
	    « TU EN AS 2 » ou pourquoi on ne peut pas s'en servir maintenant, bouton du prix en
	    Robux, bouton UTILISER), et en bas l'invitation des amis (parrainage), « Ajouter aux
	    favoris » et la demande d'un pouce vers le haut (jamais récompensé) ;
	  - les effets en cours sous le bouton du haut (« CHAUSSONS · 42 S », « MÉDAILLE AU COU ») ;
	  - la carte « SECONDE CHANCE » au centre quand tout le monde est attrapé : compte à
	    rebours dans un anneau, [1] OUVRIR TOUTES LES CAGES (trousseau), [2] M'ÉVADER SEUL
	    (passe-partout), avec le prix ou « TU EN AS 1 ».

	build(Kit, parent) ; setChip(Kit, view, visible, haut, touche) ; setOpen(view, ouvert) ;
	setKeys(Kit, view, touche) ; setShelves(Kit, view, rayons, choisi, précédent, suivant) ;
	setRows(Kit, view, lignes, makeModel) (seulement les lignes données sont montrées) ;
	setFooter(Kit, view, inviter, favori, texte) ; setEffects(Kit, view, effets, haut) ;
	setSursis(Kit, view, données ou nil).
	Les boutons (TextButton) sont dans view.Chip, view.Close, view.Invite, view.Favorite,
	view.Tabs[rayon], view.Rows[clé].Buy / .Use et view.Options[clé] : le contrôleur les branche.
	Aucun require ni service (dev/tests/ui.test.luau la construit avec Lune).
]]

local ShopView = {}

ShopView.Width = 660
ShopView.Height = 446
ShopView.RowHeight = 58
ShopView.Margin = 64 -- bord gauche -> texte (la marge rouge est à 46)
ShopView.PerShelf = 3 -- lignes d'un rayon (au plus)
ShopView.TabsTop = 92

export type Row = {
	Cle: string,
	Nom: string,
	Description: string,
	Icone: string?, -- image du produit (rbxassetid://…) ; sinon l'objet en 3D
	Prix: number?, -- nil : pas encore en vente
	Stock: number,
	Usable: boolean,
	Why: string?,
}
export type Option = { Cle: string, Titre: string, Prix: number?, Stock: number, Key: string }
export type Shelf = { Cle: string, Nom: string, Stock: number } -- Stock : objets qu'on y a
export type Effect = { Cle: string, Texte: string, Reste: number? } -- Reste : secondes

-- Orientation de la caméra (sans CFrame.lookAt, qui diffère dans Lune).
local function lookAt(from: Vector3, to: Vector3): CFrame
	local back = (from - to).Unit
	local right = Vector3.new(0, 1, 0):Cross(back).Unit
	local up = back:Cross(right)
	return CFrame.fromMatrix(from, right, up, back)
end

local function bounds(model: Instance): (Vector3, number)
	local lo, hi = Vector3.new(math.huge, math.huge, math.huge), Vector3.new(-math.huge, -math.huge, -math.huge)
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") and part.Transparency < 1 then
			local p, h = part.CFrame.Position, part.Size / 2
			local r = h.Magnitude
			lo = Vector3.new(math.min(lo.X, p.X - r), math.min(lo.Y, p.Y - r), math.min(lo.Z, p.Z - r))
			hi = Vector3.new(math.max(hi.X, p.X + r), math.max(hi.Y, p.Y + r), math.max(hi.Z, p.Z + r))
		end
	end
	if lo.X == math.huge then
		return Vector3.zero, 1
	end
	local size = hi - lo
	return (lo + hi) / 2, math.max(size.X, size.Y, size.Z) * 0.5
end

local function price(n: number): string
	return `{n} R$`
end

-- Bouton plat : cadre cliquable (TextButton sans texte) et son étiquette.
local function button(Kit, name: string, size: Vector2, color: Color3, filled: boolean, parent: Instance?)
	local C, F = Kit.Colors, Kit.Fonts
	local b = Kit.make("TextButton", {
		Name = name,
		Size = UDim2.fromOffset(size.X, size.Y),
		BackgroundColor3 = if filled then color else C.Encre,
		BackgroundTransparency = if filled then 0.05 else 0.35,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		FontFace = Kit.Fonts.Gras,
		Text = "",
	}, nil)
	Kit.corner(b, UDim.new(0, 4))
	Kit.stroke(b, color, if filled then 0.4 else 0.25, 1)
	Kit.list(b, true, 6, {
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Center,
	})
	local label = Kit.label({
		Name = "Texte",
		LayoutOrder = 2,
		FontFace = F.Gras,
		TextSize = 12,
		TextColor3 = if filled then C.Encre else color,
		Text = "",
	}, b)
	b.Parent = parent
	return b, label
end

local function setButton(Kit, b: TextButton, text: string, color: Color3, filled: boolean)
	local C = Kit.Colors
	local label = b:FindFirstChild("Texte") :: TextLabel
	label.Text = Kit.track(text, Kit.Hair)
	label.TextColor3 = if filled then C.Encre else color
	b.BackgroundColor3 = if filled then color else C.Encre
	b.BackgroundTransparency = if filled then 0.05 else 0.35
	local stroke = b:FindFirstChildOfClass("UIStroke")
	if stroke then
		stroke.Color = color
	end
end

function ShopView.build(Kit, parent: Instance?)
	local C, F = Kit.Colors, Kit.Fonts
	local gui = Kit.screen("Boutique", 9, parent, false)
	local pgui = Kit.screen("Comptoir", 9, parent, true) -- tout l'écran : la fenêtre tient sur téléphone
	local view = { Gui = gui, PanelGui = pgui, Rows = {}, Options = {} } :: any

	-- Bouton du haut ----------------------------------------------------------------
	local chip = Kit.make("TextButton", {
		Name = "Economat",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 8),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 28),
		BackgroundColor3 = C.Encre,
		BackgroundTransparency = 0.3,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		FontFace = Kit.Fonts.Gras,
		Text = "",
		Visible = false,
	}, gui)
	Kit.corner(chip, UDim.new(0, 4))
	Kit.stroke(chip, C.Laiton, 0.35, 1)
	Kit.padding(chip, 8, 0)
	Kit.list(chip, true, 7, { VerticalAlignment = Enum.VerticalAlignment.Center })
	view.ChipKey = Kit.keycap("B", chip)
	view.ChipKey.LayoutOrder = 1
	Kit.label({
		Name = "Nom",
		LayoutOrder = 2,
		FontFace = F.Gras,
		TextSize = 11,
		TextColor3 = C.Laiton,
		Text = Kit.track("ÉCONOMAT"),
	}, chip)
	view.Chip = chip
	local effects = Kit.make("Frame", {
		Name = "Effets",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 8),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 22),
		BackgroundTransparency = 1,
		Visible = false,
	}, gui)
	Kit.list(effects, true, 6, { VerticalAlignment = Enum.VerticalAlignment.Center })
	view.Effects = effects
	view.EffectChips = {}

	-- Fenêtre du comptoir -------------------------------------------------------------
	local shade = Kit.make("Frame", {
		Name = "Voile",
		Size = UDim2.new(1, 0, 1, 200),
		Position = UDim2.fromOffset(0, -100),
		BackgroundColor3 = C.Encre,
		BackgroundTransparency = 0.45,
		BorderSizePixel = 0,
		Visible = false,
	}, pgui)
	view.Shade = shade
	local W, H, M = ShopView.Width, ShopView.Height, ShopView.Margin
	local panel = Kit.make("Frame", {
		Name = "Comptoir",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(W, H),
		BackgroundColor3 = C.Encre,
		BackgroundTransparency = 0.06,
		BorderSizePixel = 0,
		Visible = false,
	}, pgui)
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
		Position = UDim2.fromOffset(M, 16),
		FontFace = F.Titre,
		TextSize = 26,
		Text = "Économat",
	}, panel)
	Kit.label({
		Name = "SousTitre",
		Position = UDim2.fromOffset(M, 52),
		FontFace = F.Note,
		TextSize = 13,
		TextColor3 = C.OsPale,
		Text = "Fournitures de l’internat, payables en Robux.",
	}, panel)
	local close, _ = button(Kit, "Fermer", Vector2.new(104, 28), C.Os, false, panel)
	close.AnchorPoint = Vector2.new(1, 0)
	close.Position = UDim2.new(1, -18, 0, 18)
	close.Modal = true -- libère la souris (première personne) tant que la fenêtre est ouverte
	view.CloseKey = Kit.keycap("B", close)
	view.CloseKey.LayoutOrder = 1
	setButton(Kit, close, "FERMER", C.Os, false)
	view.Close = close
	Kit.make("Frame", {
		Name = "Trait",
		Position = UDim2.fromOffset(M, 84),
		Size = UDim2.new(1, -M - 18, 0, 1),
		BackgroundColor3 = C.Os,
		BackgroundTransparency = 0.8,
		BorderSizePixel = 0,
	}, panel)
	-- Rayons (onglets) : [Q] ÉVASION   DISCRÉTION   OUTILS [R]
	local tabs = Kit.make("Frame", {
		Name = "Rayons",
		Position = UDim2.fromOffset(M, ShopView.TabsTop),
		Size = UDim2.new(1, -M - 18, 0, 26),
		BackgroundTransparency = 1,
	}, panel)
	Kit.list(tabs, true, 6, { VerticalAlignment = Enum.VerticalAlignment.Center })
	view.TabsFrame = tabs
	view.Tabs = {}
	view.PrevKey = Kit.keycap("Q", tabs)
	view.PrevKey.LayoutOrder = 0
	view.NextKey = Kit.keycap("R", tabs)
	view.NextKey.LayoutOrder = 99
	local rh = ShopView.RowHeight
	local list = Kit.make("Frame", {
		Name = "Fournitures",
		Position = UDim2.fromOffset(M, ShopView.TabsTop + 36),
		Size = UDim2.new(1, -M - 18, 0, ShopView.PerShelf * rh + (ShopView.PerShelf - 1) * 8),
		BackgroundTransparency = 1,
	}, panel)
	Kit.list(list, false, 8)
	view.List = list

	-- Bas : parrainage, favoris, pouce vers le haut.
	local foot = Kit.make("Frame", {
		Name = "Pied",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, M, 1, -14),
		Size = UDim2.new(1, -M - 18, 0, 70),
		BackgroundTransparency = 1,
	}, panel)
	Kit.make("Frame", {
		Name = "Trait",
		Size = UDim2.new(1, 0, 0, 1),
		BackgroundColor3 = C.Os,
		BackgroundTransparency = 0.8,
		BorderSizePixel = 0,
	}, foot)
	view.Referral = Kit.label({
		Name = "Parrainage",
		Position = UDim2.fromOffset(0, 12),
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.new(1, -190, 0, 0),
		TextWrapped = true,
		FontFace = F.Note,
		TextSize = 12,
		TextColor3 = C.Os,
		Text = "",
	}, foot)
	view.Like = Kit.label({
		Name = "Pouce",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.new(1, -190, 0, 0),
		TextWrapped = true,
		FontFace = F.Note,
		TextSize = 12,
		TextColor3 = C.OsPale,
		Text = "Le jeu te plaît ? Un pouce vers le haut sur sa page nous aide beaucoup.",
	}, foot)
	local invite = button(Kit, "Inviter", Vector2.new(176, 26), C.Laiton, false, foot)
	invite.AnchorPoint = Vector2.new(1, 0)
	invite.Position = UDim2.new(1, 0, 0, 10)
	setButton(Kit, invite, "INVITER DES AMIS", C.Laiton, false)
	view.Invite = invite
	local favorite = button(Kit, "Favori", Vector2.new(176, 26), C.Os, false, foot)
	favorite.AnchorPoint = Vector2.new(1, 1)
	favorite.Position = UDim2.fromScale(1, 1)
	setButton(Kit, favorite, "AJOUTER AUX FAVORIS", C.Os, false)
	view.Favorite = favorite

	-- Seconde chance ---------------------------------------------------------------------
	local sgui = Kit.screen("SecondeChance", 11, parent, true)
	view.SursisGui = sgui
	local card = Kit.make("Frame", {
		Name = "SecondeChance",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.56),
		Size = UDim2.fromOffset(600, 236),
		BackgroundColor3 = C.Encre,
		BackgroundTransparency = 0.12,
		BorderSizePixel = 0,
		Visible = false,
	}, sgui)
	Kit.corner(card, UDim.new(0, 6))
	Kit.stroke(card, C.Sang, 0.35, 1)
	view.Sursis = card
	Kit.label({
		Name = "Haut",
		Position = UDim2.fromOffset(28, 22),
		FontFace = F.Gras,
		TextSize = 11,
		TextColor3 = C.SangVif,
		Text = Kit.track("TOUT LE MONDE EST ATTRAPÉ"),
	}, card)
	Kit.label({
		Name = "Titre",
		Position = UDim2.fromOffset(28, 40),
		FontFace = F.Titre,
		TextSize = 32,
		Text = "Seconde chance",
	}, card)
	view.SursisText = Kit.label({
		Name = "Phrase",
		Position = UDim2.fromOffset(28, 90),
		Size = UDim2.fromOffset(440, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		TextWrapped = true,
		FontFace = F.Note,
		TextSize = 13,
		TextColor3 = C.OsPale,
		Text = "Moui ne bouge plus… Ouvrez les cages avant que la nuit se referme sur vous.",
	}, card)
	local ring = Kit.ring(70, 3, card)
	ring.Frame.AnchorPoint = Vector2.new(1, 0)
	ring.Frame.Position = UDim2.new(1, -26, 0, 22)
	Kit.setRingColor(ring, C.SangVif, C.Os)
	view.Ring = ring
	view.Seconds = Kit.label({
		Name = "Secondes",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		FontFace = F.Gras,
		TextSize = 24,
		TextXAlignment = Enum.TextXAlignment.Center,
		Text = "",
		ZIndex = 3,
	}, ring.Frame)
	local row = Kit.make("Frame", {
		Name = "Choix",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 28, 1, -22),
		Size = UDim2.new(1, -56, 0, 58),
		BackgroundTransparency = 1,
	}, card)
	Kit.list(row, true, 12)
	view.Choices = row
	return view
end

-- Bouton visible (à cliquer, toucher ou manette) : la fenêtre ou la carte de seconde chance.
function ShopView.setChip(Kit, view, visible: boolean, top: number, keyName: string)
	view.Chip.Visible = visible
	view.Chip.Position = UDim2.new(0.5, 0, 0, top)
	view.ChipKey.Visible = keyName ~= ""
	if keyName ~= "" then
		(view.ChipKey :: any).Lettre.Text = Kit.track(keyName, Kit.Hair)
	end
end

function ShopView.setOpen(view, open: boolean)
	view.Panel.Visible = open
	view.Shade.Visible = open
end

function ShopView.setKeys(Kit, view, keyName: string)
	view.CloseKey.Visible = keyName ~= ""
	if keyName ~= "" then
		(view.CloseKey :: any).Lettre.Text = Kit.track(keyName, Kit.Hair)
	end
end

local function makeRow(Kit, view, key: string)
	local C, F = Kit.Colors, Kit.Fonts
	local frame = Kit.make("Frame", {
		Name = key,
		Size = UDim2.new(1, 0, 0, ShopView.RowHeight),
		BackgroundTransparency = 1,
	}, view.List)
	local icon = Kit.make("Frame", {
		Name = "Icone",
		Size = UDim2.fromOffset(ShopView.RowHeight, ShopView.RowHeight),
		BackgroundColor3 = C.Encre,
		BackgroundTransparency = 0.4,
		BorderSizePixel = 0,
		ClipsDescendants = true,
	}, frame)
	Kit.corner(icon, UDim.new(0, 4))
	Kit.stroke(icon, C.Os, 0.78, 1)
	local viewport = Kit.make("ViewportFrame", {
		Name = "Objet",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Ambient = Color3.fromRGB(150, 140, 125),
		LightColor = Color3.fromRGB(255, 236, 205),
		LightDirection = Vector3.new(-0.5, -1, -0.7),
	}, icon)
	local camera = Kit.make("Camera", { Name = "Camera", FieldOfView = 30 }, viewport)
	viewport.CurrentCamera = camera
	local image = Kit.make("ImageLabel", {
		Name = "Image",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ScaleType = Enum.ScaleType.Crop,
		Image = "",
		Visible = false,
	}, icon)
	local x = ShopView.RowHeight + 14
	local name = Kit.label({
		Name = "Nom",
		Position = UDim2.fromOffset(x, 2),
		FontFace = F.Titre,
		TextSize = 15,
		Text = "",
	}, frame)
	local desc = Kit.label({
		Name = "Description",
		Position = UDim2.fromOffset(x, 24),
		Size = UDim2.new(1, -x - 120, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		TextWrapped = true,
		FontFace = F.Note,
		TextSize = 12,
		TextColor3 = C.OsPale,
		Text = "",
	}, frame)
	local status = Kit.label({
		Name = "Etat",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, x, 1, -1),
		FontFace = F.Gras,
		TextSize = 10,
		TextColor3 = C.Laiton,
		Text = "",
	}, frame)
	local buy = button(Kit, "Acheter", Vector2.new(104, 28), C.Laiton, false, frame)
	buy.AnchorPoint = Vector2.new(1, 0)
	buy.Position = UDim2.new(1, 0, 0, 0)
	local use = button(Kit, "Utiliser", Vector2.new(104, 28), C.Laiton, true, frame)
	use.AnchorPoint = Vector2.new(1, 1)
	use.Position = UDim2.fromScale(1, 1)
	setButton(Kit, use, "UTILISER", C.Laiton, true)
	local r = {
		Frame = frame,
		Viewport = viewport,
		Camera = camera,
		Image = image,
		Name = name,
		Description = desc,
		Status = status,
		Buy = buy,
		Use = use,
		Model = nil :: string?,
	}
	view.Rows[key] = r
	return r
end

-- Fabrique une ligne d'avance, cachée : la première ouverture du comptoir n'attend rien.
function ShopView.prepare(Kit, view, key: string)
	if not view.Rows[key] then
		makeRow(Kit, view, key).Frame.Visible = false
	end
end

function ShopView.setRows(Kit, view, rows: { Row }, makeModel: (string) -> Model?)
	local C = Kit.Colors
	local shown = {}
	for i, data in rows do
		local r = view.Rows[data.Cle] or makeRow(Kit, view, data.Cle)
		shown[data.Cle] = true
		r.Frame.Visible = true
		r.Frame.LayoutOrder = i
		r.Name.Text = data.Nom
		r.Description.Text = data.Description
		local icon = data.Icone or ""
		r.Image.Image = icon
		r.Image.Visible = icon ~= ""
		r.Viewport.Visible = icon == ""
		if icon == "" and r.Model ~= data.Cle then
			r.Model = data.Cle
			for _, child in r.Viewport:GetChildren() do
				if child:IsA("Model") then
					child:Destroy()
				end
			end
			local model = makeModel(data.Cle)
			if model then
				if data.Cle == "Reveil" then
					-- son cadran regarde vers -Z : demi-tour vers la caméra
					for _, part in model:GetDescendants() do
						if part:IsA("BasePart") then
							part.CFrame = CFrame.Angles(0, math.pi, 0) * part.CFrame
						end
					end
				end
				model.Parent = r.Viewport
				local center, radius = bounds(model)
				local dist = radius / math.tan(math.rad(r.Camera.FieldOfView / 2)) * 1.15
				r.Camera.CFrame = lookAt(center + Vector3.new(0.45, 0.35, 1).Unit * dist, center)
			end
		end
		if data.Prix then
			setButton(Kit, r.Buy, price(data.Prix), C.Laiton, false)
			r.Buy.Active = true
		else
			setButton(Kit, r.Buy, "BIENTÔT", C.OsPale, false)
			r.Buy.Active = false
		end
		r.Use.Visible = data.Usable and data.Stock > 0
		if data.Stock > 0 and not data.Usable and data.Why then
			r.Status.Text = `{Kit.track(`TU EN AS {data.Stock}`, Kit.Hair)}  ·  {data.Why}`
			r.Status.TextColor3 = C.Laiton
		elseif data.Stock > 0 then
			r.Status.Text = Kit.track(`TU EN AS {data.Stock}`, Kit.Hair)
			r.Status.TextColor3 = C.Laiton
		elseif data.Usable and data.Prix then
			r.Status.Text = Kit.track("ACHETÉ, IL SERT TOUT DE SUITE", Kit.Hair)
			r.Status.TextColor3 = C.Os
		else
			r.Status.Text = "" -- pas besoin de dire pourquoi on ne peut pas utiliser ce qu'on n'a pas
		end
	end
	for key, r in view.Rows do
		if not shown[key] then
			r.Frame.Visible = false
		end
	end
end

local function makeTab(Kit, view, key: string)
	local C, F = Kit.Colors, Kit.Fonts
	local b = Kit.make("TextButton", {
		Name = key,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 26),
		BackgroundColor3 = C.Encre,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		FontFace = Kit.Fonts.Gras,
		Text = "",
	}, view.TabsFrame)
	Kit.corner(b, UDim.new(0, 4))
	local stroke = Kit.stroke(b, C.Laiton, 1, 1)
	Kit.padding(b, 10, 0)
	Kit.list(b, true, 5, { VerticalAlignment = Enum.VerticalAlignment.Center })
	local label = Kit.label({ Name = "Texte", LayoutOrder = 1, FontFace = F.Gras, TextSize = 12, Text = "" }, b)
	local count = Kit.label({
		Name = "Nombre",
		LayoutOrder = 2,
		FontFace = F.Gras,
		TextSize = 10,
		TextColor3 = C.Laiton,
		Text = "",
	}, b)
	local t = { Button = b, Label = label, Count = count, Stroke = stroke }
	view.Tabs[key] = t
	return t
end

-- Onglets des rayons ; choisi = clé du rayon montré ; touches précédent / suivant ("" : au doigt).
function ShopView.setShelves(Kit, view, shelves: { Shelf }, selected: string, prev: string, next: string)
	local C = Kit.Colors
	for i, shelf in shelves do
		local t = view.Tabs[shelf.Cle] or makeTab(Kit, view, shelf.Cle)
		local on = shelf.Cle == selected
		t.Button.LayoutOrder = i
		t.Label.Text = Kit.track(shelf.Nom, Kit.Hair)
		t.Label.TextColor3 = if on then C.Laiton else C.OsPale
		t.Count.Text = if shelf.Stock > 0 then tostring(shelf.Stock) else ""
		t.Count.Visible = shelf.Stock > 0
		t.Stroke.Transparency = if on then 0.25 else 1
		t.Button.BackgroundTransparency = if on then 0.35 else 1
	end
	view.PrevKey.Visible = prev ~= ""
	view.NextKey.Visible = next ~= ""
	if prev ~= "" then
		(view.PrevKey :: any).Lettre.Text = Kit.track(prev, Kit.Hair)
	end
	if next ~= "" then
		(view.NextKey :: any).Lettre.Text = Kit.track(next, Kit.Hair)
	end
end

-- Effets en cours (chaussons, sels, médaille, plan) en haut au centre, sous le bouton.
function ShopView.setEffects(Kit, view, effects: { Effect }, top: number)
	local C = Kit.Colors
	view.Effects.Visible = #effects > 0
	view.Effects.Position = UDim2.new(0.5, 0, 0, top)
	local shown = {}
	for i, e in effects do
		local chip = view.EffectChips[e.Cle]
		if not chip then
			chip = Kit.chip("", C.Laiton, view.Effects)
			chip.Name = e.Cle
			view.EffectChips[e.Cle] = chip
		end
		shown[e.Cle] = true
		chip.LayoutOrder = i
		chip.Visible = true
		local text = if e.Reste then `{e.Texte} · {math.max(0, math.ceil(e.Reste))} S` else e.Texte
		Kit.setChip(chip, text, if e.Reste and e.Reste <= 5 then C.SangVif else C.Laiton)
	end
	for key, chip in view.EffectChips do
		if not shown[key] then
			chip.Visible = false
		end
	end
end

function ShopView.setFooter(Kit, view, invite: boolean, favorite: boolean, referral: string)
	view.Invite.Visible = invite
	view.Favorite.Visible = favorite
	view.Referral.Text = referral
end

local function makeOption(Kit, view, key: string)
	local C, F = Kit.Colors, Kit.Fonts
	local b = Kit.make("TextButton", {
		Name = key,
		Size = UDim2.fromOffset(260, 58),
		BackgroundColor3 = C.Encre,
		BackgroundTransparency = 0.25,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		FontFace = Kit.Fonts.Gras,
		Text = "",
		Modal = true,
	}, view.Choices)
	Kit.corner(b, UDim.new(0, 4))
	Kit.stroke(b, C.Laiton, 0.2, 1)
	local cap = Kit.keycap("1", b)
	cap.AnchorPoint = Vector2.new(0, 0.5)
	cap.Position = UDim2.new(0, 12, 0.5, 0)
	local title = Kit.label({
		Name = "Titre",
		Position = UDim2.fromOffset(46, 11),
		FontFace = F.Gras,
		TextSize = 13,
		TextColor3 = C.Os,
		Text = "",
	}, b)
	local sub = Kit.label({
		Name = "Prix",
		Position = UDim2.fromOffset(46, 31),
		FontFace = F.Gras,
		TextSize = 11,
		TextColor3 = C.Laiton,
		Text = "",
	}, b)
	local o = { Button = b, Key = cap, Title = title, Sub = sub }
	view.Options[key] = o
	return o
end

-- data = nil : carte cachée ; sinon { Left = s, Total = s, Options = { Option... } }.
function ShopView.setSursis(Kit, view, data: any)
	view.Sursis.Visible = data ~= nil
	if not data then
		return
	end
	local left = math.max(0, data.Left)
	Kit.setRing(view.Ring, if data.Total > 0 then left / data.Total else 0)
	view.Seconds.Text = tostring(math.ceil(left))
	if data.Text then
		view.SursisText.Text = data.Text
	end
	local shown = {}
	for i, option in data.Options do
		local o = view.Options[option.Cle] or makeOption(Kit, view, option.Cle)
		shown[option.Cle] = true
		o.Button.LayoutOrder = i
		o.Button.Visible = true
		o.Key.Visible = option.Key ~= ""
		if option.Key ~= "" then
			(o.Key :: any).Lettre.Text = Kit.track(option.Key, Kit.Hair)
		end
		o.Title.Position = UDim2.fromOffset(if option.Key ~= "" then 46 else 16, 11)
		o.Sub.Position = UDim2.fromOffset(if option.Key ~= "" then 46 else 16, 31)
		o.Title.Text = Kit.track(option.Titre, Kit.Hair)
		o.Sub.Text = if option.Stock > 0
			then Kit.track(`TU EN AS {option.Stock}`, Kit.Hair)
			elseif option.Prix then Kit.track(price(option.Prix), Kit.Hair)
			else ""
	end
	for key, o in view.Options do
		if not shown[key] then
			o.Button.Visible = false
		end
	end
end

return ShopView
