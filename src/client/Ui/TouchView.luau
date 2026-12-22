--[[
	Boutons tactiles (maquette Figma « Mobile — exploration ») : des ronds d'encre cerclés
	d'os, posés en arc autour du bouton de saut de Roblox ; pleins quand l'action est en
	cours (course, accroupi, lampe allumée, souffle retenu).
	build(Kit, parent) ; button(Kit, view, nom, texte) ; place(view, centreSaut, tailleSaut,
	{ boutons... }) ; setActive(Kit, bouton, actif). Aucun require ni service.
]]

local TouchView = {}

-- Emplacements autour du bouton de saut (degrés, l'écran a son Y vers le bas) :
-- 1 à gauche (sous le pouce), 2 en haut à gauche, 3 au-dessus ; 4 (LANCER, réveil en main)
-- sur un anneau extérieur, entre 1 et 2 (Figma « Mobile — réveil en main ») ; 5 (PILES,
-- changer les piles) sur l'anneau extérieur, entre 2 et 3 ; 6 (SIGNAL) à gauche de 1.
-- Un bouton facultatif garde toujours sa place (Slots), même si l'autre n'est pas là.
TouchView.Angles = { 180, 225, 270, 202, 248, 179 }
TouchView.Rings = { 1, 1, 1, 1.85, 1.85, 1.85 } -- distance au bouton de saut (1 = premier anneau)
TouchView.Slots = { Lancer = 4, Vaporiser = 4, Piles = 5, Signal = 6 } :: { [string]: number }

function TouchView.build(Kit, parent: Instance?)
	-- Pas d'UIScale ici : la taille suit celle du bouton de saut de Roblox.
	local gui = Kit.make("ScreenGui", {
		Name = "Tactile",
		DisplayOrder = 3,
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, parent)
	return { Gui = gui, Buttons = {} } :: any
end

function TouchView.button(Kit, view, name: string, text: string)
	local C = Kit.Colors
	local button = Kit.make("TextButton", {
		Name = name,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(56, 56),
		BackgroundColor3 = C.Encre,
		BackgroundTransparency = 0.5,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
		Visible = false,
	}, view.Gui)
	Kit.corner(button)
	Kit.stroke(button, C.Os, 0.62, 1.5)
	Kit.label({
		Name = "Texte",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		AutomaticSize = Enum.AutomaticSize.None,
		Size = UDim2.fromScale(1, 1),
		FontFace = Kit.Fonts.Gras,
		TextSize = 10,
		TextXAlignment = Enum.TextXAlignment.Center,
		-- Les mots longs (ACCROUPI) restent serrés pour tenir dans le rond.
		Text = if utf8.len(text) <= 6 then Kit.track(text, Kit.Hair) else text,
	}, button)
	view.Buttons[name] = button
	return button
end

-- Taille d'un bouton pour un bouton de saut de jumpSize pixels.
function TouchView.sizeFor(jumpSize: number): number
	return math.round(math.clamp(jumpSize * 0.8, 56, 76))
end

-- Pose les boutons donnés (dans l'ordre des emplacements) et cache les autres.
function TouchView.place(view, jumpCenter: Vector2, jumpSize: number, names: { string })
	local size = TouchView.sizeFor(jumpSize)
	local radius = jumpSize / 2 + size / 2 + 26
	local shown = {}
	for index, name in names do
		local i = TouchView.Slots[name] or index
		local button = view.Buttons[name]
		local angle = math.rad(TouchView.Angles[i] or 180)
		local r = radius * (TouchView.Rings[i] or 1)
		if button then
			button.Size = UDim2.fromOffset(size, size)
			button.Position = UDim2.fromOffset(
				math.round(jumpCenter.X + math.cos(angle) * r),
				math.round(jumpCenter.Y + math.sin(angle) * r)
			)
			button.Visible = true
			shown[name] = true
		end
	end
	for name, button in view.Buttons do
		if not shown[name] then
			button.Visible = false
		end
	end
end

local lit: { [TextButton]: boolean } = {} -- état déjà dessiné

function TouchView.setActive(Kit, button: TextButton, on: boolean)
	if lit[button] == on then
		return
	end
	lit[button] = on
	local C = Kit.Colors
	button.BackgroundColor3 = if on then C.Os else C.Encre
	button.BackgroundTransparency = if on then 0.12 else 0.5
	local label = button:FindFirstChild("Texte") :: TextLabel?
	if label then
		label.TextColor3 = if on then C.Encre else C.Os
	end
end

return TouchView
