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
local heartbeatDub: Sound? = nil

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

-- A 2D one-shot. Cleans itself up when it ends.
local function oneShot(name: string, id: string, volume: number, pitch: number)
	local sound = localSound(name, id, volume, pitch)
	sound:Play()
	sound.Ended:Once(function()
		sound:Destroy()
	end)
end

-- A one-shot 3D voice needs a part to live on. This one is invisible and
-- non-interactive: it exists only so its sounds have a position to pan from.
local function anchorAt(origin: Vector3): Part
	local anchor = Instance.new("Part")
	anchor.Name = "AudioAnchor"
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.Transparency = 1
	anchor.Size = Vector3.one
	anchor.Position = origin
	anchor.Parent = Workspace
	return anchor
end

-- One layer of the ping voice. Layers share an anchor, so the whole voice is
-- one part and one cleanup.
local function pingLayer(anchor: BasePart, name: string, volume: number, pitch: number): Sound
	local sound = Instance.new("Sound")
	sound.Name = name
	sound.SoundId = Config.SOUND_PING
	sound.Volume = volume
	sound.PlaybackSpeed = pitch
	sound.RollOffMode = Enum.RollOffMode.InverseTapered
	sound.RollOffMinDistance = Config.PING_ROLLOFF_MIN
	sound.RollOffMaxDistance = Config.PING_ROLLOFF_MAX
	sound.Parent = anchor
	sound:Play()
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

-- A ping is a voice, not a beep: a bright transient, a low body under it, and
-- a quieter reflection a beat later. All three layers are the same engine-local
-- placeholder at different pitches, so no new asset ids are involved.
-- "noise" pings are silent to everyone -- they exist for the hunter, not the
-- room.
function Audio.playPing(origin: Vector3, kind: string)
	if kind ~= "echo" then
		return
	end

	-- The ping originates at the pinger's own root, so "very close" means
	-- "mine". Yours starts at your ears and should not blast them; someone
	-- else's is a thing happening out in the maze and stays at full volume.
	local mine = false
	local listener = listenerPosition()
	if listener then
		mine = (origin - listener).Magnitude <= Config.PING_SELF_RADIUS
	end

	local volume = Config.PING_VOLUME * (if mine then Config.PING_SELF_VOLUME_MULT else 1)
	local pitch = Config.PING_PITCH * (if mine then Config.PING_SELF_PITCH_MULT else 1)

	local anchor = anchorAt(origin)

	pingLayer(anchor, "PingTransient", volume, pitch)
	pingLayer(anchor, "PingBody", volume * Config.PING_BODY_VOLUME_MULT,
		pitch * Config.PING_BODY_PITCH_MULT)

	task.delay(Config.PING_ECHO_DELAY, function()
		if anchor.Parent then
			pingLayer(anchor, "PingEcho", volume * Config.PING_ECHO_VOLUME_MULT,
				pitch * Config.PING_ECHO_PITCH_MULT)
		end
	end)

	task.delay(Config.PING_SOUND_LIFETIME, function()
		anchor:Destroy()
	end)
end

--------------------------------------------------------------------------
-- hunter
--------------------------------------------------------------------------

-- These are transitions, not a stream: the server sends one snapshot per
-- state change. The breath is the continuous locator; these cues only mark
-- what the hunter is doing.
function Audio.onHunterState(state: string, _position: Vector3)
	if state == "Chase" then
		oneShot("StingLow", Config.SOUND_HEARTBEAT,
			Config.HUNTER_STING_VOLUME, Config.HUNTER_STING_PITCH)
		oneShot("StingSharp", Config.SOUND_PING,
			Config.HUNTER_STING_SHARP_VOLUME, Config.HUNTER_STING_SHARP_PITCH)
	elseif state == "Search" then
		oneShot("Alert", Config.SOUND_HEARTBEAT,
			Config.HUNTER_ALERT_VOLUME, Config.HUNTER_ALERT_SEARCH_PITCH)
	elseif state == "Investigate" then
		oneShot("Alert", Config.SOUND_HEARTBEAT,
			Config.HUNTER_ALERT_VOLUME, Config.HUNTER_ALERT_PITCH)
	end
end

function Audio.playEscape()
	oneShot("Escape", Config.SOUND_ESCAPE, Config.PING_VOLUME, Config.ESCAPE_PITCH)
end

function Audio.playCaught()
	oneShot("Caught", Config.SOUND_CAUGHT, Config.PING_VOLUME, Config.CAUGHT_PITCH)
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
	heartbeatDub = localSound("HeartbeatDub", Config.SOUND_HEARTBEAT, Config.HEARTBEAT_DUB_VOLUME, Config.HEARTBEAT_DUB_PITCH)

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
	-- not the hunter's. The second, quieter thump is what makes it read as a
	-- heartbeat instead of a metronome.
	task.spawn(function()
		while true do
			local root = hunterRoot()
			local listener = listenerPosition()

			if root and listener and heartbeat then
				local dist = (root.Position - listener).Magnitude
				if dist <= Config.HEARTBEAT_RADIUS then
					local t = dist / Config.HEARTBEAT_RADIUS
					local loudness = 1 - t
					heartbeat.Volume = Config.HEARTBEAT_VOLUME * loudness
					heartbeat:Play()
					task.delay(Config.HEARTBEAT_DUB_DELAY, function()
						local dub = heartbeatDub
						if dub then
							dub.Volume = Config.HEARTBEAT_DUB_VOLUME * loudness
							dub:Play()
						end
					end)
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
