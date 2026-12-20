--!strict
-- ReplicatedStorage/MazeGen.luau
-- Deterministic: one seed produces an identical grid on the server and on
-- every client. Contains NO Instances -- topology only.
--
-- Section 3.5 of SOUNDER-SPEC.md, with three deltas:
--   1. `Cell` is typed with a string indexer instead of named fields, because
--      --!strict rejects grid[y][x][d.name] against a sealed field list and
--      both rules cannot hold literally. Field access still reads .N/.E/.S/.W.
--   2. `hasWallBetween` is added for the milestone 5 audio occlusion count.
--   3. A second layout style, "Loops": the same backtracker spanning tree,
--      then a heavy braid plus carved open rooms, instead of the light braid.
--      The style is derived from the seed (styleForSeed), so the existing
--      three-argument generate(seed, cols, rows) calls on the server and on
--      clients (HudController, AudioController) stay in sync with no change
--      to the RoundChanged payload. An explicit style may be passed as the
--      optional fourth argument, mainly for Studio command-bar checks; a
--      caller that does decides to match what its clients derive.
-- The Classic algorithm itself is unchanged.

local Config = require(script.Parent.Config)

export type Cell = { [string]: boolean }   -- N, E, S, W, seen
export type Grid = { { Cell } }            -- grid[y][x]
export type Style = "Classic" | "Loops"

type Dir = { name: string, dx: number, dy: number, opp: string }

local MazeGen = {}

local DIRS: { Dir } = {
	{ name = "N", dx =  0, dy = -1, opp = "S" },
	{ name = "E", dx =  1, dy =  0, opp = "W" },
	{ name = "S", dx =  0, dy =  1, opp = "N" },
	{ name = "W", dx = -1, dy =  0, opp = "E" },
}

MazeGen.DIRS = DIRS

local STYLES: { Style } = { "Classic", "Loops" }

MazeGen.STYLES = STYLES

-- The style MazeService picks for a round. Derived from the seed alone, on a
-- separate Random stream, so (a) the server and every client derive the same
-- style from the seed RoundChanged already carries, and (b) the main rng in
-- generate() is untouched, so a Classic seed produces the same grid it always
-- did.
function MazeGen.styleForSeed(seed: number): Style
	if Random.new(seed):NextNumber() < Config.LOOP_STYLE_CHANCE then
		return "Loops"
	end
	return "Classic"
end

local function inBounds(grid: Grid, x: number, y: number): boolean
	return grid[y] ~= nil and grid[y][x] ~= nil
end

local function key(x: number, y: number): number
	return y * 1000 + x
end

local function newGrid(cols: number, rows: number): Grid
	local grid: Grid = {}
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
	local deadEnds: { Vector2 } = {}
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
			local options: { Dir } = {}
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

-- Carve open rooms into the grid by removing every internal wall of a
-- LOOP_ROOM_SIZE square block. Only ever removes walls, so a grid the
-- backtracker made fully connected stays fully connected; the rooms are
-- where a player (and the hunter) can actually manoeuvre instead of queueing
-- in a one-cell corridor.
function MazeGen.carveRooms(grid: Grid, rng: Random, attempts: number)
	local rows = #grid
	if rows == 0 then return end
	local cols = #grid[1]
	local size = Config.LOOP_ROOM_SIZE
	if cols < size or rows < size then return end

	for _ = 1, attempts do
		local x0 = rng:NextInteger(1, cols - size + 1)
		local y0 = rng:NextInteger(1, rows - size + 1)
		for dy = 0, size - 1 do
			for dx = 0, size - 1 do
				local x, y = x0 + dx, y0 + dy
				if dx < size - 1 then
					grid[y][x].E = false
					grid[y][x + 1].W = false
				end
				if dy < size - 1 then
					grid[y][x].S = false
					grid[y + 1][x].N = false
				end
			end
		end
	end
end

-- Breadth-first search. Returns the cell furthest from `start` -- that's the exit.
function MazeGen.farthestFrom(grid: Grid, start: Vector2): (Vector2, number)
	local dist: { [number]: number } = { [key(start.X, start.Y)] = 0 }
	local queue: { Vector2 } = { start }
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

function MazeGen.generate(seed: number, cols: number, rows: number, style: Style?): (Grid, Vector2)
	local rng = Random.new(seed)
	local grid = newGrid(cols, rows)
	local stack: { Vector2 } = { Vector2.new(1, 1) }
	grid[1][1].seen = true

	while #stack > 0 do
		local at = stack[#stack]
		local open: { Dir } = {}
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

	if (style or MazeGen.styleForSeed(seed)) == "Loops" then
		MazeGen.braid(grid, rng, Config.LOOP_BRAID_RATIO)
		MazeGen.carveRooms(grid, rng, Config.LOOP_ROOM_ATTEMPTS)
	else
		MazeGen.braid(grid, rng, Config.BRAID_RATIO)
	end
	local exit = MazeGen.farthestFrom(grid, Vector2.new(1, 1))
	return grid, exit
end

--------------------------------------------------------------------------
-- ADDED beyond 3.5
--------------------------------------------------------------------------

-- True if a wall stands between two orthogonally adjacent cells. Cells that
-- are not adjacent, or that are outside the grid, count as walled.
function MazeGen.hasWallBetween(grid: Grid, ax: number, ay: number, bx: number, by: number): boolean
	if not inBounds(grid, ax, ay) or not inBounds(grid, bx, by) then
		return true
	end
	for _, d in DIRS do
		if ax + d.dx == bx and ay + d.dy == by then
			return grid[ay][ax][d.name]
		end
	end
	return true   -- diagonal or distant: treat as blocked
end

-- Every cell reachable from `start`, as a set keyed by key(x, y). Used to
-- confirm the exit is walkable and to pick a hunter spawn that is not sealed.
function MazeGen.reachable(grid: Grid, start: Vector2): { [number]: boolean }
	local seen: { [number]: boolean } = { [key(start.X, start.Y)] = true }
	local queue: { Vector2 } = { start }
	local head = 1

	while head <= #queue do
		local at = queue[head]; head += 1
		for _, d in DIRS do
			if not grid[at.Y][at.X][d.name] then
				local nx, ny = at.X + d.dx, at.Y + d.dy
				if inBounds(grid, nx, ny) and not seen[key(nx, ny)] then
					seen[key(nx, ny)] = true
					table.insert(queue, Vector2.new(nx, ny))
				end
			end
		end
	end
	return seen
end

MazeGen.key = key
MazeGen.inBounds = inBounds

return MazeGen
