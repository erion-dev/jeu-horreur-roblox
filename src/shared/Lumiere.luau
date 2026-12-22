--[[
	Calculs purs de la lumière côté client (RenduController, LumiereController), sans require,
	testés par dev/tests/lumiere.test.luau :
	  - Lumiere.mood(ambiances, y, lobby) : étalonnage du lieu (cave, rez-de-chaussée, étage,
	    grenier, parloir) d'après la hauteur du regard ;
	  - Lumiere.toward(actuel, voulu, k) : glisse d'un étalonnage à l'autre ;
	  - Lumiere.texel(hauteur) : agrandissement (entier) de la trame et du grain pour cet écran ;
	  - Lumiere.band(phase, dt, danger, réglages) : place de la bande de parasites ;
	  - Lumiere.bounce(distance, portée) : force du rebond de la lampe torche sur ce qu'elle vise ;
	  - Lumiere.eyes(niveau, dt, sombre, réglages) : l'œil s'habitue lentement au noir et
	    s'éblouit vite ;
	  - Lumiere.reach(écart, réglages) : part de lumière d'une lampe selon sa distance (0 : endormie) ;
	  - Lumiere.step(valeur, paliers) : valeur de 0 à 1 arrondie à une nuance.
]]

local Lumiere = {}

export type Mood = {
	MinY: number?, -- hauteur (studs) à partir de laquelle ce lieu commence ; nil : le parloir
	Tint: Color3,
	Saturation: number,
	Contrast: number,
	Brightness: number,
}

-- Le lieu le plus haut dont MinY est sous `y` ; au parloir, l'entrée sans MinY.
function Lumiere.mood(moods: { [string]: Mood }, y: number, lobby: boolean): (Mood?, string?)
	local best: Mood?, name: string? = nil, nil
	for key, mood in moods do
		if mood.MinY == nil then
			if lobby then
				return mood, key
			end
		elseif not lobby and y >= mood.MinY then
			local current = best and best.MinY
			if current == nil or mood.MinY > current then
				best, name = mood, key
			end
		end
	end
	return best, name
end

function Lumiere.toward(from: Mood, to: Mood, k: number): Mood
	k = math.clamp(k, 0, 1)
	return {
		MinY = to.MinY,
		Tint = from.Tint:Lerp(to.Tint, k),
		Saturation = from.Saturation + (to.Saturation - from.Saturation) * k,
		Contrast = from.Contrast + (to.Contrast - from.Contrast) * k,
		Brightness = from.Brightness + (to.Brightness - from.Brightness) * k,
	}
end

-- Un pixel de la trame couvre un nombre entier de pixels de l'écran (sinon : moiré).
function Lumiere.texel(height: number): number
	return math.max(1, math.floor(height / 1080 + 0.5))
end

export type Band = { Haut: number, Traverse: { number }, Pause: { number } }

--[[
	Bande de parasites : `phase` va de 0 à 1 le temps de la traversée, puis de 1 à 2 pendant la
	pause. Renvoie la nouvelle phase et la place du haut de la bande (part de l'écran), nil
	pendant la pause.
]]
function Lumiere.band(phase: number, dt: number, danger: number, settings: Band): (number, number?)
	local times = if phase < 1 then settings.Traverse else settings.Pause
	local duration = times[1] + (times[2] - times[1]) * math.clamp(danger, 0, 1)
	phase += dt / duration
	if phase >= 2 then
		phase = 0
	end
	if phase >= 1 then
		return phase, nil
	end
	return phase, -settings.Haut + phase * (1 + settings.Haut)
end

-- Part de lumière que renvoie la surface visée : pleine de près, nulle au bout du faisceau.
-- Tout contre un mur elle baisse un peu, sinon l'image blanchit.
function Lumiere.bounce(distance: number, range: number): number
	if range <= 0 or distance >= range then
		return 0
	end
	local far = 1 - math.max(distance, 0) / range
	local near = math.clamp(distance / 4, 0.35, 1)
	return far * far * near
end

-- Accoutumance au noir, de 0 à 1 (Lente et Vite : secondes pour y arriver, pour la perdre).
function Lumiere.eyes(level: number, dt: number, dark: boolean, settings: { Lente: number, Vite: number }): number
	local speed = if dark then 1 / settings.Lente else -1 / settings.Vite
	return math.clamp(level + speed * dt, 0, 1)
end

export type Reach = { Loin: number, Fondu: number, Etage: number, FonduEtage: number }

-- Part de lumière (0 à 1) d'une lampe à `offset` de la caméra : pleine de près, elle pâlit puis
-- s'éteint au loin ; plus tôt à un autre étage (une lampe est au-dessus des yeux, à moins de
-- 12 studs). 0 : la lampe peut dormir.
function Lumiere.reach(offset: Vector3, settings: Reach): number
	local same = offset.Y > -5 and offset.Y < 12
	local far = if same then settings.Loin else settings.Etage
	local fade = if same then settings.Fondu else settings.FonduEtage
	local distance = math.sqrt(offset.X * offset.X + offset.Z * offset.Z)
	return math.clamp((far - distance) / math.max(fade, 1), 0, 1)
end

-- Arrondit `value` (0 à 1) à l'une des `steps` nuances : ce qui en dépend ne change qu'en passant
-- d'une nuance à l'autre.
function Lumiere.step(value: number, steps: number): number
	return math.floor(math.clamp(value, 0, 1) * steps + 0.5) / steps
end

return Lumiere
