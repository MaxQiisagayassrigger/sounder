--!strict
-- StarterPlayerScripts/HudController.luau
--
-- All UI, created in code. There is no .rbxm anywhere in this repo and there
-- is not going to be one -- the whole game stays diffable.
--
-- The clock is derived from the absolute endsAt the server sent, re-read every
-- frame from workspace:GetServerTimeNow(). Nothing counts down in a variable,
-- so a hitch or a mid-round join corrects itself on the next frame.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Config)
local MazeGen = require(ReplicatedStorage.MazeGen)
local Signal = require(ReplicatedStorage.Signal)

local player = Players.LocalPlayer

local Hud = {}

Hud.PingRequested = Signal.new()     -- ()            mobile button
Hud.AssistRequested = Signal.new()   -- (cell: Vector2)

local gui: ScreenGui
local clockLabel: TextLabel
local stateLabel: TextLabel
local statusLabel: TextLabel
local chargesLabel: TextLabel
local escapedFrame: Frame
local escapedList: Frame
local ringSegments: { Frame } = {}
local ringLabel: TextLabel
local mapFrame: Frame?

local roundState = "Intermission"
local roundEndsAt = 0
local roundSeed = 0

--------------------------------------------------------------------------
-- small builders
--------------------------------------------------------------------------

local function text(name: string, parent: Instance, size: number, colour: Color3): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.BackgroundTransparency = 1
	label.Font = Config.HUD_FONT
	label.TextSize = size
	label.TextColor3 = colour
	label.TextXAlignment = Enum.TextXAlignment.Center
	label.Text = ""
	label.Parent = parent
	return label
end

local function frame(name: string, parent: Instance): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.BackgroundTransparency = 1
	f.BorderSizePixel = 0
	f.Parent = parent
	return f
end

local function clockText(seconds: number): string
	local whole = math.max(0, math.floor(seconds))
	return ("%d:%02d"):format(math.floor(whole / 60), whole % 60)
end

--------------------------------------------------------------------------
-- build
--------------------------------------------------------------------------

