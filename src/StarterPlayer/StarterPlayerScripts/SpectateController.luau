--!strict
-- StarterPlayerScripts/SpectateController.luau
--
-- A caught player gets a camera locked to ESCAPED players (2.3).
--
-- That restriction is the point, not a limitation: a caught player who could
-- watch the people still inside would just call out directions over voice,
-- and the whole information economy of the game would collapse. If nobody has
-- escaped yet, there is nothing to watch.
--
-- Not in the section 3.1 module list; the alternative was another hundred
-- lines inside init.client.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Config)

local player = Players.LocalPlayer

local Spectate = {}

local index = 1
local active = false

local function escapedPlayers(): { Player }
	local out: { Player } = {}
	for _, other in Players:GetPlayers() do
		if other ~= player and other:GetAttribute("SounderStatus") == "Escaped" then
			table.insert(out, other)
		end
	end
	table.sort(out, function(a, b)
		return a.UserId < b.UserId
	end)
	return out
end

local function apply()
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end

	if not active then
		local character = player.Character
		local own = character and character:FindFirstChildOfClass("Humanoid")
		if own then
			camera.CameraSubject = own
		end
		return
	end

	local list = escapedPlayers()
	if #list == 0 then
		return
	end

	index = ((index - 1) % #list) + 1
	local target = list[index]
	local character = target.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		camera.CameraSubject = humanoid
	end
end

function Spectate.setStatus(status: string)
	local next = status == "Caught"
	if next ~= active then
		active = next
		index = 1
	end
	apply()
end

function Spectate.bind()
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if processed or not active then
			return
		end
		if input.KeyCode == Enum.KeyCode.RightBracket then
			index += 1
			apply()
		elseif input.KeyCode == Enum.KeyCode.LeftBracket then
			index -= 1
			apply()
		end
	end)

	Players.PlayerRemoving:Connect(function()
		if active then
			task.defer(apply)
		end
	end)

	task.spawn(function()
		while true do
			task.wait(Config.SPECTATE_REFRESH)
			if active then
				apply()      -- pick up newly escaped players and respawns
			end
		end
	end)
end

return Spectate
