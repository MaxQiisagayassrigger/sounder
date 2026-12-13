# Milestone prompts

Six prompts, one per milestone. **Paste them one at a time.** Each is scoped so
that the agent builds that milestone and nothing beyond it, and each ends with
its "done when" so you know what you're judging.

`CLAUDE.md` carries the standing rules — no `Highlight`, every number in
`Config`, server owns truth, absolute `endsAt`, `Grid` not Workspace, no
redesigning in silence, no marketplace assets, no `.rbxm`. Claude Code loads it
automatically, so the prompts below don't repeat it; they only carry what is
specific to their milestone.

Don't start a milestone until the previous one's "done when" is actually true
in Studio. The feel of the ping has to be right before the maze lands on it.

---

## 01 — One dark room, one ping

```
Build milestone 1 of the Roblox game described in SOUNDER-SPEC.md (in this repo).

Scope: ONLY milestone 1 — "One dark room, one ping". Do not build the maze
generator, the hunter, the round loop, or any UI beyond a cooldown indicator.

Deliver:
1. A Rojo project (default.project.json) targeting Roblox Studio, with the
   folder layout from section 3.1 — but only create the modules milestone 1
   needs: Config, Remotes, Grid, LightingSetup, RevealController, InputController,
   and a minimal server script.
2. Config.luau exactly as written in section 3.4.
3. LightingSetup.luau exactly as written in section 3.7 — all six properties.
4. A hand-built test room: a 5x5 grid of Neon wall parts on Config.CELL spacing,
   built in code by a server script at startup, each one registered with Grid.
5. The ping: E on desktop, a screen button on mobile. Client asks the server,
   the server enforces PING_COOLDOWN and broadcasts PingEmitted, every client
   runs RevealController.play. The sweep delay must be distance / WAVE_SPEED
   and the brightness falloff must match section 3.8.

Constraints:
- Luau with --!strict at the top of every module.
- No marketplace assets, no plugins, no external models.
- Every number comes from Config. If you need a number that isn't there, add it
  to Config rather than inlining it.
- Grid.wallsWithin must be the bucket lookup from section 3.6, not a Workspace scan.
- Do not use Highlight instances anywhere.

When it runs: tell me exactly what to do in Studio to test it, list every number
in Config you think is wrong after building it and in which direction, and list
anything you had to decide that the spec left open.
```

**Done when:** pressing E feels good enough that you press it again without a
reason to.

---

## 02 — Maze generation and the exit

```
Build milestone 2 of SOUNDER-SPEC.md. Milestone 1 is done and in the repo.

Scope: ONLY milestone 2 — "Maze generation and the exit". No round loop, no
clock, no hunter, no scoring, no HUD beyond the cooldown indicator milestone 1
already has. Single player is fine; don't build for eight yet.

Deliver:
1. MazeGen.luau exactly as written in section 3.5 — pure, deterministic, no
   Instances. Do not skip or reweight the braid.
2. Grid.luau exactly as written in section 3.6, replacing whatever minimal
   version milestone 1 needed.
3. MazeService.luau with build(seed) and clear(). It turns a Grid into parts:
   Neon, Config.DARK, Anchored, CastShadow = false, CanQuery = false, each one
   registered with Grid. Include a floor and a closed perimeter.
4. Spawn at cell (1,1). The exit goes in MazeGen.farthestFrom(grid, (1,1)) and
   is the one non-black object in the game — pick something readable in a scene
   with no lights and say what you picked and why.
5. A server-side chat command that regenerates from a new seed (and accepts an
   explicit seed, so a bad layout can be reproduced). It must clear the old
   parts and Grid buckets, rebuild, and move players to the new spawn.
6. Retire milestone 1's hand-built room. The ping now reveals maze walls with
   no change to RevealController.

Verify before you hand it back: the same seed produces the identical grid twice,
and clear() leaves no orphaned parts or stale Grid buckets after ten rebuilds.

When it runs: Studio steps to test it, every Config number you now think is
wrong and in which direction, and anything the spec left open that you decided.
```

**Done when:** you can regenerate ten times and walk out of all ten, and the
braid ratio visibly produces loops.

---

## 03 — Round loop and HUD

```
Build milestone 3 of SOUNDER-SPEC.md. Milestones 1 and 2 are done and in the repo.

Scope: ONLY milestone 3 — "Round loop and HUD". Still no hunter; this milestone
is the shell. No assist ping (bank the charges, don't build spending them), no
spectating, no persistence, no difficulty scaling.

Deliver:
1. RoundService.luau: the Intermission / Generating / Playing / Ending state
   machine, driving MazeService.build and clear. getState() and a .StateChanged
   signal, per section 3.2. Rounds start with MIN_PLAYERS and roll into the
   next one on their own.
2. Signal.luau — write it, don't require one.
3. The RoundChanged remote per section 3.3: state, endsAt, seed. endsAt is
   absolute, from workspace:GetServerTimeNow(). Never send a remaining count.
   A client joining mid-round gets the current state and the same endsAt.
4. Escape: touching the exit part fires PlayerEscaped (userId, secondsLeft,
   bankedCharges), moves the player to a lobby platform, and banks their
   remaining ping charges capped at ASSIST_CHARGE_CAP. Banked charges are
   tracked and displayed but cannot be spent yet.
5. HudController.luau, built entirely in code: the round clock derived from
   endsAt, the ping cooldown ring, and the escaped list. Nothing in a .rbxm.
6. Round end on all players escaped or the ROUND_TIME expiry, whichever first.
   Anyone still inside at expiry is scored as caught.

When it runs: Studio steps to test it, every Config number you now think is
wrong and in which direction, and anything the spec left open that you decided.
```

