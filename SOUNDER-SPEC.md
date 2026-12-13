# SOUNDER — Roblox Game Concept & Build Spec

> Every ping shows you the way out. Every ping tells it where you are.

| | |
|---|---|
| **Genre** | Co-op horror / procedural maze |
| **Players** | 1–8, drop-in |
| **Round length** | 5 minutes + 20s intermission |
| **Stack** | Luau + Rojo. No plugins, no marketplace assets. |
| **Art budget** | Zero models — parts, one humanoid rig, code-built UI |
| **Scope** | ~14 modules, 6 milestones |

---

# PART 1 — THE FIVE CONCEPTS

Five were written, one was picked. The other four are here with their real cut
reasons, because some of those cuts are taste rather than merit — if you'd
rather build a different one, the reasoning is visible.

### 1. Sounder — **PICKED** — co-op horror
A pitch-black procedural maze. You have no torch — only an echo ping that
sweeps outward, lights whatever it touches, and fades. The thing in the maze
navigates by exactly the same pings.

**Why picked:** The tension is entirely self-inflicted, which is rare and
memorable. It is also almost pure systems work — generation, reveal, AI, round
flow — so it needs no modelling, no textures and no bought assets to feel
finished. That makes it the concept an AI coding agent can actually take from
zero to shippable.

### 2. Ghostline — cut — speedrun platformer
A procedurally assembled obby where your personal best runs beside you as a
translucent ghost, and the server record runs as a second one. Recorder,
replayer, chunk library, split timer, ghost interpolation.

**Cut because:** the fun scales with how good the hand-built course chunks are.
That's level-design labour, not code, and it's the part an agent can't do for you.

### 3. Deflect — cut — reflex PvP
One ball, eight players, a timed parry window that shrinks every exchange.
Miss and you're out. Rounds last ninety seconds.

**Cut because:** well served already (Blade Ball et al.), and it lives or dies
on netcode feel — latency compensation on a parry window is the hardest thing
here to get right without playtesting against real players on real pings.

### 4. Salvage Co. — cut — physics co-op
Four players haul physics cargo out of a flooding wreck before the water
reaches the deck. No combat — the whole game is shouting about who's carrying
the other end.

**Cut because:** network ownership of shared physics objects is the single most
bug-prone corner of Roblox. Two players gripping one crate is a research project.

### 5. Bloom — cut — idle tycoon
Plots, growth timers, rare mutations, a shop, prestige, DataStore saves. The
most commercially proven shape on the platform and the easiest of the five to
build correctly.

**Cut because:** safe isn't the reason to ask for a game concept. Worth keeping
in the drawer as the follow-up that actually earns Robux.

---

# PART 2 — SOUNDER GAME DESIGN

## 2.1 The round

Up to eight players spawn together in a freshly generated maze with no light of
any kind. There is one exit, and its location is different every round.

Pressing **E** emits a ping. A wavefront travels outward at 90 studs/second;
every wall it passes flares and then fades back to black over ~1.6 seconds. You
get a snapshot of the geometry around you, brightest at the centre and dimmest
at the edge.

The hunter hears that ping from up to 140 studs away — deliberately further
than you can see — and walks to the point it came from. Crucially it goes to
**where the ping started**, not where you are now. A ping is therefore also a
decoy, if you're willing to move immediately after throwing one.

Sprinting makes noise you didn't choose: a 25-stud stimulus every 0.6 seconds
with no light attached. Walking is silent and blind.

## 2.2 The co-op hook (the thing that makes it a game and not a tech demo)

Escaping doesn't end your round. Players who reach the exit **bank their
remaining ping charges** and can spend them to ping *into* the maze on behalf
of the people still inside — lighting a corridor they can see but the pinger
can't.

- It costs the trapped player nothing.
- It gives escaped players something to do besides watch a black screen.
- It creates the good argument: *whose ping just brought it down that hallway.*

Cap the bank at 3 charges so it stays a resource, not a floodlight.

## 2.3 Win / lose

