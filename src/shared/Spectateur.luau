--[[
	Mode spectateur : en cage ou dehors, on regarde un coéquipier encore dans l'internat.
	Module pur, sans require ni service : SpectateController s'en sert,
	dev/tests/spectateur.test.luau le teste avec Lune. Réglages : Config.Spectateur.

	  Spectateur.cycle(ids, actuel, pas)  → coéquipier suivant (pas = 1) ou précédent (-1)
	                                        dans la liste triée ; actuel absent : le premier
	  Spectateur.yaw(regard)              → angle horizontal (radians) d'une direction
	                                        (0 = vers -Z, comme une caméra sans rotation)
	  Spectateur.orbit(point, yaw, pitch, distance) → position de l'œil, à `distance` du
	                                        point visé, qui regarde dans la direction (yaw, pitch)
	  Spectateur.pull(distance, touche, marge) → distance de l'œil quand un mur est entre lui
	                                        et le point visé (touche = distance du mur, ou nil)
	  Spectateur.wrap(angle)              → angle ramené entre -π et π
]]

local Spectateur = {}

function Spectateur.cycle(ids: { number }, current: number?, step: number): number?
	if #ids == 0 then
		return nil
	end
	local index = if current then table.find(ids, current) else nil
	if not index then
		return ids[1]
	end
	return ids[(index - 1 + step) % #ids + 1]
end

function Spectateur.yaw(look: Vector3): number
	return math.atan2(-look.X, -look.Z)
end

function Spectateur.orbit(focus: Vector3, yaw: number, pitch: number, distance: number): Vector3
	local forward = Vector3.new(-math.sin(yaw) * math.cos(pitch), math.sin(pitch), -math.cos(yaw) * math.cos(pitch))
	return focus - forward * distance
end

function Spectateur.pull(distance: number, hit: number?, margin: number): number
	if hit == nil then
		return distance
	end
	return math.clamp(hit - margin, 0.5, distance)
end

function Spectateur.wrap(angle: number): number
	return (angle + math.pi) % (2 * math.pi) - math.pi
end

return Spectateur
