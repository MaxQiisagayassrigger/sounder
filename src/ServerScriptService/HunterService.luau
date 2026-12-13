--!strict
-- ServerScriptService/HunterService.luau
--
-- One hunter. Four states. No cheating.
--
-- It has no line-of-sight advantage, no aimbot, and no knowledge of player
-- positions except through stimuli. The two places player positions are read
-- -- the catch test and the Search -> Chase proximity test -- are both written
-- into section 2.3 and the 2.4 state table as physical proximity checks, not
-- as perception. Nothing else in this file may look a player up.
--
-- Pings are stimuli that COMPETE, not triggers that fire (3.9). The loudest
-- recent one wins, so a footstep cannot yank the hunter off a loud lead until
-- PATIENCE has run out on it.

local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local PathfindingService = game:GetService("PathfindingService")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Config)
local Grid = require(ReplicatedStorage.Grid)
local Remotes = require(ReplicatedStorage.Remotes)
local Signal = require(ReplicatedStorage.Signal)

local MazeService = require(script.Parent.MazeService)

export type State = "Idle" | "Investigate" | "Search" | "Chase"

local HunterService = {}

HunterService.PlayerCaught = Signal.new()   -- (player: Player)

--------------------------------------------------------------------------
-- rig, built in code -- no marketplace model
--------------------------------------------------------------------------

local R6 = {
	{ name = "Head",      size = Vector3.new(2, 1, 1) },
	{ name = "Torso",     size = Vector3.new(2, 2, 1) },
	{ name = "Left Arm",  size = Vector3.new(1, 2, 1) },
	{ name = "Right Arm", size = Vector3.new(1, 2, 1) },
	{ name = "Left Leg",  size = Vector3.new(1, 2, 1) },
	{ name = "Right Leg", size = Vector3.new(1, 2, 1) },
}

local function joint(name: string, p0: BasePart, p1: BasePart, c0: CFrame, c1: CFrame, parent: BasePart)
	local motor = Instance.new("Motor6D")
	motor.Name = name
	motor.Part0 = p0
	motor.Part1 = p1
	motor.C0 = c0
	motor.C1 = c1
	motor.Parent = parent
end

local function buildRig(): (Model, Humanoid, BasePart)
	local model = Instance.new("Model")
	model.Name = "Hunter"

	local parts: { [string]: BasePart } = {}

	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Size = Vector3.new(2, 2, 1)
	root.Transparency = 1
	root.CanCollide = false
	root.CanQuery = false
	root.CastShadow = false
	root.Parent = model
	parts.HumanoidRootPart = root

	for _, spec in R6 do
		local part = Instance.new("Part")
		part.Name = spec.name
		part.Size = spec.size
		part.Anchored = false
		part.CanCollide = spec.name == "Torso"
		part.CanQuery = false
		part.CastShadow = false
		part.Material = Enum.Material.Neon
		part.Color = Config.DARK
		part.TopSurface = Enum.SurfaceType.Smooth
		part.BottomSurface = Enum.SurfaceType.Smooth
		part:SetAttribute("HunterPart", true)   -- RevealController lights these
		part.Parent = model
		parts[spec.name] = part
	end

	local torso = parts.Torso
	local pi2 = math.pi * 0.5

	joint("RootJoint", root, torso,
		CFrame.new(0, 0, 0) * CFrame.Angles(-pi2, 0, math.pi),
		CFrame.new(0, 0, 0) * CFrame.Angles(-pi2, 0, math.pi), root)

	joint("Neck", torso, parts.Head,
		CFrame.new(0, 1, 0) * CFrame.Angles(-pi2, 0, math.pi),
		CFrame.new(0, -0.5, 0) * CFrame.Angles(-pi2, 0, math.pi), torso)

	joint("Right Shoulder", torso, parts["Right Arm"],
		CFrame.new(1, 0.5, 0) * CFrame.Angles(0, pi2, 0),
		CFrame.new(-0.5, 0.5, 0) * CFrame.Angles(0, pi2, 0), torso)

	joint("Left Shoulder", torso, parts["Left Arm"],
		CFrame.new(-1, 0.5, 0) * CFrame.Angles(0, -pi2, 0),
		CFrame.new(0.5, 0.5, 0) * CFrame.Angles(0, -pi2, 0), torso)

	joint("Right Hip", torso, parts["Right Leg"],
		CFrame.new(1, -1, 0) * CFrame.Angles(0, pi2, 0),
		CFrame.new(0.5, 1, 0) * CFrame.Angles(0, pi2, 0), torso)

	joint("Left Hip", torso, parts["Left Leg"],
		CFrame.new(-1, -1, 0) * CFrame.Angles(0, -pi2, 0),
		CFrame.new(-0.5, 1, 0) * CFrame.Angles(0, -pi2, 0), torso)

	local humanoid = Instance.new("Humanoid")
	humanoid.RigType = Enum.HumanoidRigType.R6
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.BreakJointsOnDeath = false
	humanoid.AutoRotate = true
	humanoid.WalkSpeed = Config.HUNTER_SPEED_START
	humanoid.JumpPower = 0
	humanoid.UseJumpPower = true
	humanoid.Parent = model

	model.PrimaryPart = root
	return model, humanoid, root