| Outcome | Condition |
|---|---|
| Escape | Reach the exit part. Player is moved to the lobby platform, keeps banked charges. |
| Caught | Hunter within `CATCH_RANGE` (4 studs). Player becomes a spectator with a free camera locked to escaped players. |
| Round end | All players escaped or caught, **or** the 5-minute clock expires. Anyone still inside at expiry is scored as caught. |

## 2.4 The hunter — four states, no cheating

It has no line-of-sight advantage, no aimbot, and no knowledge of player
positions except through stimuli. It is slower than a sprinting player at the
start of the round and faster than one by minute four.

| State | Behaviour | Leaves when |
|---|---|---|
| **Idle** | Patrols between random cells at half speed, breathing audibly | Any stimulus lands inside hearing radius |
| **Investigate** | Paths directly to the stimulus origin at full speed | Arrives, or a louder stimulus outbids the current one |
| **Search** | Sweeps the three cells nearest the origin for 8s | Timer expires → Idle, or a player comes within 18 studs |
| **Chase** | Tracks the player directly, +15% speed, audio cue on all clients | Loses the player for 4s, or catches them |

**The breathing sound is not decoration — it is the counterplay.** Being able
to locate the hunter by ear is the only information the player gets for free.
Ship it in the same milestone as the AI, not later.

## 2.5 The maze

Recursive-backtracker on a 21×21 grid of 16-stud cells, seeded per round so the
server and every client derive the identical layout from one number.

The exit goes in the cell with the greatest **breadth-first distance** from
spawn, which guarantees the round is a journey rather than a lucky first turn.

Then **braid it**: reopen roughly 12% of dead ends.

> A perfect maze has exactly one path between any two points, which makes the
> hunter unloseable and the game hopeless. Loops are what let a player break
> pursuit. This one line of code is the difference between tense and unfair.

---

# PART 3 — TECHNICAL SPEC

**Ownership rule:** the server owns truth — maze, cooldowns, hunter, scoring.
Clients own the reveal, because tweening a few hundred parts is a rendering job
and has no business crossing the network. The server broadcasts *that a ping
happened at a point*; every client renders it independently.

## 3.1 Project layout (Rojo)

```
src/
  ReplicatedStorage/
    Config.luau           -- every tunable, one table, no magic numbers elsewhere
    Remotes.luau          -- creates/returns the remote instances
    MazeGen.luau          -- pure + deterministic from a seed; runs on both sides
    Grid.luau             -- cell <-> world coords, and the wall bucket lookup
    Signal.luau           -- tiny event class (or use a known-good one)
  ServerScriptService/
    init.server.luau      -- boots the services in order
    RoundService.luau     -- state machine: Intermission/Generating/Playing/Ending
    MazeService.luau      -- builds parts from MazeGen, places spawn and exit
    PingService.luau      -- validates cooldown, stamps origin, broadcasts, feeds hunter
    HunterService.luau    -- stimulus queue, state machine, PathfindingService
    ScoreService.luau     -- escapes, survival time, assists
    DataService.luau      -- DataStore with retry + session lock
  StarterPlayer/StarterPlayerScripts/
    init.client.luau
    LightingSetup.luau    -- the six properties that make it actually black
    RevealController.luau -- the wavefront tweens
    InputController.luau  -- ping key, sprint, mobile button
    AudioController.luau  -- ping sound, hunter breathing, proximity heartbeat
    HudController.luau    -- cooldown ring, round clock, escaped list (built in code)
```

## 3.2 Module responsibilities

| Module | Owns | Key API |
|---|---|---|
| `Config` | All numbers | frozen table |
| `MazeGen` | Grid topology only, no Instances | `generate(seed, cols, rows) -> Grid`, `farthestFrom(grid, start) -> Vector2` |
| `Grid` | Coordinate maths + spatial buckets | `cellToWorld`, `worldToCell`, `register(part)`, `wallsWithin(origin, radius)` |
| `MazeService` | Turning a Grid into parts; spawn/exit placement | `build(seed)`, `clear()` |
| `RoundService` | The clock and the state machine | `getState()`, `.StateChanged` |
| `PingService` | Cooldown authority, stimulus dispatch | `request(player)`, `emitNoise(pos, loudness)` |
| `HunterService` | One hunter instance, its states and pathing | `spawn(cell)`, `hear(origin, loudness)`, `despawn()` |
| `RevealController` | Client-side wall tweens | `play(origin, hue)` |
| `HudController` | All UI, created in code — no `.rbxm` | `setClock`, `setCooldown`, `addEscaped` |

