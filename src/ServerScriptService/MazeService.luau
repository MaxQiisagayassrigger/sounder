--!strict
-- ServerScriptService/MazeService.luau
--
-- Turns a MazeGen.Grid into parts, and places the spawn, the exit and the
-- lobby. The topology is MazeGen's; the Instances are entirely this module's.
--
-- Wall parts per section 3.8: Neon, Config.DARK, Anchored, CastShadow = false,
-- CanQuery = false. They stay CanCollide = true -- PathfindingService builds
-- its navmesh from collision geometry, so a non-colliding wall is a wall the
-- hunter walks through.
--
-- Only the N and W wall of each cell is built, plus the S wall of the last row
-- and the E wall of the last column. Every other face is some other cell's N
-- or W, and building both would double the part count for no visible gain.

local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Config)
local Grid = require(ReplicatedStorage.Grid)
local MazeGen = require(ReplicatedStorage.MazeGen)

local MAZE_FOLDER = "Maze"

export type Build = {
	seed: number,
	style: MazeGen.Style,
	grid: MazeGen.Grid,
	spawnCell: Vector2,
	exitCell: Vector2,
	exitDistance: number,
}

local MazeService = {}

local current: Build? = nil
local folder: Folder? = nil
local exitPart: BasePart? = nil
local lobbyPart: BasePart? = nil

--------------------------------------------------------------------------
-- part factory
--------------------------------------------------------------------------

local function newWall(name: string, size: Vector3, position: Vector3, parent: Instance): BasePart
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.Position = position
	part.Anchored = true
	part.CanCollide = true
	part.CanQuery = false          -- walls never need raycasts
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.Neon
	part.Color = Config.DARK
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part:SetAttribute("Reveal", true)   -- the client buckets these and only these
	part.Parent = parent
	return part
end

--------------------------------------------------------------------------
-- lobby
--------------------------------------------------------------------------

-- The lobby is built once and outlives every maze, so escaped players are not
-- standing on a part that clear() is about to destroy.
local function ensureLobby(): BasePart
	if lobbyPart and lobbyPart.Parent then
		return lobbyPart
	end

	local mazeMiddle = Grid.cellCenter(math.floor(Config.COLS / 2), math.floor(Config.ROWS / 2))

	local part = Instance.new("Part")
	part.Name = "LobbyPlatform"
	part.Size = Vector3.new(Config.LOBBY_SIZE, 2, Config.LOBBY_SIZE)
	part.Position = Vector3.new(mazeMiddle.X, Config.LOBBY_Y, mazeMiddle.Z)
	part.Anchored = true
	part.CanCollide = true
	part.CanQuery = true
	part.CastShadow = false
	part.Material = Enum.Material.Neon
	part.Color = Config.LOBBY_COLOR
	part.TopSurface = Enum.SurfaceType.Smooth
	part.Parent = Workspace

	lobbyPart = part
	return part
end

function MazeService.getLobbyPosition(): Vector3
	local part = ensureLobby()
	return part.Position + Vector3.new(0, 4, 0)
end

--------------------------------------------------------------------------
-- build / clear
--------------------------------------------------------------------------

function MazeService.clear()
	if folder then
		folder:Destroy()
		folder = nil
	end
	exitPart = nil
	current = nil
	Grid.clear()
end

