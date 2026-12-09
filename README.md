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

The physics rig matches the Web prototype: 66 px natural spring length, 30 px compressed length, and 230 px maximum stretch. Under gravity it stands about 84 px tall and compresses to about 59 px, so a 64 px one-cell gap requires charging while you walk. Tile size does not redefine the spring lengths. The window auto-pauses whenever it loses focus.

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
<<<<<<< HEAD
godot --headless --path . --script tools/component_test.gd   # 96 component / Web feel checks
=======
godot --headless --path . --script tools/component_test.gd   # component, editor and Web regression checks
>>>>>>> main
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

<<<<<<< HEAD
- **`coil_rig.gd`** is a small physics solver: a head body (mass 1.0) and a foot body (mass 1.35) connected by a damped spring. Charging drives the rest length toward a crouch, releasing applies an impulse along the head→foot axis. Three relaxation passes keep the pair from violating min/max length.
- **`coil_demo.gd`** builds collision data by scanning the tile layers: every horizontal run of tiles becomes one rectangle, so the level is authored in the editor and read back as a flat list of boxes. It also runs a fixed camera frame per room with a 0.23 s blend, and synthesises all audio as `AudioStreamWAV` at startup.
- **`shaft_room.gd`** is a `@tool` script. Select any of the five layers in `shaft_map.tscn` and you can edit its `room_cells`, `camera_cell`, `checkpoint_cell`, `break_energy`, `title` and `hint` from the inspector; the script draws the room and camera bounds directly in the viewport.
- Impact energy is always `½·m·v² / 1000`, calculated from the **actual pre-contact velocity**. Whole-cell drop distance is telemetry only and never overwrites velocity. The Godot maps retain their authored energy thresholds; the Web demo uses the different momentum proxy `m·v↓`, so the numerical thresholds are not interchangeable.

### Web 手感对齐修复（2026-12-07）

本次保留现有主井、组件和美术，只修复移植改变的基础运动规则：

1. **角色尺寸与弹簧长度恢复原值。** 原版 Godot 为适配网格，把自然长度设成约 78.05 px、压缩长度 35 px、出生间距 67 px；现在分别恢复 Web 的 **66 / 30 / 56 px**。自然站立时的两端距离由重力与刚度决定，约 55 px，不再强行凑成 1.5 格。
2. **不再用下落格数重写速度。** 删除碰撞前 `sqrt(2*g*CELL*drop)` 的速度覆盖和纯下落能量替换。按过 S/C、在介质中减速、弹簧拉回下身等情况，全部使用同一条真实运动轨迹；HUD 同样读取真实速度。
3. **组件地板先判破碎，再解算碰撞。** 新增 `on_impact()` 预碰撞阶段。击碎的板当步不再把角色推回板面或清零速度，保留 83% 的法线速度继续下坠，与 Web 的 `break-and-continue` 一致。
4. **普通组件的落地回弹与地形一致。** 硬组件使用 0.12 恢复系数；蹦床保留自身的回弹，避免重复加成。三个位置约束迭代只修正接触，不额外触发撞击、碎板或蹦床发射。地面材质只在顶部支撑接触时生效，不在侧擦时改变行走。
5. **保留本来正确的移动参数。** 240 Hz、重力 1050、质量 1/1.35、释放冲量 1160、回收刚度 185、地面加速 650 / 制动 2600 均未改大来掩盖问题。主井和试验场都增加两端向下速度及实际间距读数。

`tools/component_test.gd` 新增 Web 实测轨迹参考断言。在同样的平地与输入时间线上：

| 观测项 | Web | 修复前 Godot | 修复后 Godot |
|---|---:|---:|---:|
| 自然稳定距离（2 s） | 55.0186 px | 67.0000 px | 55.0185 px |
| 压缩后距离（再按 S 0.7 s） | 29.9951 px | 34.9951 px | 29.9951 px |
| 释放首步上身速度 | -1147.056 px/s | -1149.847 px/s | -1147.056 px/s |
| 同时机回收后的上身最高点 y | 152.889 px | 142.283 px | 152.889 px |
| 同时机回收后的下身最高点 y | 191.371 px | 190.674 px | 191.372 px |