## 3.3 Remote contract

| Remote | Type | Direction | Payload | Notes |
|---|---|---|---|---|
| `PingRequested` | RemoteEvent | client → server | *(none)* | Server owns the cooldown. The client's copy is cosmetic only — never trust it. |
| `PingEmitted` | RemoteEvent | server → all | `origin: Vector3`, `hue: number`, `kind: "echo" \| "noise"` | Each client renders it locally. `"noise"` renders no light. |
| `RoundChanged` | RemoteEvent | server → all | `state: string`, `endsAt: number`, `seed: number` | Send an **absolute** time from `workspace:GetServerTimeNow()`, never a counting-down number. |
| `PlayerEscaped` | RemoteEvent | server → all | `userId: number`, `secondsLeft: number`, `bankedCharges: number` | Drives the HUD list and the assist budget. |
| `AssistPing` | RemoteEvent | client → server | `cell: Vector2` | Escaped players only; server re-checks both that and the bank. |
| `HunterStateChanged` | RemoteEvent | server → all | `state: string`, `position: Vector3` | Audio only. Do **not** send this to a client that could render it as a marker. |

## 3.4 Config.luau — paste-ready

```lua
--!strict
-- ReplicatedStorage/Config.luau
return table.freeze({
	-- ping
	PING_COOLDOWN          = 2.5,   -- seconds; long enough that a ping is a decision
	PING_RADIUS            = 60,    -- studs; about four cells of sight
	WAVE_SPEED             = 90,    -- studs/sec; edge reached in ~0.7s
	FADE_TIME              = 1.6,   -- seconds; how long the snapshot lasts
	LIT                    = Color3.fromRGB(224, 160, 60),
	DARK                   = Color3.fromRGB(2, 3, 3),

	-- player noise
	SPRINT_NOISE_RADIUS    = 25,
	SPRINT_NOISE_INTERVAL  = 0.6,
	WALK_SPEED             = 16,
	SPRINT_SPEED           = 24,

	-- hunter
	HEAR_RADIUS            = 140,   -- deliberately > PING_RADIUS: it hears further than you see
	PATIENCE               = 6,     -- seconds one stimulus holds its claim
	REPATH_INTERVAL        = 0.5,   -- hard cap on ComputeAsync frequency
	SEARCH_TIME            = 8,
	CHASE_TRIGGER_RANGE    = 18,
	CHASE_LOSE_TIME        = 4,
	CHASE_SPEED_BONUS      = 1.15,
	HUNTER_SPEED_START     = 11,
	HUNTER_SPEED_END       = 19,    -- ramps linearly across the round
	HUNTER_IDLE_SPEED_MULT = 0.5,
	CATCH_RANGE            = 4,
	STUCK_WINDOW           = 1.0,   -- seconds
	STUCK_DISTANCE         = 2,     -- studs moved in that window before we repath

	-- maze
	COLS                   = 21,
	ROWS                   = 21,
	CELL                   = 16,    -- studs; corridors two characters wide
	WALL_HEIGHT            = 14,
	WALL_THICKNESS         = 2,
	BRAID_RATIO            = 0.12,  -- fraction of dead ends reopened into loops

	-- round
	ROUND_TIME             = 300,
	INTERMISSION           = 20,
	MIN_PLAYERS            = 1,
	ASSIST_CHARGE_CAP      = 3,
})
```

## 3.5 MazeGen.luau — complete implementation

