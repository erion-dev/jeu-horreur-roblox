--[[
	Échelle de l'interface : chaque écran (ScreenGui ou BillboardGui) a un UIScale
	« Echelle » ; Scale.attach(gui) le règle sur la hauteur de l'écran (Kit.scaleFor) et le
	tient à jour quand la fenêtre change de taille.
]]

local Kit = require(script.Parent.Kit)

local Scale = {}

local scales: { UIScale } = {}
local watching: RBXScriptConnection? = nil

function Scale.get(): number
	local camera = workspace.CurrentCamera
	return if camera then Kit.scaleFor(camera.ViewportSize) else 1
end

local function apply()
	local value = Scale.get()
	for i = #scales, 1, -1 do
		local scale = scales[i]
		if scale.Parent then
			scale.Scale = value
		else
			table.remove(scales, i)
		end
	end
end

local function watchCamera()
	if watching then
		watching:Disconnect()
		watching = nil
	end
	local camera = workspace.CurrentCamera
	if camera then
		watching = camera:GetPropertyChangedSignal("ViewportSize"):Connect(apply)
	end
	apply()
end

local started = false

function Scale.attach(gui: Instance)
	local scale = gui:FindFirstChild("Echelle")
	if not (scale and scale:IsA("UIScale")) then
		scale = Kit.make("UIScale", { Name = "Echelle" }, gui)
	end
	table.insert(scales, scale :: UIScale)
	if not started then
		started = true
		workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(watchCamera)
		watchCamera()
	else
		(scale :: UIScale).Scale = Scale.get()
	end
end

return Scale
