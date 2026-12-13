--!strict
-- ServerScriptService/RoundService.luau
--
-- The clock and the state machine: Intermission -> Generating -> Playing ->
-- Ending -> Intermission.
--
-- RoundChanged carries an ABSOLUTE endsAt from workspace:GetServerTimeNow().
-- Nothing in this file ever sends a remaining count. A client that joins
-- mid-round or hitches for a second stays in sync for free, because it derives
-- the remainder itself every frame.
--
-- Per-player status does not travel on a remote. 3.3 has six remotes and none
-- of them says "you were caught", so status and banked charges ride on Player
-- attributes instead -- server-written, engine-replicated, readable by every
-- client for the escaped list and the spectate target list. See the handover
-- notes; adding a seventh remote was the alternative.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Config)
local Remotes = require(ReplicatedStorage.Remotes)
local Signal = require(ReplicatedStorage.Signal)

local MazeService = require(script.Parent.MazeService)
local HunterService = require(script.Parent.HunterService)
local PingService = require(script.Parent.PingService)
local ScoreService = require(script.Parent.ScoreService)
local DataService = require(script.Parent.DataService)

export type State = "Intermission" | "Generating" | "Playing" | "Ending"

local STATUS_LOBBY = "Lobby"
local STATUS_INSIDE = "Inside"
local STATUS_ESCAPED = "Escaped"
local STATUS_CAUGHT = "Caught"

local RoundService = {}

RoundService.StateChanged = Signal.new()   -- (state: State, endsAt: number, seed: number)

local state: State = "Intermission"
local endsAt = 0
local seed = 0
local playingStartedAt = 0
local difficulty = Config.DIFFICULTY_START
local rng = Random.new()

--------------------------------------------------------------------------
-- player status
--------------------------------------------------------------------------

local function setStatus(player: Player, status: string)
	player:SetAttribute("SounderStatus", status)
end

local function statusOf(player: Player): string
	return player:GetAttribute("SounderStatus") :: string? or STATUS_LOBBY
end

local function setCharges(player: Player, amount: number)
	player:SetAttribute("SounderCharges", math.clamp(amount, 0, Config.ASSIST_CHARGE_CAP))
end

local function chargesOf(player: Player): number
	return player:GetAttribute("SounderCharges") :: number? or 0
end

local function insidePlayers(): { Player }
	local out: { Player } = {}
	for _, player in Players:GetPlayers() do
		if statusOf(player) == STATUS_INSIDE then
			table.insert(out, player)
		end
	end
	return out
end

--------------------------------------------------------------------------
-- movement
--------------------------------------------------------------------------

local function place(player: Player, position: Vector3)
	local character = player.Character
	if not character then
		return
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if root then
		character:PivotTo(CFrame.new(position))
		;(root :: BasePart).AssemblyLinearVelocity = Vector3.zero
	end
end

local function prepareCharacter(character: Model)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.WalkSpeed = Config.WALK_SPEED
		humanoid.JumpPower = Config.JUMP_POWER
		humanoid.UseJumpPower = true
	end
end

--------------------------------------------------------------------------
-- broadcast
--------------------------------------------------------------------------

local function broadcast()
	Remotes.RoundChanged:FireAllClients(state, endsAt, seed)
	RoundService.StateChanged:Fire(state, endsAt, seed)
end

local function tell(player: Player)
	Remotes.RoundChanged:FireClient(player, state, endsAt, seed)
end

local function enter(next: State, duration: number)
	state = next
	endsAt = Workspace:GetServerTimeNow() + duration
	broadcast()
end

function RoundService.getState(): State
	return state
end

function RoundService.getEndsAt(): number
	return endsAt
end

function RoundService.getSeed(): number
	return seed
end

function RoundService.getDifficulty(): number
	return difficulty
end

--------------------------------------------------------------------------
-- escape / catch
--------------------------------------------------------------------------

local function secondsLeft(): number
	return math.max(0, endsAt - Workspace:GetServerTimeNow())
end

-- 2.2 says escaped players "bank their remaining ping charges" but never says
-- how many a player holds inside the maze -- inside, pings are limited by
-- cooldown alone. Charges are therefore earned by escaping early: one per
-- ASSIST_CHARGE_SECONDS still on the clock, capped at ASSIST_CHARGE_CAP.
local function chargesFor(left: number): number
	return math.clamp(
		math.floor(left / Config.ASSIST_CHARGE_SECONDS),
		0,
		Config.ASSIST_CHARGE_CAP
	)
end

local function escape(player: Player)
	if statusOf(player) ~= STATUS_INSIDE then
		return
	end

	local left = secondsLeft()
	local banked = chargesFor(left)

	setStatus(player, STATUS_ESCAPED)
	setCharges(player, banked)
	ScoreService.recordEscape(player, left)
	place(player, MazeService.getLobbyPosition())

	Remotes.PlayerEscaped:FireAllClients(player.UserId, left, banked)
end

local function catch(player: Player)
	if statusOf(player) ~= STATUS_INSIDE then
		return
	end

	setStatus(player, STATUS_CAUGHT)
	setCharges(player, 0)
	ScoreService.recordCaught(player, Workspace:GetServerTimeNow() - playingStartedAt)
	place(player, MazeService.getLobbyPosition())
end

--------------------------------------------------------------------------
-- the machine
--------------------------------------------------------------------------

