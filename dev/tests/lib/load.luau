--[[
	Charge un module du jeu dans Lune avec les types Roblox (Instance, Vector3, CFrame,
	Color3, Enum...) comme dans Roblox. Seul require possible : un module voisin
	(script.Parent.Nom). Les chemins partent de la racine du dépôt (lancer les tests
	depuis la racine).
]]

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")

local globals = {
	Instance = roblox.Instance,
	Vector2 = roblox.Vector2,
	Vector3 = roblox.Vector3,
	CFrame = roblox.CFrame,
	Color3 = roblox.Color3,
	BrickColor = roblox.BrickColor,
	UDim = roblox.UDim,
	UDim2 = roblox.UDim2,
	NumberRange = roblox.NumberRange,
	NumberSequence = roblox.NumberSequence,
	NumberSequenceKeypoint = roblox.NumberSequenceKeypoint,
	ColorSequence = roblox.ColorSequence,
	Font = roblox.Font,
	Enum = roblox.Enum,
}

local loaded: { [string]: any } = {}

local function load(path: string): any
	-- script.Parent.Nom → le chemin du module voisin, que notre require charge à son tour.
	local folder = path:match("^(.*)/") or "."
	local siblings = setmetatable({}, {
		__index = function(_, name)
			return `{folder}/{name}.luau`
		end,
	})
	local env: { [string]: any } = table.clone(globals)
	env.script = { Parent = siblings }
	env.require = function(target: string): any
		if loaded[target] == nil then
			loaded[target] = load(target)
		end
		return loaded[target]
	end
	setmetatable(env, { __index = getfenv() })
	return luau.load(fs.readFile(path), { debugName = path, environment = env })()
end

return load
