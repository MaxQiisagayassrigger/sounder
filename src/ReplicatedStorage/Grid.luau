--!strict
-- ReplicatedStorage/Grid.luau
--
-- Section 3.6 of SOUNDER-SPEC.md unchanged, plus four helpers noted below.
--
-- cellToWorld returns the cell's MINIMUM CORNER, not its centre -- that is the
-- reading that makes it the exact inverse of worldToCell, which floors. Use
-- cellCenter when you want the middle of a cell (spawns, exits, pathing
-- targets). Getting this backwards puts everything half a cell out.
--
-- wallsWithin is a bucket lookup over the cell grid. It is never a Workspace
-- scan, and nothing in the ping path may call GetDescendants.

local Config = require(script.Parent.Config)
local MazeGen = require(script.Parent.MazeGen)

local Grid = {}
local buckets: { [number]: { BasePart } } = {}
local registered = 0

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
	registered = 0
end

function Grid.register(part: BasePart)
	local cx, cy = Grid.worldToCell(part.Position)
	local k = key(cx, cy)
	if not buckets[k] then buckets[k] = {} end
	table.insert(buckets[k], part)
	registered += 1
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

--------------------------------------------------------------------------
-- ADDED beyond 3.6
--------------------------------------------------------------------------

-- The middle of a cell. cellToWorld gives its corner.
function Grid.cellCenter(x: number, y: number): Vector3
	local half = Config.CELL * 0.5
	return Grid.cellToWorld(x, y) + Vector3.new(half, 0, half)
end

-- How many parts are currently bucketed. Diagnostic only -- a rebuild that
-- leaks will show up here before it shows up as a frame-rate problem.
function Grid.count(): number
	return registered
end

-- True if a world point is inside the maze footprint at all.
function Grid.inMaze(p: Vector3): boolean
	local x, y = Grid.worldToCell(p)
	return x >= 1 and x <= Config.COLS and y >= 1 and y <= Config.ROWS
end

-- How many walls a straight line between two world points crosses. This is
-- the occlusion model: walls are CanQuery = false, so a raycast would sail
-- straight through them. The client already derived the grid from the seed,
-- so count off the topology instead. Cheap, exact, and no spatial query.
function Grid.wallsCrossed(grid: MazeGen.Grid, a: Vector3, b: Vector3): number
	local ax, ay = Grid.worldToCell(a)
	local bx, by = Grid.worldToCell(b)
	if ax == bx and ay == by then
		return 0
	end

	local flat = Vector3.new(b.X - a.X, 0, b.Z - a.Z)
	local steps = math.max(1, math.ceil(flat.Magnitude / (Config.CELL * Config.OCCLUSION_SAMPLE)))

	local crossed = 0
	local cx, cy = ax, ay

	for i = 1, steps do
		local p = a:Lerp(b, i / steps)
		local nx, ny = Grid.worldToCell(p)
		-- Walk orthogonally to the sampled cell; a diagonal jump is two steps.
		local guard = 0
		while (cx ~= nx or cy ~= ny) and guard < Config.COLS + Config.ROWS do
			guard += 1
			local tx, ty = cx, cy
			if cx ~= nx then
				tx = cx + (nx > cx and 1 or -1)
			else
				ty = cy + (ny > cy and 1 or -1)
			end
			if MazeGen.hasWallBetween(grid, cx, cy, tx, ty) then
				crossed += 1
			end
			cx, cy = tx, ty
		end
	end

	return crossed
end

return Grid
