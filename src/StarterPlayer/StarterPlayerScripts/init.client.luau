--!strict
-- StarterPlayerScripts/init.client.luau
--
-- Wires the client controllers to the six remotes and to the player's own
-- status attributes. No game logic lives here.
--
-- The server sends one Vector3 per ping. Everything visible on this machine is
-- computed on this machine.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage.Remotes)

local LightingSetup = require(script.LightingSetup)
local Reveal = require(script.RevealController)
local Input = require(script.InputController)
local Audio = require(script.AudioController)
local Hud = require(script.HudController)
local Spectate = require(script.SpectateController)

local player = Players.LocalPlayer

LightingSetup.apply()
Reveal.bind()
Audio.bind()
Input.bind()
Spectate.bind()
Hud.build()
Hud.bind(Input.cooldownRemaining)

local currentSeed = 0

--------------------------------------------------------------------------
-- remotes
--------------------------------------------------------------------------

Remotes.PingEmitted.OnClientEvent:Connect(function(origin: Vector3, hue: Color3, kind: string)
	if kind == "echo" then
		Reveal.play(origin, hue)
	end
	Audio.playPing(origin, kind)
end)

Remotes.RoundChanged.OnClientEvent:Connect(function(state: string, endsAt: number, seed: number)
	currentSeed = seed
	Hud.setRound(state, endsAt, seed)
	Audio.setSeed(seed)
end)

Remotes.PlayerEscaped.OnClientEvent:Connect(function(userId: number, secondsLeft: number, banked: number)
	Hud.addEscaped(userId, secondsLeft, banked)
	if userId == player.UserId then
		Audio.playEscape()
	end
end)

Remotes.HunterStateChanged.OnClientEvent:Connect(function(state: string, position: Vector3)
	Audio.onHunterState(state, position)
end)

Hud.PingRequested:Connect(function()
	Input.requestPing()
end)

Hud.AssistRequested:Connect(function(cell: Vector2)
	Remotes.AssistPing:FireServer(cell)
end)

--------------------------------------------------------------------------
-- own status
--------------------------------------------------------------------------
-- Status and banked charges arrive as Player attributes rather than on a
-- seventh remote; see the note at the top of RoundService.

local lastStatus = ""

local function syncStatus()
	local status = player:GetAttribute("SounderStatus") :: string? or "Lobby"
	local charges = player:GetAttribute("SounderCharges") :: number? or 0

	Hud.setStatus(status, charges)
	Spectate.setStatus(status)

	if status == "Escaped" then
		Hud.showMap(currentSeed)
	else
		Hud.hideMap()
	end

	if status == "Caught" and lastStatus ~= "Caught" then
		Audio.playCaught()
	end
	lastStatus = status
end

player:GetAttributeChangedSignal("SounderStatus"):Connect(syncStatus)
player:GetAttributeChangedSignal("SounderCharges"):Connect(syncStatus)
syncStatus()

print("[Sounder] client up")
