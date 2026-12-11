--[[
	Endurance du sprint (logique pure, sans Roblox : testée par dev/tests/stamina.test.luau).

	local state = Stamina.new(Config.Stamina)
	local running = Stamina.step(state, dt, wantsSprint, isMoving) -- à chaque image

	On ne court que si l'on bouge, que l'on veut courir et que l'on n'est pas à bout de
	souffle. Vidée, l'endurance bloque le sprint jusqu'à remonter à `Recover`.
]]

export type Settings = {
	Max: number,
	Drain: number,
	Regen: number,
	RegenDelay: number,
	Recover: number,
}

export type State = {
	value: number,
	exhausted: boolean,
	sinceSprint: number,
	settings: Settings,
}

local Stamina = {}

function Stamina.new(settings: Settings): State
	return {
		value = settings.Max,
		exhausted = false,
		sinceSprint = math.huge,
		settings = settings,
	}
end

function Stamina.step(state: State, dt: number, wantsSprint: boolean, moving: boolean): boolean
	local s = state.settings
	local running = wantsSprint and moving and not state.exhausted and state.value > 0
	if running then
		state.value = math.max(0, state.value - s.Drain * dt)
		state.sinceSprint = 0
		if state.value <= 0 then
			state.exhausted = true
		end
	else
		state.sinceSprint += dt
		if state.sinceSprint >= s.RegenDelay then
			state.value = math.min(s.Max, state.value + s.Regen * dt)
		end
		if state.exhausted and state.value >= s.Recover then
			state.exhausted = false
		end
	end
	return running
end

-- Remplissage entre 0 et 1, pour la jauge.
function Stamina.ratio(state: State): number
	return state.value / state.settings.Max
end

return Stamina
