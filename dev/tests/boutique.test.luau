-- Boutique de l'internat (Config.Boutique, Shared/Boutique). Lancer :
-- lune run dev/tests/boutique.test.luau [articles.json]
-- Avec un chemin, exporte aussi les articles (tools/create_products.py s'en sert).
local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")
local Check = require("./lib/check")
local load = require("./lib/load")

local Config = load("src/shared/Config.luau")
local Boutique = load("src/shared/Boutique.luau")
local check = Check.check
local B = Config.Boutique

-- Réglages -----------------------------------------------------------------------------
local seen = {}
for _, a in B.Articles do
	check(`{a.Cle} : clé unique`, not seen[a.Cle])
	seen[a.Cle] = true
	check(`{a.Cle} : clé en lettres simples`, string.match(a.Cle, "^%w+$") ~= nil)
	check(`{a.Cle} : nom (50 caractères au plus)`, typeof(a.Nom) == "string" and utf8.len(a.Nom) <= 50)
	check(
		`{a.Cle} : description sur une ligne de la boutique`,
		typeof(a.Description) == "string" and #a.Description > 10 and utf8.len(a.Description) <= 52
	)
	check(
		`{a.Cle} : prix conseillé (1 Robux au moins)`,
		typeof(a.Prix) == "number" and a.Prix >= 1 and a.Prix % 1 == 0
	)
	check(`{a.Cle} : limite par partie`, (a.Max or a.MaxEquipe or 0) >= 1)
	check(`{a.Cle} : id forcé valide`, a.Id == nil or (typeof(a.Id) == "number" and a.Id >= 0))
end
for _, key in { "PassePartout", "Trousseau", "Piles", "Reveil", "Chaussons", "Sels", "Medaille", "Plan", "Fusible" } do
	check(`article {key} attendu par ShopService`, Boutique.article(B, key) ~= nil)
end
-- Rayons : chaque article dans un rayon connu, au plus 3 par rayon (ShopView.PerShelf).
local shelves = {}
for _, r in B.Rayons do
	check(`rayon {r.Cle} : nom`, typeof(r.Nom) == "string" and #r.Nom > 0)
	shelves[r.Cle] = true
	local n = #Boutique.shelf(B, r.Cle)
	check(`rayon {r.Cle} : 1 à 3 articles (une page de la fenêtre)`, n >= 1 and n <= 3, n)
end
for _, a in B.Articles do
	check(`{a.Cle} : rayon connu`, shelves[a.Rayon] == true, a.Rayon)
end
check("au plus 4 rayons (onglets)", #B.Rayons >= 1 and #B.Rayons <= 4)
check("effets : durées", B.Effets.Chaussons > 0 and B.Effets.Sels > 0 and B.Effets.Plan > 0)
check("feutre : moins de bruit", B.Feutre > 0 and B.Feutre < 1)
check("médaille : Moui étourdi un instant", B.MedailleEtourdi > 0 and B.MedailleEtourdi <= 10)
check("cadeau de parrainage : un article", Boutique.article(B, B.Parrainage.Cadeau) ~= nil)
check("parrainage : au moins 1", B.Parrainage.Nombre >= 1 and B.Parrainage.Max >= 1)
check("seconde chance : quelques secondes", B.Sursis >= 5 and B.Sursis <= 30)
check("Moui étourdi : quelques secondes", B.Etourdi > 0 and B.Etourdi <= 20)
check("magasin à part", B.Magasin ~= Config.Pages.Magasin and B.Magasin ~= Config.Badges.Magasin)
-- Les noms doivent se distinguer une fois simplifiés (reconnaissance par le nom).
local names = {}
for _, a in B.Articles do
	local n = Boutique.normalize(a.Nom)
	check(`{a.Cle} : nom reconnaissable`, #n >= 4 and not names[n], n)
	names[n] = true
end

-- Noms des produits ---------------------------------------------------------------------
check("nom simplifié", Boutique.normalize("Réveil remonté") == "reveilremonte")
check("tirets et majuscules ignorés", Boutique.normalize("PASSE-partout") == Boutique.normalize("Passe partout"))
check("cédille et œ", Boutique.normalize("Façon Œuvre") == "faconoeuvre")
local products = Boutique.match(B.Articles, {
	{ Name = "passe partout", Id = 111, Prix = 25, Icone = 117779169522655 },
	{ Name = "Trousseau du Surveillant", Id = 222, Prix = 75 },
	{ Name = "Autre chose", Id = 333, Prix = 5 },
	{ Name = "Reveil", Id = 444, Prix = 10 }, -- par sa clé
})
check("produit reconnu par son nom", products.PassePartout and products.PassePartout.Id == 111)
check("prix du produit", products.Trousseau and products.Trousseau.Prix == 75)
check("produit reconnu par la clé", products.Reveil and products.Reveil.Id == 444)
check("produit absent", products.Piles == nil)
check("image du produit", products.PassePartout and products.PassePartout.Icone == 117779169522655)
check("sans image", products.Trousseau and products.Trousseau.Icone == nil)
check("grand id lisible", Boutique.decode("PassePartout=117779169522655").PassePartout == 117779169522655)
local forced = Boutique.match(
	{ { Cle = "Piles", Nom = "Piles neuves", Id = 999 } },
	{ { Name = "x", Id = 999, Prix = 7 } }
)
check("id forcé", forced.Piles and forced.Piles.Id == 999 and forced.Piles.Prix == 7)

-- Attributs -----------------------------------------------------------------------------
local text = Boutique.encode({ Trousseau = 1, PassePartout = 2, Piles = 0 })
check("encodage trié, sans zéro", text == "PassePartout=2,Trousseau=1", text)
local back = Boutique.decode(text)
check("décodage", back.PassePartout == 2 and back.Trousseau == 1 and back.Piles == nil)
check("décodage vide", next(Boutique.decode(nil)) == nil and next(Boutique.decode("")) == nil)

-- Utilisation ---------------------------------------------------------------------------
local function ctx(extra)
	local c = {
		Phase = "Partie",
		Etat = nil,
		Prisonniers = 0,
		Utilises = {},
		Equipe = {},
		Pile = 50,
		Piles = 0,
		LampeMax = 100,
		LampePleine = 0.9,
		Reserve = 3,
	}
	for k, v in extra or {} do
		c[k] = v
	end
	return c
end
local function can(key, extra)
	return (Boutique.usable(B, key, ctx(extra)))
end
check("passe-partout : en cage", can("PassePartout", { Etat = "Prisonnier", Prisonniers = 1 }))
check("passe-partout : pas libre", not can("PassePartout"))
check("passe-partout : pas au parloir", not can("PassePartout", { Etat = "Prisonnier", Phase = "Attente" }))
check(
	"passe-partout : limite par partie",
	not can(
		"PassePartout",
		{ Etat = "Prisonnier", Utilises = { PassePartout = Boutique.article(B, "PassePartout").Max } }
	)
)
check("passe-partout : pas après la fin", not can("PassePartout", { Etat = "Prisonnier", Fini = true }))
check("trousseau : un coéquipier en cage", can("Trousseau", { Prisonniers = 1 }))
check("trousseau : dehors aussi", can("Trousseau", { Etat = "Sorti", Prisonniers = 2 }))
check("trousseau : personne en cage", not can("Trousseau"))
check("trousseau : une fois pour l'équipe", not can("Trousseau", { Prisonniers = 1, Equipe = { Trousseau = 1 } }))
check("trousseau : pas depuis le parloir", not can("Trousseau", { Etat = "Attente", Prisonniers = 1 }))
check("piles : libre", can("Piles"))
check("piles : caché, non", not can("Piles", { Cache = true }))
check("piles : tout est plein", not can("Piles", { Pile = 100, Piles = 3 }))
check("piles : lampe pleine mais sac pas plein", can("Piles", { Pile = 100, Piles = 1 }))
check("réveil : libre", can("Reveil"))
check("réveil : déjà un en main", not can("Reveil", { ReveilEnMain = true }))
check("réveil : en cage, non", not can("Reveil", { Etat = "Prisonnier" }))
check("sans parloir (Phase nil) : en partie", can("Reveil", { Phase = nil }))
check("chaussons : libre", can("Chaussons"))
check("chaussons : caché aussi (avant de ressortir)", can("Chaussons", { Cache = true }))
check("chaussons : déjà aux pieds", not can("Chaussons", { Actifs = { Chaussons = true } }))
check("chaussons : en cage, non", not can("Chaussons", { Etat = "Prisonnier" }))
check("sels : libre", can("Sels"))
check("sels : caché, non", not can("Sels", { Cache = true }))
check("sels : effet en cours", not can("Sels", { Actifs = { Sels = true } }))
check("médaille : libre", can("Medaille"))
check("médaille : déjà portée", not can("Medaille", { Actifs = { Medaille = true } }))
check("médaille : une par partie", not can("Medaille", { Utilises = { Medaille = 1 } }))
check("médaille : sur l'épaule de Moui, trop tard", not can("Medaille", { Etat = "Emporte" }))
check("plan : en partie", can("Plan", { Objectifs = 3 }))
check("plan : en cage aussi (il aide l'équipe)", can("Plan", { Etat = "Prisonnier", Objectifs = 1 }))
check("plan : déjà déplié", not can("Plan", { Objectifs = 3, Actifs = { Plan = true } }))
check("plan : plus rien à trouver", not can("Plan", { Objectifs = 0 }))
check("plan : deux fois pour l'équipe", not can("Plan", { Objectifs = 2, Equipe = { Plan = 2 } }))
check("fusible : pendant une coupure", can("Fusible", { Courant = false }))
check("fusible : le courant passe", not can("Fusible", { Courant = true }) and not can("Fusible"))
check("fusible : depuis une cage aussi", can("Fusible", { Courant = false, Etat = "Prisonnier" }))
check("fusible : pas au parloir", not can("Fusible", { Courant = false, Phase = "Attente" }))
local _, why = Boutique.usable(B, "PassePartout", ctx())
check("une raison est donnée", typeof(why) == "string" and #why > 3)

-- Données du DataStore ------------------------------------------------------------------
local data = Boutique.clean({ Stock = { PassePartout = 2.7, Bidon = -1, [3] = 4 }, Recus = { "a", 5 }, Annonces = "x" })
check("nettoyage : stock entier", data.Stock.PassePartout == 2 and data.Stock.Bidon == nil)
check("nettoyage : reçus", #data.Recus == 1 and data.Annonces == 0)
check("nettoyage : rien", next(Boutique.clean(nil).Stock) == nil)

local d = Boutique.clean(nil)
check("achat compté", Boutique.receipt(d, "R1", "Trousseau") and d.Stock.Trousseau == 1)
check("même reçu : rien de plus", not Boutique.receipt(d, "R1", "Trousseau") and d.Stock.Trousseau == 1)
check("autre reçu", Boutique.receipt(d, "R2", "Trousseau") and d.Stock.Trousseau == 2)
for i = 1, Boutique.StockMax + 10 do
	Boutique.receipt(d, `X{i}`, "Piles")
end
check("reçus gardés : les derniers seulement", #d.Recus == Boutique.Recus and table.find(d.Recus, "R1") == nil)
check("stock plafonné", d.Stock.Piles == Boutique.StockMax)
check("prendre", Boutique.take(d, "Trousseau") and d.Stock.Trousseau == 1)
check("prendre le dernier", Boutique.take(d, "Trousseau") and d.Stock.Trousseau == nil)
check("plus rien à prendre", not Boutique.take(d, "Trousseau"))

local guest = Boutique.clean(nil)
check("invité : cadeau", Boutique.invited(guest, 42, "PassePartout", 1) and guest.Stock.PassePartout == 1)
check("invité : une seule fois", not Boutique.invited(guest, 43, "PassePartout", 1) and guest.Parrain == 42)
local host = Boutique.clean(nil)
check("parrain hors ligne : cadeau", Boutique.referred(host, 7, "PassePartout", 1, 2, false))
check("parrain hors ligne : annoncé plus tard", host.Annonces == 1 and host.Stock.PassePartout == 1)
check("parrain : même invité une fois", not Boutique.referred(host, 7, "PassePartout", 1, 2, true))
check(
	"parrain en ligne : pas d'annonce en attente",
	Boutique.referred(host, 8, "PassePartout", 1, 2, true) and host.Annonces == 1
)
check(
	"parrain : plafond d'invités",
	not Boutique.referred(host, 9, "PassePartout", 1, 2, true) and host.Stock.PassePartout == 2
)

local out = process.args[1]
if out then
	local list = {}
	for _, a in B.Articles do
		table.insert(list, { Cle = a.Cle, Nom = a.Nom, Prix = a.Prix, Description = a.Description })
	end
	fs.writeFile(out, serde.encode("json", list, true))
end

Check.finish("Boutique")
