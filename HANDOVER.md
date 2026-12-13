# Handover — all six milestones

Rule 8: I cannot run Roblox Studio, so **nothing below has been playtested and
I am not claiming any of it works.** There is also no Luau toolchain on this
machine — no `rojo`, no `luau-analyze`, no Homebrew to install them — so the
code has not been typechecked or even syntax-checked by a real parser. What it
has had is a structural pass (block and bracket balance on all 19 files, every
`Config.*` reference resolved against the table, every `require` resolved
against a real file, every cross-module call resolved against an export).
Expect the first `rojo build` to surface `--!strict` complaints.

**Rule 1 was overridden on your instruction.** You asked for the game, so all
six milestones are here, built through rather than roughed in. The cost is the
one rule 1 names: the ping's feel was never judged before the maze, the hunter
and the round loop were stacked on top of it. If `WAVE_SPEED` and `FADE_TIME`
turn out wrong, they are now wrong underneath five other systems.

---

## 1. Getting it into Studio

There is no Rojo on this machine, so **the project file is unverified** — it is
the first thing to check.

```bash
rojo serve
```

Then in Studio: Plugins → Rojo → Connect. Or build a place file directly:

```bash
rojo build -o Sounder.rbxl
```

The tree it produces:

| Studio location | From |
|---|---|
| `ReplicatedStorage.Config` / `.Remotes` / `.MazeGen` / `.Grid` / `.Signal` | mapped one file each, so `require(ReplicatedStorage.Config)` reads exactly as section 3.8 writes it |
| `ServerScriptService.Sounder` | a **Script** (from `init.server.luau`) with the six services as ModuleScript children |
| `StarterPlayer.StarterPlayerScripts.Sounder` | a **LocalScript** with the six controllers as children |

That Script-with-children shape is how Rojo maps a directory containing an
`init.server.luau`, and it is why every server module says
`require(script.Parent.MazeService)` — `script.Parent` is the `Sounder` Script.

**Before the first run:** Game Settings → Security → Enable Studio Access to
API Services, if you want milestone 6 to actually persist. With it off the game
still runs — `DataService` degrades to in-memory profiles and warns once.

---

## 2. Testing it, milestone by milestone

Run each of these as a separate check. If one fails, the ones after it will
fail for reasons that have nothing to do with their own code.

### 01 — the ping

1. Press Play. The screen should be **black**, not dark blue. If it is blue,
   the problem is in `LightingSetup` and it is one of the six properties.
2. Press **E**. Walls should flare amber outward from you and fade.
3. Watch the *edge* of the reveal, not the centre. The sweep is
   `distance / WAVE_SPEED`; at the shipped 90 studs/sec the 60-stud edge lights
   0.67s in. If it reads as "everything lit at once", `WAVE_SPEED` is too high.
4. Press E repeatedly. Confirm it refuses inside 2.5s — the ring in the
   bottom-right fills as the cooldown runs down.
5. Console should print `[Sounder] server up` and `[Sounder] client up`.

### 02 — the maze

1. In the Command Bar with the game running:
   `workspace.Maze.Seed.Value` — that is the round's seed.
2. `#workspace.Maze.Walls:GetChildren()` — expect roughly 450–500 walls, plus
   441 floor tiles under `workspace.Maze.Floors`.
3. Walk from spawn (cell 1,1) and find the pulsing green ball. It is the only
   non-black object in the game and it sits at the BFS-farthest cell.
4. **Check the braid.** In the Command Bar:
   ```lua
   local M = require(game.ReplicatedStorage.MazeGen)
   local g = M.generate(workspace.Maze.Seed.Value, 21, 21)
   local dead = 0
   for y = 1, 21 do for x = 1, 21 do
     local w = 0
     for _, d in {"N","E","S","W"} do if g[y][x][d] then w += 1 end end
     if w == 3 then dead += 1 end
   end end
   print("dead ends remaining:", dead)
   ```
   Compare against a run with `BRAID_RATIO = 0`. The braided count should be
   noticeably lower. If it is not, the braid is not running.
5. Let the round end and a new one start; confirm `Grid.count()` does not grow
   across rebuilds:
   `print(require(game.ReplicatedStorage.Grid).count())` — server side, via a
   Script, since Grid is per-peer state.

### 03 — the round loop

