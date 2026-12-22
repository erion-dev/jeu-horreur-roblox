--[[
	Interface « Registre de l'internat » (src/client/Ui) : construit toutes les vues avec
	Lune et vérifie quelques règles (polices, anneau, boutons tactiles…).
	Lancer : lune run dev/tests/ui.test.luau [dossier]
	Avec un dossier, exporte aussi des scènes en JSON (scenes.json) pour l'aperçu :
	  python3 tools/apercu_ui.py dossier/scenes.json dossier [--fond image.png]
]]

local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local Check = require("./lib/check")
local load = require("./lib/load")

local check, near = Check.check, Check.near
local Instance, Vector2 = roblox.Instance, roblox.Vector2
local Color3, UDim2 = roblox.Color3, roblox.UDim2

local Kit = load("src/client/Ui/Kit.luau")
local HudView = load("src/client/Ui/HudView.luau")
local ObjectivesView = load("src/client/Ui/ObjectivesView.luau")
local TeamView = load("src/client/Ui/TeamView.luau")
local PromptView = load("src/client/Ui/PromptView.luau")
local MessagesView = load("src/client/Ui/MessagesView.luau")
local TouchView = load("src/client/Ui/TouchView.luau")
local LobbyView = load("src/client/Ui/LobbyView.luau")
local NoteView = load("src/client/Ui/NoteView.luau")
local BulletinView = load("src/client/Ui/BulletinView.luau")
local SignalView = load("src/client/Ui/SignalView.luau")
local CoffreView = load("src/client/Ui/CoffreView.luau")
local SpectateView = load("src/client/Ui/SpectateView.luau")
local InventoryView = load("src/client/Ui/InventoryView.luau")
local QteView = load("src/client/Ui/QteView.luau")
local ShopView = load("src/client/Ui/ShopView.luau")
local AdminView = load("src/client/Ui/AdminView.luau")
local Admin = load("src/shared/Admin.luau")
local Config = load("src/shared/Config.luau")
local Objets = load("src/shared/Objets.luau")
local Reveil = load("src/shared/Reveil.luau")
local Pages = load("src/shared/Pages.luau")
local C = Kit.Colors

-- Kit ---------------------------------------------------------------------------------
check("espacement des lettres", Kit.track("AB") == "A" .. Kit.Thin .. "B")
check("espacement fin", Kit.track("ÉT", Kit.Hair) == "É" .. Kit.Hair .. "T")
for i = 1, 1200 do
	Kit.track(`TEXTE {i}`) -- (plus que ce que la mémoire garde)
end
check(
	"espacement : juste après oubli",
	Kit.track("AB") == "A" .. Kit.Thin .. "B" and Kit.track("AB") == Kit.track("AB")
)
check("échappement RichText", Kit.escape("a<b&c>") == "a&lt;b&amp;c&gt;")
near("échelle téléphone (390 px de haut)", Kit.scaleFor(Vector2.new(844, 390)), Kit.MinScale)
near("échelle de référence", Kit.scaleFor(Vector2.new(1280, 720)), 1)
near("échelle grand écran", Kit.scaleFor(Vector2.new(3840, 2160)), Kit.MaxScale)

local ring = Kit.ring(44, 2, nil)
Kit.setRing(ring, 0.25)
near("anneau 25 % : moitié droite", ring.Right.Rotation, 90)
near("anneau 25 % : moitié gauche vide", ring.Left.Rotation, 180)
Kit.setRing(ring, 0.75)
near("anneau 75 % : moitié droite pleine", ring.Right.Rotation, 180)
near("anneau 75 % : moitié gauche", ring.Left.Rotation, 270)
Kit.setRing(ring, 0)
check("anneau vide : traits cachés", not ring.Strokes[1].Enabled and not ring.Strokes[2].Enabled)

