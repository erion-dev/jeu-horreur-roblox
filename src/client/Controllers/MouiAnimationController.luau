--[[
	Animation de Moui Barley par script (aucun fichier d'animation à envoyer sur Roblox) :
	MouiPose calcule la rotation de chaque os d'après sa vitesse et son état (attributs
	Etat et Defonce du modèle, écrits par MouiService). Ici, on suit ces attributs et on fait
	passer le corps en douceur d'une situation à l'autre : il se ramasse puis hurle, flaire
	en fouillant, enfonce une porte à coups d'épaule, emporte sa victime.

	Bone.Transform n'est pas répliqué : chaque client anime sa propre copie du squelette.
	Si l'import n'a pas gardé les os, Moui se déplace sans animation (un avertissement).
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local MouiPose = require(ReplicatedStorage.Shared.MouiPose)
local MouiRig = require(script.Parent.Parent:WaitForChild("MouiRig"))

local MouiAnimationController = {}

local MAX_DISTANCE = 220 -- plus loin, inutile de l'animer
-- De loin, on ne voit pas la différence : il bouge 30 fois par seconde, puis 15.
local FAR, FAR_STEP = 70, 1 / 30
local FARTHER, FARTHER_STEP = 120, 1 / 15

local rig: MouiRig.Rig? = nil
local warned = false
-- (Chaque réglage part de 0 : voir MouiPose.Params.)
local params = {
	phase = 0,
	walk = 0,
	run = 0,
	time = 0,
	reach = 0,
	look = 0,
	sniff = 0,
	wind = 0,
	roar = 0,
	carry = 0,
	bash = 0,
	blow = 0,
	blind = 0,
}
local state: any = nil -- état en cours, et depuis quand
local since = 0
local bashing: number? = nil -- début des coups dans la porte
local animated = false -- Moui a été animé à cette image
local waited = 0 -- secondes depuis sa dernière pose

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

local function update(frame: number)
	animated = false
	waited += frame
	local r = rig
	if not r or not r.root.Parent then
		return
	end
	local camera = workspace.CurrentCamera
	local distance = if camera then (camera.CFrame.Position - r.root.Position).Magnitude else 0
	if distance > MAX_DISTANCE then
		waited = 0
		return
	end
	animated = true
	if distance > FAR and waited < (if distance > FARTHER then FARTHER_STEP else FAR_STEP) - 0.002 then
		return
	end
	local dt = math.min(waited, 0.25)
	waited = 0

	local now = os.clock()
	local v = r.root.AssemblyLinearVelocity
	local speed = Vector3.new(v.X, 0, v.Z).Magnitude
	if r.model:GetAttribute("Etat") ~= state then
		state = r.model:GetAttribute("Etat")
		since = now
	end
	local t = now - since
	local function ease(key: string, target: number, quick: number)
		local p = params :: any
		p[key] += (target - p[key]) * (1 - math.exp(-dt * quick))
	end
	ease("walk", math.clamp(speed / 5, 0, 1), 6)
	ease("run", math.clamp((speed - 9) / 6, 0, 1), 5)
	ease("reach", if state == "Poursuite" then 1 else 0, 6)
	-- Repéré : il se ramasse un instant, puis le cri jaillit.
	local spotted = state == "Repere"
	ease("wind", if spotted and t < 0.2 then 1 else 0, 15)
	ease("roar", if spotted and t >= 0.2 then 1 else 0, if spotted then 16 else 5)
	-- Fouille : penché, il flaire et balaie la pièce, en s'arrêtant de chaque côté.
	local look = 0
	if state == "Fouille" then
		look = math.clamp(1.6 * math.sin(t * 1.25), -1, 1)
	elseif state == "Alerte" then
		look = 0.45 * math.sin(t * 2.1)
	elseif state == "Ronde" then
		look = 0.6 * math.sin(now * 0.43) ^ 3 -- un coup d'œil de temps en temps
	end
	ease("look", look, 4)
	ease("sniff", if state == "Fouille" then 1 else 0, 3)
	ease("blind", if state == "Aveugle" then 1 else 0, 9)
	ease("carry", if state == "Capture" then 1 else 0, 8)
	-- Porte qui lui barre le chemin : un coup d'épaule toutes les Config.Porte.Coup secondes.
	if r.model:GetAttribute("Defonce") then
		bashing = bashing or now
		params.blow = ((now - (bashing :: number)) / Config.Porte.Coup) % 1
	else
		bashing = nil
	end
	ease("bash", if bashing then 1 else 0, 10)
	params.phase = MouiPose.advance(params.phase, dt, speed, params.run)
	params.time = now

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
