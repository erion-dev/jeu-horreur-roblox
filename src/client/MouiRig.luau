--[[
	Squelette de Moui Barley côté client : retrouve ses os dans un modèle et leur applique
	une pose de MouiPose (rotation de chaque os dans le repère de Moui, plus un décalage
	éventuel). Utilisé par MouiAnimationController (le vrai Moui) et CinematicController
	(sa copie dans la cinématique du réveil).

	Bone.Transform n'est pas répliqué : chaque client pose sa propre copie des os.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local MouiPose = require(ReplicatedStorage.Shared.MouiPose)

local MouiRig = {}

MouiRig.Scale = Config.MouiHeight / 8.2 -- les décalages de MouiPose sont pour 8,2 studs

export type Rig = {
	model: Model,
	root: BasePart,
	bones: { [string]: Bone },
	rest: { [string]: CFrame }, -- rotation de repos de chaque os dans le repère de Moui
	back: { [string]: CFrame }, -- et son inverse, calculé une fois pour toutes
}

-- Os du modèle (remis au repos) ; nil si l'import n'a pas gardé le squelette.
function MouiRig.new(model: Model, root: BasePart): Rig?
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
		return nil
	end
	-- Repère de Moui : X vers sa droite, Y en haut, Z vers l'arrière (comme MouiPose).
	local side = right.WorldPosition - left.WorldPosition
	side = Vector3.new(side.X, 0, side.Z).Unit
	local frame = CFrame.fromMatrix(Vector3.zero, side, Vector3.yAxis, side:Cross(Vector3.yAxis))
	local rest, back = {}, {}
	for name, bone in bones do
		local q = (frame:Inverse() * bone.WorldCFrame).Rotation
		rest[name], back[name] = q, q:Inverse()
	end
	return { model = model, root = root, bones = bones, rest = rest, back = back }
end

-- Rotation R exprimée dans le repère de Moui → Transform de l'os : Q⁻¹ · R · Q.
function MouiRig.apply(rig: Rig, pose: { [string]: any })
	for name, bone in rig.bones do
		local p = pose[name]
		local q = rig.rest[name]
		if p and q then
			local back = rig.back[name]
			local transform = back * CFrame.Angles(p.r[1], p.r[2], p.r[3]) * q
			local o = p.o
			if o then
				transform = CFrame.new(back * (Vector3.new(o[1], o[2], o[3]) * MouiRig.Scale)) * transform
			end
			bone.Transform = transform
		elseif q then
			bone.Transform = CFrame.identity
		end
	end
end

return MouiRig
