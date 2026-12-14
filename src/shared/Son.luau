--[[
	Petit outil commun : joue un son d'Assets.Sons une fois, en 3D sur `parent` (une pièce ou
	un attachement) ou en 2D (parent = SoundService), puis le détruit.

	  Son.play("PorteClaque", porte, Config.Sons.Porte, Config.Sons.PorteDistance)
]]

local Assets = require(script.Parent.Assets)

local Son = {}

function Son.play(key: string, parent: Instance, volume: number, distance: number?, pitch: number?): Sound?
	local id = (Assets.Sons :: any)[key]
	if typeof(id) ~= "number" or id == 0 then
		return nil
	end
	local s = Instance.new("Sound")
	s.Name = key
	s.SoundId = `rbxassetid://{id}`
	s.Volume = volume
	s.PlaybackSpeed = (pitch or 1) * (0.95 + math.random() * 0.1)
	if distance then
		s.RollOffMode = Enum.RollOffMode.InverseTapered
		s.RollOffMinDistance = 8
		s.RollOffMaxDistance = distance
	end
	s.Parent = parent
	s:Play()
	s.Ended:Once(function()
		s:Destroy()
	end)
	return s
end

return Son
