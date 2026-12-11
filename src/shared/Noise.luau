--[[
	Bruit d'un joueur selon sa vitesse (logique pure : testée par dev/tests/noise.test.luau).
	Le serveur s'en sert pour Moui (NoiseService), le client pour l'indicateur à l'écran.

	Niveaux : 0 immobile, 1 accroupi (ou très lent), 2 marche, 3 course.
]]

export type Settings = {
	WalkSpeed: number,
	CrouchSpeed: number,
	Noise: { Still: number, Crouch: number, Walk: number, Sprint: number },
}

local Noise = {}

Noise.Names = { [0] = "Silence", [1] = "Discret", [2] = "Marche", [3] = "Course" }

-- Renvoie le niveau (0 à 3) et le rayon d'écoute en studs.
function Noise.fromSpeed(speed: number, config: Settings): (number, number)
	if speed < 1 then
		return 0, config.Noise.Still
	elseif speed <= config.CrouchSpeed + 1 then
		return 1, config.Noise.Crouch
	elseif speed <= config.WalkSpeed + 2 then
		return 2, config.Noise.Walk
	end
	return 3, config.Noise.Sprint
end

return Noise
