--[[
	Souffle retenu dans une cachette (logique pure, sans Roblox : testée par
	dev/tests/breath.test.luau). Le serveur s'en sert pour décider si le joueur caché
	respire (bruit léger), retient son souffle (silence) ou reprend son souffle d'un coup
	(gros bruit) après avoir trop tenu.

	local state = Breath.new(Config.Cachette)
	local mode = Breath.step(state, dt, wantsHold) -- « Retient », « Respire » ou « Halete »

	  Retient  la jauge se vide : aucun bruit
	  Respire  respiration normale : un petit bruit que Moui entend tout près
	  Halete   la jauge s'est vidée : il reprend son souffle bruyamment pendant GaspTime,
	           puis il faut remonter jusqu'à Recover pour pouvoir retenir à nouveau
]]

export type Settings = {
	BreathMax: number,
	HoldDrain: number,
	BreathRegen: number,
	BreathRecover: number,
	GaspTime: number,
}

export type State = {
	value: number,
	exhausted: boolean,
	gasp: number,
	settings: Settings,
}

local Breath = {}

function Breath.new(settings: Settings): State
	return { value = settings.BreathMax, exhausted = false, gasp = 0, settings = settings }
end

function Breath.step(state: State, dt: number, wantsHold: boolean): string
	local s = state.settings
	if state.gasp > 0 then
		state.gasp = math.max(0, state.gasp - dt)
		state.value = math.min(s.BreathMax, state.value + s.BreathRegen * dt)
		return "Halete"
	end
	if wantsHold and not state.exhausted and state.value > 0 then
		state.value = math.max(0, state.value - s.HoldDrain * dt)
		if state.value <= 0 then
			state.exhausted = true
			state.gasp = s.GaspTime
			return "Halete"
		end
		return "Retient"
	end
	state.value = math.min(s.BreathMax, state.value + s.BreathRegen * dt)
	if state.exhausted and state.value >= s.BreathRecover then
		state.exhausted = false
	end
	return "Respire"
end

-- Remplissage entre 0 et 1, pour la jauge.
function Breath.ratio(state: State): number
	return state.value / state.settings.BreathMax
end

return Breath
