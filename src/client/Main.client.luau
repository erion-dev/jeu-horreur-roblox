--[[
	Point d'entrée client. Chaque contrôleur peut exposer Init() puis Start(), lancés
	dans l'ordre de ORDER : un nouveau contrôleur = une nouvelle ligne.
]]

local Controllers = script.Parent:WaitForChild("Controllers")

local ORDER = {
	"MovementController",
	"FlashlightController",
	"HudController",
	"AmbianceController",
	"MouiAnimationController",
	"DangerController",
	"RenduController",
	"HideController",
	"ObjectiveController",
	"MessageController",
	"PromptController",
	"TeamController",
	"TouchController",
	"CinematicController",
	"LobbyController",
	"ReveilController",
	"MouiSonController",
	"MenaceController",
	"NoteController",
	"OrageController",
	"FrissonController",
	"SpectateController",
	"InventoryController",
	"GeneratorController",
	"ShopController",
	"LumiereController",
	"PrechargementController",
	"ExtincteurController",
	"PrisonController",
	"ConsigneController",
	"BulletinController",
	"SignalController",
	"CoffreController",
	"AdminController",
}

local loaded = {}
for _, name in ORDER do
	local module = Controllers:FindFirstChild(name)
	if module then
		loaded[name] = require(module)
	else
		warn("[Main] Contrôleur introuvable : " .. name)
	end
end

for _, name in ORDER do
	local controller = loaded[name]
	if controller and controller.Init then
		controller.Init()
	end
end

for _, name in ORDER do
	local controller = loaded[name]
	if controller and controller.Start then
		task.spawn(controller.Start)
	end
end