function MazeService.build(seed: number): Build
	MazeService.clear()

	-- The style is picked here, per round, but derived from the seed so that
	-- clients re-deriving the grid from RoundChanged's seed (HUD map, audio
	-- occlusion) land on the same style with no extra payload. See
	-- MazeGen.styleForSeed.
	local style = MazeGen.styleForSeed(seed)
	local grid, exitCell = MazeGen.generate(seed, Config.COLS, Config.ROWS, style)
	local _, exitDistance = MazeGen.farthestFrom(grid, Config.SPAWN_CELL)

	local root = Instance.new("Folder")
	root.Name = MAZE_FOLDER
	root.Parent = Workspace

	local walls = Instance.new("Folder")
	walls.Name = "Walls"
	walls.Parent = root

	local floors = Instance.new("Folder")
	floors.Name = "Floors"
	floors.Parent = root

	-- The seed rides along on the folder so a client that joins late can
	-- rebuild the same topology without waiting for the next RoundChanged.
	local seedValue = Instance.new("IntValue")
	seedValue.Name = "Seed"
	seedValue.Value = seed
	seedValue.Parent = root

	-- Which style was picked for this seed, next to the seed itself, so it can
	-- be inspected in Studio the same way. Informational only: clients derive
	-- the style from the seed (see styleForSeed), they do not read this.
	local styleValue = Instance.new("StringValue")
	styleValue.Name = "Style"
	styleValue.Value = style
	styleValue.Parent = root

	local half = Config.CELL * 0.5
	local thickness = Config.WALL_THICKNESS
	local height = Config.WALL_HEIGHT

	for y = 1, Config.ROWS do
		for x = 1, Config.COLS do
			local corner = Grid.cellToWorld(x, y)
			local cell = grid[y][x]

			-- floor tile, one per cell, so the reveal shows a space and not
			-- a set of floating lines
			local tile = Instance.new("Part")
			tile.Name = ("Floor_%d_%d"):format(x, y)
			tile.Size = Vector3.new(
				Config.CELL - Config.FLOOR_INSET,
				Config.FLOOR_THICKNESS,
				Config.CELL - Config.FLOOR_INSET
			)
			tile.Position = Vector3.new(
				corner.X + half,
				-Config.FLOOR_THICKNESS * 0.5,
				corner.Z + half
			)
			tile.Anchored = true
			tile.CanCollide = true
			tile.CanTouch = false
			tile.CastShadow = false
			tile.Material = Enum.Material.Neon
			tile.Color = Config.DARK
			tile.TopSurface = Enum.SurfaceType.Smooth
			tile.BottomSurface = Enum.SurfaceType.Smooth
			tile:SetAttribute("Reveal", true)    -- the client buckets these and only these
			tile:SetAttribute("Floor", true)     -- RevealController dims these
			tile.Parent = floors
			Grid.register(tile)

			if cell.N then
				local part = newWall(
					("N_%d_%d"):format(x, y),
					Vector3.new(Config.CELL + thickness, height, thickness),
					Vector3.new(corner.X + half, height * 0.5, corner.Z),
					walls
				)
				Grid.register(part)
			end

			if cell.W then
				local part = newWall(
					("W_%d_%d"):format(x, y),
					Vector3.new(thickness, height, Config.CELL + thickness),
					Vector3.new(corner.X, height * 0.5, corner.Z + half),
					walls
				)
				Grid.register(part)
			end

			if y == Config.ROWS and cell.S then
				local part = newWall(
					("S_%d_%d"):format(x, y),
					Vector3.new(Config.CELL + thickness, height, thickness),
					Vector3.new(corner.X + half, height * 0.5, corner.Z + Config.CELL),
					walls
				)
				Grid.register(part)
			end

			if x == Config.COLS and cell.E then
				local part = newWall(
					("E_%d_%d"):format(x, y),
					Vector3.new(thickness, height, Config.CELL + thickness),
					Vector3.new(corner.X + Config.CELL, height * 0.5, corner.Z + half),
					walls
				)
				Grid.register(part)
			end
		end
	end

	-- The exit: the one non-black object in the game. Deliberately NOT
	-- registered with Grid, so no ping ever dims it back to Config.DARK.
	local exit = Instance.new("Part")
	exit.Name = "Exit"
	exit.Shape = Enum.PartType.Ball
	exit.Size = Vector3.new(Config.EXIT_SIZE, Config.EXIT_SIZE, Config.EXIT_SIZE)
	exit.Position = Grid.cellCenter(exitCell.X, exitCell.Y) + Vector3.new(0, Config.EXIT_HEIGHT * 0.5, 0)
	exit.Anchored = true
	exit.CanCollide = false
	exit.CanQuery = false
	exit.CanTouch = true
	exit.CastShadow = false
	exit.Material = Enum.Material.Neon
	exit.Color = Config.EXIT_COLOR
	exit.Transparency = Config.EXIT_PULSE_MAX
	exit.Parent = root
	exitPart = exit

	TweenService:Create(
		exit,
		TweenInfo.new(
			Config.EXIT_PULSE_TIME,
			Enum.EasingStyle.Sine,
			Enum.EasingDirection.InOut,
			-1,
			true
		),
		{ Transparency = Config.EXIT_PULSE_MIN }
	):Play()

	ensureLobby()
	folder = root

	current = {
		seed = seed,
		style = style,
		grid = grid,
		spawnCell = Config.SPAWN_CELL,
		exitCell = exitCell,
		exitDistance = exitDistance,
	}

	return current :: Build
end

--------------------------------------------------------------------------
-- queries
--------------------------------------------------------------------------

function MazeService.getBuild(): Build?
	return current
end

function MazeService.getGrid(): MazeGen.Grid?
	return current and current.grid or nil
end

function MazeService.getExitPart(): BasePart?
	return exitPart
end

function MazeService.getSpawnPosition(): Vector3
	local cell = current and current.spawnCell or Config.SPAWN_CELL
	return Grid.cellCenter(cell.X, cell.Y) + Vector3.new(0, 4, 0)
end

function MazeService.getExitPosition(): Vector3
	if not current then
		return MazeService.getSpawnPosition()
	end
	return Grid.cellCenter(current.exitCell.X, current.exitCell.Y)
end

-- Any reachable cell. This is what Idle patrols between -- it must be able
-- to wander the whole maze, including past the spawn.
function MazeService.pickRandomCell(rng: Random): Vector2
	local build = current
	if not build then
		return Config.SPAWN_CELL
	end

	local reachable = MazeGen.reachable(build.grid, build.spawnCell)
	local candidates: { Vector2 } = {}
	for y = 1, Config.ROWS do
		for x = 1, Config.COLS do
			if reachable[MazeGen.key(x, y)] then
				table.insert(candidates, Vector2.new(x, y))
			end
		end
	end

	if #candidates == 0 then
		return Config.SPAWN_CELL
	end
	return candidates[rng:NextInteger(1, #candidates)]
end

-- A START cell for the hunter: reachable, and at least HUNTER_SPAWN_MIN_CELLS
-- away from the player spawn, so round one does not open with it on top of
-- you. Falls back to the exit end rather than ever returning the spawn cell.
function MazeService.pickHunterCell(rng: Random): Vector2
	local build = current
	if not build then
		return Config.SPAWN_CELL
	end

	local reachable = MazeGen.reachable(build.grid, build.spawnCell)
	local candidates: { Vector2 } = {}

	for y = 1, Config.ROWS do
		for x = 1, Config.COLS do
			if reachable[MazeGen.key(x, y)] then
				local manhattan = math.abs(x - build.spawnCell.X) + math.abs(y - build.spawnCell.Y)
				if manhattan >= Config.HUNTER_SPAWN_MIN_CELLS then
					table.insert(candidates, Vector2.new(x, y))
				end
			end
		end
	end

	if #candidates == 0 then
		return build.exitCell
	end
	return candidates[rng:NextInteger(1, #candidates)]
end

return MazeService