```lua
--!strict
-- ReplicatedStorage/MazeGen.luau
-- Deterministic: one seed produces an identical grid on the server and on
-- every client. Contains NO Instances -- topology only.
local Config = require(script.Parent.Config)

export type Cell = { N: boolean, E: boolean, S: boolean, W: boolean, seen: boolean }
export type Grid = { { Cell } }  -- grid[y][x]

local MazeGen = {}

local DIRS = {
	{ name = "N", dx =  0, dy = -1, opp = "S" },
	{ name = "E", dx =  1, dy =  0, opp = "W" },
	{ name = "S", dx =  0, dy =  1, opp = "N" },
	{ name = "W", dx = -1, dy =  0, opp = "E" },
}

local function inBounds(grid: Grid, x: number, y: number): boolean
	return grid[y] ~= nil and grid[y][x] ~= nil
end

local function key(x: number, y: number): number
	return y * 1000 + x
end

local function newGrid(cols: number, rows: number): Grid
	local grid = {}
	for y = 1, rows do
		grid[y] = {}
		for x = 1, cols do
			grid[y][x] = { N = true, E = true, S = true, W = true, seen = false }
		end
	end
	return grid
end

-- Reopen a fraction of dead ends so the maze has loops.
-- DO NOT SKIP THIS. A perfect maze makes the hunter unloseable.
function MazeGen.braid(grid: Grid, rng: Random, ratio: number)
	local deadEnds = {}
	for y = 1, #grid do
		for x = 1, #grid[y] do
			local walls = 0
			for _, d in DIRS do
				if grid[y][x][d.name] then walls += 1 end
			end
			if walls == 3 then table.insert(deadEnds, Vector2.new(x, y)) end
		end
	end

	for _, cell in deadEnds do
		if rng:NextNumber() <= ratio then
			local options = {}
			for _, d in DIRS do
				local nx, ny = cell.X + d.dx, cell.Y + d.dy
				if grid[cell.Y][cell.X][d.name] and inBounds(grid, nx, ny) then
					table.insert(options, d)
				end
			end
			if #options > 0 then
				local d = options[rng:NextInteger(1, #options)]
				grid[cell.Y][cell.X][d.name] = false
				grid[cell.Y + d.dy][cell.X + d.dx][d.opp] = false
			end
		end
	end
end

-- Breadth-first search. Returns the cell furthest from `start` -- that's the exit.
function MazeGen.farthestFrom(grid: Grid, start: Vector2): (Vector2, number)
	local dist = { [key(start.X, start.Y)] = 0 }
	local queue = { start }
	local head = 1
	local best, bestD = start, 0

	while head <= #queue do
		local at = queue[head]; head += 1
		local d0 = dist[key(at.X, at.Y)]
		for _, d in DIRS do
			if not grid[at.Y][at.X][d.name] then           -- wall is open
				local nx, ny = at.X + d.dx, at.Y + d.dy
				if inBounds(grid, nx, ny) and dist[key(nx, ny)] == nil then
					dist[key(nx, ny)] = d0 + 1
					if d0 + 1 > bestD then
						bestD, best = d0 + 1, Vector2.new(nx, ny)
					end
					table.insert(queue, Vector2.new(nx, ny))
				end
			end
		end
	end
	return best, bestD
end

function MazeGen.generate(seed: number, cols: number, rows: number): (Grid, Vector2)
	local rng = Random.new(seed)
	local grid = newGrid(cols, rows)
	local stack = { Vector2.new(1, 1) }
	grid[1][1].seen = true

	while #stack > 0 do
		local at = stack[#stack]
		local open = {}
		for _, d in DIRS do
			local nx, ny = at.X + d.dx, at.Y + d.dy
			if inBounds(grid, nx, ny) and not grid[ny][nx].seen then
				table.insert(open, d)
			end
		end

		if #open == 0 then
			table.remove(stack)
		else
			local d = open[rng:NextInteger(1, #open)]
			local nx, ny = at.X + d.dx, at.Y + d.dy
			grid[at.Y][at.X][d.name] = false
			grid[ny][nx][d.opp] = false
			grid[ny][nx].seen = true
			table.insert(stack, Vector2.new(nx, ny))
		end
	end

	MazeGen.braid(grid, rng, Config.BRAID_RATIO)
	local exit = MazeGen.farthestFrom(grid, Vector2.new(1, 1))
	return grid, exit
end

return MazeGen
```

## 3.6 Grid.luau — spatial buckets

