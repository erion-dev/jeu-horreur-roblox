--[[
	Charge un module du jeu dans Lune avec les types Roblox (Instance, Vector3, CFrame,
	Color3, Enum...) comme dans Roblox. Ne marche que pour les modules sans require ;
	les chemins partent de la racine du dépôt (lancer les tests depuis la racine).
]]

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")

local env = setmetatable({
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
}, { __index = getfenv() })

return function(path: string): any
	return luau.load(fs.readFile(path), { debugName = path, environment = env })()
end
