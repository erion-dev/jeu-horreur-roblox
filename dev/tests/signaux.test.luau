--[[
	Signaux d'équipe (Shared/Signaux, Config.Signal) : ce qui est montré, et le rythme.
	  lune run dev/tests/signaux.test.luau
]]

local roblox = require("@lune/roblox")
local Check = require("./lib/check")
local load = require("./lib/load")
local check = Check.check
local Vector3 = roblox.Vector3

local Config = load("src/shared/Config.luau")
local Signaux = load("src/shared/Signaux.luau")
local Kit = load("src/client/Ui/Kit.luau")
local G = Config.Signal

local point = Vector3.new(10, 2, 0)
local piles = { Position = point + Vector3.new(3, 0, 0), Cle = "Piles" }
local cle = { Position = point + Vector3.new(0, 0, 1), Cle = "Cle" }
check("rien autour", Signaux.pick(G, point, { Objets = {} }) == "Ici")
check("l'objet le plus proche", Signaux.pick(G, point, { Objets = { piles, cle } }) == "Cle")
check("dans l'autre ordre", Signaux.pick(G, point, { Objets = { cle, piles } }) == "Cle")
check(
	"objet trop loin",
	Signaux.pick(G, point, { Objets = { { Position = point + Vector3.new(9, 0, 0), Cle = "Cle" } } }) == "Ici"
)
check("Moui d'abord", Signaux.pick(G, point, { Moui = point + Vector3.new(5, 2, 0), Objets = { cle } }) == "Moui")
check("Moui ailleurs", Signaux.pick(G, point, { Moui = point + Vector3.new(30, 0, 0), Objets = { cle } }) == "Cle")

local times = {}
check("premier signal", Signaux.allow(G, times, 100))
check("trop vite", not Signaux.allow(G, times, 100 + G.Delai / 2))
local sent = 1
for i = 1, 20 do
	if Signaux.allow(G, times, 100 + i * G.Delai) then
		sent += 1
	end
end
check("pas plus d'une rafale", sent <= G.Rafale * math.ceil(20 * G.Delai / G.Fenetre) + G.Rafale, tostring(sent))
check("rafale complète", sent >= G.Rafale)
check("puis on peut encore", Signaux.allow(G, times, 1000) and #times == 1)

for key, kind in G.Genres do
	check(`{key} : couleur du Kit`, Kit.Colors[kind.Couleur] ~= nil)
	check(`{key} : court`, utf8.len(kind.Texte) :: number <= 16)
end
Check.finish("Signaux d'équipe")
