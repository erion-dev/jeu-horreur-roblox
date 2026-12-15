--[[
	Déplacements du joueur en première personne.

	  Maj (ou bouton « Courir » sur mobile, maintenu) : courir, tant qu'il reste de l'endurance.
	  C ou Ctrl gauche (bouton « Accroupi ») : s'accroupir / se relever. Lent mais presque
	  silencieux, l'œil descend et on ne saute plus.

	La tête se balance un peu en marchant, le champ de vision s'élargit en courant.
	HudController lit l'état avec GetStamina(), IsCrouching() et IsSprinting().
	Les boutons tactiles sont dessinés par TouchController (SetSprint, ToggleCrouch).
	Le serveur est prévenu quand on s'accroupit (RemoteEvent Remotes.Accroupi) : Moui voit
	moins loin un joueur accroupi. Sels revigorants (boutique, attribut « Sels » du Player =
	heure du serveur de fin) : endurance pleine et sans fin jusque-là.
]]

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Stamina = require(ReplicatedStorage.Shared.Stamina)

local MovementController = {}

local player = Players.LocalPlayer
local stamina = Stamina.new(Config.Stamina)
local humanoid: Humanoid? = nil
local wantsSprint = false
local crouching = false
local sprinting = false
local drop = 0 -- descente actuelle de l'œil (accroupi)
local bobTime = 0
local bobAmount = 0
local crouchRemote: RemoteEvent? = nil
local sentCrouch = false

function MovementController.GetStamina(): (number, boolean)
	return Stamina.ratio(stamina), stamina.exhausted
end

function MovementController.IsCrouching(): boolean
	return crouching
end

function MovementController.IsSprinting(): boolean
	return sprinting
end

function MovementController.SetSprint(on: boolean)
	wantsSprint = on
	if on then
		crouching = false
	end
end

function MovementController.ToggleCrouch()
	crouching = not crouching
	if crouching then
		wantsSprint = false
	end
end

local function onSprint(_: string, state: Enum.UserInputState): Enum.ContextActionResult
	if state == Enum.UserInputState.Begin then
		MovementController.SetSprint(true)
	elseif state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
		MovementController.SetSprint(false)
	end
	return Enum.ContextActionResult.Pass
end

local function onCrouch(_: string, state: Enum.UserInputState): Enum.ContextActionResult
	if state == Enum.UserInputState.Begin then
		MovementController.ToggleCrouch()
	end
	return Enum.ContextActionResult.Sink
end

local function onCharacter(character: Model)
	humanoid = character:WaitForChild("Humanoid") :: Humanoid
	crouching = false
	wantsSprint = false
	sentCrouch = false
	stamina = Stamina.new(Config.Stamina)
end

local function update(dt: number)
	local h = humanoid
	if not h or h.Health <= 0 or not h.Parent then
		return
	end
	local moving = h.MoveDirection.Magnitude > 0.1
	local salts = player:GetAttribute("Sels")
	if typeof(salts) == "number" and salts > workspace:GetServerTimeNow() then
		stamina.value = stamina.settings.Max
		stamina.exhausted = false
	end
	sprinting = Stamina.step(stamina, dt, wantsSprint and not crouching, moving)
	if crouching ~= sentCrouch and crouchRemote then
		sentCrouch = crouching
		crouchRemote:FireServer(crouching)
	end
	h.WalkSpeed = if crouching then Config.CrouchSpeed elseif sprinting then Config.SprintSpeed else Config.WalkSpeed
	h.UseJumpPower = false
	h.JumpHeight = if crouching then 0 else Config.JumpHeight

	-- Œil plus bas accroupi, petit balancement de la tête quand on avance.
	local k = math.min(1, dt * 10)
	drop += ((if crouching then Config.CrouchCameraDrop else 0) - drop) * k
	local target = 0
	if moving and h.FloorMaterial ~= Enum.Material.Air then
		target = if crouching
			then Config.HeadBob.Crouch
			elseif sprinting then Config.HeadBob.Sprint
			else Config.HeadBob.Walk
		bobTime += dt * (if sprinting then 13 elseif crouching then 6 else 9)
	end
	bobAmount += (target - bobAmount) * math.min(1, dt * 6)
	h.CameraOffset =
		Vector3.new(math.cos(bobTime / 2) * bobAmount * 0.6, -drop + math.abs(math.sin(bobTime)) * bobAmount, 0)

	local camera = workspace.CurrentCamera
	if camera and not camera:GetAttribute("Cinematique") then -- la cinématique règle le sien
		local fov = if sprinting then Config.SprintFov else Config.Fov
		camera.FieldOfView += (fov - camera.FieldOfView) * math.min(1, dt * 6)
	end
end

function MovementController.Start()
	player.CharacterAdded:Connect(onCharacter)
	if player.Character then
		task.spawn(onCharacter, player.Character)
	end

	ContextActionService:BindAction("Courir", onSprint, false, Enum.KeyCode.LeftShift, Enum.KeyCode.ButtonL3)
	ContextActionService:BindAction(
		"Accroupi",
		onCrouch,
		false,
		Enum.KeyCode.C,
		Enum.KeyCode.LeftControl,
		Enum.KeyCode.ButtonB
	)

	RunService.RenderStepped:Connect(update)
	task.spawn(function()
		crouchRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Accroupi") :: RemoteEvent
	end)
end

return MovementController