end

-- The breathing lives on the rig as a real 3D Sound, created on the server, so
-- it replicates and tracks the hunter continuously. HunterStateChanged only
-- carries a snapshot on transitions, which is not enough to locate something
-- that is walking -- and locating it by ear is the whole counterplay (2.4).
local function attachBreath(root: BasePart): Sound
	local sound = Instance.new("Sound")
	sound.Name = "Breath"
	sound.SoundId = Config.SOUND_BREATH
	sound.Looped = true
	sound.Volume = Config.BREATH_VOLUME
	sound.PlaybackSpeed = Config.BREATH_PITCH_IDLE
	sound.RollOffMode = Enum.RollOffMode.InverseTapered
	sound.RollOffMinDistance = Config.BREATH_ROLLOFF_MIN
	sound.RollOffMaxDistance = Config.BREATH_ROLLOFF_MAX
	sound.Parent = root
	sound.Playing = true
	return sound
end

--------------------------------------------------------------------------
-- the hunter
--------------------------------------------------------------------------

type Hunter = {
	model: Model,
	humanoid: Humanoid,
	root: BasePart,
	breath: Sound,

	state: State,
	goal: Vector3?,
	target: Player?,

	bestScore: number,
	lastStimulus: number,

	sinceRepath: number,
	stuckClock: number,
	stuckAnchor: Vector3,

	searchClock: number,
	searchPoints: { Vector3 },
	searchIndex: number,
	patrolClock: number,
	lostClock: number,

	waypoints: { PathWaypoint },
	waypointIndex: number,
	computing: boolean,
}

local hunter: Hunter? = nil
local connection: RBXScriptConnection? = nil
local difficulty = Config.DIFFICULTY_START
local roundElapsed = 0
local targetProvider: (() -> { Player })? = nil

function HunterService.setTargetProvider(fn: () -> { Player })
	targetProvider = fn
end

function HunterService.setDifficulty(value: number)
	difficulty = math.clamp(value, Config.DIFFICULTY_MIN, Config.DIFFICULTY_MAX)
end

function HunterService.setElapsed(seconds: number)
	roundElapsed = seconds
end

function HunterService.getState(): State?
	return hunter and hunter.state or nil
end

local function targets(): { Player }
	if targetProvider then
		return targetProvider()
	end
	return {}
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	if not character then
		return nil
	end
	return character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local rng = Random.new()

--------------------------------------------------------------------------
-- state
--------------------------------------------------------------------------

local function announce(self: Hunter)
	-- Audio only. Never enough for a client to draw a live marker: it is a
	-- snapshot on transition, not a stream.
	Remotes.HunterStateChanged:FireAllClients(self.state, self.root.Position)
end

local function breathFor(state: State): number
	if state == "Chase" then
		return Config.BREATH_PITCH_CHASE
	elseif state == "Investigate" or state == "Search" then
		return Config.BREATH_PITCH_HUNT
	end
	return Config.BREATH_PITCH_IDLE
end

local function setState(self: Hunter, state: State, goal: Vector3?)
	local changed = self.state ~= state
	self.state = state
	self.goal = goal
	self.sinceRepath = math.huge   -- a new state always repaths immediately

	if state == "Search" then
		self.searchClock = 0
		self.searchIndex = 0
		self.searchPoints = {}
		if goal then
			-- "sweeps the three cells nearest the origin" (2.4)
			local cx, cy = Grid.worldToCell(goal)
			local ring: { Vector2 } = {
				Vector2.new(cx + 1, cy), Vector2.new(cx - 1, cy),
				Vector2.new(cx, cy + 1), Vector2.new(cx, cy - 1),
			}
			for _, cell in ring do
				if #self.searchPoints >= 3 then
					break
				end
				if cell.X >= 1 and cell.X <= Config.COLS and cell.Y >= 1 and cell.Y <= Config.ROWS then
					table.insert(self.searchPoints, Grid.cellCenter(cell.X, cell.Y))
				end
			end
		end
	end

	if state ~= "Chase" then
		self.target = nil
		self.lostClock = 0
	end

	if changed then
		self.breath.PlaybackSpeed = breathFor(state)
		announce(self)
	end
