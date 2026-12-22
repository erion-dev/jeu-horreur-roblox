--[[
	Sons de Moui, chez chaque joueur, en 3D sur sa HumanoidRootPart (Config.Sons) :
	  - ses pas lourds, calés sur l'animation (MouiAnimationController.Gait : un pas quand une
	    jambe est le plus en avant), plus forts quand il court ;
	  - sa respiration rauque en boucle, plus rapide quand il poursuit quelqu'un ;
	  - un grognement quand il entend quelque chose (Etat « Alerte »), plus grave quand il
	    attrape quelqu'un (« Capture ») ;
	  - son cri quand il repère quelqu'un (« Repere »).
	Muet tant qu'il dort (« Attente ») et pendant la cinématique (elle a sa bande-son).
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Assets = require(ReplicatedStorage.Shared.Assets)
local MouiPose = require(ReplicatedStorage.Shared.MouiPose)
local MouiAnimationController = require(script.Parent.MouiAnimationController)

local MouiSonController = {}

local S = Config.Sons
local STRIKES = { math.pi / 2, 3 * math.pi / 2 } -- phases où un pied touche le sol
local GROWL_GAP = 5 -- secondes minimum entre deux grognements
local SCREAM_GAP = 3

-- Respiration selon l'état : volume (fois Config.Sons.MouiSouffle) et vitesse de lecture.
local BREATH = {
	Ronde = { 1, 1 },
	Alerte = { 1.1, 1.05 },
	Fouille = { 1.1, 1.05 },
	Repere = { 0.5, 1.2 },
	Poursuite = { 1.3, 1.3 },
	Capture = { 1.1, 1.15 },
	Aveugle = { 1.4, 1.35 },
	Guet = { 0, 0.9 }, -- il retient son souffle : seul le cœur du joueur le trahit
}

type Voice = {
	Model: Model,
	Root: BasePart,
	Breath: Sound?,
	Growl: Sound?,
	Scream: Sound?,
	Steps: { Sound },
	NextStep: number,
	Phase: number,
	LastPhase: number?,
	Run: number,
	Volume: number,
	LastGrowl: number,
	LastScream: number,
	State: string?,
}

local voice: Voice? = nil
local rng = Random.new()

local function make(root: BasePart, key: string, volume: number, distance: number, looped: boolean?): Sound?
	local id = (Assets.Sons :: any)[key]
	if typeof(id) ~= "number" or id == 0 then
		return nil
	end
	local s = Instance.new("Sound")
	s.Name = "Son" .. key
	s.SoundId = `rbxassetid://{id}`
	s.Volume = volume
	s.Looped = looped == true
	s.RollOffMode = Enum.RollOffMode.InverseTapered
	s.RollOffMinDistance = 10
	s.RollOffMaxDistance = distance
	s.Parent = root
	return s
end

local function setup(model: Instance)
	if not model:IsA("Model") then
		return
	end
	local root = model:WaitForChild("HumanoidRootPart", 10)
	if not (root and root:IsA("BasePart")) then
		return
	end
	local steps = {}
	for _ = 1, 2 do
		local s = make(root, "MouiPas", S.MouiPas, S.MouiDistance * 0.7)
		if s then
			table.insert(steps, s)
		end
	end
	voice = {
		Model = model,
		Root = root,
		Breath = make(root, "MouiSouffle", 0, S.MouiDistance * 0.6, true),
		Growl = make(root, "MouiGrogne", S.MouiGrogne, S.MouiDistance),
		Scream = make(root, "MouiCri", S.MouiCri, S.MouiDistance * 1.3),
		Steps = steps,
		NextStep = 1,
		Phase = 0,
		LastPhase = nil,
		Run = 0,
		Volume = 0,
		LastGrowl = -math.huge,
		LastScream = -math.huge,
		State = nil,
	}
end

local function muted(v: Voice): boolean
	local camera = workspace.CurrentCamera
	return v.Model:GetAttribute("Etat") == "Attente"
		or v.Model:GetAttribute("Etat") == nil
		or (camera ~= nil and camera:GetAttribute("Cinematique") == true)
end

local function playOnce(s: Sound?, volume: number, speed: number)
	if not s then
		return
	end
	s.Volume = volume
	s.PlaybackSpeed = speed
	s.TimePosition = 0
	s:Play()
end

-- La phase passe-t-elle par un appui (entre `from` et `to`, en avançant) ?
local function crossed(from: number, to: number): boolean
	if to == from then
		return false
	end
	for _, strike in STRIKES do
		if to > from then
			if from < strike and strike <= to then
				return true
			end
		elseif strike > from or strike <= to then -- la phase a fait le tour
			return true
		end
	end
	return false
end

local function onState(v: Voice, state: string?)
	if state == v.State then
		return
	end
	v.State = state
	local now = os.clock()
	if muted(v) then
		return
	end
	if state == "Repere" and now - v.LastScream >= SCREAM_GAP then
		v.LastScream = now
		playOnce(v.Scream, S.MouiCri, rng:NextNumber(0.95, 1.05))
	elseif state == "Alerte" and now - v.LastGrowl >= GROWL_GAP then
		v.LastGrowl = now
		playOnce(v.Growl, S.MouiGrogne, rng:NextNumber(0.95, 1.08))
	elseif state == "Aveugle" then
		v.LastScream = now
		playOnce(v.Scream, S.MouiCri * 0.8, 1.18)
	elseif state == "Capture" then
		v.LastGrowl = now
		playOnce(v.Growl, S.MouiGrogne, 0.8)
	end
end

local function update(dt: number)
	local v = voice
	if not v then
		return
	end
	if not v.Root.Parent then
		voice = nil
		return
	end
	local state = v.Model:GetAttribute("Etat")
	onState(v, if typeof(state) == "string" then state else nil)
	local silent = muted(v)

	-- Respiration : fondu vers le volume de l'état.
	local breath = v.Breath
	if breath then
		local spec = BREATH[v.State or ""] or { 0, 1 }
		local goal = if silent then 0 else S.MouiSouffle * spec[1]
		v.Volume += (goal - v.Volume) * (1 - math.exp(-dt * 3))
		breath.Volume = v.Volume
		breath.PlaybackSpeed += (spec[2] - breath.PlaybackSpeed) * (1 - math.exp(-dt * 2))
		if v.Volume > 0.01 and not breath.IsPlaying then
			breath:Play()
		elseif v.Volume <= 0.01 and breath.IsPlaying then
			breath:Stop()
		end
	end

	-- Pas : la phase de l'animation, ou la nôtre si Moui n'est pas animé.
	local vel = v.Root.AssemblyLinearVelocity
	local speed = Vector3.new(vel.X, 0, vel.Z).Magnitude
	local phase, run = MouiAnimationController.Gait()
	if not phase then
		v.Run += (math.clamp((speed - 9) / 6, 0, 1) - v.Run) * (1 - math.exp(-dt * 6))
		v.Phase = MouiPose.advance(v.Phase, dt, speed, v.Run)
		phase, run = v.Phase, v.Run
	end
	local last = v.LastPhase
	v.LastPhase = phase
	if last and speed > 1.5 and not silent and #v.Steps > 0 and crossed(last, phase :: number) then
		local s = v.Steps[v.NextStep]
		v.NextStep = v.NextStep % #v.Steps + 1
		playOnce(s, S.MouiPas * (0.75 + 0.35 * run), rng:NextNumber(0.9, 1.06))
	end
end

function MouiSonController.Start()
	CollectionService:GetInstanceAddedSignal("Moui"):Connect(function(instance)
		task.spawn(setup, instance)
	end)
	CollectionService:GetInstanceRemovedSignal("Moui"):Connect(function(instance)
		if voice and voice.Model == instance then
			voice = nil
		end
	end)
	for _, instance in CollectionService:GetTagged("Moui") do
		task.spawn(setup, instance)
	end
	RunService.RenderStepped:Connect(update)
end

return MouiSonController
