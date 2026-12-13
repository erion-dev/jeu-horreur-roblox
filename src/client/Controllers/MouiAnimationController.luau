--[[
	Animation de Moui Barley par script (aucun fichier d'animation à envoyer sur Roblox) :
	MouiPose calcule la rotation de chaque os d'après sa vitesse et son état (attributs
	Etat et Cible du modèle, écrits par MouiService).

	Bone.Transform n'est pas répliqué : chaque client anime sa propre copie du squelette.
	Si l'import n'a pas gardé les os, Moui se déplace sans animation (un avertissement).
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local MouiPose = require(ReplicatedStorage.Shared.MouiPose)
local MouiRig = require(script.Parent.Parent:WaitForChild("MouiRig"))

local MouiAnimationController = {}

local MAX_DISTANCE = 220 -- plus loin, inutile de l'animer

local rig: MouiRig.Rig? = nil
local warned = false
local params: MouiPose.Params = { phase = 0, walk = 0, run = 0, reach = 0, roar = 0, look = 0, time = 0 }
local animated = false -- Moui a été animé à cette image

local function setup(model: Model)
	local root = model:WaitForChild("HumanoidRootPart", 10)
	if not (root and root:IsA("BasePart")) then
		return
	end
	local found = MouiRig.new(model, root)
	if not found then
		if not warned then
			warned = true
			warn("[MouiAnimationController] Pas de squelette sur Moui : il se déplacera sans animation.")
		end
		return
	end
	rig = found
end

local function update(dt: number)
	animated = false
	local r = rig
	if not r or not r.root.Parent then
		return
	end
	local camera = workspace.CurrentCamera
	if camera and (camera.CFrame.Position - r.root.Position).Magnitude > MAX_DISTANCE then
		return
	end
	animated = true

	local v = r.root.AssemblyLinearVelocity
	local speed = Vector3.new(v.X, 0, v.Z).Magnitude
	local state = r.model:GetAttribute("Etat")
	local k = 1 - math.exp(-dt * 6)
	local function ease(key: string, target: number)
		local p = params :: any
		p[key] += (target - p[key]) * k
	end
	ease("walk", math.clamp(speed / 5, 0, 1))
	ease("run", math.clamp((speed - 9) / 6, 0, 1))
	ease("reach", if state == "Poursuite" then 1 elseif state == "Capture" then 0.35 else 0)
	ease("roar", if state == "Repere" then 1 else 0)
	ease("look", if state == "Fouille" or state == "Alerte" then math.sin(os.clock() * 1.4) else 0)
	params.phase = MouiPose.advance(params.phase, dt, speed, params.run)
	params.time = os.clock()

	MouiRig.apply(r, MouiPose.compute(params))
end

-- Phase de la marche (radians) et course (0 à 1), pour caler les pas (MouiSonController) ;
-- nil si Moui n'est pas animé en ce moment (pas de squelette, ou trop loin).
function MouiAnimationController.Gait(): (number?, number)
	if animated then
		return params.phase, params.run
	end
	return nil, 0
end

function MouiAnimationController.Start()
	local function onAdded(instance: Instance)
		if instance:IsA("Model") then
			task.spawn(setup, instance)
		end
	end
	CollectionService:GetInstanceAddedSignal("Moui"):Connect(onAdded)
	CollectionService:GetInstanceRemovedSignal("Moui"):Connect(function(instance)
		if rig and rig.model == instance then
			rig = nil
		end
	end)
	for _, instance in CollectionService:GetTagged("Moui") do
		onAdded(instance)
	end
	RunService.RenderStepped:Connect(update)
end

return MouiAnimationController
