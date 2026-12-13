--!strict
-- ServerScriptService/DataService.luau
--
-- DataStore access with retries and a session lock.
--
-- Three things here exist because of Part 5 of the spec:
--   * every call is wrapped in pcall with exponential backoff;
--   * a session lock stops two servers writing the same profile;
--   * writes happen on PlayerRemoving AND game:BindToClose, because a
--     shutdown that only handles the former eats the last round for everyone
--     still in the server.
--
-- DataStores are disabled in Studio by default. With them off, every call here
-- fails its retries, logs once, and the game keeps running on in-memory
-- profiles -- that is deliberate, so the rest of the game is testable in
-- Studio without touching Game Settings.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Config)

export type Profile = {
	escapes: number,
	catches: number,
	assists: number,
	rounds: number,
	bestSurvival: number,
	streak: number,
	bestStreak: number,
	lockJob: string?,
	lockAt: number,
}

local DataService = {}

local store: DataStore? = nil
local storeOk = false
local warned = false

local profiles: { [Player]: Profile } = {}
local loading: { [Player]: boolean } = {}

local function blank(): Profile
	return {
		escapes = 0,
		catches = 0,
		assists = 0,
		rounds = 0,
		bestSurvival = 0,
		streak = 0,
		bestStreak = 0,
		lockJob = nil,
		lockAt = 0,
	}
end

local function keyFor(player: Player): string
	return ("player_%d"):format(player.UserId)
end

--------------------------------------------------------------------------
-- retry wrapper
--------------------------------------------------------------------------

local function retry<T>(label: string, fn: () -> T): (boolean, T?)
	local delay = Config.DATA_RETRY_BASE

	for attempt = 1, Config.DATA_RETRIES do
		local ok, result = pcall(fn)
		if ok then
			return true, result
		end

		if attempt == Config.DATA_RETRIES then
			if not warned then
				warned = true
				warn(("[Sounder] DataStore %s failed after %d attempts: %s")
					:format(label, Config.DATA_RETRIES, tostring(result)))
				warn("[Sounder] Continuing with in-memory profiles. In Studio, enable "
					.. "Game Settings > Security > Enable Studio Access to API Services.")
			end
			return false, nil
		end

		task.wait(delay)
		delay *= 2
	end

	return false, nil
end

--------------------------------------------------------------------------
-- load / release
--------------------------------------------------------------------------

-- Claims the session lock and returns the stored profile. UpdateAsync makes
-- the read and the claim one atomic operation, which is the only way the lock
-- is worth having.
local function loadProfile(player: Player): Profile
	if not storeOk or not store then
		return blank()
	end

	local jobId = if game.JobId ~= "" then game.JobId else "studio"

	local ok, result = retry("load " .. keyFor(player), function()
		return (store :: DataStore):UpdateAsync(keyFor(player), function(saved: any)
			local profile: Profile = saved or blank()

			local held = profile.lockJob
			local age = os.time() - (profile.lockAt or 0)
			if held and held ~= jobId and age < Config.SESSION_LOCK_STALE then
				return nil          -- someone else holds it; abort the write
			end

			profile.lockJob = jobId
			profile.lockAt = os.time()
			return profile
		end)
	end)

	if ok and result then
		return result :: Profile
	end
	return blank()
end

local function saveProfile(player: Player, release: boolean)
	local profile = profiles[player]
	if not profile or not storeOk or not store then
		return
	end

	local jobId = if game.JobId ~= "" then game.JobId else "studio"

	retry("save " .. keyFor(player), function()
		return (store :: DataStore):UpdateAsync(keyFor(player), function(saved: any)
			local held = saved and saved.lockJob
			local age = saved and (os.time() - (saved.lockAt or 0)) or math.huge
			if held and held ~= jobId and age < Config.SESSION_LOCK_STALE then
				return nil          -- another server took over; do not clobber
			end

			local out = table.clone(profile)
			out.lockJob = if release then nil else jobId
			out.lockAt = if release then 0 else os.time()
			return out
		end)
	end)
end

--------------------------------------------------------------------------
-- public
--------------------------------------------------------------------------

function DataService.get(player: Player): Profile
	local profile = profiles[player]
	if profile then
		return profile
	end
	-- A player who pings before their profile lands gets a blank one rather
	-- than a yield in the middle of a round.
	profile = blank()
	profiles[player] = profile
	return profile
end

function DataService.isLoaded(player: Player): boolean
	return profiles[player] ~= nil and not loading[player]
end

local function buildLeaderstats(player: Player, profile: Profile)
	local existing = player:FindFirstChild("leaderstats")
	local folder: Folder
	if existing then
		folder = existing :: Folder
	else
		folder = Instance.new("Folder")
		folder.Name = "leaderstats"
		folder.Parent = player
	end

	local function value(name: string, amount: number)
		local found = folder:FindFirstChild(name)
		local entry: IntValue
		if found then
			entry = found :: IntValue
		else
			entry = Instance.new("IntValue")
			entry.Name = name
			entry.Parent = folder
		end
		entry.Value = amount
	end

	value("Escapes", profile.escapes)
	value("Streak", profile.streak)
	value("Best", math.floor(profile.bestSurvival))
end

function DataService.refreshLeaderstats(player: Player)
	buildLeaderstats(player, DataService.get(player))
end

local function onPlayerAdded(player: Player)
	loading[player] = true
	local profile = loadProfile(player)
	loading[player] = nil

	if not player.Parent then
		return                      -- left while we were loading
	end

	-- Anything recorded against a transient profile while the load was in
	-- flight is folded in rather than dropped. Rare, but it is exactly the
	-- kind of loss nobody ever reproduces.
	local transient = profiles[player]
	if transient then
		profile.escapes += transient.escapes
		profile.catches += transient.catches
		profile.assists += transient.assists
		profile.rounds += transient.rounds
		profile.streak = math.max(profile.streak, transient.streak)
		profile.bestStreak = math.max(profile.bestStreak, transient.bestStreak)
		profile.bestSurvival = math.max(profile.bestSurvival, transient.bestSurvival)
	end

	profiles[player] = profile
	buildLeaderstats(player, profile)
end

local function onPlayerRemoving(player: Player)
	saveProfile(player, true)
	profiles[player] = nil
	loading[player] = nil
end

function DataService.start()
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(Config.DATASTORE_NAME)
	end)

	if ok and result then
		store = result
		storeOk = true
	else
		warn("[Sounder] DataStore unavailable; running with in-memory profiles only.")
	end

	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end
	Players.PlayerAdded:Connect(function(player)
		task.spawn(onPlayerAdded, player)
	end)
	Players.PlayerRemoving:Connect(onPlayerRemoving)

	-- periodic autosave, so a crash costs at most DATA_AUTOSAVE seconds
	task.spawn(function()
		while true do
			task.wait(Config.DATA_AUTOSAVE)
			for _, player in Players:GetPlayers() do
				if profiles[player] then
					task.spawn(saveProfile, player, false)
				end
			end
		end
	end)

	-- The other half of the shutdown story. Without this, a server restart
	-- loses the last round for everyone still inside.
	game:BindToClose(function()
		if RunService:IsStudio() and not storeOk then
			return
		end

		local pending = 0
		for _, player in Players:GetPlayers() do
			if profiles[player] then
				pending += 1
				task.spawn(function()
					saveProfile(player, true)
					pending -= 1
				end)
			end
		end

		local deadline = os.clock() + Config.SHUTDOWN_BUDGET
		while pending > 0 and os.clock() < deadline do
			task.wait(Config.ROUND_TICK)
		end
	end)
end

return DataService
