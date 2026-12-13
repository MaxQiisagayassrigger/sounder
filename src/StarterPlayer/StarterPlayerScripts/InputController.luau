--!strict
-- StarterPlayerScripts/InputController.luau
--
-- E to ping, Shift to sprint, a screen button on mobile, ButtonX on a gamepad.
--
-- The cooldown tracked here is COSMETIC. It exists so the ring has something
-- to draw and so we do not spam the wire; PingService decides whether a ping
-- actually happened, and a client that lies about its cooldown gets silently
-- rejected there.

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local ContextActionService = game:GetService("ContextActionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Config)
local Remotes = require(ReplicatedStorage.Remotes)

local player = Players.LocalPlayer

local Input = {}

local lastPing = -math.huge
local sprinting = false

local function status(): string
	return player:GetAttribute("SounderStatus") :: string? or "Lobby"
end

local function humanoid(): Humanoid?
	local character = player.Character
	return character and character:FindFirstChildOfClass("Humanoid") or nil
end

function Input.cooldownRemaining(): number
	return math.max(0, Config.PING_COOLDOWN - (os.clock() - lastPing))
end

function Input.requestPing()
	if status() ~= "Inside" then
		return
	end
	if Input.cooldownRemaining() > 0 then
		return
	end
	lastPing = os.clock()
	Remotes.PingRequested:FireServer()
end

local function applySprint()
	local h = humanoid()
	if not h then
		return
	end
	-- Sprinting is not a remote. The server watches actual root velocity, so
	-- setting WalkSpeed here is a request the physics has to make true before
	-- it makes any noise.
	h.WalkSpeed = if sprinting and status() == "Inside" then Config.SPRINT_SPEED else Config.WALK_SPEED
end

function Input.bind()
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if processed then
			return
		end
		if input.KeyCode == Enum.KeyCode.E then
			Input.requestPing()
		elseif input.KeyCode == Enum.KeyCode.LeftShift or input.KeyCode == Enum.KeyCode.RightShift then
			sprinting = true
			applySprint()
		end
	end)

	UserInputService.InputEnded:Connect(function(input: InputObject)
		if input.KeyCode == Enum.KeyCode.LeftShift or input.KeyCode == Enum.KeyCode.RightShift then
			sprinting = false
			applySprint()
		end
	end)

	ContextActionService:BindAction("SounderPing", function(_, state: Enum.UserInputState)
		if state == Enum.UserInputState.Begin then
			Input.requestPing()
		end
		return Enum.ContextActionResult.Pass
	end, false, Enum.KeyCode.ButtonX)

	ContextActionService:BindAction("SounderSprint", function(_, state: Enum.UserInputState)
		sprinting = state == Enum.UserInputState.Begin
		applySprint()
		return Enum.ContextActionResult.Pass
	end, false, Enum.KeyCode.ButtonL2)

	player.CharacterAdded:Connect(function()
		sprinting = false
		task.wait(Config.SPAWN_SETTLE)
		applySprint()
	end)

	player:GetAttributeChangedSignal("SounderStatus"):Connect(applySprint)
end

return Input
