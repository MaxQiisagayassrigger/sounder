--!strict
-- ServerScriptService/ScoreService.luau
--
-- Escapes, survival time, assists. Round-scoped tallies live here; anything
-- that has to outlive the server goes straight into the player's DataService
-- profile as it happens, so a crash mid-round costs one round and not ten.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Config)

local DataService = require(script.Parent.DataService)

export type Summary = {
	participants: number,
	escaped: number,
	caught: number,
	ratio: number,
}

local ScoreService = {}

local escapedThisRound: { [Player]: number } = {}    -- player -> seconds left
local caughtThisRound: { [Player]: number } = {}     -- player -> seconds survived
local assistsThisRound: { [Player]: number } = {}
local participants: { [Player]: boolean } = {}

function ScoreService.beginRound(players: { Player })
	table.clear(escapedThisRound)
	table.clear(caughtThisRound)
	table.clear(assistsThisRound)
	table.clear(participants)

	for _, player in players do
		participants[player] = true
	end
end

function ScoreService.addParticipant(player: Player)
	participants[player] = true
end

function ScoreService.recordEscape(player: Player, secondsLeft: number)
	if escapedThisRound[player] then
		return
	end
	escapedThisRound[player] = secondsLeft
	participants[player] = true

	local profile = DataService.get(player)
	profile.escapes += 1
	profile.rounds += 1
	profile.streak += 1
	profile.bestStreak = math.max(profile.bestStreak, profile.streak)

	local survived = Config.ROUND_TIME - secondsLeft
	profile.bestSurvival = math.max(profile.bestSurvival, survived)

	DataService.refreshLeaderstats(player)
end

function ScoreService.recordCaught(player: Player, survivedSeconds: number)
	if caughtThisRound[player] or escapedThisRound[player] then
		return
	end
	caughtThisRound[player] = survivedSeconds
	participants[player] = true

	local profile = DataService.get(player)
	profile.catches += 1
	profile.rounds += 1
	profile.streak = 0
	profile.bestSurvival = math.max(profile.bestSurvival, survivedSeconds)

	DataService.refreshLeaderstats(player)
end

function ScoreService.recordAssist(player: Player)
	assistsThisRound[player] = (assistsThisRound[player] or 0) + 1

	local profile = DataService.get(player)
	profile.assists += 1
end

function ScoreService.hasEscaped(player: Player): boolean
	return escapedThisRound[player] ~= nil
end

function ScoreService.hasResolved(player: Player): boolean
	return escapedThisRound[player] ~= nil or caughtThisRound[player] ~= nil
end

function ScoreService.endRound(): Summary
	local total, escaped, caught = 0, 0, 0

	for player in participants do
		if player.Parent then
			total += 1
			if escapedThisRound[player] then
				escaped += 1
			elseif caughtThisRound[player] then
				caught += 1
			end
		end
	end

	return {
		participants = total,
		escaped = escaped,
		caught = caught,
		ratio = if total > 0 then escaped / total else 0,
	}
end

return ScoreService
