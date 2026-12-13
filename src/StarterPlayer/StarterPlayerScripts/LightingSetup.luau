--!strict
-- StarterPlayerScripts/LightingSetup.luau
--
-- Darkness is six properties, not one. Setting ClockTime to midnight gets you
-- dim blue. Check all of these before concluding the reveal is broken.

local Lighting = game:GetService("Lighting")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Config)

local LightingSetup = {}

function LightingSetup.apply()
	Lighting.Ambient                  = Color3.new(0, 0, 0)
	Lighting.OutdoorAmbient           = Color3.new(0, 0, 0)
	Lighting.Brightness               = 0
	Lighting.EnvironmentDiffuseScale  = 0
	Lighting.EnvironmentSpecularScale = 0
	Lighting.GlobalShadows            = false
	Lighting.ClockTime                = 0
	Lighting.FogColor                 = Color3.new(0, 0, 0)
	Lighting.FogEnd                   = 140          -- hides the far reveal edge cheaply

	-- A Sky will still light the scene. Remove it.
	-- Atmosphere does the same thing by a different route, so it goes too.
	for _, child in Lighting:GetChildren() do
		if child:IsA("Sky") or child:IsA("Atmosphere") then
			child:Destroy()
		end
	end

	-- Near-black Neon still writes to the bloom buffer. If the walls glow
	-- faintly when they should be invisible, this is the knob -- not a
	-- ColorCorrection hack.
	for _, child in Lighting:GetDescendants() do
		if child:IsA("BloomEffect") then
			child.Intensity = math.min(child.Intensity, Config.BLOOM_INTENSITY)
		end
	end

	-- Anything added later (a Sky dropped in by a plugin, a Studio default
	-- restored on play) gets the same treatment.
	Lighting.ChildAdded:Connect(function(child)
		if child:IsA("Sky") or child:IsA("Atmosphere") then
			child:Destroy()
		elseif child:IsA("BloomEffect") then
			child.Intensity = math.min(child.Intensity, Config.BLOOM_INTENSITY)
		end
	end)
end

return LightingSetup
