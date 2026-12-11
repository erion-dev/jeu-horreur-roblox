--[[
	Fondus des groupes d'éléments (Kit.part / Kit.fade) : Fade.group(parts, opacité) puis
	Fade.to(groupe, cible, durée, fini?). Un nouveau fondu remplace celui en cours.
]]

local RunService = game:GetService("RunService")

local Kit = require(script.Parent.Kit)

local Fade = {}

export type Group = { Parts: { Kit.FadePart }, Alpha: number, Conn: RBXScriptConnection? }

function Fade.group(parts: { Kit.FadePart }, alpha: number?): Group
	local group = { Parts = parts, Alpha = alpha or 0, Conn = nil }
	Kit.fade(parts, group.Alpha)
	return group
end

function Fade.set(group: Group, alpha: number)
	if group.Conn then
		group.Conn:Disconnect()
		group.Conn = nil
	end
	group.Alpha = alpha
	Kit.fade(group.Parts, alpha)
end

function Fade.to(group: Group, target: number, duration: number, done: (() -> ())?)
	if group.Conn then
		group.Conn:Disconnect()
		group.Conn = nil
	end
	if duration <= 0 then
		Fade.set(group, target)
		if done then
			done()
		end
		return
	end
	local from, start = group.Alpha, os.clock()
	local conn: RBXScriptConnection
	conn = RunService.RenderStepped:Connect(function()
		local k = math.clamp((os.clock() - start) / duration, 0, 1)
		group.Alpha = from + (target - from) * k
		Kit.fade(group.Parts, group.Alpha)
		if k >= 1 then
			conn:Disconnect()
			if group.Conn == conn then
				group.Conn = nil
			end
			if done then
				done()
			end
		end
	end)
	group.Conn = conn
end

return Fade
