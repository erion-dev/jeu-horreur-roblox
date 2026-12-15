--[[
	Salle d'attente : le « Registre des entrées » du grand parloir, à gauche (maquette Figma
	« PC — salle d'attente (parloir) », page « UI v2 — Registre ») : une marge rouge, les
	lignes tapées à la machine, puis un pied qui change.
	  - Hors d'un groupe : les portes (« Porte 2 ····· 3 / 4 »), pied « choix ».
	  - Dans le groupe d'une porte : ses joueurs avec « signé » en laiton, la nuit choisie au
	    vote de son ardoise (NUIT Cauchemar · 2 votes sur 3, et ce qu'on a voté soi-même), et
	    le pied « attente » ([E] Signe le registre · 2 / 3 prêts), « depart » (TOUT LE MONDE A
	    SIGNÉ, « L'internat ouvre ses portes dans 4 »), « voyage » (le groupe part dans son
	    serveur), « occupe » (l'internat de ce serveur sert à un autre groupe), « arrivee »
	    (serveur du groupe : on attend les camarades) ou « encours » (PARTIE EN COURS).
	Plus un voile noir plein écran pour le fondu du départ, avec une ligne de texte.
	build(Kit, parent) ; setPlace(view, lieu, titre) ; setRows(Kit, view, rows) ;
	setNight(Kit, view, info) ; setFooter(Kit, view, mode, info) ; setBlack(view, opacité,
	texte?). Aucun require ni service.
]]

local LobbyView = {}

local SLOTS = 4 -- lignes du registre : joueurs d'un groupe, ou portes
local WIDTH = 360

local function rule(Kit, parent: Instance, order: number)
	return Kit.make("Frame", {
		Name = "Filet",
		LayoutOrder = order,
		Size = UDim2.fromOffset(WIDTH, 1),
		BackgroundColor3 = Kit.Colors.Os,
		BackgroundTransparency = 0.82,
		BorderSizePixel = 0,
	}, parent)
end

function LobbyView.build(Kit, parent: Instance?)
	local C, F = Kit.Colors, Kit.Fonts
	local gui = Kit.screen("Parloir", 4, parent, false)
	local view = { Gui = gui, Rows = {} } :: any

	local root = Kit.make("Frame", {
		Name = "Registre",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 64, 0.5, -20),
		AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.fromOffset(0, 0),
		BackgroundColor3 = C.Encre,
		BackgroundTransparency = 0.16,
		BorderSizePixel = 0,
	}, gui)
	Kit.corner(root, UDim.new(0, 2))
	Kit.stroke(root, C.Os, 0.88)
	Kit.make("UIPadding", {
		PaddingTop = UDim.new(0, 22),
		PaddingBottom = UDim.new(0, 22),
		PaddingRight = UDim.new(0, 28),
	}, root)
	Kit.list(root, true, 18)
	view.Root = root

	Kit.make("Frame", {
		Name = "Marge",
		LayoutOrder = 1,
		Size = UDim2.new(0, 2, 1, 0),
		BackgroundColor3 = C.Sang,
		BackgroundTransparency = 0.1,
		BorderSizePixel = 0,
	}, root)
	local body = Kit.make("Frame", {
		Name = "Contenu",
		LayoutOrder = 2,
		AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.fromOffset(0, 0),
		BackgroundTransparency = 1,
	}, root)
	Kit.list(body, false, 10)

	view.Place = Kit.label({
		Name = "Lieu",
		LayoutOrder = 1,
		FontFace = F.Gras,
		TextSize = 11,
		TextTransparency = 0.45,
		Text = Kit.track("PARLOIR DE L’INTERNAT"),
	}, body)
	view.Title = Kit.label({
		Name = "Titre",
		LayoutOrder = 2,
		FontFace = F.Titre,
		TextSize = 24,
		Text = "Registre des entrées",
	}, body)
	rule(Kit, body, 3)
	view.List = Kit.make("Frame", {
		Name = "Signatures",
		LayoutOrder = 4,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromOffset(WIDTH, 0),
		BackgroundTransparency = 1,
	}, body)
	Kit.list(view.List, false, 8)
	rule(Kit, body, 5)

	-- La nuit choisie : NUIT  Cauchemar  ·  2 votes sur 3, puis ton vote.
	local night = Kit.make("Frame", {
		Name = "Nuit",
		LayoutOrder = 6,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromOffset(WIDTH, 0),
		BackgroundTransparency = 1,
	}, body)
	Kit.list(night, false, 3)
	local nightLine = Kit.make("Frame", {
		Name = "Ligne",
		LayoutOrder = 1,
		AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.fromOffset(0, 0),
		BackgroundTransparency = 1,
	}, night)
	Kit.list(nightLine, true, 8, { VerticalAlignment = Enum.VerticalAlignment.Center })
	Kit.label({
		Name = "Etiquette",
		LayoutOrder = 1,
		FontFace = F.Gras,
		TextSize = 11,
		TextTransparency = 0.45,
		Text = Kit.track("NUIT"),
	}, nightLine)
	view.NightName = Kit.label({
		Name = "Niveau",
		LayoutOrder = 2,
		FontFace = F.Note,
		TextSize = 18,
		Text = "Normal",
	}, nightLine)
	view.NightCount = Kit.label({
		Name = "Voix",
		LayoutOrder = 3,
		FontFace = F.Moyen,
		TextSize = 13,
		TextTransparency = 0.4,
	}, nightLine)
	view.NightHelp = Kit.label({
		Name = "Aide",
		LayoutOrder = 2,
		FontFace = F.Note,
		TextSize = 13,
		TextColor3 = C.OsPale,
		TextTransparency = 0.25,
	}, night)
	view.Night = night

	-- Pied « attente » : [E] Signe le registre · 2 / 3 prêts.
	local wait = Kit.make("Frame", {
		Name = "PiedAttente",
		LayoutOrder = 7,
		AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.fromOffset(0, 0),
		BackgroundTransparency = 1,
	}, body)
	Kit.list(wait, true, 8, { VerticalAlignment = Enum.VerticalAlignment.Center })
	view.Hint = Kit.hint("E", "Signe le registre", wait)
	view.Hint.LayoutOrder = 1
	view.Count = Kit.label({
		Name = "Compte",
		LayoutOrder = 2,
		FontFace = F.Moyen,
		TextSize = 13,
		TextTransparency = 0.4,
	}, wait)
	view.Wait = wait

	-- Pied « depart » / « encours » : statut, grande ligne.
	view.Status = Kit.label({
		Name = "Statut",
		LayoutOrder = 8,
		FontFace = F.Gras,
		TextSize = 11,
	}, body)
	view.Big = Kit.label({
		Name = "Annonce",
		LayoutOrder = 9,
		FontFace = F.Titre,
		TextSize = 20,
	}, body)
	view.Help = Kit.label({
		Name = "Aide",
		LayoutOrder = 10,
		FontFace = F.Note,
		TextSize = 13,
		TextColor3 = C.OsPale,
		TextTransparency = 0.25,
	}, body)

	-- Voile du fondu au noir (départ pour l'internat), par-dessus tout.
	local black = Kit.screen("ParloirFondu", 50, parent, true)
	view.BlackGui = black
	view.Black = Kit.make("Frame", {
		Name = "Noir",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Visible = false,
	}, black)
	view.BlackText = Kit.label({
		Name = "Texte",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		FontFace = F.Note,
		TextSize = 20,
		TextColor3 = C.OsPale,
		Text = "",
	}, view.Black)
	LobbyView.setNight(Kit, view, { Level = "Normal", Votes = 0, Total = 1 })
	LobbyView.setFooter(Kit, view, "attente", { Ready = 0, Total = 1 })
	return view
end

-- En-tête : « PORTE 2 · GRAND PARLOIR », puis le titre.
function LobbyView.setPlace(Kit, view, place: string, title: string)
	view.Place.Text = Kit.track(place)
	view.Title.Text = title
end

-- Couleur d'un niveau de difficulté : bleu pâle (Facile), os (Normal), rouge (Cauchemar).
function LobbyView.nightColor(Kit, level: string): Color3
	local C = Kit.Colors
	return if level == "Facile" then C.Souffle elseif level == "Cauchemar" then C.SangVif else C.Os
end

--[[
	La nuit choisie au vote. info = {
	  Level   : niveau qui l'emporte (ou celui de la partie en cours) ;
	  Votes   : joueurs qui ont voté ; Total : joueurs au parloir ;
	  Mine    : ce que tu as voté (nil : pas encore voté) ;
	  InGame  : vrai pendant une partie (on ne vote pas) }
]]
function LobbyView.setNight(Kit, view, info: any)
	view.NightName.Text = info.Level
	view.NightName.TextColor3 = LobbyView.nightColor(Kit, info.Level)
	if info.InGame then
		view.NightCount.Text = "·  partie en cours"
		view.NightHelp.Text = "Tu pourras voter pour la prochaine nuit au tableau."
		return
	end
	view.NightCount.Text = if info.Votes == 0
		then "·  personne n’a voté"
		else `·  {info.Votes} vote{if info.Votes > 1 then "s" else ""} sur {info.Total}`
	view.NightHelp.Text = if info.Mine
		then `Ton vote : {info.Mine}. Égalité : Normal.`
		else "Vote sur l’ardoise « Quelle nuit ? » de ton alcôve."
end

-- Une ligne : un joueur du groupe (Ready = a signé), ou une porte (State = son texte,
-- Ready = la mettre en laiton).
export type Row = { Name: string, Ready: boolean, Me: boolean, State: string? }

-- Lignes du registre : les joueurs du groupe (ou les portes), puis des lignes vides jusqu'à 4.
function LobbyView.setRows(Kit, view, rows: { Row })
	local C, F = Kit.Colors, Kit.Fonts
	for i = 1, math.max(SLOTS, #rows) do
		local line = view.Rows[i]
		if not line then
			local frame = Kit.make("Frame", {
				Name = "Ligne" .. i,
				LayoutOrder = i,
				Size = UDim2.fromOffset(WIDTH, 24),
				BackgroundTransparency = 1,
			}, view.List)
			local number = Kit.label({
				Name = "Numero",
				FontFace = F.Note,
				TextSize = 15,
				TextColor3 = C.OsPale,
				AutomaticSize = Enum.AutomaticSize.None,
				Size = UDim2.new(0, 24, 1, 0),
				Text = `{i}.`,
			}, frame)
			local name = Kit.label({
				Name = "Nom",
				FontFace = F.Note,
				TextSize = 17,
				AutomaticSize = Enum.AutomaticSize.None,
				Position = UDim2.fromOffset(30, 0),
				Size = UDim2.new(1, -150, 1, 0),
				TextTruncate = Enum.TextTruncate.AtEnd,
			}, frame)
			local state = Kit.label({
				Name = "Etat",
				FontFace = F.Note,
				TextSize = 14,
				AutomaticSize = Enum.AutomaticSize.None,
				AnchorPoint = Vector2.new(1, 0),
				Position = UDim2.fromScale(1, 0),
				Size = UDim2.new(0, 120, 1, 0),
				TextXAlignment = Enum.TextXAlignment.Right,
			}, frame)
			line = { Frame = frame, Number = number, Name = name, State = state }
			view.Rows[i] = line
		end
		local row = rows[i]
		line.Frame.Visible = i <= SLOTS or row ~= nil
		if row then
			line.Number.TextTransparency = 0.2
			line.Name.Text = if row.Me then `{row.Name} (toi)` else row.Name
			line.Name.TextTransparency = 0
			line.State.Text = row.State or (if row.Ready then "signé" else "pas encore signé…")
			line.State.TextColor3 = if row.Ready then C.Laiton else C.OsPale
			line.State.TextTransparency = if row.Ready then 0 else 0.2
		else
			line.Number.TextTransparency = 0.65
			line.Name.Text = "……………"
			line.Name.TextTransparency = 0.7
			line.State.Text = ""
		end
	end
end

--[[
	Pied du registre. mode :
	  "attente" : info = { Ready, Total, MeReady, Left (secondes avant le départ forcé ou nil) }
	  "depart"  : info = { Left (secondes avant le départ), MeReady }
	  "choix"   : info = { Places, Busy (un groupe joue ici), Team (serveur d'un groupe) }
	  "voyage", "occupe", "encours" : info = {}
	  "arrivee" : info = { Left (secondes au plus avant la partie) }
]]
function LobbyView.setFooter(Kit, view, mode: string, info: any)
	local C = Kit.Colors
	view.Wait.Visible = mode == "attente"
	view.Status.Visible = mode ~= "attente"
	view.Big.Visible = mode ~= "attente"
	if mode == "attente" then
		local action = view.Hint:FindFirstChild("Action")
		if action and action:IsA("TextLabel") then
			action.Text = if info.MeReady then "Rayer ta signature" else "Signe le registre"
		end
		view.Count.Text = `·  {info.Ready} / {info.Total} prêt{if info.Ready > 1 then "s" else ""}`
		view.Help.Text = if info.Left
			then `Départ au plus tard dans {math.max(0, math.ceil(info.Left))} s.`
			else "La partie commence quand tout le monde a signé."
	elseif mode == "depart" then
		view.Status.Text = Kit.track("TOUT LE MONDE A SIGNÉ")
		view.Status.TextColor3 = C.Laiton
		view.Status.TextTransparency = 0.1
		view.Big.Text = `L’internat ouvre ses portes dans {math.max(0, math.ceil(info.Left or 0))}`
		view.Help.Text = if info.MeReady == false
			then "Signe vite le registre, on part sans attendre."
			else "Rayer ta signature annule le départ."
	elseif mode == "choix" then
		view.Status.Text = Kit.track("FORME TON GROUPE")
		view.Status.TextColor3 = C.Laiton
		view.Status.TextTransparency = 0.1
		view.Big.Text = "Entre dans l’alcôve d’une porte"
		view.Help.Text = if info.Busy
			then "Un groupe est dans l’internat : vous partirez après lui."
			elseif info.Team then "Le portemanteau ramène au grand parloir."
			else `{info.Places or 4} joueurs au plus. Chaque groupe vit sa propre nuit.`
	elseif mode == "voyage" then
		view.Status.Text = Kit.track("EN ROUTE")
		view.Status.TextColor3 = C.Laiton
		view.Status.TextTransparency = 0.1
		view.Big.Text = "Ton groupe part pour l’internat…"
		view.Help.Text = "Une nuit rien que pour vous."
	elseif mode == "occupe" then
		view.Status.Text = Kit.track("INTERNAT OCCUPÉ")
		view.Status.TextColor3 = C.Sang
		view.Status.TextTransparency = 0
		view.Big.Text = "Un autre groupe est dans l’internat."
		view.Help.Text = "Votre tour viendra à la fin de sa partie."
	elseif mode == "arrivee" then
		view.Status.Text = Kit.track("TON GROUPE ARRIVE")
		view.Status.TextColor3 = C.Laiton
		view.Status.TextTransparency = 0.1
		view.Big.Text = "La nuit tombe sur l’internat…"
		view.Help.Text = `On attend tes camarades, {math.max(0, math.ceil(info.Left or 0))} s au plus.`
	else
		view.Status.Text = Kit.track("PARTIE EN COURS")
		view.Status.TextColor3 = C.Sang
		view.Status.TextTransparency = 0
		view.Big.Text = "Tes camarades sont dans l’internat."
		view.Help.Text = "Tu entreras à la prochaine partie."
	end
end

-- Voile noir : 0 = transparent (caché), 1 = noir complet ; texte au milieu (ou rien).
function LobbyView.setBlack(view, alpha: number, text: string?)
	view.Black.BackgroundTransparency = 1 - alpha
	view.Black.Visible = alpha > 0
	view.BlackText.Text = text or ""
	view.BlackText.TextTransparency = 1 - alpha * alpha
end

return LobbyView
