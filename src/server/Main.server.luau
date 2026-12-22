--[[
	Point d'entrée serveur. Chaque service peut exposer Init() (préparation, sans attendre
	les autres services) puis Start() (connexion des événements, lancement des boucles).
	Ils sont lancés dans l'ordre de ORDER : un nouveau service = une nouvelle ligne.
]]

local Services = script.Parent:WaitForChild("Services")

local ORDER = {
	"ModelService",
	"MapService",
	"PlayerService",
	"NoiseService",
	"CageService",
	"MouiService",
	"HideService",
	"ObjectiveService",
	"LobbyService",
	"ReveilService",
	"SolService",
	"PileService",
	"DoorService",
	"PowerService",
	"VerreService",
	"NoteService",
	"OrageService",
	"FrissonService",
	"BadgesService",
	"DecorService",
	"ShopService",
	"ExtincteurService",
	"PrisonService",
	"ConsigneService",
	"BulletinService",
	"SignalService",
	"CoffreService",
	"AdminService",
}

local loaded = {}
for _, name in ORDER do
	local module = Services:FindFirstChild(name)
	if module then
		loaded[name] = require(module)
	else
		warn("[Main] Service introuvable : " .. name)
	end
end

for _, name in ORDER do
	local service = loaded[name]
	if service and service.Init then
		service.Init()
	end
end

for _, name in ORDER do
	local service = loaded[name]
	if service and service.Start then
		task.spawn(service.Start)
	end
end