1. Watch the clock at the top. It is derived from an absolute `endsAt` every
   frame, so: pause the server in the debugger for a few seconds, resume, and
   the clock should **jump to the correct time**, not resume where it stopped.
   That is the whole point of not sending a countdown.
2. Touch the exit. You should be moved to a dark platform 220 studs below the
   maze, appear in the ESCAPED list top-right, and get an assist-charge count.
3. Let a round run to expiry without escaping. You should be scored as caught.
4. Confirm the next round has a different seed and a different exit.

### 04 — the hunter

1. `workspace.Hunter` should exist during a round. It is a code-built R6 rig.
2. **The breathing is the test.** Stand still with the game quiet and turn.
   The breath is a 3D Sound on the rig, replicated from the server, so it
   should pan and get louder as it approaches. If you cannot hear it at all,
   the `rbxasset://` placeholder is the first suspect (see §4).
3. **The decoy test — this is milestone 4's "done when".** Ping in one corner,
   immediately walk (do not sprint) to another. Watch `workspace.Hunter`'s
   position in the Explorer, or add a temporary print in `setState`. It should
   commit to where you pinged, arrive, sweep three cells, and give up.
4. Sprint (Shift) and confirm it reacts without any light appearing — sprint
   emits a `"noise"` ping, which renders nothing.
5. Ping while it is investigating a *louder* nearer ping and confirm it does
   **not** switch until `PATIENCE` (6s) has expired on the first one.
6. Let it reach you. Catch is at 4 studs and applies in every state.

### 05 — co-op

Two clients: Test → Players → 2, then Start.

1. Confirm the two players ping in different colours.
2. Have player A escape. A gets a maze minimap bottom-left, drawn in code from
   the round seed. B does not.
3. A clicks a cell near B. B should see that corridor light up in A's colour,
   and A's charge count should drop by one.
4. Confirm the hunter hears the assist ping — that is the argument the feature
   exists to create.
5. Have B get caught. B's camera should lock to A. `[` and `]` cycle. B must
   **not** be able to watch anyone still inside; that restriction is the point.

### 06 — persistence

1. With API services enabled, escape once, then stop and restart the server.
   Your `leaderstats` Escapes should survive.
2. Force the shutdown path: escape, then use Studio's stop button while still
   in the round. `BindToClose` should still write.
3. Escape several rounds in a row and watch the hunter get faster. Difficulty
   moves `DIFFICULTY_STEP` (0.08) per round toward `DIFFICULTY_MAX` (1.6).

---

## 3. Config numbers I now think are wrong

Ordered by how confident I am. I have read every line of the mechanic and
none of it in motion, so treat these as priors, not findings.

### Change these first

**`BRAID_RATIO = 0.12` — too low. Try 0.20–0.25.**
A 21×21 recursive backtracker leaves roughly 90–110 dead ends; reopening 12%
of them adds about a dozen loops across 441 cells. Your own spec says loops are
the difference between tense and unfair, and a dozen is not many places to
break pursuit. This is the single number I would change before playing.

**`HUNTER_SPEED_END = 19` contradicts section 2.4.**
2.4 says the hunter is "faster than [a sprinting player] by minute four".
`SPRINT_SPEED` is 24. At t = 1 the hunter reaches 19. It is never faster than a
sprinting player — not at minute four, not ever. Either `HUNTER_SPEED_END`
wants to go to about **26**, or `SPRINT_SPEED` comes down to about **18**. I did
not pick one; the two readings make very different games.

**`HUNTER_IDLE_SPEED_MULT = 0.5` — too low. Try 0.65.**
Idle speed is `11 × 0.5 = 5.5` studs/sec. Crossing the 336-stud maze at that
rate takes a minute, so a patrolling hunter is nearly stationary and the
Idle state stops being a threat you can wander into.

### Watch these

**`FADE_TIME = 1.6` — probably wants to go up, 2.2–2.6.**
Quart-Out spends most of its travel early: the snapshot is more than half gone
in the first 0.4s. With `PING_COOLDOWN` at 2.5 there is a stretch of total
darkness every cycle. If you would rather keep 1.6, change the easing to
`Enum.EasingStyle.Linear` instead — same lifetime, much more of it visible.