**Done when:** the game plays a full five-minute round solo, ends, and starts a
new one cleanly with a fresh seed.

---

## 04 — The hunter

```
Build milestone 4 of SOUNDER-SPEC.md. Milestones 1 through 3 are done and in
the repo.

Scope: ONLY milestone 4 — "The hunter". No assist ping, no per-player ping hues,
no spectator camera work beyond what a catch minimally needs, no persistence.

Deliver:
1. HunterService.luau: one hunter, spawned per round in a cell far from the
   player spawn. A humanoid rig built in code — no marketplace model.
2. The stimulus model from section 3.9. Pings are stimuli that compete, not
   triggers that fire: the loudest recent one wins, and PATIENCE decides when a
   stale claim can be outbid. A footstep must not be able to yank it off a loud
   lead.
3. The four states from section 2.4 — Idle, Investigate, Search, Chase — with
   the exact transitions in that table, and the speed ramp from section 3.9
   evaluated once a second from RoundService.
4. PathfindingService with the rate cap (REPATH_INTERVAL) and the stuck detector
   from section 3.9. Right-angle mazes are the worst case for Roblox
   pathfinding; assume it will wedge and handle it.
5. Sprint: SPRINT_SPEED on shift, emitting a noise stimulus every
   SPRINT_NOISE_INTERVAL with loudness SPRINT_NOISE_RADIUS / HEAR_RADIUS and
   kind "noise" — heard by the hunter, rendered by nobody. Walking is silent.
6. THE BREATHING SOUND SHIPS IN THIS MILESTONE, NOT LATER. Being able to locate
   the hunter by ear is the only information the player gets for free; without
   it the hunter is just unfair. A 3D-attached looping sound on the rig, audible
   in Idle, with the state changes cued through HunterStateChanged (audio only —
   nothing that a client could render as a position marker).
7. Catch at CATCH_RANGE: the player becomes a spectator and the round-end
   condition from milestone 3 now counts catches.

It has no line-of-sight advantage, no aimbot, and no knowledge of player
positions except through stimuli. If it turns out too weak, that is a note in
your reply about which Config numbers to change and in which direction — not a
fallback in the code. Do not give it a shortcut to a player position under any
condition.

When it runs: Studio steps to test it, every Config number you now think is
wrong and in which direction, and anything the spec left open that you decided.
```

**Done when:** you can ping from one corner, run to another, and watch it commit
to the wrong place.

---

## 05 — Co-op layer

```
Build milestone 5 of SOUNDER-SPEC.md. Milestones 1 through 4 are done and in
the repo.

Scope: ONLY milestone 5 — "Co-op layer". No persistence, no leaderstats, no
per-round difficulty scaling.

Deliver:
1. Multiple players through the whole round: joins during Intermission, joins
   mid-round as spectators, leaves at any point without breaking round end.
2. Per-player ping hues — deterministic from userId so the same player is the
   same colour to everyone, and passed as the hue argument PingEmitted already
   carries. Add the palette to Config.
3. Spectating after a catch: a free camera locked to escaped players, cycling
   between them.
4. The assist ping: the AssistPing remote (client -> server, cell: Vector2).
   Escaped players only, spending from the bank built in milestone 3. The server
   re-checks both that the player has escaped and that the bank has a charge —
   the client's copy of either is cosmetic. It resolves the cell to a world
   origin and broadcasts PingEmitted like any other ping. It costs the trapped
   player nothing, and the hunter hears it exactly as it hears a normal ping.
5. Audio pass: occlusion on the hunter's breathing, and a proximity heartbeat
   within 40 studs. Both radii into Config.

When it runs: Studio steps to test it with two clients (say exactly how to run
two players in Studio), every Config number you now think is wrong and in which
direction, and anything the spec left open that you decided.
```

**Done when:** two people in one round argue about whose ping brought it over.

---

## 06 — Persistence and escalation

```
Build milestone 6 of SOUNDER-SPEC.md. Milestones 1 through 5 are done and in
the repo.

Scope: ONLY milestone 6 — "Persistence and escalation". This is the last
milestone; still don't add anything the spec doesn't ask for.

Deliver:
1. DataService.luau: DataStore access wrapped in pcall with exponential backoff
   and retries, plus a session lock so two servers can't write the same profile.
2. Writes on PlayerRemoving AND game:BindToClose — otherwise a shutdown eats the
   last round for everyone still in it.
3. Persisted per player: escapes, catches, best survival time, current escape
   streak, longest escape streak. Surfaced as leaderstats.
4. Per-round difficulty scaling driven by how many players escaped the previous
   round, applied to the hunter's speed ramp and hearing. Every scaling number
   and every clamp goes in Config — including the ceiling, so round twenty is
   still a game.
5. The scaling has to be legible to the player: say what you did to communicate
   the current difficulty, and keep it to the HUD you already have.

DataStores are off by default in Studio — say which Game Settings toggle to flip
and how to verify a write actually landed.

When it runs: Studio steps to test it, every Config number you now think is
wrong and in which direction, and anything the spec left open that you decided.
```

**Done when:** stats survive a server restart, and round eight is meaningfully
harder than round one.