`wallsWithin` **must** be a bucket lookup over the cell grid, not a loop over
every part in the Workspace. The maze is a grid; use it.

```lua
--!strict
-- ReplicatedStorage/Grid.luau
local Config = require(script.Parent.Config)

local Grid = {}
local buckets: { [number]: { BasePart } } = {}

local function key(x: number, y: number): number
	return y * 1000 + x
end

function Grid.cellToWorld(x: number, y: number): Vector3
	return Vector3.new((x - 1) * Config.CELL, 0, (y - 1) * Config.CELL)
end

function Grid.worldToCell(p: Vector3): (number, number)
	return math.floor(p.X / Config.CELL) + 1, math.floor(p.Z / Config.CELL) + 1
end

function Grid.clear()
	table.clear(buckets)
end

function Grid.register(part: BasePart)
	local cx, cy = Grid.worldToCell(part.Position)
	local k = key(cx, cy)
	if not buckets[k] then buckets[k] = {} end
	table.insert(buckets[k], part)
end

function Grid.wallsWithin(origin: Vector3, radius: number): { BasePart }
	local out = {}
	local cx, cy = Grid.worldToCell(origin)
	local span = math.ceil(radius / Config.CELL)
	for y = cy - span, cy + span do
		for x = cx - span, cx + span do
			local bucket = buckets[key(x, y)]
			if bucket then
				for _, part in bucket do
					if (part.Position - origin).Magnitude <= radius then
						table.insert(out, part)
					end
				end
			end
		end
	end
	return out
end

return Grid
```

## 3.7 LightingSetup.luau — real darkness

Setting `ClockTime` to midnight gets you dim blue, not black. All of these are
required:

```lua
-- StarterPlayerScripts/LightingSetup.luau
local Lighting = game:GetService("Lighting")

Lighting.Ambient                  = Color3.new(0, 0, 0)
Lighting.OutdoorAmbient           = Color3.new(0, 0, 0)
Lighting.Brightness               = 0
Lighting.EnvironmentDiffuseScale  = 0
Lighting.EnvironmentSpecularScale = 0
Lighting.GlobalShadows            = false
Lighting.ClockTime                = 0
Lighting.FogColor                 = Color3.new(0, 0, 0)
Lighting.FogEnd                   = 140          -- hides the far reveal edge cheaply

-- A Sky will still light the scene. Remove it.
for _, child in Lighting:GetChildren() do
	if child:IsA("Sky") then child:Destroy() end
end
```

## 3.8 RevealController.luau — the wavefront

Walls are **Neon** parts with a near-black `Color`. Neon is self-illuminated, so
it is visible in a scene with zero light sources and invisible when its colour
is near black. Raising the colour *is* the reveal.

> **Do not use `Highlight` instances.** The engine renders only about 31 of
> them; the obvious approach silently stops working partway through the maze.

```lua
--!strict
-- StarterPlayerScripts/RevealController.luau
local TweenService = game:GetService("TweenService")
local Config = require(ReplicatedStorage.Config)
local Grid   = require(ReplicatedStorage.Grid)

local FADE = TweenInfo.new(Config.FADE_TIME, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)

local Reveal = {}

function Reveal.play(origin: Vector3, hue: Color3?)
	local lit = hue or Config.LIT
	for _, wall in Grid.wallsWithin(origin, Config.PING_RADIUS) do
		local dist = (wall.Position - origin).Magnitude
		local strength = 1 - (dist / Config.PING_RADIUS) ^ 0.7   -- brightest at the centre
		task.delay(dist / Config.WAVE_SPEED, function()          -- <-- the sweep
			if not wall.Parent then return end
			wall.Color = Config.DARK:Lerp(lit, strength)
			TweenService:Create(wall, FADE, { Color = Config.DARK }):Play()
		end)
	end
end

return Reveal
```

Wall parts are created once, in `MazeService`, with:
`Material = Enum.Material.Neon`, `Color = Config.DARK`, `Anchored = true`,
`CastShadow = false`, `CanQuery = false` (they never need raycasts).

## 3.9 HunterService.luau — the hearing model

Pings are **stimuli that compete**, not triggers that fire. The loudest recent
one wins, so a footstep can't yank the hunter off a loud lead.