local function waitUntilEnd(shouldStop: (() -> boolean)?)
	while Workspace:GetServerTimeNow() < endsAt do
		if shouldStop and shouldStop() then
			return
		end
		task.wait(Config.ROUND_TICK)
	end
end

local function runIntermission()
	enter("Intermission", Config.INTERMISSION)

	for _, player in Players:GetPlayers() do
		setStatus(player, STATUS_LOBBY)
		setCharges(player, 0)
		place(player, MazeService.getLobbyPosition())
	end

	waitUntilEnd()

	-- Hold here rather than starting an empty round.
	while #Players:GetPlayers() < Config.MIN_PLAYERS do
		endsAt = Workspace:GetServerTimeNow() + Config.INTERMISSION
		broadcast()
		waitUntilEnd()
	end
end

local function runGenerating()
	seed = rng:NextInteger(1, 2 ^ 30)
	enter("Generating", Config.GENERATING_TIME)

	MazeService.build(seed)
	HunterService.setDifficulty(difficulty)
	HunterService.setElapsed(0)
	HunterService.spawn(MazeService.pickHunterCell(rng))

	waitUntilEnd()
end

local function runPlaying()
	local roster = Players:GetPlayers()
	ScoreService.beginRound(roster)
	PingService.resetCooldowns()

	for _, player in roster do
		setStatus(player, STATUS_INSIDE)
		setCharges(player, 0)
		place(player, MazeService.getSpawnPosition())
	end

	playingStartedAt = Workspace:GetServerTimeNow()
	enter("Playing", Config.ROUND_TIME)

	local exitPosition = MazeService.getExitPosition()
	local rampClock = 0

	while Workspace:GetServerTimeNow() < endsAt do
		task.wait(Config.ROUND_TICK)
		rampClock += Config.ROUND_TICK

		-- speed ramp, "evaluated once a second from RoundService" (3.9)
		if rampClock >= Config.SPEED_RAMP_INTERVAL then
			rampClock = 0
			HunterService.setElapsed(Workspace:GetServerTimeNow() - playingStartedAt)
		end

		local remaining = 0
		for _, player in Players:GetPlayers() do
			if statusOf(player) == STATUS_INSIDE then
				remaining += 1
				local character = player.Character
				local root = character and character:FindFirstChild("HumanoidRootPart")
				if root then
					local flat = (root :: BasePart).Position - exitPosition
					if Vector3.new(flat.X, 0, flat.Z).Magnitude <= Config.EXIT_SIZE then
						escape(player)
						remaining -= 1
					end
				end
			end
		end

		if remaining == 0 then
			break            -- everyone escaped or was caught
		end
	end

	-- Anyone still inside at expiry is scored as caught (2.3).
	for _, player in insidePlayers() do
		catch(player)
	end
end

local function runEnding()
	HunterService.despawn()
	enter("Ending", Config.ENDING_TIME)

	local summary = ScoreService.endRound()

	-- Escalation: the round after an easy round is harder, and vice versa.
	if summary.participants > 0 then
		if summary.ratio > Config.ESCAPE_TARGET_RATIO then
			difficulty += Config.DIFFICULTY_STEP
		else
			difficulty -= Config.DIFFICULTY_STEP
		end
		difficulty = math.clamp(difficulty, Config.DIFFICULTY_MIN, Config.DIFFICULTY_MAX)
	end

	for _, player in Players:GetPlayers() do
		place(player, MazeService.getLobbyPosition())
	end

	waitUntilEnd()
	MazeService.clear()
end

--------------------------------------------------------------------------
-- boot
--------------------------------------------------------------------------

function RoundService.start()
	PingService.setPolicy({
		canPing = function(player: Player): boolean
			return state == "Playing" and statusOf(player) == STATUS_INSIDE
		end,

		canAssist = function(player: Player): boolean
			return state == "Playing"
				and statusOf(player) == STATUS_ESCAPED
				and chargesOf(player) > 0
		end,

		spendAssist = function(player: Player): boolean
			local have = chargesOf(player)
			if have <= 0 then
				return false
			end
			setCharges(player, have - 1)
			ScoreService.recordAssist(player)
			return true
		end,
	})

	HunterService.setTargetProvider(insidePlayers)

	HunterService.PlayerCaught:Connect(function(player: Player)
		catch(player)
	end)

	local function onPlayer(player: Player)
		setStatus(player, if state == "Playing" then STATUS_CAUGHT else STATUS_LOBBY)
		setCharges(player, 0)
		player:SetAttribute("SounderHue", PingService.hueFor(player))
		DataService.refreshLeaderstats(player)
		tell(player)

		player.CharacterAdded:Connect(function(character)
			prepareCharacter(character)
			task.wait(Config.SPAWN_SETTLE)
			if statusOf(player) == STATUS_INSIDE then
				place(player, MazeService.getSpawnPosition())
			else
				place(player, MazeService.getLobbyPosition())
			end
		end)

		if player.Character then
			prepareCharacter(player.Character)
		end
	end

	for _, player in Players:GetPlayers() do
		onPlayer(player)
	end
	Players.PlayerAdded:Connect(onPlayer)

	task.spawn(function()
		while true do
			runIntermission()
			runGenerating()
			runPlaying()
			runEnding()
		end
	end)
end

return RoundService