function Hud.build()
	gui = Instance.new("ScreenGui")
	gui.Name = "SounderHud"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true          -- keeps AbsolutePosition and input.Position in one space
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = player:WaitForChild("PlayerGui")

	-- clock ------------------------------------------------------------
	clockLabel = text("Clock", gui, Config.HUD_CLOCK_SIZE, Config.HUD_INK)
	clockLabel.AnchorPoint = Vector2.new(0.5, 0)
	clockLabel.Position = UDim2.new(0.5, 0, 0, Config.HUD_MARGIN)
	clockLabel.Size = UDim2.new(0, Config.HUD_CLOCK_WIDTH, 0, Config.HUD_CLOCK_ROW)

	stateLabel = text("State", gui, Config.HUD_TEXT_SIZE, Config.HUD_DIM)
	stateLabel.AnchorPoint = Vector2.new(0.5, 0)
	stateLabel.Position = UDim2.new(0.5, 0, 0, Config.HUD_MARGIN + Config.HUD_CLOCK_ROW)
	stateLabel.Size = UDim2.new(0, Config.HUD_STATE_WIDTH, 0, Config.HUD_ROW)

	-- status / charges ---------------------------------------------------
	statusLabel = text("Status", gui, Config.HUD_TEXT_SIZE, Config.HUD_DIM)
	statusLabel.AnchorPoint = Vector2.new(0.5, 1)
	statusLabel.Position = UDim2.new(0.5, 0, 1, -Config.HUD_MARGIN)
	statusLabel.Size = UDim2.new(0, Config.HUD_WIDE, 0, Config.HUD_ROW)

	chargesLabel = text("Charges", gui, Config.HUD_TEXT_SIZE, Config.HUD_INK)
	chargesLabel.AnchorPoint = Vector2.new(0.5, 1)
	chargesLabel.Position = UDim2.new(0.5, 0, 1, -Config.HUD_STATUS_LIFT)
	chargesLabel.Size = UDim2.new(0, Config.HUD_WIDE, 0, Config.HUD_ROW)

	-- escaped list -------------------------------------------------------
	escapedFrame = frame("Escaped", gui)
	escapedFrame.AnchorPoint = Vector2.new(1, 0)
	escapedFrame.Position = UDim2.new(1, -Config.HUD_MARGIN, 0, Config.HUD_MARGIN)
	escapedFrame.Size = UDim2.new(0, Config.HUD_PANEL_WIDTH, 0, Config.HUD_PANEL_HEIGHT)

	local escapedTitle = text("Title", escapedFrame, Config.HUD_TEXT_SIZE, Config.HUD_DIM)
	escapedTitle.TextXAlignment = Enum.TextXAlignment.Right
	escapedTitle.Size = UDim2.new(1, 0, 0, Config.HUD_ROW)
	escapedTitle.Text = "ESCAPED"

	escapedList = frame("List", escapedFrame)
	escapedList.Position = UDim2.new(0, 0, 0, Config.HUD_ROW + Config.HUD_LIST_GAP * 2)
	escapedList.Size = UDim2.new(1, 0, 1, -(Config.HUD_ROW + Config.HUD_LIST_GAP * 2))

	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	layout.Padding = UDim.new(0, Config.HUD_LIST_GAP)
	layout.Parent = escapedList

	-- cooldown ring ------------------------------------------------------
	-- A ring of RING_SEGMENTS frames on a circle. No image assets, so the
	-- ring is drawn out of the only primitive available.
	local ring = frame("Ring", gui)
	local span = Config.RING_RADIUS * 2 + Config.RING_DOT * 2
	ring.AnchorPoint = Vector2.new(1, 1)
	ring.Position = UDim2.new(1, -Config.RING_INSET, 1, -Config.RING_INSET)
	ring.Size = UDim2.new(0, span, 0, span)

	for index = 1, Config.RING_SEGMENTS do
		local angle = (index - 1) / Config.RING_SEGMENTS * math.pi * 2 - math.pi * 0.5
		local dot = Instance.new("Frame")
		dot.Name = ("Seg%d"):format(index)
		dot.AnchorPoint = Vector2.new(0.5, 0.5)
		dot.Position = UDim2.new(
			0.5, math.cos(angle) * Config.RING_RADIUS,
			0.5, math.sin(angle) * Config.RING_RADIUS
		)
		dot.Size = UDim2.new(0, Config.RING_DOT, 0, Config.RING_DOT)
		dot.BorderSizePixel = 0
		dot.BackgroundColor3 = Config.HUD_DIM
		dot.BackgroundTransparency = Config.RING_OFF_ALPHA
		dot.Parent = ring

		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(1, 0)
		corner.Parent = dot

		table.insert(ringSegments, dot)
	end

	ringLabel = text("RingLabel", ring, Config.HUD_TEXT_SIZE, Config.HUD_DIM)
	ringLabel.AnchorPoint = Vector2.new(0.5, 0.5)
	ringLabel.Position = UDim2.new(0.5, 0, 0.5, 0)
	ringLabel.Size = UDim2.new(1, 0, 0, Config.HUD_ROW)
	ringLabel.Text = "E"

	-- The ring doubles as the touch target, so mobile gets a ping button
	-- without a second widget competing for the same corner.
	local button = Instance.new("TextButton")
	button.Name = "PingButton"
	button.AnchorPoint = Vector2.new(1, 1)
	button.Position = UDim2.new(1, -Config.RING_INSET, 1, -Config.RING_INSET)
	button.Size = UDim2.new(0, span, 0, span)
	button.BackgroundTransparency = 1
	button.Text = ""
	button.AutoButtonColor = false
	button.Parent = gui

	button.Activated:Connect(function()
		Hud.PingRequested:Fire()
	end)
end

--------------------------------------------------------------------------
-- round / clock
--------------------------------------------------------------------------

function Hud.setRound(state: string, endsAt: number, seed: number)
	roundState = state
	roundEndsAt = endsAt

	if seed ~= roundSeed then
		roundSeed = seed
		Hud.clearEscaped()
		Hud.hideMap()
	end

	stateLabel.Text = string.upper(state)