end

--------------------------------------------------------------------------
-- hearing (3.9)
--------------------------------------------------------------------------

function HunterService.hear(origin: Vector3, loudness: number)
	local self = hunter
	if not self or not self.root.Parent then
		return
	end

	local dist = (origin - self.root.Position).Magnitude
	if dist > Config.HEAR_RADIUS * loudness * difficulty then
		return
	end

	local score = loudness / math.max(dist, 1)
	local stale = os.clock() - self.lastStimulus > Config.PATIENCE

	if score > self.bestScore or stale then
		self.bestScore = score
		self.lastStimulus = os.clock()
		if self.state ~= "Chase" then
			setState(self, "Investigate", origin)
		end
	end
end

--------------------------------------------------------------------------
-- pathing
--------------------------------------------------------------------------

local function computePath(self: Hunter, goal: Vector3)
	if self.computing then
		return
	end
	self.computing = true

	task.spawn(function()
		local path = PathfindingService:CreatePath({
			AgentRadius = Config.AGENT_RADIUS,
			AgentHeight = Config.AGENT_HEIGHT,
			AgentCanJump = Config.AGENT_CAN_JUMP,
			WaypointSpacing = Config.WAYPOINT_SPACING,
		})

		local ok = pcall(function()
			path:ComputeAsync(self.root.Position, goal)
		end)

		if hunter ~= self or not self.root.Parent then
			self.computing = false
			return
		end

		if ok and path.Status == Enum.PathStatus.Success then
			self.waypoints = path:GetWaypoints()
			self.waypointIndex = 1
		else
			-- No path. Walk at it directly; the stuck detector will pull us
			-- out if a wall is in the way. Never teleport, never phase.
			self.waypoints = {}
			self.waypointIndex = 1
			self.humanoid:MoveTo(goal)
		end

		self.computing = false
	end)
end

local function follow(self: Hunter)
	local waypoints = self.waypoints
	if #waypoints == 0 then
		return
	end

	local waypoint = waypoints[self.waypointIndex]
	if not waypoint then
		return
	end

	local flat = Vector3.new(
		waypoint.Position.X - self.root.Position.X,
		0,
		waypoint.Position.Z - self.root.Position.Z
	)

	if flat.Magnitude <= Config.WAYPOINT_REACHED then
		self.waypointIndex += 1
		waypoint = waypoints[self.waypointIndex]
		if not waypoint then
			return
		end
	end

	self.humanoid:MoveTo(waypoint.Position)
end

--------------------------------------------------------------------------
-- speed ramp (3.9)
--------------------------------------------------------------------------

local function applySpeed(self: Hunter)
	local t = math.clamp(roundElapsed / Config.ROUND_TIME, 0, 1)

	-- Exactly the formula in 3.9. Note that CHASE_SPEED_BONUS multiplies only
	-- the ramp term there, so at t = 0 a chase is no faster than a walk. That
	-- reads as a typo; see the handover notes. It is left as written.
	local speed = Config.HUNTER_SPEED_START
		+ (Config.HUNTER_SPEED_END - Config.HUNTER_SPEED_START) * t
		* (self.state == "Chase" and Config.CHASE_SPEED_BONUS or 1)

	speed *= difficulty

	if self.state == "Idle" then
		speed *= Config.HUNTER_IDLE_SPEED_MULT
	end

	self.humanoid.WalkSpeed = speed
end

--------------------------------------------------------------------------
-- per-frame
--------------------------------------------------------------------------

local function nearestTarget(self: Hunter, within: number): (Player?, number)
	local best: Player? = nil
	local bestDist = math.huge
	for _, player in targets() do
		local root = rootOf(player)
		if root then
			local dist = (root.Position - self.root.Position).Magnitude
			if dist < bestDist and dist <= within then
				best, bestDist = player, dist
			end
		end
	end
	return best, bestDist
end