**`WAVE_SPEED = 90` — probably wants to go down, 55–70.**
The 60-stud edge lights 0.67s after the centre. That is fast enough that the
sweep may read as a flash rather than a wave, which is the one thing milestone
1 exists to get right.

**`HEAR_RADIUS = 140` — may be too much of a 21×21 map.**
The maze is 336 studs across, 475 on the diagonal. A 140-stud hearing radius
covers a large fraction of it, so almost any ping is heard. That is the stated
intent ("deliberately further than you can see"), but if the hunter feels
omnipresent, this is the knob, down toward 110 — not `PATIENCE`.

**`CATCH_RANGE = 4` — may be unreachable.**
`AGENT_RADIUS` is 2.5 and a character is roughly 2 studs across, so
pathfinding may hold the hunter at about 4 studs and never close. If catches
never land, go to 5 before suspecting the state machine.

### Fine as they are

`PING_COOLDOWN`, `PING_RADIUS`, `SEARCH_TIME`, `ROUND_TIME`, `PATIENCE`,
`REPATH_INTERVAL`, the `STUCK_*` pair, and the `DIFFICULTY_*` group — 7 rounds
at 0.08 lands round eight at 1.56 against a 1.6 ceiling, which is exactly the
"meaningfully harder" milestone 6 asks for.

Everything I added is a guess by construction: `FLOOR_LIT_MULT`,
`OCCLUSION_PER_WALL`, `ASSIST_CHARGE_SECONDS`, `CHASE_KEEP_RANGE`, and the
whole audio block.

---

## 4. Things the spec left open that I had to decide

### Sound is the weakest part of this build

No marketplace assets means no asset IDs, and Roblox has no way to synthesise
audio. Every sound is therefore an **engine-local `rbxasset://` placeholder**:
`electronicpingshort.wav` for the ping, `uuhhh.mp3` pitched to 0.32 and looped
for the breathing, `bass.wav` for the heartbeat. They are the right *shape* and
they are almost certainly not the right *sound*, and section 2.4 is explicit
that the breathing is the counterplay rather than decoration. If any path
strings turn out to be wrong the Sounds just fail silently — check the Output.

**Uploading five real audio files and swapping the five `SOUND_*` keys in
Config is the highest-value change available to this build.** It is also the
one place where the no-marketplace rule costs the game something real, which
you may want to carve an exception for.

### No remote says "you were caught"

Section 3.3 has six remotes and none of them can tell a client its own status,
which milestones 4 and 5 both need. Rather than add a seventh, per-player state
rides on **Player attributes** — `SounderStatus` (`Lobby`/`Inside`/`Escaped`/
`Caught`), `SounderCharges`, `SounderHue`. Server-written, engine-replicated,
readable by every client, which the escaped list and the spectate target list
both wanted anyway. The six remotes are otherwise exactly as specified. If you
would rather have the seventh remote, `RoundService.setStatus` is the one place
to change.

### How many charges a player banks

2.2 says escaped players bank "their remaining ping charges", but nothing in
the spec gives a player a charge count inside the maze — in there, pings are
limited by cooldown alone. So charges are **earned by escaping early**: one per
`ASSIST_CHARGE_SECONDS` (60) still on the clock, capped at 3. It fits the
`PlayerEscaped` payload carrying `secondsLeft`, and it makes escaping fast
worth something. It is a real invention though, and the alternative reading —
a fixed pool of pings per round, with the cooldown on top — is a different and
arguably better game.

### Where an assist ping's cell comes from

`AssistPing` carries a `cell: Vector2`, so something has to pick one. Escaped
players get a **maze minimap drawn in code from the round seed** — which is
what the seed is on the wire for; the client runs the same `MazeGen` and gets
the same topology. Trapped players do not get it. An exploiter can of course
run `MazeGen` themselves at any time, exactly as they can raise `Brightness`;
Part 5 already concedes that fight.

### The hunter, and four judgement calls inside it

**Chase is entered only from Search**, because that is literally what the 2.4
table says. I think this is too weak and it is the thing I would change first
after the braid ratio: a hunter that walks straight past you while Investigating
and does not react is strange, and Chase will fire rarely. It is left as
written. Catch, separately, applies in **every** state — 2.3 states it as a
proximity outcome, not a Chase outcome.