end

function Hud.setClock(seconds: number)
	clockLabel.Text = clockText(seconds)
	clockLabel.TextColor3 = if roundState == "Playing" and seconds <= Config.HUD_WARN_SECONDS
		then Config.HUD_WARN
		else Config.HUD_INK
end

local lastLit = -1

function Hud.setCooldown(ready: number)
	local lit = math.floor(math.clamp(ready, 0, 1) * Config.RING_SEGMENTS + 0.0001)
	if lit == lastLit then
		return          -- 48 frames a tick, 60 ticks a second, for no change
	end
	lastLit = lit

	for index, dot in ringSegments do
		local on = index <= lit
		dot.BackgroundColor3 = if on then Config.HUD_INK else Config.HUD_DIM
		dot.BackgroundTransparency = if on then Config.RING_ON_ALPHA else Config.RING_OFF_ALPHA
	end
	ringLabel.TextColor3 = if lit >= Config.RING_SEGMENTS then Config.HUD_INK else Config.HUD_DIM
end

function Hud.setStatus(status: string, charges: number)
	if status == "Inside" then
		statusLabel.Text = "E to ping   -   SHIFT to sprint (it hears you)"
		statusLabel.TextColor3 = Config.HUD_DIM
	elseif status == "Escaped" then
		statusLabel.Text = "OUT. Click the map to ping for someone still inside."
		statusLabel.TextColor3 = Config.EXIT_COLOR
	elseif status == "Caught" then
		statusLabel.Text = "CAUGHT - spectating. [ and ] to change who you follow."
		statusLabel.TextColor3 = Config.HUD_WARN
	else
		statusLabel.Text = "Waiting for the next round."
		statusLabel.TextColor3 = Config.HUD_DIM
	end

	chargesLabel.Text = if status == "Escaped"
		then ("ASSIST CHARGES  %d / %d"):format(charges, Config.ASSIST_CHARGE_CAP)
		else ""
end

--------------------------------------------------------------------------
-- escaped list
--------------------------------------------------------------------------

local escapedOrder = 0

function Hud.clearEscaped()
	escapedOrder = 0
	for _, child in escapedList:GetChildren() do
		if child:IsA("TextLabel") then
			child:Destroy()
		end
	end
end

function Hud.addEscaped(userId: number, secondsLeft: number, banked: number)
	escapedOrder += 1

	-- Resolve locally first; only reach for the web call for someone who has
	-- already left, so the common path never yields inside a remote handler.
	local name = ("User %d"):format(userId)
	local target = Players:GetPlayerByUserId(userId)
	if target then
		name = target.DisplayName
	else
		local ok, resolved = pcall(function()
			return Players:GetNameFromUserIdAsync(userId)
		end)
		if ok and resolved then
			name = resolved
		end
	end

	local label = text(("Escaped%d"):format(escapedOrder), escapedList, Config.HUD_TEXT_SIZE, Config.EXIT_COLOR)
	label.TextXAlignment = Enum.TextXAlignment.Right
	label.Size = UDim2.new(1, 0, 0, Config.HUD_ESCAPED_ROW)
	label.LayoutOrder = escapedOrder
	label.Text = ("%s  %s  +%d"):format(name, clockText(secondsLeft), banked)
end

--------------------------------------------------------------------------
-- assist map
--------------------------------------------------------------------------
-- Escaped players get a picker, because AssistPing carries a cell and a cell
-- has to come from somewhere. The map is derived from the seed the server
-- already broadcasts -- the client runs the same MazeGen and gets the same
-- topology, which is the entire reason the seed is on the wire.
--
-- Only escaped players build it. An exploiter could of course run MazeGen
-- themselves at any time; so could they raise Brightness. Part 5 already
-- concedes that fight.

function Hud.hideMap()
	if mapFrame then
		mapFrame:Destroy()
		mapFrame = nil
	end
end

