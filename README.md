<div align="center">

# COILFALL · 下坠协议

A two-body spring platformer about falling down a shaft and breaking through it.

![Godot](https://img.shields.io/badge/Godot-4.4%2B-478cbf?style=for-the-badge&logo=godotengine&logoColor=white)
![GDScript](https://img.shields.io/badge/GDScript-100%25-355570?style=for-the-badge)
![Release](https://img.shields.io/badge/release-v1.0.0-7ef2ce?style=for-the-badge)
![Status](https://img.shields.io/badge/status-playable%20prototype-ffb476?style=for-the-badge)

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
| `L` | Switch between the shaft and the component lab |

The rig stands 1.5 grid cells tall and crouches to 1 cell, so a one-cell gap can be squeezed through by charging while you walk. The window auto-pauses whenever it loses focus.

## Play the release

The release build is **one self-contained executable** — the whole game (scripts and scenes) is embedded inside it, so there is nothing to install and no `Godot` needed on the target machine.

1. Take `build/COILFALL-1.0.0-win64.zip` (or the folder of the same name next to it).
2. Unzip it anywhere — Desktop, a USB stick, another PC.
3. Double-click **`COILFALL.exe`**.

| | |
|---|---|
| Size | ~104 MB exe, ~36 MB zipped |
| Requirements | Windows 10 / 11, 64-bit, GPU with OpenGL 3.3 (~anything from 2010 on) |
| Installer / registry / save files | none — delete the folder to remove it |
| Integrity | `SHA256SUMS.txt` ships next to the exe |

The exe also carries its own icon, product name and version, so it looks right in Explorer, the taskbar and the Start menu shortcut you might make for it.

## Map components (jam build)

The jam build adds twelve reusable pieces of level furniture on top of the shaft:
sticky panels, trampolines, one-way platforms, membranes, fully solid blocks,
breakable plates, impact pressure plates, pushable crates, ice, conveyor belts,
damping volumes and pistons. Each one is a **folder** under `components/` holding
its script and its scene side by side (`components/ice_floor/ice_floor.tscn`), so
dragging that one scene into a room is the whole workflow. They snap to the same
64 px grid as the tile rooms, and a pressure plate can drive pistons, belts and
breakables by sharing an activation channel name.

Play them one by one in the lab:

```bash
godot --path . lab/lab.tscn        # or press L in the shaft
```

![The thirteen component stations](docs/lab.png)

Every station has a caption, the HUD lists all thirteen, and `TAB` cycles.
Full parameter reference, wiring rules and the known limitations are in
**[docs/COMPONENTS.md](docs/COMPONENTS.md)**.

```bash
godot --headless --path . --script tools/component_test.gd   # 144 behaviour checks
godot --headless --path . --script tools/build_lab_map.gd    # rebuild the lab map
```

## Building a release

Requires **Godot 4.4 or newer** and, one time, the **export templates** for that exact engine version. In the editor: *Editor → Manage Export Templates → Download and Install*. This checkout was built with `4.7.2.stable`; the templates live in `%APPDATA%\Godot\export_templates\<version>\` (or `<godot>\editor_data\export_templates\<version>\` for a portable install).

```powershell
# Windows: exe + README.txt + SHA256SUMS.txt + zip, all under build/
powershell -ExecutionPolicy Bypass -File tools/build_release.ps1

# explicit engine, or re-export without a second asset import
powershell -ExecutionPolicy Bypass -File tools/build_release.ps1 -Godot "C:\Godot\godot.exe" -SkipImport
```

The script locates Godot, checks the templates *before* doing any work, reads the version from `project.godot`, exports through the `Windows Desktop` preset in `export_presets.cfg`, and writes the player-facing `README.txt` from `tools/release_readme.txt`.

Every export setting that matters lives in `export_presets.cfg`:

| Setting | Value | Why |
|---|---|---|
| `binary_format/embed_pck` | `true` | one file instead of exe + `.pck` |
| `binary_format/architecture` | `x86_64` | the common Windows target |
| `application/icon` | `res://icon.ico` | icon baked into the exe |
| `application/modify_resources` | `true` | lets Godot patch version info and icon |
| `debug/export_console_wrapper` | `0` | no stray `.console.exe` in the release |

Bump `config/version` in `project.godot` and the artifact name follows automatically. Want Linux or Web too? Add a preset for it in the editor, then pass its name to Godot's `--export-release`; the script's structure stays the same.

### Regenerating the icon

`icon.png` (window/taskbar) and `icon.ico` (multi-size, embedded in the exe) are drawn from code in the game's palette — no design tool involved:

```powershell
powershell -ExecutionPolicy Bypass -File tools/make_icon.ps1
```

## Running from source

**Windows — just double-click `试玩.cmd`.** It finds Godot on `PATH` or in a common install folder, imports the assets if this is a fresh copy, and launches the project. Extra arguments are forwarded to the engine.

**Any platform — from the command line:**

```bash
godot --headless --path . --import   # first run only: build the asset cache
godot --path .                       # or: godot --path /full/path/to/Fall_Game
```

**In the editor:** open `project.godot` and press `F5` — the editor imports everything on first open.

> **Why the import step?** `.godot/` caches imported assets (the window icon, and any texture you add later) and is intentionally not committed. It is rebuilt on first open; `试玩.cmd` runs it once for you.

There is nothing to install, build, or configure. Nothing is generated at runtime: every visual is a placeholder node and every sound is an empty `AudioStreamPlayer` slot, so the project ships with no external assets at all.

## Project Structure

```
Fall_Game/
├── docs/
│   ├── .gdignore       # keeps the README screenshot out of the asset pipeline
│   └── screenshot.png
├── tools/
│   ├── .gdignore       # build tooling is not a game asset
│   ├── build_release.ps1   # one-command shippable build
│   ├── make_icon.ps1       # draws icon.png / icon.ico
│   ├── build_lab_map.gd    # regenerates lab/lab_map.tscn
│   ├── component_test.gd   # headless behaviour tests for every component
│   ├── screenshot.gd       # renders a scene to a PNG, for visual diffs
│   ├── lab_tour.tscn/.gd   # screenshot driver, walks all 13 stations
│   └── release_readme.txt  # player-facing README text for the zip
├── build/              # generated releases, gitignored
│   ├── .gdignore       # stops build artifacts being packed into the game
│   └── COILFALL-1.0.0-win64{,.zip}
├── .gitattributes
├── .gitignore
├── README.md
├── export_presets.cfg  # Windows Desktop preset: single-file exe, custom icon
├── icon.png            # window icon, generated by tools/make_icon.ps1
├── icon.ico            # 7 sizes, embedded into the exe at export time
├── 试玩.cmd            # Windows launcher: finds Godot, imports once, runs
├── project.godot       # entry point: res://main.tscn, 1140x720, v1.0.0
├── main.tscn           # root scene: Coilfall + Level
├── game/               # the loop and the rules around it
│   ├── game.gd             # orchestrator: per-frame order, run state, public API
│   ├── shaft_builder.gd    # tile layers -> rectangles + component registry (static)
│   ├── world_fx.gd         # particles, impact rings, screen shake
│   ├── room_camera.gd      # fixed camera frame per room + the 0.23 s blend
│   ├── component_bus.gd    # pressure-plate channels, breakable groups
│   └── run_state.gd        # gate progress, restart, pause, practice keys
├── collision/          # one file per collision layer, resolved in a fixed order
│   ├── solver.gd           # dispatch: components -> blocks -> terrain
│   ├── layer_components.gd # static components + the spring blocker
│   ├── layer_blocks.gd     # pushable crates, block impacts and queries
│   ├── layer_terrain.gd    # baked tiles, cracked gates, landing energy
│   └── geometry.gd         # segment/rect maths (static, no state)
├── audio/
│   └── audio_bank.gd       # binds AudioStreamPlayer nodes by name and plays them
├── visual/
│   └── art_slot.gd     # the placeholder art slot: flat colour, or your texture
├── player/
│   ├── player.tscn     # Visual / Collision / Animation / Audio sub-nodes
│   ├── player_view.gd  # copies the two bodies onto the nodes each frame
│   └── coil_line.gd    # the spring, as a Line2D
├── rig/
│   └── coil_rig.gd     # the two-body spring rig and its solver
├── level/              # the level as a tree of nodes
│   ├── shaft_level.tscn   # 5 Room nodes, each holding Platform / Gate / Dock
│   ├── level_template.tscn # copy this to start a new grid level (see docs/LEVEL.md)
│   ├── spawn_point.tscn   # drag into a room to decide where the player respawns
│   ├── rooms/room_01.tscn # example room built with the painter; copy it for new rooms
│   ├── rooms/room_02.tscn # same, with the game runtime scene embedded (F6 to play)
│   ├── room.tscn/.gd      # camera frame, checkpoint, title
│   ├── platform.tscn/.gd  # solid / shelf / wall
│   ├── gate.tscn/.gd      # cracked plate: break energy + hint live on the node
│   ├── dock.tscn/.gd      # recovery pad
│   ├── solid_thing.gd     # shared base: cells, thin, body_rect(), art slot
│   ├── shaft_backdrop.gd  # grid + room labels (the only drawn background)
│   └── fx_art.gd          # particles, rings (placeholder)
├── legacy/             # archived tile-based level (.gdignore: hidden from the editor)
│   ├── .gdignore
│   ├── shaft_map.tscn  shaft_room.gd  shaft_tiles.png
│   └── README.txt      how to restore it
├── gamemod/            # the runnable initialization scene (full node tree)
│   └── game_mod.tscn      # Coilfall + Level + Viewport/WorldView/World/Camera/Hud — drag a room into Level
├── ui/
│   ├── coil_hud.gd     # HUD, telemetry and objective panel (immediate mode)
│   └── palette.gd      # every colour in the game, single source
├── components/         # one folder per component (Chinese folder, ascii file names)
│   ├── map_component.gd    # @tool base: grid snap, collision hooks, art sync
│   ├── 冰面/
│   │   ├── ice_floor.gd
│   │   └── ice_floor.tscn   ← drag this into the level
│   ├── 粘性平台/  蹦床/  传送带/  活塞/  …  (13 in total)
├── addons/grid_editor/  # editor-only: cell-snapped drag-to-resize handles
│   ├── plugin.cfg
│   ├── grid_editor_plugin.gd
│   └── grid_resize.gd
├── lab/
│   ├── lab.tscn        # component test map (13 stations)
│   ├── lab.gd          # station switching, inherits game/game.gd
│   ├── lab_hud.gd      # station index + live telemetry
│   └── lab_map.tscn    # generated: 13 rooms of components
└── docs/
    ├── COMPONENTS.md   # component manual: parameters, wiring, limitations
    └── LEVEL.md        # step-by-step: build a new grid level in the editor
```

### How the pieces fit

- **`rig/coil_rig.gd`** is a small physics solver: a head body (mass 1.0) and a foot body (mass 1.35) connected by a damped spring. Charging drives the rest length toward a crouch, releasing applies an impulse along the head→foot axis. Three relaxation passes keep the pair from violating min/max length.
- **`game/game.gd`** is the orchestrator: it owns the per-frame order and the live state, and forwards the work to the helpers next to it. `shaft_builder.gd` turns the tile layers into flat rectangles (so the level is authored in the editor and read back as a list of boxes), `world_fx.gd` runs the particles, `room_camera.gd` blends the fixed camera frame per room, `run_state.gd` owns gate progress and restarts, and `component_bus.gd` carries the plate channels. `stage.gd` builds the playfield (world renders inside a SubViewport so the Camera2D only moves the world, never the HUD).
- **`collision/`** is the physics. There is no Godot body anywhere in the game, so every contact is resolved by three layers — static components, pushable blocks, then the baked tiles — run in that order by `solver.gd`: a pressure plate sitting flush in the floor row has to see the landing speed before the floor tile eats it. `layer_components.gd` also owns the rule that the coil may not be dragged through a `solid_block`.
- **Nothing is generated at runtime any more.** No sound is synthesised and no art is drawn from code as a final look: every visible thing is a node with a `Visual` placeholder (`visual/art_slot.gd`) — a flat colour block (or a circle for the player's bodies) that you replace by dropping a texture on it. **Collision hangs under `Visual`** (`Visual/Collision/Shape`), so moving or replacing the look takes the collider with it. Every sound is an `AudioStreamPlayer` node under `Player/Audio` with an empty `stream`; `audio_bank.gd` binds them by name and stays silent until you fill them.
- **The player is a scene** (`player/player.tscn`): `Visual/{Coil,Head,Foot}` for the look, `Collision/{HeadShape,FootShape}` for the bodies — their radius is what the solver actually uses — plus `Animation` (an `AnimationPlayer` that plays any clip you name after an event) and `Audio`. `player_view.gd` only copies the simulated positions onto those nodes.
- **Grid + resize handles.** Every map entity sits on the 64 px grid and snaps when dragged. `addons/grid_editor/` is an editor-only plugin that draws eight handles on any node with a `cells` property: dragging an edge resizes in whole cells and keeps the opposite corner pinned. Its maths lives in `grid_resize.gd`, so the headless suite asserts it instead of relying on hand-testing.
- **Building a new level:** copy `level/level_template.tscn`, move the `Room` wherever you like, drop `platform.tscn` / `gate.tscn` / `dock.tscn` / components under it, then point a copy of `main.tscn` at it. Full walkthrough in [docs/LEVEL.md](docs/LEVEL.md). Room-relative coordinates mean dragging a Room takes its colliders with it (`visual/grid_space.gd`).
- **The level is a scene tree.** `level/shaft_level.tscn` holds five `Room` nodes; under each are `Platform`, `Gate` and component instances. `shaft_builder.gd` only *reads* that tree — nothing is baked or generated. Gate energy, titles and hints are exports on the `Gate` node, so tuning a room is inspector work. The old tile-based level is archived in `legacy/` (hidden from the editor by a `.gdignore`) so it cannot be mistaken for the real one.
- **The editor shows what the game shows.** An entity paints only its art slot at runtime *and* in the editor; the editor adds no tint, no grid, no extra box — the only overlay is a 1 px outline and the component label. `Room` additionally draws its bounds, the camera frame and the checkpoint so you can see the framing you will get.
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

- The interface text is Chinese; the HUD uses `Microsoft YaHei` with `PingFang SC` and `Noto Sans CJK SC` fallbacks, and a monospace face for numbers. These are system fonts, so no font files are shipped.
- `.godot/` is intentionally ignored — it caches absolute paths and imported assets per machine and is rebuilt on first open.
- `build/` is ignored too, but its `.gdignore` is committed: without it Godot would treat previous release artifacts as project resources and pack them back into the next build.
- This is a prototype: `project.godot` targets the `gl_compatibility` renderer so it runs on almost any GPU.
- Release builds are not code-signed, so Windows SmartScreen will show "unknown publisher" on first run — expected for a jam prototype. Signing needs a paid certificate and the `codesign/*` keys already present in `export_presets.cfg`.

## License

No license has been chosen for this prototype yet. Ask before reusing it.
