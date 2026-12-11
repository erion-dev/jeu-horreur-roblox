--[[
	Réglages généraux du jeu, partagés entre le serveur et le client.
]]

local Config = {}

Config.MinPlayers = 1
Config.MaxPlayers = 4

-- Moui Barley
Config.MouiHeight = 8.2 -- hauteur en studs (le modèle est remis à cette taille au chargement)
-- Statue temporaire de Moui (allée centrale du réfectoire), pour vérifier le modèle en jeu.
Config.MouiPreview = true
Config.MouiPreviewPosition = Vector3.new(-24, 0, 0)

-- Joueur : vitesses en studs par seconde (Roblox par défaut : 16).
Config.WalkSpeed = 12
Config.SprintSpeed = 21
Config.CrouchSpeed = 6
Config.JumpHeight = 5 -- 0 quand on est accroupi
Config.RespawnDelay = 3 -- secondes avant de réapparaître (le temps que les cages existent)

-- Endurance du sprint : environ 5 s de course, puis il faut souffler.
Config.Stamina = {
	Max = 100,
	Drain = 20, -- perdue par seconde de course
	Regen = 16, -- regagnée par seconde, après la pause
	RegenDelay = 1, -- secondes sans courir avant de récupérer
	Recover = 30, -- à bout de souffle : il faut remonter jusqu'ici pour recourir
}

-- Caméra
Config.Fov = 70
Config.SprintFov = 77
Config.CrouchCameraDrop = 1.6 -- l'œil descend de tant de studs accroupi
Config.HeadBob = { Walk = 0.07, Sprint = 0.15, Crouch = 0.04 } -- balancement de la tête

-- Bruit : rayon (studs) dans lequel Moui entendra un joueur, selon son allure.
Config.Noise = {
	Still = 0,
	Crouch = 6,
	Walk = 20,
	Sprint = 48,
	Interval = 0.15, -- secondes entre deux mesures côté serveur
}

-- Lampe torche (F)
Config.Flashlight = {
	Range = 42,
	Angle = 55,
	Brightness = 2.4,
	Color = Color3.fromRGB(255, 236, 205),
}

return Config
