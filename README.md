<div align="center">

# COILFALL · 下坠协议

A two-body spring platformer about falling down a shaft and breaking through it.

![Godot](https://img.shields.io/badge/Godot-4.4%2B-478cbf?style=for-the-badge&logo=godotengine&logoColor=white)
![GDScript](https://img.shields.io/badge/GDScript-100%25-355570?style=for-the-badge)
![Status](https://img.shields.io/badge/status-playable%20prototype-7ef2ce?style=for-the-badge)

</div>

![COILFALL gameplay](docs/screenshot.png)

## What is this?

COILFALL is a game-jam prototype built in Godot 4. Instead of controlling one body, you control **two**: a head and a foot joined by a spring. Compress the coil, release it, and the stored energy throws the foot downward or the head upward. Gravity does the rest.

The goal is to descend a five-room shaft. Each room is sealed by orange **cracked plates** that only give way when you land on them with enough impact energy, so every floor is a timing puzzle: charge, let go, and arrive at the right speed.

## Controls

| Key | Action |
|-----|--------|
| `A` / `D` or `←` / `→` | Move left / right |
| `S` / `↓` (hold, then release) | Compress the spring, release to fire |
| `C` (hold) | Retract — pull the head and foot together |
| `R` | Restart the current room |
| `Shift` + `R` | Restart the whole shaft |
| `1` – `5` | Jump to a room for practice |
| `P` | Pause |

The rig stands 1.5 grid cells tall and crouches to 1 cell, so a one-cell gap can be squeezed through by charging while you walk.

## Quick Start

You need **Godot 4.4 or newer** (developed and tested on 4.7.2, no other dependencies, no plugins).

**Windows — just double-click `试玩.cmd`.** It finds Godot on `PATH` or in a common install folder, imports the assets if this is a fresh copy, and launches the project. Extra arguments are forwarded to the engine.

**Any platform — from the command line:**

```bash
godot --headless --path . --import   # first run only: build the asset cache
godot --path .                       # or: godot --path /full/path/to/Fall_Game
```

**In the editor:** open `project.godot` and press `F5` — the editor imports everything on first open.

> **Why the import step?** `.godot/` holds Godot's imported texture cache and is intentionally not committed. Without it `shaft_map.tscn` cannot resolve `shaft_tiles.png` and the game starts with an empty shaft. `试玩.cmd` handles this for you; the manual command above is only needed if you launch the engine directly.

There is nothing to install, build, or configure. All art and all sound effects are generated at runtime from code — the project has no external asset dependencies beyond one 64×64 tile atlas.

## Project Structure

```
Fall_Game/
├── docs/
│   ├── .gdignore       # keeps the README screenshot out of the asset pipeline
│   └── screenshot.png
├── .gitattributes
├── .gitignore
├── README.md
├── 试玩.cmd            # Windows launcher: finds Godot, imports once, runs
├── project.godot       # entry point: res://main.tscn, 1140x720
├── main.tscn           # root scene: Coilfall + ShaftMap
├── shaft_map.tscn      # the level: five TileMapLayers of room data
├── shaft_tiles.png     # 4-tile atlas (solid / shelf / gate / dock)
├── coil_demo.gd        # game loop: terrain build, collision, camera, particles, audio
├── coil_rig.gd         # the two-body spring rig and its solver
├── coil_hud.gd         # HUD, telemetry and objective panel (immediate mode)
├── shaft_art.gd        # procedural shaft, platforms, gates and character art
└── shaft_room.gd       # @tool room metadata; draws room bounds in the editor
```

### How the pieces fit

- **`coil_rig.gd`** is a small physics solver: a head body (mass 1.0) and a foot body (mass 1.35) connected by a damped spring. Charging drives the rest length toward a crouch, releasing applies an impulse along the head→foot axis. Three relaxation passes keep the pair from violating min/max length.
- **`coil_demo.gd`** builds collision data by scanning the tile layers: every horizontal run of tiles becomes one rectangle, so the level is authored in the editor and read back as a flat list of boxes. It also runs a fixed camera frame per room with a 0.23 s blend, and synthesises all audio as `AudioStreamWAV` at startup.
- **`shaft_room.gd`** is a `@tool` script. Select any of the five layers in `shaft_map.tscn` and you can edit its `room_cells`, `camera_cell`, `checkpoint_cell`, `break_energy`, `title` and `hint` from the inspector; the script draws the room and camera bounds directly in the viewport.
- Impact energy is `½·m·v² / 1000` for a physical hit, or `m·g·cell·cells / 1000` when you fall a whole number of grid cells, so drop height is what really matters.

### The shaft

| # | Room | Break energy |
|---|------|--------------|
| 01 | 校准层 — Calibration | 250 |
| 02 | 偏移层 — Offset | 650 |
| 03 | 加固层 — Reinforced | 790 |
| 04 | 深井闸门 — Deep gate | 925 |
| 05 | 回收站 — Recovery (dock, end of run) | — |

## Notes

- The interface text is Chinese; the HUD uses `Microsoft YaHei` with `PingFang SC` and `Noto Sans CJK SC` fallbacks, and a monospace face for numbers.
- `.godot/` is intentionally ignored — it caches absolute paths and imported assets per machine and is rebuilt on first open.
- This is a prototype: `project.godot` targets the `gl_compatibility` renderer so it runs on almost any GPU.

## License

No license has been chosen for this prototype yet. Ask before reusing it.
