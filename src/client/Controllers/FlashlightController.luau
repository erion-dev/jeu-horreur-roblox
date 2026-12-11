--[[
	Lampe torche : F (bouton « Lampe » sur mobile) l'allume ou l'éteint.

	La lumière est un SpotLight dans la tête (créé par PlayerService) : le serveur
	l'allume pour que tout le monde la voie. On l'allume aussi tout de suite ici (pas
	d'attente réseau) et on la vise chaque image là où regarde la caméra.
]]

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local FlashlightController = {}

local player = Players.LocalPlayer
local remote: RemoteEvent? = nil
local on = false

local function getAttachment(): Attachment?
	local character = player.Character
	local head = character and character:FindFirstChild("Head")
	local attachment = head and head:FindFirstChild("LampeTorche")
	return if attachment and attachment:IsA("Attachment") then attachment else nil
end

local function apply()
	local attachment = getAttachment()
	local light = attachment and attachment:FindFirstChild("Faisceau")
	if light and light:IsA("SpotLight") then
		light.Enabled = on
	end
end

-- Allume ou éteint (touche F, ou bouton « Lampe » de TouchController).
function FlashlightController.Toggle()
	on = not on
	apply()
	if remote then
		remote:FireServer(on)
	end
end

local function onToggle(_: string, state: Enum.UserInputState): Enum.ContextActionResult
	if state == Enum.UserInputState.Begin then
		FlashlightController.Toggle()
	end
	return Enum.ContextActionResult.Sink
end

function FlashlightController.IsOn(): boolean
	return on
end

function FlashlightController.Start()
	remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("LampeTorche") :: RemoteEvent
	-- Nouveau personnage : la lampe repart éteinte.
	player.CharacterAdded:Connect(function()
		on = false
	end)

	ContextActionService:BindAction("Lampe", onToggle, false, Enum.KeyCode.F, Enum.KeyCode.ButtonY)

	-- La lampe suit le regard (un peu à droite et sous les yeux, comme tenue en main).
	RunService:BindToRenderStep("ViserLampe", Enum.RenderPriority.Camera.Value + 1, function()
		local attachment = getAttachment()
		local camera = workspace.CurrentCamera
		if attachment and camera then
			attachment.WorldCFrame = camera.CFrame * CFrame.new(0.6, -0.5, -0.4)
		end
	end)
end

return FlashlightController
