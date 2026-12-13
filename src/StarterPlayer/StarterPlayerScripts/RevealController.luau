--!strict
-- StarterPlayerScripts/RevealController.luau
--
-- The wavefront. Section 3.8.
--
-- Walls are Neon parts with a near-black Color. Neon is self-illuminated, so
-- it is visible in a scene with zero light sources and invisible when its
-- colour is near black. Raising the colour IS the reveal.
--
-- Do NOT use Highlight instances. The engine renders only about 31 of them;
-- the obvious approach silently stops working partway through the maze.
--
-- This runs entirely on the client. The server told it one Vector3.

local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Config)
local Grid = require(ReplicatedStorage.Grid)

local FADE = TweenInfo.new(Config.FADE_TIME, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)

local Reveal = {}

-- Kept current by bind(). The hunter moves, so it cannot live in a Grid
-- bucket, but neither may the ping path go looking for it in the Workspace.
local hunterParts: { BasePart } = {}

function Reveal.play(origin: Vector3, hue: Color3?)
	local lit = hue or Config.LIT

	for _, wall in Grid.wallsWithin(origin, Config.PING_RADIUS) do
		local dist = (wall.Position - origin).Magnitude
		local strength = 1 - (dist / Config.PING_RADIUS) ^ Config.REVEAL_FALLOFF   -- brightest at the centre

		-- Floors come back dimmer than walls so that walls still read as walls.
		if wall:GetAttribute("Floor") then
			strength *= Config.FLOOR_LIT_MULT
		end

		task.delay(dist / Config.WAVE_SPEED, function()          -- <-- the sweep
			if not wall.Parent then return end
			wall.Color = Config.DARK:Lerp(lit, strength)
			TweenService:Create(wall, FADE, { Color = Config.DARK }):Play()
		end)
	end

	-- "sweeps outward, lights whatever it touches" (2.1) -- including the
	-- thing in the maze. The hunter is not in the Grid buckets because it
	-- moves, so it is swept separately, in its own colour, off a list kept
	-- up to date by bind(). Nothing here touches the Workspace.
	if Config.REVEAL_HUNTER then
		for _, part in hunterParts do
			local dist = (part.Position - origin).Magnitude
			if dist <= Config.PING_RADIUS then
				local strength = 1 - (dist / Config.PING_RADIUS) ^ Config.REVEAL_FALLOFF
				task.delay(dist / Config.WAVE_SPEED, function()
					if not part.Parent then return end
					part.Color = Config.DARK:Lerp(Config.HUNTER_LIT, strength)
					TweenService:Create(part, FADE, { Color = Config.DARK }):Play()
				end)
			end
		end
	end
end

--------------------------------------------------------------------------
-- client-side Grid registration
--------------------------------------------------------------------------
-- The server builds the maze; the parts replicate. The client has to bucket
-- them itself, because Grid is per-peer state. Nothing here scans the
-- Workspace on the ping path -- registration happens once, on arrival.

-- Only parts the server tagged with Reveal are bucketed. The Exit is
-- deliberately untagged: bucket it and the next ping fades the one non-black
-- object in the game back to black.
local function consider(instance: Instance)
	if instance:IsA("BasePart") and instance:GetAttribute("Reveal") then
		Grid.register(instance)
	end
end

local function trackHunter(model: Model)
	table.clear(hunterParts)

	local function add(child: Instance)
		if child:IsA("BasePart") and child:GetAttribute("HunterPart") then
			table.insert(hunterParts, child)
		end
	end

	for _, child in model:GetChildren() do
		add(child)
	end
	model.ChildAdded:Connect(add)      -- parts can replicate after the model
end

function Reveal.bind()
	local function attach(child: Instance)
		if child:IsA("Folder") and child.Name == "Maze" then
			Grid.clear()
			for _, descendant in child:GetDescendants() do
				consider(descendant)
			end
			child.DescendantAdded:Connect(consider)

		elseif child:IsA("Model") and child.Name == "Hunter" then
			trackHunter(child)
		end
	end

	for _, child in Workspace:GetChildren() do
		attach(child)
	end

	Workspace.ChildAdded:Connect(attach)
	Workspace.ChildRemoved:Connect(function(child)
		if child:IsA("Folder") and child.Name == "Maze" then
			Grid.clear()
		elseif child:IsA("Model") and child.Name == "Hunter" then
			table.clear(hunterParts)
		end
	end)
end

return Reveal
