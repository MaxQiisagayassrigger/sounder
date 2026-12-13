# Sounder

A Roblox co-op horror game in a pitch-black procedural maze.

You have no torch, only an echo ping that sweeps outward, lights whatever it touches, and fades. The hunter in the maze navigates by exactly the same pings. 1 to 8 players, drop-in, five-minute rounds. Built entirely in code with Luau and Rojo: no plugins, no marketplace assets, no models.

## Run it locally

You need [Roblox Studio](https://create.roblox.com) and [Rojo](https://rojo.space).

```bash
rojo serve   # then connect from the Rojo plugin in Roblox Studio
rojo build -o Sounder.rbxlx
```

## What's in here

| Path | What it is |
|---|---|
| `SOUNDER-SPEC.md` | The full design spec |
| `src/ServerScriptService/` | Maze, ping, hunter, round, score and data services |
| `src/ReplicatedStorage/` | Shared config, maze generator, grid, remotes |
| `src/StarterPlayer/StarterPlayerScripts/` | HUD, input, reveal, audio, lighting, spectating |
| `CLAUDE.md`, `PROMPTS.md`, `HANDOVER.md` | Notes used to build it with an AI coding agent |


## Contributing

Contributions are welcome: bug fixes, features, art, sound and ideas. See [CONTRIBUTING.md](CONTRIBUTING.md) to get started, or open an issue to say hi.

## License

Code is released under the [MIT License](LICENSE).
