--!strict
-- ReplicatedStorage/Remotes.luau
--
-- Creates (server) or waits for (client) the six remotes from section 3.3.
-- This is the only module in the game with a side effect at require time.
--
--   PingRequested       c -> s   ()                                   server owns the cooldown
--   PingEmitted         s -> all (origin: Vector3, hue: Color3, kind: string)
--   RoundChanged        s -> all (state: string, endsAt: number, seed: number)
--   PlayerEscaped       s -> all (userId, secondsLeft, bankedCharges)
--   AssistPing          c -> s   (cell: Vector2)                      escaped players only
--   HunterStateChanged  s -> all (state: string, position: Vector3)   audio only
--
-- "kind" is "echo" (renders light) or "noise" (renders nothing; heard by the
-- hunter only). It is a string rather than an enum so the payload stays
-- inspectable in the Studio network view.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local FOLDER_NAME = "SounderRemotes"

local NAMES = {
	"PingRequested",
	"PingEmitted",
	"RoundChanged",
	"PlayerEscaped",
	"AssistPing",
	"HunterStateChanged",
}

local Remotes: { [string]: RemoteEvent } = {}

if RunService:IsServer() then
	local folder = ReplicatedStorage:FindFirstChild(FOLDER_NAME)
	if not folder then
		folder = Instance.new("Folder")
		;(folder :: Folder).Name = FOLDER_NAME
		;(folder :: Folder).Parent = ReplicatedStorage
	end

	for _, name in NAMES do
		local remote = folder:FindFirstChild(name)
		if not remote then
			remote = Instance.new("RemoteEvent")
			;(remote :: RemoteEvent).Name = name
			;(remote :: RemoteEvent).Parent = folder
		end
		Remotes[name] = remote :: RemoteEvent
	end
else
	local folder = ReplicatedStorage:WaitForChild(FOLDER_NAME)
	for _, name in NAMES do
		Remotes[name] = folder:WaitForChild(name) :: RemoteEvent
	end
end

return Remotes
