-- Badges Roblox (Config.Badges, BadgesService). Lancer : lune run dev/tests/badges.test.luau
local fs = require("@lune/fs")
local Check = require("./lib/check")
local load = require("./lib/load")

local Config = load("src/shared/Config.luau")
local Pages = load("src/shared/Pages.luau")
local check = Check.check
local B = Config.Badges

local keys = {}
for key in B.Liste do
	table.insert(keys, key)
end
table.sort(keys)
check("5 badges (gratuits en un jour sur create.roblox.com)", #keys == 5, tostring(#keys))

for _, key in keys do
	local badge = B.Liste[key]
	check(`{key} : id (0 = pas encore créé)`, typeof(badge.Id) == "number" and badge.Id >= 0 and badge.Id % 1 == 0)
	check(`{key} : nom (50 caractères au plus)`, typeof(badge.Nom) == "string" and utf8.len(badge.Nom) <= 50)
	check(
		`{key} : description`,
		typeof(badge.Description) == "string" and #badge.Description > 10 and utf8.len(badge.Description) <= 1000
	)
	check(`{key} : icône assets/badges/{key}.png`, fs.isFile(`assets/badges/{key}.png`))
end

-- Les badges attendus par BadgesService.
for _, key in { "PremiereEvasion", "SansEgratignure", "Liberateur", "NuitCauchemar", "Archiviste" } do
	check(`badge {key} configuré`, B.Liste[key] ~= nil)
end
check("libérateur : au moins 1 coéquipier", B.Liberations >= 1)
check(
	"archiviste : le nombre de pages est dans la description",
	string.find(B.Liste.Archiviste.Description, tostring(#Pages), 1, true) ~= nil
)
check("nuit de cauchemar : niveau qui existe", Config.Difficulte.Niveaux.Cauchemar ~= nil)
check("magasin des compteurs différent de celui des pages", B.Magasin ~= Config.Pages.Magasin)

Check.finish("Badges")
