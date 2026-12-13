--!strict
-- StarterPlayerScripts/AudioController.luau
--
-- Ping sound, hunter breathing, proximity heartbeat.
--
-- The breathing itself is NOT created here. It is a Sound the server parented
-- to the hunter's root, so it replicates and tracks the rig continuously --
-- HunterStateChanged is a snapshot on transition and could never localise
-- something that is walking. What this module does to the breathing is
-- occlude it, locally.
--
-- Occlusion cannot be a raycast: walls are CanQuery = false, so a ray sails
-- straight through them. It is counted off the grid the client derives from
-- the round seed instead. Cheap, exact, no spatial query.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Config)
local Grid = require(ReplicatedStorage.Grid)
local MazeGen = require(ReplicatedStorage.MazeGen)

local player = Players.LocalPlayer

local Audio = {}

local grid: MazeGen.Grid? = nil
local seed = 0
local heartbeat: Sound? = nil
local sting: Sound? = nil

--------------------------------------------------------------------------
-- helpers
--------------------------------------------------------------------------

local function localSound(name: string, id: string, volume: number, pitch: number): Sound
	local sound = Instance.new("Sound")
	sound.Name = name
	sound.SoundId = id
	sound.Volume = volume
	sound.PlaybackSpeed = pitch
	sound.Parent = SoundService
	return sound
end

local function listenerPosition(): Vector3?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return root and (root :: BasePart).Position or nil
end

local function hunterRoot(): BasePart?
	local model = Workspace:FindFirstChild("Hunter")
	if not model then
		return nil
	end
	return model:FindFirstChild("HumanoidRootPart") :: BasePart?
end

-- 1 for "nothing in the way", falling toward OCCLUSION_FLOOR per wall crossed.
local function occlusion(from: Vector3, to: Vector3): number
	local g = grid
	if not g then
		return 1
	end
	local walls = Grid.wallsCrossed(g, from, to)
	if walls <= 0 then
		return 1
	end
	return math.max(Config.OCCLUSION_FLOOR, Config.OCCLUSION_PER_WALL ^ walls)
end

--------------------------------------------------------------------------
-- pings
--------------------------------------------------------------------------

-- A one-shot 3D sound at the ping origin. "noise" pings are silent to
-- everyone -- they exist for the hunter, not for the room.
function Audio.playPing(origin: Vector3, kind: string)
	if kind ~= "echo" then
		return
	end

	local anchor = Instance.new("Part")
	anchor.Name = "PingSound"
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.Transparency = 1
	anchor.Size = Vector3.one
	anchor.Position = origin
	anchor.Parent = Workspace

	local sound = Instance.new("Sound")
	sound.SoundId = Config.SOUND_PING
	sound.Volume = Config.PING_VOLUME
	sound.PlaybackSpeed = Config.PING_PITCH
	sound.RollOffMode = Enum.RollOffMode.InverseTapered
	sound.RollOffMinDistance = Config.PING_ROLLOFF_MIN
	sound.RollOffMaxDistance = Config.PING_ROLLOFF_MAX
	sound.Parent = anchor
	sound:Play()

	task.delay(Config.PING_SOUND_LIFETIME, function()
		anchor:Destroy()
	end)
end

--------------------------------------------------------------------------
-- hunter
--------------------------------------------------------------------------

function Audio.onHunterState(state: string, _position: Vector3)
	if state == "Chase" and sting then
		sting.PlaybackSpeed = Config.CAUGHT_PITCH
		sting:Play()
	end
end

function Audio.playEscape()
	local sound = localSound("Escape", Config.SOUND_ESCAPE, Config.PING_VOLUME, Config.ESCAPE_PITCH)
	sound:Play()
	sound.Ended:Once(function()
		sound:Destroy()
	end)
end

function Audio.playCaught()
	local sound = localSound("Caught", Config.SOUND_CAUGHT, Config.PING_VOLUME, Config.CAUGHT_PITCH)
	sound:Play()
	sound.Ended:Once(function()
		sound:Destroy()
	end)
end

--------------------------------------------------------------------------
-- per-round grid
--------------------------------------------------------------------------

function Audio.setSeed(next: number)
	if next == seed then
		return
	end
	seed = next
	grid = if next ~= 0 then (MazeGen.generate(next, Config.COLS, Config.ROWS)) else nil
end

--------------------------------------------------------------------------
-- loops
--------------------------------------------------------------------------

function Audio.bind()
	heartbeat = localSound("Heartbeat", Config.SOUND_HEARTBEAT, Config.HEARTBEAT_VOLUME, Config.HEARTBEAT_PITCH)
	sting = localSound("Sting", Config.SOUND_CAUGHT, Config.PING_VOLUME, Config.CAUGHT_PITCH)

	-- Occlusion on the replicated breathing. Writing Volume here is a local
	-- change to a replicated instance: it affects this client only, which is
	-- exactly what an occlusion model should do.
	-- Recounted every OCCLUSION_INTERVAL rather than every frame: walking one
	-- frame's worth of studs cannot change how many walls are in the way.
	local sinceOcclusion = 0
	RunService.Heartbeat:Connect(function(dt: number)
		sinceOcclusion += dt
		if sinceOcclusion < Config.OCCLUSION_INTERVAL then
			return
		end
		sinceOcclusion = 0

		local root = hunterRoot()
		if not root then
			return
		end

		local breath = root:FindFirstChild("Breath") :: Sound?
		local listener = listenerPosition()
		if not breath or not listener then
			return
		end

		breath.Volume = Config.BREATH_VOLUME * occlusion(listener, root.Position)
	end)

	-- Proximity heartbeat: faster the closer it is, and only inside
	-- HEARTBEAT_RADIUS. It is deliberately not occluded -- it is your pulse,
	-- not the hunter's.
	task.spawn(function()
		while true do
			local root = hunterRoot()
			local listener = listenerPosition()

			if root and listener and heartbeat then
				local dist = (root.Position - listener).Magnitude
				if dist <= Config.HEARTBEAT_RADIUS then
					local t = dist / Config.HEARTBEAT_RADIUS
					heartbeat.Volume = Config.HEARTBEAT_VOLUME * (1 - t)
					heartbeat:Play()
					task.wait(Config.HEARTBEAT_FAST
						+ (Config.HEARTBEAT_SLOW - Config.HEARTBEAT_FAST) * t)
				else
					task.wait(Config.HEARTBEAT_SLOW)
				end
			else
				task.wait(Config.HEARTBEAT_SLOW)
			end
		end
	end)
end

return Audio