```lua
--!strict
-- ServerScriptService/HunterService.luau (excerpt)
function Hunter:hear(origin: Vector3, loudness: number)
	local dist = (origin - self.root.Position).Magnitude
	if dist > Config.HEAR_RADIUS * loudness then return end

	local score = loudness / math.max(dist, 1)
	local stale = os.clock() - self.lastStimulus > Config.PATIENCE

	if score > self.bestScore or stale then
		self.bestScore    = score
		self.lastStimulus = os.clock()
		self:setState("Investigate", origin)
	end
end

-- Repathing is rate-limited and also triggered by the stuck detector.
function Hunter:step(dt: number)
	self.sinceRepath += dt

	-- stuck detection: right-angle mazes are the worst case for Roblox pathfinding
	self.stuckClock += dt
	if self.stuckClock >= Config.STUCK_WINDOW then
		local moved = (self.root.Position - self.stuckAnchor).Magnitude
		if moved < Config.STUCK_DISTANCE and self.state ~= "Idle" then
			self.sinceRepath = math.huge   -- force a repath from where we actually are
		end
		self.stuckAnchor = self.root.Position
		self.stuckClock  = 0
	end

	if self.sinceRepath >= Config.REPATH_INTERVAL and self.goal then
		self.sinceRepath = 0
		self:computePath(self.goal)        -- PathfindingService:CreatePath():ComputeAsync()
	end
end
```

Speed ramp, evaluated once a second from `RoundService`:

```lua
local t = elapsed / Config.ROUND_TIME     -- 0 -> 1
humanoid.WalkSpeed = Config.HUNTER_SPEED_START
	+ (Config.HUNTER_SPEED_END - Config.HUNTER_SPEED_START) * t
	* (self.state == "Chase" and Config.CHASE_SPEED_BONUS or 1)
```

## 3.10 PingService.luau — server-side cooldown

```lua
function PingService.request(player: Player)
	local last = cooldowns[player] or 0
	if os.clock() - last < Config.PING_COOLDOWN then return end   -- silent reject
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not root then return end

	cooldowns[player] = os.clock()
	local origin = root.Position

	Remotes.PingEmitted:FireAllClients(origin, hueFor(player), "echo")
	HunterService.hear(origin, 1.0)
end
```

Sprint noise calls the same path with `loudness = Config.SPRINT_NOISE_RADIUS /
Config.HEAR_RADIUS` and `kind = "noise"` (rendered by nobody, heard by the hunter).

---

# PART 4 — BUILD ORDER

Each milestone is playable on its own. This game is entirely about feel, and
the feel of the ping has to be right before anything is built on top of it.
**Hand these to Claude Code one at a time, not all at once.**

### 01 — One dark room, one ping
No maze, no hunter, no rounds. A hand-placed box room, Lighting turned all the
way off, Neon walls, and the reveal sweep on a keypress. Tune `WAVE_SPEED` and
`FADE_TIME` here and nowhere else.
**Done when:** pressing E feels good enough that you press it again without a reason to.

### 02 — Maze generation and the exit
`MazeGen`, `Grid`, `MazeService`. A chat command that regenerates from a new
seed. Exit marked with the one non-black object in the game.
**Done when:** you can regenerate ten times and walk out of all ten, and the braid ratio visibly produces loops.

### 03 — Round loop and HUD
`RoundService` state machine, spawns, the clock, the cooldown ring, escaped
list. Still no hunter — this milestone is the shell.
**Done when:** the game plays a full five-minute round solo, ends, and starts a new one cleanly with a fresh seed.

### 04 — The hunter
Stimulus queue, four states, `PathfindingService` with the stuck detector.
Ship the breathing sound in this milestone, not later.
**Done when:** you can ping from one corner, run to another, and watch it commit to the wrong place.

### 05 — Co-op layer
Multiple players, per-player ping hues, spectating after a catch, and the
assist ping from outside. Audio pass: occlusion, heartbeat within 40 studs.
**Done when:** two people in one round argue about whose ping brought it over.