坐标 y 越小越高。参考断言允许少量 float32/JS double 差异，同时覆盖窄道、空中反向释放、质心动量、移动制动和 45 秒稳定性。新增碰撞回归验证“同一真实速度不因纯下落标记而改变结果”“碎板当步继续下坠”“约束迭代不触发二次撞击”。旧测试中的近碰撞下落夹具改为显式赋予真实落速，不再靠格数标记制造冲击。

**兼容边界：** 现有关卡仍使用 Godot 的能量阈值；粘附发射、阻挡弹簧的实体、冰面、推箱等是项目原有扩展，不声称这些行为与没有相应组件的 Web Demo 完全相同。未重新发布旧 `build/` 可执行文件；请 F5 从源码测试，之后再重新导出。
=======
- **`rig/coil_rig.gd`** is a small physics solver: a head body (mass 1.0) and a foot body (mass 1.35) connected by a damped spring. Charging drives the rest length toward a crouch, releasing applies an impulse along the head→foot axis. Three relaxation passes keep the pair from violating min/max length.
- **`game/game.gd`** is the orchestrator: it owns the per-frame order and the live state, and forwards the work to the helpers next to it. `shaft_builder.gd` turns the tile layers into flat rectangles (so the level is authored in the editor and read back as a list of boxes), `world_fx.gd` runs the particles, `room_camera.gd` blends the fixed camera frame per room, `run_state.gd` owns gate progress and restarts, and `component_bus.gd` carries the plate channels. `stage.gd` builds the playfield (world renders inside a SubViewport so the Camera2D only moves the world, never the HUD).
- **`collision/`** is the physics. There is no Godot body anywhere in the game, so every contact is resolved by three layers — static components, pushable blocks, then the baked tiles — run in that order by `solver.gd`: a pressure plate sitting flush in the floor row has to see the landing speed before the floor tile eats it. `layer_components.gd` also owns the rule that the coil may not be dragged through a `solid_block`.
- **Nothing is generated at runtime any more.** No sound is synthesised and no art is drawn from code as a final look: every visible thing is a node with a `Visual` placeholder (`visual/art_slot.gd`) — a flat colour block (or a circle for the player's bodies) that you replace by dropping a texture on it. **Collision hangs under `Visual`** (`Visual/Collision/Shape`), so moving or replacing the look takes the collider with it. Every sound is an `AudioStreamPlayer` node under `Player/Audio` with an empty `stream`; `audio_bank.gd` binds them by name and stays silent until you fill them.
- **The player is a scene** (`player/player.tscn`): `Visual/{Coil,Head,Foot}` for the look, `Collision/{HeadShape,FootShape}` for the bodies — their radius is what the solver actually uses — plus `Animation` (an `AnimationPlayer` that plays any clip you name after an event) and `Audio`. `player_view.gd` only copies the simulated positions onto those nodes.
- **Grid + resize handles.** Every map entity sits on the 64 px grid and snaps when dragged. `addons/grid_editor/` is an editor-only plugin that draws eight handles on any node with a `cells` property: dragging an edge resizes in whole cells and keeps the opposite corner pinned. Its maths lives in `grid_resize.gd`, so the headless suite asserts it instead of relying on hand-testing.
- **Building a new level:** copy `level/level_template.tscn`, move the `Room` wherever you like, drop `platform.tscn` / `gate.tscn` / `dock.tscn` / components under it, then point a copy of `main.tscn` at it. Full walkthrough in [docs/LEVEL.md](docs/LEVEL.md). Room-relative coordinates mean dragging a Room takes its colliders with it (`visual/grid_space.gd`).
- **The level is a scene tree.** `level/shaft_level.tscn` holds five `Room` nodes; under each are `Platform`, `Gate` and component instances. `shaft_builder.gd` only *reads* that tree — nothing is baked or generated. Gate energy, titles and hints are exports on the `Gate` node, so tuning a room is inspector work. The old tile-based level is archived in `legacy/` (hidden from the editor by a `.gdignore`) so it cannot be mistaken for the real one.
- **The editor shows what the game shows.** An entity paints only its art slot at runtime *and* in the editor; the editor adds no tint, no grid, no extra box — the only overlay is a 1 px outline and the component label. `Room` additionally draws its bounds, the camera frame and the checkpoint so you can see the framing you will get.
- Impact energy is always `½·m·v² / 1000`, calculated from the **actual pre-contact velocity**. Whole-cell drop distance is telemetry only and never overwrites velocity. The Godot maps retain their authored energy thresholds; the Web demo uses the different momentum proxy `m·v↓`, so the numerical thresholds are not interchangeable.

### Web feel alignment (ported 2026-12-08)

The modular runtime keeps the existing shaft, components and art; only the base movement rules that the port had changed are restored to the Web prototype. The state lives where it does now — `rig/coil_rig.gd`, `collision/layer_terrain.gd`, `collision/layer_components.gd`, `ui/coil_hud.gd` — not in the old monolithic demo.

1. **Body size and spring length back to the original values.** The old Godot build stretched the spring to fit the grid (natural ≈ 78.05 px, compressed 35 px, spawn 67 px); it is now the Web **66 / 30 / 56 px**. The resting span is whatever gravity and stiffness make it, about 55 px — the rig is no longer forced into 1.5 cells.
2. **Fall distance no longer rewrites velocity.** The pre-contact `sqrt(2*g*CELL*drop)` speed override and the drop-energy substitution are gone. Charging, damping media and the spring pulling a body back all follow one real trajectory; the HUD reads the same real velocity.
3. **Component floors break before the collision is resolved.** `map_component.on_impact()` runs as a pre-resolution pass. A board that shatters no longer pushes the body back to its surface or zeroes its speed: it keeps 83% of the normal velocity and keeps falling, matching the Web `break-and-continue`.
4. **Hard components rebound like the terrain.** They use the same 0.12 restitution; the trampoline keeps its own launch instead of stacking on top of it. The three positional constraint passes only correct contact — they cannot fire an impact, shatter a board or launch a trampoline. Ground surfaces only bite on a supporting contact, not on a side graze.
5. **Movement parameters that were already right stay put.** 240 Hz, gravity 1050, mass 1/1.35, release impulse 1160, retract stiffness 185 and ground acceleration 650 / brake 2600 were not inflated to hide the problem. Both the shaft HUD and the lab HUD now show each body's downward speed and the live end-to-end distance.

`tools/component_test.gd` gains Web-measured trajectory assertions. Same flat floor and input timeline:

| Observation | Web | Godot before | Godot after |
|---|---:|---:|---:|
| Resting span after 2 s | 55.0186 px | 67.0000 px | 55.0185 px |
| Compressed span (another 0.7 s of S) | 29.9951 px | 34.9951 px | 29.9951 px |
| Head speed on the first release step | -1147.056 px/s | -1149.847 px/s | -1147.056 px/s |
| Head apex after the same-time retract | 152.889 px | 142.283 px | 152.889 px |
| Foot apex after the same-time retract | 191.371 px | 190.674 px | 191.372 px |

Lower y is higher. The reference assertions allow for float32 vs JS double drift and also cover the narrow gap, air reverse release, centre-of-mass momentum, walking brake and 45 s stability. New collision regressions pin down "the same real speed cannot change result because of a drop flag", "a broken plate keeps falling in the same step" and "constraint iterations cannot fire a second impact". Near-impact test fixtures now seed the real fall speed instead of faking it from a grid row.

**Compatibility boundary:** the existing levels keep their Godot energy thresholds. Sticky launches, spring-blocking solids, ice and crate pushing are project extensions and are not claimed to match a Web demo that has no such components. The old `build/` executable was not re-exported; test from source with F5 and export afterwards.
>>>>>>> main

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
