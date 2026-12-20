--!strict
-- ReplicatedStorage/Config.luau
--
-- Every tunable in the game lives here. There are no magic numbers anywhere
-- else in the codebase -- if you need one, add it to this table.
--
-- The first block is section 3.4 of SOUNDER-SPEC.md, unchanged. Everything
-- under "ADDED" is a number the build needed that 3.4 did not carry; each one
-- is grouped and commented so the delta from the spec stays reviewable.

return table.freeze({
	----------------------------------------------------------------------
	-- SPEC 3.4 -- unchanged
	----------------------------------------------------------------------

	-- ping
	PING_COOLDOWN          = 2.5,   -- seconds; long enough that a ping is a decision
	PING_RADIUS            = 60,    -- studs; about four cells of sight
	WAVE_SPEED             = 90,    -- studs/sec; edge reached in ~0.7s
	FADE_TIME              = 1.6,   -- seconds; how long the snapshot lasts
	LIT                    = Color3.fromRGB(224, 160, 60),
	DARK                   = Color3.fromRGB(2, 3, 3),

	-- player noise
	SPRINT_NOISE_RADIUS    = 25,
	SPRINT_NOISE_INTERVAL  = 0.6,
	WALK_SPEED             = 16,
	SPRINT_SPEED           = 24,

	-- hunter
	HEAR_RADIUS            = 140,   -- deliberately > PING_RADIUS: it hears further than you see
	PATIENCE               = 6,     -- seconds one stimulus holds its claim
	REPATH_INTERVAL        = 0.5,   -- hard cap on ComputeAsync frequency
	SEARCH_TIME            = 8,
	CHASE_TRIGGER_RANGE    = 18,
	CHASE_LOSE_TIME        = 4,
	-- ADDED: hysteresis. 2.4 gives the range that STARTS a chase but not the
	-- one that ends it; using a single value makes chase flicker on the edge.
	CHASE_KEEP_RANGE       = 26,
	CHASE_SPEED_BONUS      = 1.15,
	HUNTER_SPEED_START     = 11,
	HUNTER_SPEED_END       = 19,    -- ramps linearly across the round
	HUNTER_IDLE_SPEED_MULT = 0.5,
	CATCH_RANGE            = 4,
	STUCK_WINDOW           = 1.0,   -- seconds
	STUCK_DISTANCE         = 2,     -- studs moved in that window before we repath

	-- maze
	COLS                   = 21,
	ROWS                   = 21,
	CELL                   = 16,    -- studs; corridors two characters wide
	WALL_HEIGHT            = 14,
	WALL_THICKNESS         = 2,
	BRAID_RATIO            = 0.12,  -- fraction of dead ends reopened into loops

	-- round
	ROUND_TIME             = 300,
	INTERMISSION           = 20,
	MIN_PLAYERS            = 1,
	ASSIST_CHARGE_CAP      = 3,

	----------------------------------------------------------------------
	-- ADDED -- geometry the spec described but did not number
	----------------------------------------------------------------------

	SPAWN_CELL             = Vector2.new(1, 1),
	FLOOR_THICKNESS        = 1,
	FLOOR_INSET            = 0,     -- studs shaved off each floor tile; >0 shows seams
	FLOOR_LIT_MULT         = 0.55,  -- floor reveals dimmer than walls so walls read as walls

	-- the exit is the one non-black object in the game
	EXIT_COLOR             = Color3.fromRGB(70, 235, 175),
	EXIT_SIZE              = 10,
	EXIT_HEIGHT            = 12,
	EXIT_PULSE_TIME        = 1.4,
	EXIT_PULSE_MIN         = 0.35,  -- transparency floor of the pulse
	EXIT_PULSE_MAX         = 0.0,

	-- lobby platform escaped players are moved to
	LOBBY_Y                = -220,
	LOBBY_SIZE             = 72,
	LOBBY_COLOR            = Color3.fromRGB(16, 22, 24),

	----------------------------------------------------------------------
	-- ADDED -- reveal
	----------------------------------------------------------------------

	REVEAL_FALLOFF         = 0.7,   -- brightness exponent from 3.8; lower = flatter light
	REVEAL_HUNTER          = true,  -- "lights whatever it touches" (2.1) includes the hunter
	HUNTER_LIT             = Color3.fromRGB(236, 74, 62),
	BLOOM_INTENSITY        = 0.15,  -- near-black Neon still writes to the bloom buffer

	----------------------------------------------------------------------
	-- ADDED -- player
	----------------------------------------------------------------------

	-- The remote contract (3.3) has no sprint remote, so the server detects
	-- sprinting from actual root velocity rather than trusting a client flag.
	SPRINT_DETECT_SPEED    = 18,    -- studs/sec, between WALK_SPEED and SPRINT_SPEED
	JUMP_POWER             = 0,     -- no jumping; it breaks the maze silhouette
	PLAYER_HUES            = {
		Color3.fromRGB(224, 160, 60),   -- the default LIT amber
		Color3.fromRGB( 96, 196, 232),
		Color3.fromRGB(150, 220, 110),
		Color3.fromRGB(226, 118, 196),
		Color3.fromRGB(240, 208, 100),
		Color3.fromRGB(126, 148, 244),
		Color3.fromRGB(238, 128,  84),
		Color3.fromRGB(120, 228, 200),
	},

	----------------------------------------------------------------------
	-- ADDED -- assist / co-op
	----------------------------------------------------------------------

	-- 2.2 says escaped players "bank their remaining ping charges" but never
	-- says how many a player holds inside the maze (inside, pings are limited
	-- by cooldown only). Charges are therefore earned by escaping early:
	-- one per ASSIST_CHARGE_SECONDS left on the clock, capped at
	-- ASSIST_CHARGE_CAP. See the handover notes -- this is a real open choice.
	ASSIST_CHARGE_SECONDS  = 60,
	ASSIST_COOLDOWN        = 3,     -- seconds between assist pings from one player

	----------------------------------------------------------------------
	-- ADDED -- audio
	----------------------------------------------------------------------
	-- Every SoundId here is engine-local (rbxasset://), NOT a marketplace
	-- upload, because the no-marketplace-assets rule forbids asset ids. They
	-- are placeholders with the right shape, not the right sound. Replacing
	-- these with uploaded audio is the single highest-value change to make.

	SOUND_PING             = "rbxasset://sounds/electronicpingshort.wav",
	PING_VOLUME            = 0.55,
	PING_PITCH             = 0.85,
	PING_ROLLOFF_MIN       = 10,
	PING_ROLLOFF_MAX       = 180,

	-- The ping is a voice, not a beep: a transient, a low body under it, and
	-- a delayed reflection. Each layer is a multiplier on PING_VOLUME /
	-- PING_PITCH, so the whole voice still tunes from the two above.
	PING_BODY_VOLUME_MULT  = 0.65,
	PING_BODY_PITCH_MULT   = 0.5,
	PING_ECHO_VOLUME_MULT  = 0.3,
	PING_ECHO_PITCH_MULT   = 1.0,
	PING_ECHO_DELAY        = 0.18,  -- seconds; out and back
	-- A ping originates at its caster's root, so "closer than this" means it
	-- is yours. Yours starts at your ears; it should not blast them.
	PING_SELF_RADIUS       = 6,     -- studs
	PING_SELF_VOLUME_MULT  = 0.5,
	PING_SELF_PITCH_MULT   = 1.25,

	SOUND_BREATH           = "rbxasset://sounds/uuhhh.mp3",
	BREATH_VOLUME          = 0.65,
	BREATH_PITCH_IDLE      = 0.32,
	BREATH_PITCH_HUNT      = 0.42,
	BREATH_PITCH_CHASE     = 0.58,
	BREATH_ROLLOFF_MIN     = 14,
	BREATH_ROLLOFF_MAX     = 130,

	SOUND_HEARTBEAT        = "rbxasset://sounds/bass.wav",
	HEARTBEAT_RADIUS       = 40,    -- 2.5 / milestone 5: proximity heartbeat
	HEARTBEAT_VOLUME       = 0.5,
	HEARTBEAT_PITCH        = 0.45,
	HEARTBEAT_FAST         = 0.34,  -- seconds between beats at 0 studs
	HEARTBEAT_SLOW         = 1.15,  -- seconds between beats at HEARTBEAT_RADIUS
	-- The second, quieter thump turns the beat into a lub-dub.
	HEARTBEAT_DUB_VOLUME   = 0.3,
	HEARTBEAT_DUB_PITCH    = 0.7,
	HEARTBEAT_DUB_DELAY    = 0.12,  -- seconds after the first thump

	SOUND_ESCAPE           = "rbxasset://sounds/electronicpingshort.wav",
	ESCAPE_PITCH           = 1.7,
	SOUND_CAUGHT           = "rbxasset://sounds/uuhhh.mp3",
	CAUGHT_PITCH           = 0.7,

	-- Hunter state cues. HunterStateChanged fires only on a transition, so
	-- these are one-shots layered over the continuous breathing.
	HUNTER_ALERT_VOLUME       = 0.35,  -- Investigate / Search: a low pulse
	HUNTER_ALERT_PITCH        = 0.3,
	HUNTER_ALERT_SEARCH_PITCH = 0.42,  -- Search is nearer than Investigate
	HUNTER_STING_VOLUME       = 0.85,  -- Chase: a sub drop ...
	HUNTER_STING_PITCH        = 0.45,
	HUNTER_STING_SHARP_VOLUME = 0.5,   -- ... with a sharp edge on top
	HUNTER_STING_SHARP_PITCH  = 1.5,

	-- Walls have CanQuery = false, so occlusion cannot be a raycast. It is
	-- counted off the grid the client already derived from the seed.
	OCCLUSION_PER_WALL     = 0.42,  -- volume multiplier per wall the line crosses
	OCCLUSION_SAMPLE       = 0.25,  -- fraction of a cell per sample along the line
	OCCLUSION_INTERVAL     = 0.12,  -- seconds between occlusion recalculations
	OCCLUSION_FLOOR        = 0.07,  -- never fully silent; the breathing is the counterplay

	----------------------------------------------------------------------
	-- ADDED -- HUD (all built in code; no .rbxm anywhere)
	----------------------------------------------------------------------

	HUD_FONT               = Enum.Font.Code,
	HUD_INK                = Color3.fromRGB(226, 232, 228),
	HUD_DIM                = Color3.fromRGB(112, 124, 120),
	HUD_WARN               = Color3.fromRGB(236, 116, 92),
	HUD_CLOCK_SIZE         = 30,
	HUD_TEXT_SIZE          = 16,
	HUD_WARN_SECONDS       = 30,    -- clock turns HUD_WARN below this

	HUD_MARGIN             = 18,    -- pixels from the screen edge
	HUD_ROW                = 20,
	HUD_CLOCK_ROW          = 34,
	HUD_CLOCK_WIDTH        = 200,
	HUD_STATE_WIDTH        = 320,
	HUD_WIDE               = 480,
	HUD_PANEL_WIDTH        = 220,
	HUD_PANEL_HEIGHT       = 260,
	HUD_PANEL_DIM          = 0.35,
	HUD_LIST_GAP           = 2,
	HUD_ESCAPED_ROW        = 18,
	HUD_STATUS_LIFT        = 40,    -- charges sit this far above the status line

	RING_SEGMENTS          = 48,    -- the cooldown ring is 48 frames on a circle
	RING_RADIUS            = 44,
	RING_DOT               = 5,
	RING_INSET             = 26,    -- pixels from the bottom-right corner
	RING_ON_ALPHA          = 0.05,
	RING_OFF_ALPHA         = 0.8,

	MINIMAP_PIXELS         = 300,   -- escaped players' assist picker
	MINIMAP_WALL           = 2,

	----------------------------------------------------------------------
	-- ADDED -- round flow
	----------------------------------------------------------------------

	GENERATING_TIME        = 2,     -- how long the Generating banner holds
	ENDING_TIME            = 7,
	HUNTER_SPAWN_MIN_CELLS = 8,     -- manhattan cells between spawn and hunter
	SPEED_RAMP_INTERVAL    = 1,     -- 3.9: "evaluated once a second"
	ROUND_TICK             = 0.1,   -- resolution of the round loop
	SPAWN_SETTLE           = 0.2,   -- grace after CharacterAdded before relocating
	SPECTATE_REFRESH       = 1,
	PING_SOUND_LIFETIME    = 6,
	SHUTDOWN_BUDGET        = 20,    -- seconds BindToClose will wait for writes

	----------------------------------------------------------------------
	-- ADDED -- pathfinding agent
	----------------------------------------------------------------------

	AGENT_RADIUS           = 2.5,
	AGENT_HEIGHT           = 5,
	AGENT_CAN_JUMP         = false,
	WAYPOINT_SPACING       = 4,
	WAYPOINT_REACHED       = 3,     -- studs
	ARRIVE_CELLS           = 0.5,   -- cells; close enough to count as arrived
	SEARCH_ARRIVE_CELLS    = 0.6,
	PATROL_REPICK          = 6,     -- seconds before Idle picks a new patrol cell

	----------------------------------------------------------------------
	-- ADDED -- milestone 6: persistence and escalation
	----------------------------------------------------------------------

	DATASTORE_NAME         = "SounderProfiles_v1",
	DATA_RETRIES           = 5,
	DATA_RETRY_BASE        = 0.5,   -- seconds; doubled each attempt
	DATA_AUTOSAVE          = 120,
	SESSION_LOCK_STALE     = 90,    -- seconds before another server may steal a lock

	-- Difficulty is a multiplier on the hunter's speed ramp and hearing,
	-- nudged by how many players escaped last round.
	DIFFICULTY_START       = 1.0,
	DIFFICULTY_MIN         = 0.8,
	DIFFICULTY_MAX         = 1.6,   -- the ceiling; round twenty is still a game
	DIFFICULTY_STEP        = 0.08,
	ESCAPE_TARGET_RATIO    = 0.5,   -- above this, next round gets harder
})
