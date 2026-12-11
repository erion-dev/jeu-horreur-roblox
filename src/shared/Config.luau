--[[
	Réglages généraux du jeu, partagés entre le serveur et le client.
]]

local Config = {}

Config.MinPlayers = 1
Config.MaxPlayers = 4

-- Moui Barley
Config.MouiHeight = 8.2 -- hauteur en studs (le modèle est remis à cette taille au chargement)
-- Statue temporaire de Moui devant l'apparition, pour vérifier le modèle en jeu.
Config.MouiPreview = true
Config.MouiPreviewPosition = Vector3.new(0, 0, -16)

return Config
