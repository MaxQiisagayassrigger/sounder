--!strict
-- ServerScriptService/init.server.luau
--
-- Boots the services in dependency order. Nothing here does any work of its
-- own -- if you are tempted to add game logic to this file, it belongs in a
-- service instead.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

require(ReplicatedStorage.Remotes)          -- creates the remote instances first

local DataService = require(script.DataService)
local PingService = require(script.PingService)
local RoundService = require(script.RoundService)

DataService.start()                          -- profiles and leaderstats
PingService.start()                          -- remote handlers, hues, sprint watch
RoundService.start()                         -- the clock; starts the first round

print("[Sounder] server up")
