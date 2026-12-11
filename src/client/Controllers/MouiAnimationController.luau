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

local Config = require(ReplicatedStorage.Shared.Config)
local MouiPose = require(ReplicatedStorage.Shared.MouiPose)

local MouiAnimationController = {}

local SCALE = Config.MouiHeight / 8.2 -- les décalages de MouiPose sont pour 8,2 studs
local MAX_DISTANCE = 220 -- plus loin, inutile de l'animer

type Rig = {
	model: Model,
	root: BasePart,
	bones: { [string]: Bone },
	rest: { [string]: CFrame }, -- rotation de repos de chaque os dans le repère de Moui
}

local rig: Rig? = nil
local warned = false
local params: MouiPose.Params = { phase = 0, walk = 0, run = 0, reach = 0, roar = 0, look = 0, time = 0 }

local function setup(model: Model)
	local root = model:WaitForChild("HumanoidRootPart", 10)
	if not (root and root:IsA("BasePart")) then
		return
	end
	local bones: { [string]: Bone } = {}
	for _, name in MouiPose.Bones do
		local bone = model:FindFirstChild(name, true)
		if bone and bone:IsA("Bone") then
			bone.Transform = CFrame.identity
			bones[name] = bone
		end
	end
	local left, right = bones.BrasG, bones.BrasD
	if not (left and right) then
		if not warned then
			warned = true
			warn("[MouiAnimationController] Pas de squelette sur Moui : il se déplacera sans animation.")
		end
		return
	end
	-- Repère de Moui : X vers sa droite, Y en haut, Z vers l'arrière (comme MouiPose).
	local side = right.WorldPosition - left.WorldPosition
	side = Vector3.new(side.X, 0, side.Z).Unit
	local frame = CFrame.fromMatrix(Vector3.zero, side, Vector3.yAxis, side:Cross(Vector3.yAxis))
	local rest = {}
	for name, bone in bones do
		rest[name] = (frame:Inverse() * bone.WorldCFrame).Rotation
	end
	rig = { model = model, root = root, bones = bones, rest = rest }
end

local function update(dt: number)
	local r = rig
	if not r or not r.root.Parent then
		return
	end
	local camera = workspace.CurrentCamera
	if camera and (camera.CFrame.Position - r.root.Position).Magnitude > MAX_DISTANCE then
		return
	end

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

	-- Rotation R exprimée dans le repère de Moui → Transform de l'os : Q⁻¹ · R · Q.
	local pose = MouiPose.compute(params)
	for name, bone in r.bones do
		local p = pose[name]
		local q = r.rest[name]
		if p and q then
			local transform = q:Inverse() * CFrame.Angles(p.r[1], p.r[2], p.r[3]) * q
			local o = p.o
			if o then
				transform = CFrame.new(q:Inverse() * (Vector3.new(o[1], o[2], o[3]) * SCALE)) * transform
			end
			bone.Transform = transform
		end
	end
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