local parts = {}
local cap = Kit.keycap("ESPACE", nil, parts)
check("touche : 3 éléments à faire disparaître", #parts == 3)
Kit.fade(parts, 0)
check("touche effacée", (cap:FindFirstChild("Lettre") :: any).TextTransparency == 1)
Kit.fade(parts, 1)
near("touche revenue", (cap:FindFirstChild("Lettre") :: any).TextTransparency, 0)

-- Vues --------------------------------------------------------------------------------
local root = Instance.new("Folder")
local hud = HudView.build(Kit, root)
local objectives = ObjectivesView.build(Kit, root)
local team = TeamView.build(Kit, root)
local prompt = PromptView.build(Kit, root)
local messages = MessagesView.build(Kit, root)
local touch = TouchView.build(Kit, root)

HudView.setNoise(Kit, hud, 3, "MARCHE", false, 1)
local lit = 0
for _, bar in hud.Bars do
	if bar.BackgroundTransparency < 0.5 then
		lit += 1
	end
end
check("bruit : 3 barres allumées", lit == 3)
HudView.setGauge(Kit, hud, "ENDURANCE", 0.2, C.Sang, "À BOUT DE SOUFFLE", C.Sang, 0.3, 1)
check("jauge : seuil visible", hud.GaugeTick.Visible)
near("jauge : remplissage", hud.GaugeFill.Size.X.Scale, 0.2)
HudView.setGauge(Kit, hud, "ENDURANCE", 1, C.Os, "", C.Os, nil, 0)
check("jauge pleine cachée", not hud.Gauge.Visible)
HudView.setHints(Kit, hud, "move", { { "MAJ", "Courir" }, { "C", "S’accroupir" } })
HudView.setBattery(Kit, hud, 0.6, true, 1)
check("pile visible", hud.Battery.Visible and hud.BatteryState.Text == "")
HudView.setBattery(Kit, hud, 0.1, false, 1)
check("pile faible", hud.BatteryState.Text ~= "" and hud.BatteryFill.BackgroundColor3 == C.Sang)
HudView.setBattery(Kit, hud, 0, false, 1)
check("pile vide", hud.BatteryFill.BackgroundTransparency == 1)
HudView.setBattery(Kit, hud, 1, false, 0)
check("pile cachée", not hud.Battery.Visible)
check("rappel : 2 touches", #hud.Hints:GetChildren() == 3) -- + UIListLayout

ObjectivesView.set(Kit, objectives, {
	{ Text = "Voler la nourriture", Where = "chambre froide", State = "fait" },
	{ Text = "Trouver la clé", Where = "bureau", State = "actuel" },
	{ Text = "Ouvrir", State = "afaire" },
}, { "NOURRITURE" })
check("objectifs : compte", objectives.Count.Text == Kit.track("1/3", Kit.Hair))
check("objectifs : fait = barré", objectives.Lines[1].Text == "<s>Voler la nourriture</s>")
check("objectifs : lieu de l'objectif en cours", objectives.Lines[2].Text == "Trouver la clé — bureau")
check("objectifs : objet porté", objectives.Carried.Visible and #objectives.Carried:GetChildren() == 2)
ObjectivesView.set(Kit, objectives, { { Text = "Voler", State = "actuel" } }, {})
check("objectifs : plus d'objet porté", not objectives.Carried.Visible)

-- Inventaire : piles de rechange, objets portés, réveil en main.
local function makeModel(kind: string)
	if kind == "Reveil" then
		return Reveil.build({ Scale = 1, Anchored = true, Name = "Reveil" })
	end
	return Objets.build(kind, nil, true)
end
for _, kind in Objets.Kinds do
	local model = Objets.build(kind, nil, true)
	check(`objet {kind} : pièce principale`, model.PrimaryPart ~= nil)
	check(
		`objet {kind} : icône sans lueur`,
		#model:GetDescendants() > 0 and model:FindFirstChildWhichIsA("PointLight", true) == nil
	)
	check(`objet {kind} : un nom affiché`, type(Objets.Names[kind]) == "string")
	check(`objet {kind} : lueur dans l'internat`, Objets.build(kind):FindFirstChildWhichIsA("PointLight", true) ~= nil)
end
local inventory = InventoryView.build(Kit, root)
InventoryView.setSlots(Kit, inventory, {}, makeModel)
check("inventaire vide : 4 cases", #inventory.Cells == InventoryView.Slots)
local function shown(cell): boolean
	return cell.Viewport:FindFirstChildWhichIsA("Model") ~= nil
end
check("inventaire vide : cases vides", not shown(inventory.Cells[1]))
InventoryView.setSlots(Kit, inventory, {
	{ Kind = "Piles", Count = 2 },
	{ Kind = "Cle" },
	{ Kind = "Sac" },
	{ Kind = "Conserves" },
	{ Kind = "Reveil", Held = true },
}, makeModel)
check("inventaire : 5 cases", #inventory.Cells == 5 and inventory.Cells[5].Frame.Visible)
check("inventaire : piles ×2", inventory.Cells[1].Count.Text == "×2" and shown(inventory.Cells[1]))
check("inventaire : clé sans nombre", inventory.Cells[2].Count.Text == "")
check("inventaire : réveil en main", inventory.Cells[5].Tag.Visible and not inventory.Cells[1].Tag.Visible)
check("inventaire : caméra devant l'objet", inventory.Cells[2].Camera.CFrame.Position.Magnitude > 0.5)
InventoryView.setChange(inventory, 0.5)
near("inventaire : changement des piles", inventory.Cells[1].Fill.Size.Y.Scale, 0.5)
check("inventaire : seule la case des piles se remplit", not inventory.Cells[2].Fill.Visible)
InventoryView.setChange(inventory, nil)
check("inventaire : changement fini", not inventory.Cells[1].Fill.Visible)
InventoryView.setSlots(Kit, inventory, { { Kind = "Pain" } }, makeModel)
check("inventaire : moins d'objets, 4 cases", inventory.Cells[4].Frame.Visible and not inventory.Cells[5].Frame.Visible)
check("inventaire : la case vide se vide", not shown(inventory.Cells[2]))
InventoryView.setHint(Kit, inventory, "R", "Changer les piles")
check("inventaire : rappel visible", inventory.Hint.Visible)
InventoryView.setHint(Kit, inventory, "", "")
check("inventaire : rappel caché", not inventory.Hint.Visible)
InventoryView.setCompact(inventory, true)
check("inventaire : en haut sur téléphone", inventory.Root.AnchorPoint.Y == 0)

-- QTE du groupe électrogène.
local qte = QteView.build(Kit, root)
QteView.setHits(Kit, qte, 1, 3)
check(
	"QTE : 3 voyants, 1 allumé",
	#qte.Dots == 3 and qte.Dots[1].BackgroundTransparency == 0 and qte.Dots[2].BackgroundTransparency == 1
)
QteView.setGauge(Kit, qte, 0.3, 0.6, 0.2, false)
near("QTE : aiguille", qte.Needle.Position.X.Scale, 0.3)
near("QTE : zone", qte.Zone.Size.X.Scale, 0.2)
QteView.setGauge(Kit, qte, 0.3, 0.6, 0.2, true)
check("QTE : aiguille rouge pendant la pause", qte.Needle.BackgroundColor3 == C.SangVif)
QteView.setInput(Kit, qte, "Tactile")
check("QTE tactile : bouton LÂCHER, pas de touches", qte.Leave.Visible and not qte.Hints.Visible)
QteView.setInput(Kit, qte, "Clavier")
check("QTE clavier : touches", qte.Hints.Visible and not qte.Leave.Visible)
QteView.setVisible(qte, false)
check("QTE caché", not qte.Gui.Enabled)

check("équipe cachée seul", not team.Root.Visible)
TeamView.setRow(Kit, team, "1", 1, "Lucas", "LIBRE", C.OsPale, "")
check("équipe visible à deux", team.Root.Visible)
TeamView.removeRow(team, "1")
check("équipe recachée", not team.Root.Visible)

-- Registre du parloir (salle d'attente).
local lobbyView = LobbyView.build(Kit, Instance.new("Folder"))
LobbyView.setRows(Kit, lobbyView, {
	{ Name = "Toi", Ready = false, Me = true },
	{ Name = "Lucas", Ready = true, Me = false },
})
check("registre : 4 lignes", #lobbyView.Rows == 4 and lobbyView.Rows[4].Frame.Visible)
check("registre : toi d'abord", lobbyView.Rows[1].Name.Text == "Toi (toi)")
check("registre : signé en laiton", lobbyView.Rows[2].State.TextColor3 == C.Laiton)
check("registre : ligne vide", lobbyView.Rows[3].Name.Text ~= "" and lobbyView.Rows[3].State.Text == "")
LobbyView.setFooter(Kit, lobbyView, "attente", { Ready = 1, Total = 2, MeReady = false })
check("registre : compte des prêts", string.find(lobbyView.Count.Text, "1 / 2", 1, true) ~= nil)
check("registre : pied d'attente", lobbyView.Wait.Visible and not lobbyView.Big.Visible)
LobbyView.setFooter(Kit, lobbyView, "depart", { Left = 3.2, MeReady = true })
check("registre : compte à rebours arrondi", string.find(lobbyView.Big.Text, "dans 4", 1, true) ~= nil)
check("registre : pied de départ", not lobbyView.Wait.Visible and lobbyView.Big.Visible)
LobbyView.setNight(Kit, lobbyView, { Level = "Cauchemar", Votes = 2, Total = 3, Mine = nil })
check(
	"registre : nuit choisie",
	lobbyView.NightName.Text == "Cauchemar" and lobbyView.NightName.TextColor3 == C.SangVif
)
check("registre : voix", string.find(lobbyView.NightCount.Text, "2 votes sur 3", 1, true) ~= nil)
check("registre : où voter", string.find(lobbyView.NightHelp.Text, "Quelle nuit", 1, true) ~= nil)
LobbyView.setNight(Kit, lobbyView, { Level = "Normal", Votes = 1, Total = 1, Mine = "Facile" })
check("registre : un seul vote", string.find(lobbyView.NightCount.Text, "1 vote sur 1", 1, true) ~= nil)
check("registre : ton vote", string.find(lobbyView.NightHelp.Text, "Ton vote : Facile", 1, true) ~= nil)
LobbyView.setNight(Kit, lobbyView, { Level = "Facile", Votes = 0, Total = 2, InGame = true })
check("registre : nuit de la partie en cours", string.find(lobbyView.NightCount.Text, "en cours", 1, true) ~= nil)
LobbyView.setBlack(lobbyView, 0)
check("voile caché", not lobbyView.Black.Visible)
LobbyView.setBlack(lobbyView, 1)
check("voile noir", lobbyView.Black.Visible and lobbyView.Black.BackgroundTransparency == 0)
LobbyView.setBlack(lobbyView, 1, "En route")
check("voile : texte", lobbyView.BlackText.Text == "En route" and lobbyView.BlackText.TextTransparency == 0)
-- Grand parloir : les portes, hors d'un groupe.
LobbyView.setPlace(Kit, lobbyView, "GRAND PARLOIR", "Choisis ta porte")
check("registre : titre", lobbyView.Title.Text == "Choisis ta porte")
LobbyView.setRows(Kit, lobbyView, {
	{ Name = "Porte 1", Ready = true, Me = false, State = "2 / 4" },
	{ Name = "Porte 2", Ready = false, Me = false, State = "en partie" },
})
check("porte : son état", lobbyView.Rows[1].State.Text == "2 / 4" and lobbyView.Rows[2].State.Text == "en partie")
check("porte : pas « (toi) »", lobbyView.Rows[1].Name.Text == "Porte 1")
for _, mode in { "choix", "voyage", "occupe", "arrivee", "encours" } do
	LobbyView.setFooter(Kit, lobbyView, mode, { Places = 4, Left = 12.2 })
	check(`pied « {mode} »`, not lobbyView.Wait.Visible and lobbyView.Big.Text ~= "" and lobbyView.Help.Text ~= "")
end
check("pied d'arrivée : délai", string.find(lobbyView.Help.Text, "13 s", 1, true) == nil)
LobbyView.setFooter(Kit, lobbyView, "arrivee", { Left = 12.2 })
check("pied d'arrivée : délai arrondi", string.find(lobbyView.Help.Text, "13 s", 1, true) ~= nil)
LobbyView.setFooter(Kit, lobbyView, "choix", { Places = 4, Team = true })
check("serveur d'un groupe : le portemanteau", string.find(lobbyView.Help.Text, "portemanteau", 1, true) ~= nil)

PromptView.set(Kit, prompt, "Grande porte", "Il faut la clé", "E", nil, false, true)
check("invite bloquée en rouge", prompt.Action.TextColor3 == C.SangVif)
check("invite : touche au clavier", prompt.Key.Visible and not prompt.Tap.Visible)
PromptView.set(Kit, prompt, "", "Se cacher", "E", nil, true, false)
check("invite tactile : point", prompt.Tap.Visible and not prompt.Key.Visible)
check("invite : sans objet", not prompt.Object.Visible)

MessagesView.note(Kit, messages, "C’est cadenassé.", nil)
check("note ajoutée", messages.NoteCount == 1)

for _, name in { "Courir", "Accroupi", "Lampe", "Lancer", "Piles", "Signal" } do
	TouchView.button(Kit, touch, name, string.upper(name))
end
local jump = Vector2.new(844 - 60, 390 - 55)
-- Avec un réveil en main, des piles et des coéquipiers : 6 boutons (3 sur l'anneau extérieur).
TouchView.place(touch, jump, 70, { "Courir", "Accroupi", "Lampe", "Lancer", "Piles", "Signal" })
local placed = {}
for _, name in { "Courir", "Accroupi", "Lampe", "Lancer", "Piles", "Signal" } do
	local b = touch.Buttons[name]
	table.insert(placed, Vector2.new(b.Position.X.Offset, b.Position.Y.Offset))
	local half = b.Size.X.Offset / 2
	check(
		`bouton {name} dans l'écran`,
		b.Position.X.Offset + half <= 844 and b.Position.Y.Offset - half >= 0 and b.Position.Y.Offset + half <= 390
	)
	check(
		`bouton {name} hors du saut`,
		(Vector2.new(b.Position.X.Offset, b.Position.Y.Offset) - jump).Magnitude >= 35 + half + 8
	)
end
for i = 1, #placed do
	for j = i + 1, #placed do
		check(`boutons {i} et {j} séparés`, (placed[i] - placed[j]).Magnitude >= TouchView.sizeFor(70) + 8)
	end
end
TouchView.place(touch, jump, 70, { "Courir" })
check("boutons non demandés cachés", not touch.Buttons.Lampe.Visible)

-- Pages de l'internat (Shared/Pages) et leur lecture (NoteView).
check("8 pages", #Pages == 8, tostring(#Pages))
for n, page in Pages do
	check(
		`page {n} : titre, lieu et texte`,
		page.Titre ~= "" and page.Lieu ~= "" and #page.Texte > 80 and utf8.len(page.Texte) <= 380,
		tostring(utf8.len(page.Texte))
	)
end
local note = NoteView.build(Kit, root)
check("page cachée au départ", not note.Gui.Enabled)
NoteView.set(Kit, note, Pages[5], 5, #Pages, 3, true, true, false)
check("page : titre et texte", note.Title.Text == Pages[5].Titre and note.Body.Text == Pages[5].Texte)
check("page : nouvelle", note.New.Visible)
check("page : précédente seulement", note.Prev.Frame.Visible and not note.Next.Frame.Visible)
check("page : compte des pages trouvées", string.find(note.Count.Text, "3", 1, true) ~= nil)
check("page : lieu en capitales", string.find(note.Ref.Text, "I", 1, true) ~= nil)
NoteView.set(Kit, note, Pages[6], 6, #Pages, 3, false, false, true)
check("page sans signature", not note.Sign.Visible and not note.New.Visible)
NoteView.setKeys(Kit, note, true)
check("page : flèches au téléphone", (note.Prev.Key :: any).Lettre.Text == "‹")
NoteView.setKeys(Kit, note, false)
check("page : touches au clavier", string.find((note.Close.Key :: any).Lettre.Text, "E", 1, true) ~= nil)

-- Bulletin de la nuit (BulletinView).
do
	local v = BulletinView.build(Kit, root)
	BulletinView.set(Kit, v, {
		Repere = "R",
		Titre = "T",
		Lignes = { { "Grade", "Externe" }, { "Bons points", 12 } },
		Texte = "Rien",
		Grade = "Externe",
		Compte = "12 / 20",
		Avance = 7,
		Defis = { { Texte = "D", Fait = 2, But = 2 } },
	})
	check("bulletin : lignes en trop cachées", v.Rows[2].Frame.Visible and not v.Rows[3].Frame.Visible)
	check("bulletin : défi fait", v.Challenges[1].Value.Text == "fait" and not v.Challenges[2].Frame.Visible)
	check("bulletin : barre bornée", v.Bar.Size.X.Scale == 1)
	check("bulletin : pas de cachet au dossier", not v.Stamp.Visible)
	BulletinView.setLamp(Kit, v, "blanche", Color3.new(1, 1, 1), false)
	check("bulletin : une seule ampoule", not v.Prev.Frame.Visible)
	BulletinView.setKeys(Kit, v, true)
end

-- Mode spectateur (SpectateView).
local spec = SpectateView.build(Kit, root)
check("spectateur caché au départ", not spec.Gui.Enabled)
SpectateView.set(Kit, spec, { Watching = true, Name = "Inès", State = "Cache", Index = 2, Count = 3 })
check("spectateur : nom", spec.Name.Text == "Inès" and spec.Row.Visible)
check(
	"spectateur : rang",
	string.find(spec.Top.Text, "2", 1, true) ~= nil and string.find(spec.Top.Text, "3", 1, true) ~= nil
)
check("spectateur : en cachette", (spec.State :: any).Texte.TextColor3 == C.Souffle)
check("spectateur : revenir à soi", spec.Toggle.Label.Text == "Revenir à toi")
check("spectateur : précédent et suivant", spec.Prev.Frame.Visible and spec.Next.Frame.Visible)
SpectateView.set(Kit, spec, { Watching = true, Name = "Lucas", State = "Emporte", Index = 1, Count = 1 })
check("spectateur : sur son épaule", (spec.State :: any).Texte.TextColor3 == C.Sang)
check("spectateur : un seul coéquipier", not spec.Prev.Frame.Visible and not spec.Next.Frame.Visible)
SpectateView.setKeys(Kit, spec, "Tactile")
check(
	"spectateur : flèches au téléphone",
	(spec.Prev.Key :: any).Lettre.Text == "‹" and (spec.Toggle.Key :: any).Lettre.Text == "×"
)
check("spectateur : aide au doigt", string.find(spec.Help.Text, "doigt", 1, true) ~= nil)
SpectateView.set(Kit, spec, { Watching = false })
SpectateView.setKeys(Kit, spec, "Manette")
check(
	"spectateur : sa propre vue",
	not spec.Row.Visible and not spec.Top.Visible and spec.Toggle.Label.Text == "Regarder tes coéquipiers"
)
check("spectateur : touche Y", string.find((spec.Toggle.Key :: any).Lettre.Text, "Y", 1, true) ~= nil)

-- Boutique (l'économat) : lignes, boutons, seconde chance.
local function shopModel(kind: string)
	if kind == "Reveil" then
		return Reveil.build({ Scale = 1, Anchored = true, Name = "Reveil" })
	end
	return Objets.build(kind, nil, true)
end
for _, kind in Objets.Shop do
	local model = Objets.build(kind, nil, true)
	check(`boutique : modèle {kind}`, model.PrimaryPart ~= nil and #model:GetChildren() >= 4)
end
local SHOP_ROWS = {}
for i, a in Config.Boutique.Articles do
	SHOP_ROWS[i] = {
		Cle = a.Cle,
		Nom = a.Nom,
		Description = a.Description,
		Prix = a.Prix,
		Stock = 0,
		Usable = false,
		Why = "Seulement pendant une partie.",
	}
end
local shop = ShopView.build(Kit, root)
do
	local key = SHOP_ROWS[1].Cle
	ShopView.prepare(Kit, shop, key)
	local row = shop.Rows[key]
	check("boutique : ligne prête d'avance, cachée", row ~= nil and row.Frame.Visible == false)
	ShopView.prepare(Kit, shop, key)
	check("boutique : préparée une seule fois", shop.Rows[key] == row)
end
ShopView.setRows(Kit, shop, SHOP_ROWS, shopModel)
check("boutique : une ligne par article", #shop.List:GetChildren() == #Config.Boutique.Articles + 1)
local first = shop.Rows[Config.Boutique.Articles[1].Cle]
check("boutique : prix en Robux", string.find((first.Buy :: any).Texte.Text, "R", 1, true) ~= nil)
check("boutique : rien à utiliser", not first.Use.Visible)
check("boutique : objet en 3D", first.Viewport:FindFirstChildWhichIsA("Model") ~= nil)
local rows2 = table.clone(SHOP_ROWS)
rows2[1] = table.clone(SHOP_ROWS[1])
rows2[1].Stock, rows2[1].Usable, rows2[1].Why = 2, true, nil
rows2[2] = table.clone(SHOP_ROWS[2])
rows2[2].Prix = nil
ShopView.setRows(Kit, shop, rows2, shopModel)
check("boutique : utiliser ce qu'on a", first.Use.Visible)
check("boutique : stock affiché", string.find(first.Status.Text, "2", 1, true) ~= nil)
local second = shop.Rows[Config.Boutique.Articles[2].Cle]
check("boutique : pas encore en vente", not second.Buy.Active)
check("boutique : fermée au départ", not shop.Panel.Visible)
ShopView.setOpen(shop, true)
check("boutique : ouverte", shop.Panel.Visible and shop.Shade.Visible)
check("boutique : la fenêtre libère la souris", shop.Close.Modal)
ShopView.setChip(Kit, shop, true, 76, "")
check(
	"boutique : bouton sous le bandeau, sans touche au doigt",
	shop.Chip.Position.Y.Offset == 76 and not shop.ChipKey.Visible
)
ShopView.setSursis(Kit, shop, {
	Left = 6,
	Total = 12,
	Options = {
		{ Cle = "Trousseau", Titre = "OUVRIR TOUTES LES CAGES", Prix = 75, Stock = 0, Key = "1" },
		{ Cle = "PassePartout", Titre = "M’ÉVADER SEUL", Prix = 25, Stock = 1, Key = "2" },
	},
})
check("seconde chance : visible", shop.Sursis.Visible and shop.Seconds.Text == "6")
near("seconde chance : anneau à moitié", shop.Ring.Right.Rotation, 180)
check("seconde chance : deux choix", shop.Options.Trousseau.Button.Visible and shop.Options.PassePartout.Button.Visible)
check(
	"seconde chance : stock à la place du prix",
	string.find(shop.Options.PassePartout.Sub.Text, "1", 1, true) ~= nil
)
ShopView.setSursis(
	Kit,
	shop,
	{ Left = 3, Total = 12, Options = { { Cle = "Trousseau", Titre = "X", Stock = 0, Key = "" } } }
)
check("seconde chance : choix caché", not shop.Options.PassePartout.Button.Visible)
ShopView.setSursis(Kit, shop, nil)
check("seconde chance : cachée", not shop.Sursis.Visible)
-- Rayons : seulement les lignes du rayon montré, onglets, touches.
local SHELF_OF = {}
for _, a in Config.Boutique.Articles do
	SHELF_OF[a.Cle] = a.Rayon
end
local function shelfRows(rows, shelfKey)
	local list = {}
	for _, r in rows do
		if SHELF_OF[r.Cle] == shelfKey then
			table.insert(list, r)
		end
	end
	return list
end
local function shelvesWith(counts)
	local list = {}
	for _, r in Config.Boutique.Rayons do
		table.insert(list, { Cle = r.Cle, Nom = r.Nom, Stock = counts[r.Cle] or 0 })
	end
	return list
end
ShopView.setRows(Kit, shop, shelfRows(SHOP_ROWS, "Discretion"), shopModel)
check(
	"boutique : seulement les lignes du rayon",
	shop.Rows.Chaussons.Frame.Visible and not shop.Rows.PassePartout.Frame.Visible
)
check("boutique : 3 lignes au plus par rayon", #shelfRows(SHOP_ROWS, "Discretion") <= ShopView.PerShelf)
ShopView.setShelves(Kit, shop, shelvesWith({ Evasion = 2 }), "Discretion", "Q", "R")
check("rayons : un onglet par rayon", shop.Tabs.Evasion ~= nil and shop.Tabs.Outils ~= nil)
check(
	"rayons : onglet choisi encadré",
	shop.Tabs.Discretion.Stroke.Transparency < 1 and shop.Tabs.Evasion.Stroke.Transparency == 1
)
check("rayons : objets qu'on y a", shop.Tabs.Evasion.Count.Visible and shop.Tabs.Evasion.Count.Text == "2")
check(
	"rayons : touches Q / R",
	shop.PrevKey.Visible and string.find((shop.NextKey :: any).Lettre.Text, "R", 1, true) ~= nil
)
ShopView.setShelves(Kit, shop, shelvesWith({}), "Outils", "", "")
check("rayons : sans touches au doigt", not shop.PrevKey.Visible and not shop.NextKey.Visible)
local withIcon = table.clone(shelfRows(SHOP_ROWS, "Outils")[1])
withIcon.Icone = "rbxassetid://117779169522655"
ShopView.setRows(Kit, shop, { withIcon }, shopModel)
local iconRow = shop.Rows[withIcon.Cle]
check("boutique : image du produit", iconRow.Image.Visible and not iconRow.Viewport.Visible)
-- Effets en cours.
ShopView.setEffects(Kit, shop, {
	{ Cle = "Chaussons", Texte = "CHAUSSONS", Reste = 41.2 },
	{ Cle = "Medaille", Texte = "MÉDAILLE AU COU" },
}, 44)
check("effets : visibles sous le bouton", shop.Effects.Visible and shop.Effects.Position.Y.Offset == 44)
check(
	"effets : secondes qui restent",
	string.find((string.gsub((shop.EffectChips.Chaussons :: any).Texte.Text, "%D", "")), "42", 1, true) ~= nil
)
ShopView.setEffects(Kit, shop, { { Cle = "Medaille", Texte = "MÉDAILLE AU COU" } }, 8)
check("effets : fini, caché", not shop.EffectChips.Chaussons.Visible and shop.EffectChips.Medaille.Visible)
ShopView.setEffects(Kit, shop, {}, 8)
check("effets : aucun", not shop.Effects.Visible)

-- Polices : seulement les trois familles, jamais d'espace fine en Special Elite.
local families = {
	["rbxasset://fonts/families/Merriweather.json"] = true,
	["rbxasset://fonts/families/SpecialElite.json"] = true,
	["rbxasset://fonts/families/RobotoCondensed.json"] = true,
}
local texts, badFont, badSpace = 0, 0, 0
for _, d in root:GetDescendants() do
	-- (les boutons sans texte gardent la police par défaut : on ne les compte pas)
	if d:IsA("TextLabel") or (d:IsA("TextButton") and (d :: any).Text ~= "") then
		texts += 1
		local family = (d :: any).FontFace.Family
		if not families[family] then
			badFont += 1
		end
		local t = (d :: any).Text
		if
			family == "rbxasset://fonts/families/SpecialElite.json"
			and (string.find(t, Kit.Thin, 1, true) or string.find(t, Kit.Hair, 1, true))
		then
			badSpace += 1
		end
	end
end
check("des textes ont été construits", texts > 30, tostring(texts))
check("polices de la charte seulement", badFont == 0, `{badFont} textes`)
check("pas d'espace fine en Special Elite", badSpace == 0, `{badSpace} textes`)

-- Export des scènes pour l'aperçu ------------------------------------------------------
local out = process.args[1]
if out then
	local PROPS = {
		"Name",
		"Visible",
		"Position",
		"Size",
		"AnchorPoint",
		"AutomaticSize",
		"ZIndex",
		"LayoutOrder",
		"BackgroundColor3",
		"BackgroundTransparency",
		"ClipsDescendants",
		"Rotation",
		"Text",
		"TextSize",
		"TextScaled",
		"MaxTextSize",
		"MinTextSize",
		"TextColor3",
		"TextTransparency",
		"TextXAlignment",
		"TextYAlignment",
		"TextWrapped",
		"RichText",
		"TextStrokeColor3",
		"TextStrokeTransparency",
		"FontFace",
		"Image",
		"ImageTransparency",
		"IgnoreGuiInset",
		"DisplayOrder",
		"Enabled",
		"SizeOffset",
		"Scale",
		"CornerRadius",
		"Color",
		"Thickness",
		"Transparency",
		"FillDirection",
		"Padding",
		"HorizontalAlignment",
		"VerticalAlignment",
		"SortOrder",
		"PaddingLeft",
		"PaddingRight",
		"PaddingTop",
		"PaddingBottom",
		"MinSize",
		"MaxSize",
	}
	local function encode(v: any): any
		local t = typeof(v)
		if t == "UDim2" then
			return { v.X.Scale, v.X.Offset, v.Y.Scale, v.Y.Offset }
		elseif t == "UDim" then
			return { v.Scale, v.Offset }
		elseif t == "Vector2" then
			return { v.X, v.Y }
		elseif t == "Color3" then
			return { v.R, v.G, v.B }
		elseif t == "EnumItem" then
			return v.Name
		elseif t == "Font" then
			return { v.Family, v.Weight.Name }
		elseif t == "NumberSequence" then
			local keys = {}
			for _, k in v.Keypoints do
				table.insert(keys, { k.Time, k.Value })
			end
			return keys
		elseif t == "ColorSequence" then
			return nil
		end
		return v
	end
	local function vector(v: Vector3): { number }
		return { v.X, v.Y, v.Z }
	end
	-- Contenu 3D d'un ViewportFrame (pièces, caméra, lumière) : apercu_ui.py le dessine.
	local function world(frame: Instance): any
		local parts = {}
		for _, d in frame:GetDescendants() do
			if d:IsA("BasePart") and d.Transparency < 1 then
				table.insert(parts, {
					Class = d.ClassName,
					CFrame = { d.CFrame:GetComponents() },
					Size = vector(d.Size),
					Color = encode(d.Color),
					Shape = if d:IsA("Part") then d.Shape.Name else nil,
					Material = d.Material.Name,
					Transparency = d.Transparency,
				})
			end
		end
		local camera = frame:FindFirstChildWhichIsA("Camera")
		local f = frame :: any
		return {
			Parts = parts,
			Camera = if camera
				then { CFrame = { camera.CFrame:GetComponents() }, FieldOfView = camera.FieldOfView }
				else nil,
			Ambient = encode(f.Ambient),
			LightColor = encode(f.LightColor),
			LightDirection = vector(f.LightDirection),
		}
	end
	local function dump(instance: Instance): any
		local node = { Class = instance.ClassName, Children = {} } :: any
		for _, prop in PROPS do
			local ok, value = pcall(function()
				return (instance :: any)[prop]
			end)
			if ok and value ~= nil and typeof(value) ~= "Instance" then
				node[prop] = encode(value)
			end
		end
		if instance:IsA("ViewportFrame") then
			node.World = world(instance)
			return node
		end
		for _, child in instance:GetChildren() do
			table.insert(node.Children, dump(child))
		end
		return node
	end

	local scenes = {}
	local function scene(name: string, w: number, h: number, build: (Instance) -> { any }?)
		local holder = Instance.new("Folder")
		local billboards = build(holder) or {}
		local scale = Kit.scaleFor(Vector2.new(w, h))
		for _, d in holder:GetDescendants() do
			if d:IsA("UIScale") and d.Name == "Echelle" then
				d.Scale = scale
			end
		end
		local guis = {}
		for _, gui in holder:GetChildren() do
			table.insert(guis, dump(gui))
		end
		local boards = {}
		for _, b in billboards do
			table.insert(boards, { At = { b.At.X, b.At.Y }, Gui = dump(b.Gui) })
		end
		table.insert(scenes, { Name = name, Width = w, Height = h, Inset = 58, Guis = guis, Billboards = boards })
	end

	local MOVE = { { "MAJ", "Courir" }, { "C", "S’accroupir" }, { "F", "Lampe torche" } }
	local HIDE = { { "E", "Sortir" }, { "ESPACE", "Retenir son souffle (maintenu)" } }
	local STEPS = {
		{ Text = "Voler la nourriture", Where = "chambre froide" },
		{ Text = "Trouver la clé du cadenas", Where = "un bureau ou le grenier" },
		{ Text = "Ouvrir la grande porte du hall" },
		{ Text = "S’enfuir avec la nourriture" },
	}
	local function steps(done: number)
		local list = {}
		for i, s in STEPS do
			list[i] = {
				Text = s.Text,
				Where = s.Where,
				State = if i <= done then "fait" elseif i == done + 1 then "actuel" else "afaire",
			}
		end
		return list
	end
	local function teamRows(view, rows)
		for i, r in rows do
			TeamView.setRow(Kit, view, tostring(i), i, r[1], r[2], r[3], r[4] or "")
		end
	end
	local function promptAt(holder, object, action, progress, blocked)
		local v = PromptView.build(Kit, nil)
		PromptView.set(Kit, v, object, action, "E", nil, false, blocked)
		PromptView.setProgress(Kit, v, progress)
		v.Gui.Parent = holder -- dans la scène, mais exporté à part
		return v
	end

	local function inventoryAt(holder, slots, key: string?, compact: boolean?, change: number?)
		local v = InventoryView.build(Kit, holder)
		InventoryView.setSlots(Kit, v, slots, makeModel)
		InventoryView.setCompact(v, compact == true)
		InventoryView.setChange(v, change)
		if change then
			InventoryView.setHint(Kit, v, "", "Changement des piles…")
		elseif key then
			InventoryView.setHint(Kit, v, key, "Changer les piles")
		end
		return v
	end

	scene("pc_inventaire", 1280, 720, function(holder)
		local h = HudView.build(Kit, holder)
		HudView.setTarget(h, 0, true)
		HudView.setGauge(Kit, h, "ENDURANCE", 1, C.Os, "", C.Os, nil, 0)
		HudView.setNoise(Kit, h, 1, "DISCRET", false, 1)
		HudView.setHints(Kit, h, "move", MOVE)
		HudView.setHintsAlpha(Kit, h, 0, 0)
		HudView.setWarning(Kit, h, "", 0)
		HudView.setBattery(Kit, h, 0, false, 1)
		ObjectivesView.set(Kit, ObjectivesView.build(Kit, holder), steps(2), {})
		inventoryAt(holder, {
			{ Kind = "Piles", Count = 3 },
			{ Kind = "Cle" },
			{ Kind = "Sac" },
			{ Kind = "Pain" },
			{ Kind = "Reveil", Held = true },
		}, nil, false, 0.6)
		return nil
	end)

	local function qteAt(holder, kind: string, hits: number, needle: number, paused: boolean, message: string, color)
		local q = QteView.build(Kit, holder)
		QteView.setInput(Kit, q, kind)
		QteView.setHits(Kit, q, hits, 3)
		QteView.setGauge(Kit, q, needle, 0.62, 0.2, paused)
		QteView.setMessage(Kit, q, message, color)
		return q
	end

	scene("pc_generateur", 1280, 720, function(holder)
		local h = HudView.build(Kit, holder)
		HudView.setTarget(h, 0, false)
		HudView.setGauge(Kit, h, "ENDURANCE", 1, C.Os, "", C.Os, nil, 0)
		HudView.setNoise(Kit, h, 2, "MARCHE", false, 1)
		HudView.setHints(Kit, h, "move", MOVE)
		HudView.setHintsAlpha(Kit, h, 0, 0)
		HudView.setWarning(Kit, h, "", 0)
		HudView.setBattery(Kit, h, 0.4, true, 1)
		ObjectivesView.set(Kit, ObjectivesView.build(Kit, holder), steps(1), {})
		inventoryAt(holder, { { Kind = "Piles" }, { Kind = "Sac" } })
		qteAt(holder, "Clavier", 1, 0.58, false, "Le moteur tousse…", C.Laiton)
		return nil
	end)

	scene("pc_generateur_rate", 1280, 720, function(holder)
		local h = HudView.build(Kit, holder)
		HudView.setTarget(h, 0, false)
		HudView.setGauge(Kit, h, "ENDURANCE", 1, C.Os, "", C.Os, nil, 0)
		HudView.setNoise(Kit, h, 2, "MARCHE", false, 1)
		HudView.setHints(Kit, h, "move", MOVE)
		HudView.setHintsAlpha(Kit, h, 0, 0)
		HudView.setWarning(Kit, h, "", 0)
		local q = qteAt(holder, "Manette", 0, 0, true, "Raté ! Le moteur pétarade et s’étouffe…", C.SangVif)
		QteView.setShake(q, -6)
		return nil
	end)

	scene("mobile_generateur", 844, 390, function(holder)
		local h = HudView.build(Kit, holder)
		HudView.setTarget(h, 0, false)
		HudView.setGauge(Kit, h, "ENDURANCE", 1, C.Os, "", C.Os, nil, 0)
		HudView.setNoise(Kit, h, 1, "DISCRET", false, 1)
		HudView.setHints(Kit, h, "touch", {})
		HudView.setHintsAlpha(Kit, h, 0, 0)
		HudView.setWarning(Kit, h, "", 0)
		ObjectivesView.set(Kit, ObjectivesView.build(Kit, holder), steps(1), {}, true)
		inventoryAt(holder, { { Kind = "Sac" } }, nil, true)
		qteAt(holder, "Tactile", 2, 0.7, false, "Il crachote… encore une fois !", C.Laiton)
		return nil
	end)

	scene("pc_exploration", 1280, 720, function(holder)
		local h = HudView.build(Kit, holder)
		HudView.setTarget(h, 0, true)
		HudView.setGauge(Kit, h, "ENDURANCE", 1, C.Os, "", C.Os, nil, 0)
		HudView.setNoise(Kit, h, 3, "MARCHE", false, 1)
		HudView.setHints(Kit, h, "move", MOVE)
		HudView.setHintsAlpha(Kit, h, 1, 0)
		HudView.setWarning(Kit, h, "", 0)
		ObjectivesView.set(Kit, ObjectivesView.build(Kit, holder), steps(1), {})
		HudView.setBattery(Kit, h, 0.55, true, 1)
		inventoryAt(holder, { { Kind = "Piles", Count = 2 }, { Kind = "Sac" }, { Kind = "Conserves" } }, "R")
		teamRows(TeamView.build(Kit, holder), {
			{ "Lucas", "LIBRE", C.OsPale },
			{ "Inès", "EN CACHETTE", C.Souffle },
			{ "Tom", "EN CAGE", C.Sang },
		})
		return nil
	end)

	scene("pc_invite", 1280, 720, function(holder)
		local h = HudView.build(Kit, holder)
		HudView.setTarget(h, 1, true)
		HudView.setGauge(Kit, h, "ENDURANCE", 0.22, C.Sang, "À BOUT DE SOUFFLE", C.Sang, 0.3, 1)
		HudView.setNoise(Kit, h, 1, "DISCRET", false, 1)
		HudView.setHints(Kit, h, "move", MOVE)
		HudView.setHintsAlpha(Kit, h, 0, 1)
		HudView.setWarning(Kit, h, "", 0)
		ObjectivesView.set(Kit, ObjectivesView.build(Kit, holder), steps(2), {})
		inventoryAt(holder, { { Kind = "Cle" }, { Kind = "Sac" } })
		teamRows(
			TeamView.build(Kit, holder),
			{ { "Lucas", "EN CAGE", C.Sang }, { "Inès", "LIBRE", C.OsPale, "CLÉ" } }
		)
		local p = promptAt(holder, "Cage", "Libérer", 0.62, false)
		p.Gui.Parent = nil
		return { { At = Vector2.new(690, 372), Gui = p.Gui } }
	end)

	scene("pc_cadenas", 1280, 720, function(holder)
		local h = HudView.build(Kit, holder)
		HudView.setTarget(h, 1, true)
		HudView.setGauge(Kit, h, "ENDURANCE", 1, C.Os, "", C.Os, nil, 0)
		HudView.setNoise(Kit, h, 0, "SILENCE", false, 1)
		HudView.setHints(Kit, h, "move", MOVE)
		HudView.setHintsAlpha(Kit, h, 0, 0)
		HudView.setWarning(Kit, h, "", 0)
		ObjectivesView.set(Kit, ObjectivesView.build(Kit, holder), steps(1), {})
		inventoryAt(holder, { { Kind = "Sac" } })
		local m = MessagesView.build(Kit, holder)
		MessagesView.note(Kit, m, "Inès est dehors — avec la nourriture ! Sortez vite.", C.Laiton)
		MessagesView.note(Kit, m, "C’est cadenassé. Il faut la clé du cadenas.", nil)
		local p = promptAt(holder, "Grande porte", "Il faut la clé", 0, true)
		p.Gui.Parent = nil
		return { { At = Vector2.new(660, 330), Gui = p.Gui } }
	end)

	scene("pc_poursuite", 1280, 720, function(holder)
		local h = HudView.build(Kit, holder)
		HudView.setTarget(h, 0, true)
		HudView.setGauge(Kit, h, "ENDURANCE", 0.64, C.Os, "", C.Os, nil, 1)
		HudView.setNoise(Kit, h, 5, "COURSE", true, 1)
		HudView.setHints(Kit, h, "move", MOVE)
		HudView.setHintsAlpha(Kit, h, 0, 1)
		HudView.setWarning(Kit, h, "", 0)
		ObjectivesView.set(Kit, ObjectivesView.build(Kit, holder), steps(0), {})
		local m = MessagesView.build(Kit, holder)
		MessagesView.setAlert(Kit, m, "COURS" .. Kit.Thin .. "!", "", C.SangVif, true)
		m.Alert.Visible = true
		return nil
	end)

	scene("pc_cachette", 1280, 720, function(holder)
		local h = HudView.build(Kit, holder)
		HudView.setTarget(h, 0, false)
		HudView.setGauge(Kit, h, "SOUFFLE", 0.7, C.Souffle, "", C.OsPale, nil, 1)
		HudView.setNoise(Kit, h, 1, "RESPIRATION", false, 1)
		HudView.setHints(Kit, h, "hide", HIDE)
		HudView.setHintsAlpha(Kit, h, 0.9, 1)
		HudView.setWarning(Kit, h, "RETIENS TON SOUFFLE", 0.85)
		return nil
	end)

	scene("pc_cage", 1280, 720, function(holder)
		local h = HudView.build(Kit, holder)
		HudView.setTarget(h, 0, true)
		HudView.setGauge(Kit, h, "ENDURANCE", 1, C.Os, "", C.Os, nil, 0)
		HudView.setNoise(Kit, h, 0, "SILENCE", false, 0)
		HudView.setHints(Kit, h, "move", MOVE)
		HudView.setHintsAlpha(Kit, h, 0, 0)
		HudView.setWarning(Kit, h, "", 0)
		teamRows(
			TeamView.build(Kit, holder),
			{ { "Lucas", "LIBRE", C.OsPale }, { "Inès", "SUR SON ÉPAULE", C.Sang } }
		)
		local m = MessagesView.build(Kit, holder)
		MessagesView.setBand(Kit, m, "DANS UNE CAGE", "Un coéquipier peut ouvrir la porte de ta cage.", C.SangVif)
		m.Band.Visible = true
		MessagesView.note(Kit, m, "Moui emporte Inès !", C.SangVif)
		return nil
	end)

	scene("fin_defaite", 1280, 720, function(holder)
		local m = MessagesView.build(Kit, holder)
		MessagesView.setEnd(Kit, m, false, "Moui Barley garde l’internat.", "Tout le monde a été attrapé.", 6)
		m.End.Visible = true
		return nil
	end)

	scene("fin_victoire", 1280, 720, function(holder)
		local m = MessagesView.build(Kit, holder)
		MessagesView.setEnd(
			Kit,
			m,
			true,
			"Vous avez quitté l’internat.",
			"Avec la nourriture… mais 1 joueur est resté dans les cages.",
			8
		)
		m.End.Visible = true
		return nil
	end)

	local LOBBY = {
		{ Name = "Toi", Ready = false, Me = true },
		{ Name = "Inès", Ready = true, Me = false },
		{ Name = "Lucas", Ready = true, Me = false },
	}
	scene("pc_parloir", 1280, 720, function(holder)
		local l = LobbyView.build(Kit, holder)
		LobbyView.setPlace(Kit, l, "PORTE 2 · GRAND PARLOIR", "Registre des entrées")
		LobbyView.setRows(Kit, l, LOBBY)
		LobbyView.setNight(Kit, l, { Level = "Cauchemar", Votes = 2, Total = 3, Mine = "Cauchemar" })
		LobbyView.setFooter(Kit, l, "attente", { Ready = 2, Total = 3, MeReady = false, Left = 42 })
		local p = promptAt(holder, "Registre", "Signer", 0.4, false)
		p.Gui.Parent = nil
		return { { At = Vector2.new(640, 470), Gui = p.Gui } }
	end)

	scene("pc_parloir_depart", 1280, 720, function(holder)
		local l = LobbyView.build(Kit, holder)
		local rows = table.clone(LOBBY)
		rows[1] = { Name = "Toi", Ready = true, Me = true }
		LobbyView.setRows(Kit, l, rows)
		LobbyView.setNight(Kit, l, { Level = "Normal", Votes = 0, Total = 3 })
		LobbyView.setFooter(Kit, l, "depart", { Left = 3.4, MeReady = true })
		return nil
	end)

	scene("pc_parloir_portes", 1280, 720, function(holder)
		local l = LobbyView.build(Kit, holder)
		LobbyView.setPlace(Kit, l, "GRAND PARLOIR DE L’INTERNAT", "Choisis ta porte")
		LobbyView.setRows(Kit, l, {
			{ Name = "Porte 1", Ready = true, Me = false, State = "3 / 4" },
			{ Name = "Porte 2", Ready = false, Me = false, State = "complet · 4 / 4" },
			{ Name = "Porte 3", Ready = false, Me = false, State = "en route…" },
			{ Name = "Porte 4", Ready = false, Me = false, State = "0 / 4" },
		})
		l.Night.Visible = false
		LobbyView.setFooter(Kit, l, "choix", { Places = 4 })
		return nil
	end)

	scene("pc_parloir_voyage", 1280, 720, function(holder)
		local l = LobbyView.build(Kit, holder)
		LobbyView.setPlace(Kit, l, "PORTE 3 · GRAND PARLOIR", "Registre des entrées")
		LobbyView.setRows(Kit, l, {
			{ Name = "Toi", Ready = true, Me = true },
			{ Name = "Inès", Ready = true, Me = false },
		})
		LobbyView.setNight(Kit, l, { Level = "Cauchemar", Votes = 2, Total = 2, Mine = "Cauchemar" })
		LobbyView.setFooter(Kit, l, "voyage", {})
		LobbyView.setBlack(l, 0.55, "En route pour l’internat…")
		return nil
	end)

	scene("pc_parloir_encours", 1280, 720, function(holder)
		local l = LobbyView.build(Kit, holder)
		LobbyView.setRows(Kit, l, { { Name = "Toi", Ready = false, Me = true } })
		LobbyView.setNight(Kit, l, { Level = "Facile", Votes = 0, Total = 1, InGame = true })
		LobbyView.setFooter(Kit, l, "encours", {})
		return nil
	end)

	scene("pc_page", 1280, 720, function(holder)
		local h = HudView.build(Kit, holder)
		HudView.setTarget(h, 0, true)
		local v = NoteView.build(Kit, holder)
		v.Gui.Enabled = true
		NoteView.set(Kit, v, Pages[5], 5, #Pages, 5, true, true, true)
		NoteView.setKeys(Kit, v, false)
		return nil
	end)

	local SHEET = {
		Repere = "INTERNAT MOUI BARLEY  ·  1963",
		Titre = "Bulletin de la nuit",
		Lignes = {
			{ "Discrétion", "12 / 20" },
			{ "Camaraderie", "17 / 20" },
			{ "Courage", "20 / 20" },
			{ "Butin", "14 / 20" },
			{ "Moyenne", "15,8 / 20" },
		},
		Cachet = "TABLEAU D’HONNEUR",
		Texte = "« A vidé un extincteur sur Moui pour sauver un camarade. J’hésite entre la punition et la médaille. »",
		Signature = "Le directeur",
		Conseil = "Trois chiffres à la craie, et le coffre du directeur s’ouvre. Il y garde un double de la clé.",
		Gain = "+ 142 bons points",
		Detail = "partie +82, jour +25, série de 2 jours +5, défis +30",
		Grade = "Demi-pensionnaire",
		Suivant = "Pensionnaire",
		Compte = "512 / 750",
		Avance = 0.4,
		Defis = {
			{ Texte = "Aveugle Moui avec un extincteur", Fait = 1, But = 1 },
			{ Texte = "Lis 2 pages cachées dans l’internat", Fait = 1, But = 2 },
			{ Texte = "Libère 2 coéquipiers", Fait = 0, But = 2 },
		},
	}
	local function bulletinScene(name: string, width: number, height: number, fit: number)
		scene(name, width, height, function(holder)
			local v = BulletinView.build(Kit, holder)
			v.Gui.Enabled = true
			BulletinView.set(Kit, v, SHEET)
			BulletinView.setLamp(Kit, v, "ambrée", Color3.fromRGB(255, 196, 120), true)
			BulletinView.setKeys(Kit, v, fit < 1)
			BulletinView.setFit(v, fit)
			return nil
		end)
	end
	bulletinScene("pc_bulletin", 1280, 720, 1)
	bulletinScene("mobile_bulletin", 844, 390, 0.68)

	local function safeScene(name: string, width: number, height: number, kind: string)
		scene(name, width, height, function(holder)
			local v = CoffreView.build(Kit, holder)
			v.Gui.Enabled = true
			CoffreView.setWheels(Kit, v, { 7, 4, 3 }, 2, { [1] = 7, [3] = 3 })
			CoffreView.setMessage(Kit, v, "Trois chiffres, tracés à la craie quelque part dans l’internat.")
			CoffreView.setInput(Kit, v, kind)
			return nil
		end)
	end
	safeScene("pc_coffre", 1280, 720, "Clavier")
	safeScene("mobile_coffre", 844, 390, "Tactile")

	scene("pc_signaux", 1280, 720, function(holder)
		local h = HudView.build(Kit, holder)
		HudView.setTarget(h, 0, true)
		HudView.setGauge(Kit, h, "ENDURANCE", 1, C.Os, "", C.Os, nil, 0)
		HudView.setNoise(Kit, h, 2, "DISCRET", false, 1)
		HudView.setHints(Kit, h, "move", MOVE)
		HudView.setHintsAlpha(Kit, h, 0, 0)
		HudView.setWarning(Kit, h, "", 0)
		teamRows(TeamView.build(Kit, holder), { { "Lucas", "LIBRE", C.OsPale }, { "Inès", "EN CAGE", C.SangVif } })
		local marks = Kit.screen("Signaux", 3, holder, true)
		for _, m in
			{
				{ 0.34, 0.46, "MOUI EST LÀ !", C.SangVif, "Lucas  ·  14 m" },
				{ 0.62, 0.6, "PROVISIONS", C.Laiton, "Toi  ·  6 m" },
				{ 0.8, 0.36, "À L’AIDE !", C.SangVif, "Inès  ·  41 m" },
			}
		do
			local spot = Kit.make("Frame", {
				Position = UDim2.fromScale(m[1], m[2]),
				Size = UDim2.fromOffset(SignalView.Size.X, SignalView.Size.Y),
				AnchorPoint = Vector2.new(0.5, 0.75),
				BackgroundTransparency = 1,
			}, marks)
			local v = SignalView.build(Kit, spot)
			SignalView.set(Kit, v, m[3], m[4])
			SignalView.setDetail(v, m[5])
		end
		return nil
	end)

	scene("mobile_page", 844, 390, function(holder)
		local v = NoteView.build(Kit, holder)
		v.Gui.Enabled = true
		NoteView.set(Kit, v, Pages[8], 8, #Pages, 2, false, true, false)
		NoteView.setKeys(Kit, v, true)
		NoteView.setFit(v, 0.62)
		return nil
	end)

	scene("pc_spectateur", 1280, 720, function(holder)
		local h = HudView.build(Kit, holder)
		HudView.setTarget(h, 0, false)
		HudView.setGauge(Kit, h, "ENDURANCE", 1, C.Os, "", C.Os, nil, 0)
		HudView.setNoise(Kit, h, 0, "SILENCE", false, 0)
		HudView.setHints(Kit, h, "move", MOVE)
		HudView.setHintsAlpha(Kit, h, 0, 0)
		HudView.setWarning(Kit, h, "", 0)
		teamRows(TeamView.build(Kit, holder), { { "Lucas", "LIBRE", C.OsPale }, { "Inès", "EN CACHETTE", C.Souffle } })
		local m = MessagesView.build(Kit, holder)
		MessagesView.setBand(Kit, m, "DANS UNE CAGE", "Un coéquipier peut ouvrir la porte de ta cage.", C.SangVif)
		m.Band.Visible = true
		local v = SpectateView.build(Kit, holder)
		v.Gui.Enabled = true
		SpectateView.set(Kit, v, { Watching = true, Name = "Inès", State = "Cache", Index = 2, Count = 2 })
		SpectateView.setKeys(Kit, v, "Clavier")
		return nil
	end)

	scene("pc_spectateur_soi", 1280, 720, function(holder)
		local m = MessagesView.build(Kit, holder)
		MessagesView.setBand(Kit, m, "DEHORS", "Tu as quitté l’internat. Attends tes coéquipiers…", C.Laiton)
		m.Band.Visible = true
		local v = SpectateView.build(Kit, holder)
		v.Gui.Enabled = true
		SpectateView.set(Kit, v, { Watching = false })
		SpectateView.setKeys(Kit, v, "Clavier")
		return nil
	end)

	scene("mobile_spectateur", 844, 390, function(holder)
		local h = HudView.build(Kit, holder)
		HudView.setTarget(h, 0, false)
		HudView.setGauge(Kit, h, "ENDURANCE", 1, C.Os, "", C.Os, nil, 0)
		HudView.setNoise(Kit, h, 0, "SILENCE", false, 0)
		HudView.setHints(Kit, h, "touch", {})
		HudView.setHintsAlpha(Kit, h, 0, 0)
		HudView.setWarning(Kit, h, "", 0)
		local m = MessagesView.build(Kit, holder)
		MessagesView.setBand(Kit, m, "DANS UNE CAGE", "Un coéquipier peut ouvrir la porte de ta cage.", C.SangVif)
		m.Band.Visible = true
		local t = TouchView.build(Kit, holder)
		for _, name in { "Courir", "Accroupi", "Lampe" } do
			TouchView.button(Kit, t, name, string.upper(name))
		end
		TouchView.place(t, Vector2.new(844 - 60, 390 - 55), 70, { "Courir", "Accroupi", "Lampe" })
		local v = SpectateView.build(Kit, holder)
		v.Gui.Enabled = true
		SpectateView.set(Kit, v, { Watching = true, Name = "Lucas", State = "Emporte", Index = 1, Count = 2 })
		SpectateView.setKeys(Kit, v, "Tactile")
		return nil
	end)

	scene("intro", 1280, 720, function(holder)
		local m = MessagesView.build(Kit, holder)
		MessagesView.setIntroNight(Kit, m, "Cauchemar")
		m.Intro.Visible = true
		return nil
	end)

	scene("intro_consigne", 1280, 720, function(holder)
		local m = MessagesView.build(Kit, holder)
		MessagesView.setIntroNight(Kit, m, "Normal")
		MessagesView.setIntroRule(Kit, m, "Le couvre-feu", "Quand la cloche sonne, cache-toi ou ne bouge plus.")
		m.Intro.Visible = true
		return nil
	end)

	scene("mobile_exploration", 844, 390, function(holder)
		local h = HudView.build(Kit, holder)
		HudView.setTarget(h, 0, true)
		HudView.setGauge(Kit, h, "ENDURANCE", 0.48, C.Os, "", C.Os, nil, 1)
		HudView.setNoise(Kit, h, 5, "COURSE", true, 1)
		HudView.setHints(Kit, h, "touch", {})
		HudView.setHintsAlpha(Kit, h, 0, 1)
		HudView.setWarning(Kit, h, "", 0)
		ObjectivesView.set(Kit, ObjectivesView.build(Kit, holder), steps(1), {}, true)
		HudView.setBattery(Kit, h, 0.12, true, 1)
		inventoryAt(holder, { { Kind = "Piles" }, { Kind = "Pain" } }, nil, true)
		teamRows(TeamView.build(Kit, holder), { { "Lucas", "LIBRE", C.OsPale } })
		local t = TouchView.build(Kit, holder)
		for _, name in { "Courir", "Accroupi", "Lampe" } do
			TouchView.button(Kit, t, name, string.upper(name))
		end
		TouchView.place(t, Vector2.new(844 - 60, 390 - 55), 70, { "Courir", "Accroupi", "Lampe" })
		TouchView.setActive(Kit, t.Buttons.Courir, true)
		local p = promptAt(holder, "Casier", "Se cacher", 0, false)
		PromptView.set(Kit, p, "Casier", "Se cacher", "E", nil, true, false)
		p.Gui.Parent = nil
		return { { At = Vector2.new(470, 190), Gui = p.Gui } }
	end)

	scene("mobile_cachette", 844, 390, function(holder)
		local h = HudView.build(Kit, holder)
		HudView.setTarget(h, 0, false)
		HudView.setGauge(Kit, h, "SOUFFLE", 0.12, C.Sang, "TU HALÈTES", C.Sang, 0.35, 1)
		HudView.setNoise(Kit, h, 4, "HALÈTEMENT", true, 1)
		HudView.setHints(Kit, h, "touch", {})
		HudView.setHintsAlpha(Kit, h, 0, 1)
		HudView.setWarning(Kit, h, "TU HALÈTES… IL VA T’ENTENDRE", 1)
		local t = TouchView.build(Kit, holder)
		TouchView.button(Kit, t, "Souffle", "SOUFFLE")
		TouchView.button(Kit, t, "Sortir", "SORTIR")
		TouchView.place(t, Vector2.new(844 - 60, 390 - 55), 70, { "Souffle", "Sortir" })
		return nil
	end)

	local function shopAt(holder, rows, open: boolean, chipTop: number?, keyName: string?, shelfKey: string?)
		local v = ShopView.build(Kit, holder)
		local current = shelfKey or "Evasion"
		local counts = {}
		for _, r in rows do
			counts[SHELF_OF[r.Cle]] = (counts[SHELF_OF[r.Cle]] or 0) + r.Stock
		end
		local touch = keyName == ""
		ShopView.setShelves(Kit, v, shelvesWith(counts), current, if touch then "" else "Q", if touch then "" else "R")
		ShopView.setRows(Kit, v, shelfRows(rows, current), shopModel)
		ShopView.setFooter(
			Kit,
			v,
			true,
			true,
			"Invite un ami : quand il arrive par ton invitation, vous recevez chacun 1 passe-partout."
		)
		ShopView.setOpen(v, open)
		ShopView.setKeys(Kit, v, keyName or "B")
		ShopView.setChip(Kit, v, chipTop ~= nil and not open, chipTop or 8, keyName or "B")
		return v
	end
	local function rowsWith(changes)
		local list = {}
		for i, r in SHOP_ROWS do
			list[i] = table.clone(r)
			for k, v in changes[r.Cle] or {} do
				list[i][k] = v
			end
		end
		return list
	end

	scene("pc_boutique", 1280, 720, function(holder)
		local l = LobbyView.build(Kit, holder)
		LobbyView.setRows(Kit, l, LOBBY)
		LobbyView.setNight(Kit, l, { Level = "Normal", Votes = 1, Total = 3, Mine = "Normal" })
		LobbyView.setFooter(Kit, l, "attente", { Ready = 1, Total = 3, MeReady = false, Left = 51 })
		shopAt(holder, rowsWith({ PassePartout = { Stock = 1 } }), true, 8)
		return nil
	end)

	scene("pc_parloir_economat", 1280, 720, function(holder)
		local l = LobbyView.build(Kit, holder)
		LobbyView.setRows(Kit, l, LOBBY)
		LobbyView.setNight(Kit, l, { Level = "Normal", Votes = 1, Total = 3, Mine = "Normal" })
		LobbyView.setFooter(Kit, l, "attente", { Ready = 1, Total = 3, MeReady = false, Left = 51 })
		shopAt(holder, SHOP_ROWS, false, 8)
		return nil
	end)

	scene("pc_boutique_cage", 1280, 720, function(holder)
		local h = HudView.build(Kit, holder)
		HudView.setTarget(h, 0, true)
		HudView.setGauge(Kit, h, "ENDURANCE", 1, C.Os, "", C.Os, nil, 0)
		HudView.setNoise(Kit, h, 0, "SILENCE", false, 0)
		HudView.setHints(Kit, h, "move", MOVE)
		HudView.setHintsAlpha(Kit, h, 0, 0)
		HudView.setWarning(Kit, h, "", 0)
		local m = MessagesView.build(Kit, holder)
		MessagesView.setBand(Kit, m, "DANS UNE CAGE", "Un coéquipier peut ouvrir la porte de ta cage.", C.SangVif)
		m.Band.Visible = true
		shopAt(
			holder,
			rowsWith({
				PassePartout = { Stock = 1, Usable = true, Why = nil },
				Trousseau = { Usable = true, Why = nil },
				Piles = { Why = "Seulement libre dans l’internat." },
				Reveil = { Why = "Seulement libre dans l’internat." },
			}),
			true,
			76
		)
		return nil
	end)

	local SURSIS = {
		Left = 8.4,
		Total = 12,
		Options = {
			{ Cle = "Trousseau", Titre = "OUVRIR TOUTES LES CAGES", Prix = 75, Stock = 0, Key = "1" },
			{ Cle = "PassePartout", Titre = "M’ÉVADER SEUL", Prix = 25, Stock = 1, Key = "2" },
		},
	}
	scene("pc_seconde_chance", 1280, 720, function(holder)
		local m = MessagesView.build(Kit, holder)
		MessagesView.setBand(Kit, m, "DANS UNE CAGE", "Un coéquipier peut ouvrir la porte de ta cage.", C.SangVif)
		m.Band.Visible = true
		local v = shopAt(holder, SHOP_ROWS, false, nil)
		ShopView.setSursis(Kit, v, SURSIS)
		return nil
	end)

	scene("mobile_boutique", 844, 390, function(holder)
		shopAt(
			holder,
			rowsWith({
				Piles = { Stock = 2, Usable = true, Why = nil },
				Fusible = { Usable = true, Why = nil },
				Plan = { Usable = true, Why = nil },
			}),
			true,
			8,
			"",
			"Outils"
		)
		return nil
	end)

	-- En pleine partie : rayon DISCRÉTION, chaussons en stock, médaille déjà au cou.
	scene("pc_boutique_discretion", 1280, 720, function(holder)
		local v = shopAt(
			holder,
			rowsWith({
				Chaussons = { Stock = 1, Usable = true, Why = nil },
				Sels = { Usable = true, Why = nil },
				Reveil = { Usable = true, Why = nil },
				Medaille = { Stock = 1, Why = "Tu la portes déjà." },
			}),
			true,
			8,
			"B",
			"Discretion"
		)
		ShopView.setEffects(Kit, v, { { Cle = "Medaille", Texte = "MÉDAILLE AU COU" } }, 8)
		return nil
	end)

	-- Panneau d'administration : fournitures pour un autre joueur, puis réglages de Moui.
	local function adminAt(holder, tabKey: string, choice: string?, on, note: string, ok: boolean, keys)
		local v = AdminView.build(Kit, holder)
		AdminView.setVersion(v, 76)
		AdminView.setTabs(Kit, v, Admin.Tabs, tabKey)
		AdminView.setTarget(Kit, v, choice, "Lucas · EN CAGE")
		local cells = {}
		for _, a in Admin.actions(Config.Boutique.Articles) do
			if a.Onglet == tabKey then
				local state = on[a.Cle]
				table.insert(cells, { Cle = a.Cle, Nom = a.Nom, Detail = state or a.Detail, Actif = state ~= nil })
			end
		end
		AdminView.setCells(Kit, v, cells)
		AdminView.setNote(Kit, v, note, ok)
		AdminView.setTest(v, tabKey ~= "Fournitures")
		AdminView.setKeys(Kit, v, keys[1], keys[2], keys[3])
		AdminView.setOpen(v, true)
		AdminView.setChip(Kit, v, false, "")
		return v
	end
	scene("pc_admin", 1280, 720, function(holder)
		adminAt(
			holder,
			"Fournitures",
			"Autre",
			{ ["Stock:Trousseau"] = "En stock : 6", ["Stock:Medaille"] = "En stock : 1" },
			"Fait pour Lucas : Trousseau du surveillant.",
			true,
			{ "P", "Q", "R" }
		)
		return nil
	end)
	scene("pc_admin_moui", 1280, 720, function(holder)
		adminAt(
			holder,
			"Moui",
			nil,
			{ Figer = "Figé : appuie pour le libérer" },
			"Moui est figé : libère-le d’abord.",
			false,
			{ "P", "Q", "R" }
		)
		return nil
	end)
	scene("mobile_admin", 844, 390, function(holder)
		adminAt(holder, "Lieux", "Moi", {}, "Fait pour toi : Chaufferie.", true, { "", "", "" })
		return nil
	end)
	scene("pc_admin_bouton", 1280, 720, function(holder)
		local h = HudView.build(Kit, holder)
		HudView.setTarget(h, 0, true)
		ObjectivesView.set(Kit, ObjectivesView.build(Kit, holder), steps(1), {})
		teamRows(TeamView.build(Kit, holder), { { "Lucas", "LIBRE", C.OsPale } })
		local s = shopAt(holder, SHOP_ROWS, false, 8)
		ShopView.setEffects(Kit, s, { { Cle = "Medaille", Texte = "MÉDAILLE AU COU" } }, 44)
		AdminView.setChip(Kit, AdminView.build(Kit, holder), true, "P")
		return nil
	end)

	-- Effets en cours pendant l'exploration (bouton du haut caché).
	scene("pc_effets", 1280, 720, function(holder)
		local h = HudView.build(Kit, holder)
		HudView.setTarget(h, 0, true)
		HudView.setGauge(Kit, h, "ENDURANCE", 1, C.Os, "", C.Os, nil, 0)
		HudView.setNoise(Kit, h, 1, "ACCROUPI", false, 1)
		HudView.setHints(Kit, h, "move", MOVE)
		HudView.setHintsAlpha(Kit, h, 0, 0)
		HudView.setWarning(Kit, h, "", 0)
		ObjectivesView.set(Kit, ObjectivesView.build(Kit, holder), steps(1), {})
		HudView.setBattery(Kit, h, 0.8, true, 1)
		teamRows(TeamView.build(Kit, holder), {
			{ "Lucas", "LIBRE", C.OsPale },
			{ "Inès", "EN CACHETTE", C.Souffle },
		})
		local v = shopAt(holder, SHOP_ROWS, false, nil)
		ShopView.setEffects(Kit, v, {
			{ Cle = "Medaille", Texte = "MÉDAILLE AU COU" },
			{ Cle = "Chaussons", Texte = "CHAUSSONS", Reste = 42 },
			{ Cle = "Sels", Texte = "SELS", Reste = 4 },
			{ Cle = "Plan", Texte = "PLAN", Reste = 15 },
		}, 8)
		return nil
	end)

	scene("mobile_seconde_chance", 844, 390, function(holder)
		local m = MessagesView.build(Kit, holder)
		MessagesView.setBand(Kit, m, "DANS UNE CAGE", "Un coéquipier peut ouvrir la porte de ta cage.", C.SangVif)
		m.Band.Visible = true
		local v = shopAt(holder, SHOP_ROWS, false, nil, "")
		local data = table.clone(SURSIS)
		data.Options = {
			{ Cle = "Trousseau", Titre = "OUVRIR TOUTES LES CAGES", Prix = 75, Stock = 0, Key = "" },
			{ Cle = "PassePartout", Titre = "M’ÉVADER SEUL", Prix = 25, Stock = 1, Key = "" },
		}
		ShopView.setSursis(Kit, v, data)
		return nil
	end)

	if not fs.isDir(out) then
		fs.writeDir(out)
	end
	fs.writeFile(out .. "/scenes.json", serde.encode("json", scenes, true))
	print(`{#scenes} scènes exportées dans {out}/scenes.json`)
end

Check.finish("Interface")
