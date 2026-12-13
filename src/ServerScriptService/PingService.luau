--!strict
-- ServerScriptService/PingService.luau
--
-- Cooldown authority and stimulus dispatch (3.10).
--
-- The server broadcasts THAT a ping happened at a point. It never sends a list
-- of parts and never sends a lighting instruction -- several hundred part
-- tweens is a rendering job and has no business crossing the network. Every
-- client renders the wavefront itself from the origin.
--
-- The client's own cooldown is cosmetic. This module is the only thing that
-- decides whether a ping happened.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Config)
local Grid = require(ReplicatedStorage.Grid)
local Remotes = require(ReplicatedStorage.Remotes)

local HunterService = require(script.Parent.HunterService)

local PingService = {}

local cooldowns: { [Player]: number } = {}
local assistCooldowns: { [Player]: number } = {}
local hues: { [Player]: Color3 } = {}
local slots: { [number]: Player? } = {}

-- RoundService installs the real policy at boot. The defaults keep the module
-- usable on its own -- a bare place with this service running still pings.
export type Policy = {
	canPing: (player: Player) -> boolean,
	canAssist: (player: Player) -> boolean,
	spendAssist: (player: Player) -> boolean,
}

local policy: Policy = {
	canPing = function()
		return true
	end,
	canAssist = function()
		return false
	end,
	spendAssist = function()
		return false
	end,
}

function PingService.setPolicy(next: Policy)
	policy = next
end

--------------------------------------------------------------------------
-- hues
--------------------------------------------------------------------------

local function assignHue(player: Player)
	local palette = Config.PLAYER_HUES
	for index = 1, #palette do
		if slots[index] == nil then
			slots[index] = player
			hues[player] = palette[index]
			return
		end
	end
	-- more players than colours: wrap
	hues[player] = palette[(player.UserId % #palette) + 1]
end

local function releaseHue(player: Player)
	for index, holder in slots do
		if holder == player then
			slots[index] = nil
		end
	end
	hues[player] = nil
end

function PingService.hueFor(player: Player): Color3
	return hues[player] or Config.LIT
end

--------------------------------------------------------------------------
-- emission
--------------------------------------------------------------------------

-- A stimulus with no light attached: heard by the hunter, rendered by nobody.
function PingService.emitNoise(position: Vector3, loudness: number)
	Remotes.PingEmitted:FireAllClients(position, Config.LIT, "noise")
	HunterService.hear(position, loudness)
end

function PingService.request(player: Player)
	local last = cooldowns[player] or 0
	if os.clock() - last < Config.PING_COOLDOWN then
		return                                    -- silent reject
	end
	if not policy.canPing(player) then
		return
	end

	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not root then
		return
	end

	cooldowns[player] = os.clock()
	local origin = (root :: BasePart).Position

	Remotes.PingEmitted:FireAllClients(origin, PingService.hueFor(player), "echo")
	HunterService.hear(origin, 1.0)
end

-- An escaped player spends a banked charge to light a corridor they can see
-- and the trapped player cannot. It costs the trapped player nothing, and the
-- hunter hears it exactly as it hears any other ping -- that is the argument
-- the co-op hook exists to create (2.2).
function PingService.assist(player: Player, cell: Vector2)
	if typeof(cell) ~= "Vector2" then
		return
	end

	local x = math.floor(cell.X)
	local y = math.floor(cell.Y)
	if x < 1 or x > Config.COLS or y < 1 or y > Config.ROWS then
		return
	end

	local last = assistCooldowns[player] or 0
	if os.clock() - last < Config.ASSIST_COOLDOWN then
		return
	end

	-- Both checks are re-run here. The client's copy of "have I escaped" and
	-- "do I have a charge" is display only.
	if not policy.canAssist(player) then
		return
	end
	if not policy.spendAssist(player) then
		return
	end

	assistCooldowns[player] = os.clock()

	local origin = Grid.cellCenter(x, y) + Vector3.new(0, Config.WALL_HEIGHT * 0.25, 0)
	Remotes.PingEmitted:FireAllClients(origin, PingService.hueFor(player), "echo")
	HunterService.hear(origin, 1.0)
end

function PingService.resetCooldowns()
	table.clear(cooldowns)
	table.clear(assistCooldowns)
end

function PingService.cooldownRemaining(player: Player): number
	local last = cooldowns[player] or 0
	return math.max(0, Config.PING_COOLDOWN - (os.clock() - last))
end

--------------------------------------------------------------------------
-- sprint noise
--------------------------------------------------------------------------
-- 3.3 has no sprint remote, so sprinting is detected from actual root
-- velocity rather than from a client flag. An exploiter can move fast, but
-- they cannot move fast quietly, which is the property that matters.

local function watchSprints()
	while true do
		task.wait(Config.SPRINT_NOISE_INTERVAL)

		for _, player in Players:GetPlayers() do
			if policy.canPing(player) then
				local char = player.Character
				local root = char and char:FindFirstChild("HumanoidRootPart")
				if root then
					local part = root :: BasePart
					local velocity = part.AssemblyLinearVelocity
					local speed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
					if speed >= Config.SPRINT_DETECT_SPEED then
						PingService.emitNoise(
							part.Position,
							Config.SPRINT_NOISE_RADIUS / Config.HEAR_RADIUS
						)
					end
				end
			end
		end
	end
end

--------------------------------------------------------------------------
-- boot
--------------------------------------------------------------------------

function PingService.start()
	for _, player in Players:GetPlayers() do
		assignHue(player)
	end

	Players.PlayerAdded:Connect(assignHue)
	Players.PlayerRemoving:Connect(function(player)
		releaseHue(player)
		cooldowns[player] = nil
		assistCooldowns[player] = nil
	end)

	Remotes.PingRequested.OnServerEvent:Connect(function(player)
		PingService.request(player)
	end)

	Remotes.AssistPing.OnServerEvent:Connect(function(player, cell)
		PingService.assist(player, cell :: Vector2)
	end)

	task.spawn(watchSprints)
end

return PingService