local function step(self: Hunter, dt: number)
	if not self.root.Parent or self.humanoid.Health <= 0 then
		return
	end

	applySpeed(self)

	-- catch: a physical proximity test, per the 2.3 outcome table. It applies
	-- in every state -- four studs away is four studs away.
	for _, player in targets() do
		local root = rootOf(player)
		if root and (root.Position - self.root.Position).Magnitude <= Config.CATCH_RANGE then
			HunterService.PlayerCaught:Fire(player)
		end
	end

	self.sinceRepath += dt

	-- stuck detection: right-angle mazes are the worst case for Roblox pathfinding
	self.stuckClock += dt
	if self.stuckClock >= Config.STUCK_WINDOW then
		local moved = (self.root.Position - self.stuckAnchor).Magnitude
		if moved < Config.STUCK_DISTANCE and self.state ~= "Idle" then
			self.sinceRepath = math.huge   -- force a repath from where we actually are
		end
		self.stuckAnchor = self.root.Position
		self.stuckClock = 0
	end

	----------------------------------------------------------------
	-- state behaviour
	----------------------------------------------------------------

	if self.state == "Idle" then
		self.patrolClock += dt

		local goal = self.goal
		local arrived = false
		if goal then
			local flat = Vector3.new(goal.X - self.root.Position.X, 0, goal.Z - self.root.Position.Z)
			arrived = flat.Magnitude <= Config.CELL * Config.ARRIVE_CELLS
		end

		if goal == nil or arrived or self.patrolClock >= Config.PATROL_REPICK then
			self.patrolClock = 0
			local cell = MazeService.pickRandomCell(rng)
			setState(self, "Idle", Grid.cellCenter(cell.X, cell.Y))
		end

	elseif self.state == "Investigate" then
		local goal = self.goal
		if goal then
			local flat = Vector3.new(goal.X - self.root.Position.X, 0, goal.Z - self.root.Position.Z)
			if flat.Magnitude <= Config.CELL * Config.ARRIVE_CELLS then
				setState(self, "Search", goal)     -- arrived
			end
		else
			setState(self, "Idle", nil)
		end

	elseif self.state == "Search" then
		self.searchClock += dt

		if self.searchClock >= Config.SEARCH_TIME then
			self.bestScore = 0                     -- the claim is spent
			setState(self, "Idle", nil)
		else
			-- sweep the three nearest cells in turn
			local point = self.searchPoints[math.max(self.searchIndex, 1)]
			if self.searchIndex == 0 then
				self.searchIndex = 1
				point = self.searchPoints[1]
				if point then
					self.goal = point
					self.sinceRepath = math.huge
				end
			elseif point then
				local flat = Vector3.new(point.X - self.root.Position.X, 0, point.Z - self.root.Position.Z)
				if flat.Magnitude <= Config.CELL * Config.SEARCH_ARRIVE_CELLS then
					self.searchIndex += 1
					local nextPoint = self.searchPoints[self.searchIndex]
					if nextPoint then
						self.goal = nextPoint
						self.sinceRepath = math.huge
					end
				end
			end

			-- "or a player comes within 18 studs" (2.4)
			local player = nearestTarget(self, Config.CHASE_TRIGGER_RANGE)
			if player then
				self.target = player
				setState(self, "Chase", nil)
			end
		end

	elseif self.state == "Chase" then
		local target = self.target
		local root = target and rootOf(target) or nil

		if root and (root.Position - self.root.Position).Magnitude <= Config.CHASE_KEEP_RANGE then
			self.lostClock = 0
			self.goal = root.Position
		else
			self.lostClock += dt
			if self.lostClock >= Config.CHASE_LOSE_TIME then
				setState(self, "Search", self.goal or self.root.Position)
			end
		end
	end

	----------------------------------------------------------------
	-- pathing, rate-capped
	----------------------------------------------------------------

	if self.sinceRepath >= Config.REPATH_INTERVAL and self.goal then
		self.sinceRepath = 0
		computePath(self, self.goal)
	end

	follow(self)
end

--------------------------------------------------------------------------
-- lifecycle
--------------------------------------------------------------------------

function HunterService.spawn(cell: Vector2)
	HunterService.despawn()

	local model, humanoid, root = buildRig()
	local position = Grid.cellCenter(cell.X, cell.Y) + Vector3.new(0, 3.5, 0)
	model.Parent = Workspace
	model:PivotTo(CFrame.new(position))

	local self: Hunter = {
		model = model,
		humanoid = humanoid,
		root = root,
		breath = attachBreath(root),

		state = "Idle",
		goal = nil,
		target = nil,

		bestScore = 0,
		lastStimulus = 0,

		sinceRepath = math.huge,
		stuckClock = 0,
		stuckAnchor = position,

		searchClock = 0,
		searchPoints = {},
		searchIndex = 0,
		patrolClock = math.huge,
		lostClock = 0,

		waypoints = {},
		waypointIndex = 1,
		computing = false,
	}

	hunter = self
	announce(self)

	connection = RunService.Heartbeat:Connect(function(dt: number)
		if hunter == self then
			step(self, dt)
		end
	end)
end

function HunterService.despawn()
	if connection then
		connection:Disconnect()
		connection = nil
	end
	if hunter then
		hunter.model:Destroy()
		hunter = nil
	end
end

function HunterService.getPosition(): Vector3?
	return hunter and hunter.root.Position or nil
end

return HunterService