### 06 — Persistence and escalation
`DataService` with retries, escape streaks, per-round difficulty scaling driven
by how many players escaped last round, leaderstats.
**Done when:** stats survive a server restart, and round eight is meaningfully harder than round one.

---

# PART 5 — WHERE THIS BREAKS

Roblox-specific traps that cost an afternoon each if discovered late.

**Darkness is six properties, not one.** `ClockTime` at midnight gives you dim
blue. You need `Ambient` and `OutdoorAmbient` at `(0,0,0)`, `Brightness` 0,
`EnvironmentDiffuseScale` and `EnvironmentSpecularScale` at 0, `GlobalShadows`
off, and no `Sky` in Lighting. Check all six before concluding the reveal is broken.

**Highlight instances cap out around 31.** The obvious way to light up walls
silently stops working past roughly thirty of them. Hence Neon parts with a
tweened `Color` — unlimited, cheap, and correct in a scene with no lights.

**A client can turn the lights on.** Lighting is client-side; an exploiter can
raise `Brightness` and see the whole maze. There is no clean fix. Mitigate with
`StreamingEnabled` and a tight radius so distant geometry isn't on their
machine, accept that this is PvE where the stakes are low, and never build a
monetised competitive mode on top of the darkness.

**PathfindingService is not free.** Recompute on a new stimulus or a
stuck-detection, capped at twice a second. Calling `ComputeAsync` every frame
will stall the server with one hunter and eight players.

**Humanoids wedge on 90° corners.** A right-angled maze is the worst case for
Roblox pathfinding. Track root position over a one-second window; if it moved
under two studs while in Investigate or Chase, repath from the current position.

**DataStores are off by default in Studio.** Enable API services in Game
Settings, wrap every call in `pcall` with exponential backoff, and write on
`PlayerRemoving` **and** `game:BindToClose` — otherwise a server shutdown eats
the last round of everyone still in it.

**Don't send timers as countdowns.** `RoundChanged` carries an absolute
`endsAt` from `workspace:GetServerTimeNow()`. A client that joins mid-round or
hitches for a second stays in sync for free.

**Neon at near-black still writes to the bloom buffer.** If the walls glow
faintly when they should be invisible, drop `DARK` toward `Color3.fromRGB(0,0,0)`
and lower the `BloomEffect` intensity rather than adding a ColorCorrection hack.

---

# PART 6 — KICKOFF PROMPT FOR CLAUDE CODE

Paste this to start. It scopes the agent to milestone 1 only.

```
Build milestone 1 of the Roblox game described in SOUNDER-SPEC.md (in this repo).

Scope: ONLY milestone 1 — "One dark room, one ping". Do not build the maze
generator, the hunter, the round loop, or any UI beyond a cooldown indicator.

Deliver:
1. A Rojo project (default.project.json) targeting Roblox Studio, with the
   folder layout from section 3.1 — but only create the modules milestone 1
   needs: Config, Remotes, Grid, LightingSetup, RevealController, InputController,
   and a minimal server script.
2. Config.luau exactly as written in section 3.4.
3. LightingSetup.luau exactly as written in section 3.7 — all six properties.
4. A hand-built test room: a 5x5 grid of Neon wall parts on Config.CELL spacing,
   built in code by a server script at startup, each one registered with Grid.
5. The ping: E on desktop, a screen button on mobile. Client asks the server,
   the server enforces PING_COOLDOWN and broadcasts PingEmitted, every client
   runs RevealController.play. The sweep delay must be distance / WAVE_SPEED
   and the brightness falloff must match section 3.8.

Constraints:
- Luau with --!strict at the top of every module.
- No marketplace assets, no plugins, no external models.
- Every number comes from Config. If you need a number that isn't there, add it
  to Config rather than inlining it.
- Grid.wallsWithin must be the bucket lookup from section 3.6, not a Workspace scan.
- Do not use Highlight instances anywhere.

When it runs: tell me exactly what to do in Studio to test it, and list any
number in Config you think is wrong after building it.
```

---

*Concept and build spec for Sounder. Sections 3.5–3.7 are paste-ready; the rest
is intentionally specified rather than written, so the agent makes the small
decisions and you review them.*