**The speed formula in 3.9 looks like a typo.** As written,
`CHASE_SPEED_BONUS` multiplies only the ramp term, so at t = 0 a chase is no
faster than a walk and the bonus grows with round time. I implemented it
exactly as printed. The fix, if you agree, is one line in
`HunterService.applySpeed`: multiply the whole expression instead of the delta.

**`CHASE_KEEP_RANGE = 26` is mine.** 2.4 gives the range that starts a chase
(18) but not the one that ends it, and using a single value makes Chase
flicker on and off at the boundary.

**Idle patrols the whole maze.** `pickHunterCell` keeps its distance from spawn
for the *initial* placement only; patrol uses a separate `pickRandomCell`, or
the hunter would never wander into the half of the maze you start in.

### Breathing, and why occlusion is not a raycast

The breathing Sound is created **on the server, parented to the rig's root**,
so it replicates and tracks continuously. `HunterStateChanged` is a snapshot on
transition and could never localise something that is walking — and localising
it by ear is the entire counterplay.

Occlusion could not be a raycast: walls are `CanQuery = false` per 3.8, so a
ray sails straight through them. Instead `Grid.wallsCrossed` walks the straight
line cell by cell and counts the walls it crosses, off the grid the client
already derived from the seed. The client then writes `Volume` on the
replicated Sound, which is a local-only change — exactly what an occlusion
model should be. Recomputed every 0.12s, not every frame.

### Geometry

- **`cellToWorld` returns a cell's minimum corner, not its centre.** That is
  the only reading that makes it the exact inverse of `worldToCell`, which
  floors. I added `Grid.cellCenter` for spawns, exits and path goals. Read it
  the other way and everything sits half a cell out.
- **Floor tiles, one Neon part per cell.** The spec never mentions a floor and
  you need one. Tiling it means the reveal shows a *space* rather than a set of
  floating lines; they light at `FLOOR_LIT_MULT` (0.55) so walls still read as
  walls. About 900 parts total.
- **Walls stay `CanCollide = true`.** `PathfindingService` builds its navmesh
  from collision geometry, so a non-colliding wall is a wall the hunter walks
  through. Only `CanQuery` is off, as 3.8 says.
- **The Exit is not registered with `Grid`**, so no ping ever fades the one
  non-black object in the game back to black. The client mirrors this by only
  bucketing parts the server tagged `Reveal`.
- **Pings light the hunter too**, in red (`REVEAL_HUNTER`, `HUNTER_LIT`). 2.1
  says the wavefront "lights whatever it touches", and the hunter is in the
  maze. Set `REVEAL_HUNTER = false` if you meant walls only.

### Sprinting is detected, not declared

3.3 has no sprint remote, so the server watches actual root velocity against
`SPRINT_DETECT_SPEED` (18) and emits the noise stimulus itself. An exploiter
can move fast; they cannot move fast quietly. The client still sets its own
`WalkSpeed`, which is cosmetic in the same way the client's cooldown copy is.

### Smaller ones

- **`--!strict` forced one change to section 3.5.** `Cell` is typed with a
  string indexer rather than named fields, because strict mode rejects
  `grid[y][x][d.name]` against a sealed field list. Field access still reads
  `.N` / `.E` / `.S` / `.W`. The algorithm is untouched.
- **`StreamingEnabled` is off**, though Part 5 suggests it as the exploit
  mitigation. It interacts badly with client-side `Grid` registration — parts
  stream out and leave dead bucket entries — and at ~900 small parts the maze
  does not need it. Worth its own pass; it is a real mitigation.
- **Spectating is locked to escaped players**, read as a *restriction* rather
  than a limitation: a caught player who could watch the people still inside
  would just call out directions and the game's information economy would
  collapse. If nobody has escaped yet there is nothing to watch, which is
  correct.
- **`SpectateController` is a module beyond the section 3.1 list.** The
  alternative was another hundred lines inside `init.client`.
- **A `DataStore` failure degrades to in-memory profiles** rather than erroring,
  so the whole game is testable in Studio without touching Game Settings. It
  warns once.
- **Overlapping pings**: 3.8 sets colour absolutely, so a weaker later ping
  darkens a wall a stronger earlier one lit. Left as written; it will show up
  with two pingers in milestone 5. The fix is a `math.max` against the wall's
  current brightness.