function Hud.showMap(seed: number)
	Hud.hideMap()
	if seed == 0 then
		return
	end

	local grid = MazeGen.generate(seed, Config.COLS, Config.ROWS)

	local size = Config.MINIMAP_PIXELS
	local cellPixels = size / Config.COLS

	local root = frame("Map", gui)
	root.AnchorPoint = Vector2.new(0, 1)
	root.Position = UDim2.new(0, Config.HUD_MARGIN, 1, -Config.HUD_MARGIN)
	root.Size = UDim2.new(0, size, 0, size)
	root.BackgroundTransparency = Config.HUD_PANEL_DIM
	root.BackgroundColor3 = Color3.new(0, 0, 0)

	local title = text("MapTitle", root, Config.HUD_TEXT_SIZE, Config.HUD_DIM)
	title.AnchorPoint = Vector2.new(0, 1)
	title.Position = UDim2.new(0, 0, 0, -Config.HUD_LIST_GAP)
	title.Size = UDim2.new(1, 0, 0, Config.HUD_ESCAPED_ROW)
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Text = "ASSIST - click a cell"

	local function line(x: number, y: number, w: number, h: number)
		local bar = Instance.new("Frame")
		bar.BorderSizePixel = 0
		bar.BackgroundColor3 = Config.HUD_DIM
		bar.BackgroundTransparency = Config.HUD_PANEL_DIM
		bar.Position = UDim2.new(0, x, 0, y)
		bar.Size = UDim2.new(0, w, 0, h)
		bar.Parent = root
	end

	local thickness = Config.MINIMAP_WALL
	for y = 1, Config.ROWS do
		for x = 1, Config.COLS do
			local cell = grid[y][x]
			local px = (x - 1) * cellPixels
			local py = (y - 1) * cellPixels
			if cell.N then
				line(px, py, cellPixels + thickness, thickness)
			end
			if cell.W then
				line(px, py, thickness, cellPixels + thickness)
			end
			if y == Config.ROWS and cell.S then
				line(px, py + cellPixels, cellPixels + thickness, thickness)
			end
			if x == Config.COLS and cell.E then
				line(px + cellPixels, py, thickness, cellPixels + thickness)
			end
		end
	end

	local hit = Instance.new("TextButton")
	hit.Name = "Pick"
	hit.BackgroundTransparency = 1
	hit.Text = ""
	hit.AutoButtonColor = false
	hit.Size = UDim2.new(1, 0, 1, 0)
	hit.ZIndex = 5
	hit.Parent = root

	hit.InputBegan:Connect(function(input: InputObject)
		if input.UserInputType ~= Enum.UserInputType.MouseButton1
			and input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end

		local local2d = Vector2.new(input.Position.X, input.Position.Y) - root.AbsolutePosition
		local cx = math.floor(local2d.X / cellPixels) + 1
		local cy = math.floor(local2d.Y / cellPixels) + 1

		if cx >= 1 and cx <= Config.COLS and cy >= 1 and cy <= Config.ROWS then
			Hud.AssistRequested:Fire(Vector2.new(cx, cy))

			local flash = Instance.new("Frame")
			flash.BorderSizePixel = 0
			flash.BackgroundColor3 = Config.EXIT_COLOR
			flash.Position = UDim2.new(0, (cx - 1) * cellPixels, 0, (cy - 1) * cellPixels)
			flash.Size = UDim2.new(0, cellPixels, 0, cellPixels)
			flash.ZIndex = 4
			flash.Parent = root
			task.delay(Config.FADE_TIME, function()
				flash:Destroy()
			end)
		end
	end)

	mapFrame = root
end

--------------------------------------------------------------------------
-- per-frame
--------------------------------------------------------------------------

function Hud.bind(cooldownRemaining: () -> number)
	RunService.RenderStepped:Connect(function()
		Hud.setClock(math.max(0, roundEndsAt - Workspace:GetServerTimeNow()))

		local remaining = cooldownRemaining()
		Hud.setCooldown(1 - math.clamp(remaining / Config.PING_COOLDOWN, 0, 1))
	end)
end

return Hud
