# Sounder

Roblox co-op horror. A pitch-black procedural maze; an echo ping is the only
light you get; the hunter navigates by exactly the same pings. Luau + Rojo, no
plugins, no marketplace assets, ~14 modules, 6 milestones.

`SOUNDER-SPEC.md` is the design authority — read the section a task names
before writing code. Sections 3.4, 3.5, 3.6 and 3.7 are paste-ready: paste
them, don't reinterpret them. `PROMPTS.md` holds the six milestone prompts, to
be handed over one at a time.

---

## The eight rules

Everything below this section is style. These eight are not.

### 1. Build only the milestone you were asked for

Given a spec with six milestones, the tempting move is to rough in all six and
hand back a game where nothing is finished. Don't. The feel of the ping has to
be judged before the maze lands on it, and the maze before the hunter.

If you believe you need work from a later milestone to finish the current one,
**say so in the reply and stop.** Don't build ahead to unblock yourself.

### 2. Never use `Highlight`

The engine renders roughly 31 `Highlight` instances and then silently stops —
nothing errors, the maze just stops lighting up past a certain size. This is
the single trap most likely to eat an afternoon.

Walls are **Neon parts with a tweened `Color`**. Neon is self-illuminated, so
it is visible in a scene with zero light sources and invisible at near-black.
Raising the colour *is* the reveal. Unlimited, cheap, correct.

### 3. Every number lives in `Config.luau`

Not style pedantry — the whole game is tuning, and tuning has to mean editing
one file. If you need a number that isn't in `Config`, **add it to `Config`**
rather than inlining it. No magic numbers anywhere else, including in tween
constructors, UI sizes, and audio volumes.

### 4. Server owns truth, client owns the reveal

The server owns the maze, cooldowns, the hunter, and scoring. It broadcasts
**that a ping happened at a point** — never a list of parts, never a lighting
instruction, never a per-wall payload. Several hundred part tweens is a
rendering job and must not cross the network. Every client renders the
wavefront independently from the origin.

### 5. Never send a countdown

`RoundChanged` carries an absolute `endsAt` from `workspace:GetServerTimeNow()`.
Clients derive the remainder every frame. Mid-round joins and server hitches
then stay in sync for free. The same rule applies to cooldowns and any other
timer that reaches a client.

### 6. Spatial lookups go through `Grid`, never the Workspace

No `GetDescendants()`, no `GetPartBoundsInRadius`, no Workspace scan anywhere in
the ping path. The maze is a grid — bucket walls by cell and look them up by
cell, per section 3.6.

### 7. Don't quietly redesign

If you think the braid ratio is wrong, or the hunter needs line of sight, or
the ping should be a held button — **say so in the reply and build what the
spec says.** Design disagreement is a comment, not a commit.

This matters most in milestone 4. An agent that finds the hunter too weak while
building it will be tempted to hand it a cheat fallback — direct player
positions, a line-of-sight bonus, a "close enough" snap to the nearest player.
The hunter has no knowledge of player positions except through stimuli. If it
is too weak, that is a `Config` note, not a code change.

### 8. You can't playtest, so don't claim the milestone works

You cannot run Roblox Studio. Never report a milestone as working, feeling
right, or tuned. Instead, end every milestone with:

- **Studio steps** — exactly what to do to test it, in order, including which
  place settings to change and what to look for.
- **Config numbers you now think are wrong** — every one, and in which
  direction. You have just read every line of the mechanic; your instinct about
  `WAVE_SPEED` is worth having even though you couldn't feel it.
- **Decisions the spec left open** — anything you had to choose, and what you
  chose. The spec is intentionally underspecified in places so that these
  decisions surface for review.

---

## Two things not to add

- **No marketplace assets and no `require(assetId)`.** Not for sounds, not for
  a pathfinding library, not for a UI framework, not for a `Signal` module.
  Everything is written in this repo.
- **No `.rbxm` / `.rbxmx` binaries.** The UI is built in code, in
  `HudController`. So is the test room, the maze, and the hunter rig. The whole
  game stays diffable in text.

---

## Conventions

These are style. Match them, but they are not the eight.

- `--!strict` at the top of every module.
- Tabs for indentation, matching the spec's code blocks.
- One module per file, returning one table; no side effects at require time
  except in `Remotes.luau`.
- `task.wait` / `task.spawn` / `task.delay`, never the deprecated globals.
- Remote names and payloads come from section 3.3 exactly. If a milestone needs
  a remote that isn't in 3.3, name it in the reply.
- The traps in Part 5 of the spec each cost an afternoon if found late. Skim
  Part 5 before starting any milestone; darkness in particular is six
  properties, not one.
