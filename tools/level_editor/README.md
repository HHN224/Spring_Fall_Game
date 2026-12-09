# COILFALL · 关卡工作台 v2（网页版关卡编辑器）

`index.html` 是**单文件**的关卡编辑器：拖积木拼 16 px 网格、在网页里按 240 Hz
试玩、导出可直接 F6 运行的 Godot `.tscn`。双击即可用，不需要服务器或构建。

它对齐的是 `main` 分支的当前物理（rig v3 + 细网格），不是旧版 64 px 原型。

---

## 打开与构建

- **直接用**：双击 `index.html`（Chrome / Edge / Firefox）。
- **改源码**：编辑 `src/` 下的分段源码，然后重新拼单文件：

```powershell
pwsh -File tools/level_editor/build.ps1
```

`src/` 按职责拆分，`index.html` 由它们生成：

| 文件 | 内容 |
|---|---|
| `src/shell.html` | 页面骨架、CSS、顶栏/三栏/试玩操作条 |
| `src/data.js` | 16 px 常量、调参 schema、21 个积木定义、存档读写 |
| `src/physics.js` | `rig/coil_rig.gd`、`collision/*.gd`、`components/*.gd` 的 JS 移植 |
| `src/ui.js` | 画布/检查器/绘制/试玩循环/导出 |
| `src/shell-bottom.html` | 收尾标签 |

---

## 对齐了哪些东西

- **16 px 网格**：`level.gd` / `room.gd` / `solid_thing.gd` / `map_component.gd`
  都把 `CELL` 硬编码成 16，所以这里没有「改网格宽度」选项——改了导出的场景也对不上。
- **双圆身体**：头 r=13、脚 r=16、质量 1 / 1.35；弹簧 66 / 30 / 230，
  刚度 95，释放冲量 1160（再乘 `jump_power`）。
- **收缩杆**：起跳后等弹簧伸展、相对速度反向才锁杆，自动收到 76 px；
  空中按 C 收到底 32 px；落地/再蓄力恢复弹簧。
- **上下半身分离（F）**：绳子、短按切换控制、长按收回、2.6 s 超时、隔墙不拉。
- **小跳（Space）**：固定为当前正常跳高的一半（默认 128.8 → 64.4 px）。
- **曲面支撑**：圆弧轨道的解析碰撞 + 姿态弹簧沿支撑法线；切线操控；
  水平速度在地面 ±396、空中 ±1400 的钳制。
- **对话点（E）**：打开时冻结物理，只接受 E；one_shot 读一次。
- **240 Hz 固定步进**：和 `project.godot` 的 `physics_ticks_per_second` 一致。

### 验证记录

网页移植不是「看起来差不多」：

- 平地满蓄跳高 **128.815 px**（Godot 标定 128.8），站立高 **83.93 px**、静止间距 **54.93 px**。
- 小跳 **64.39 px**（标定 64.4）。
- 同一输入时间线（出生 → 1 s 静置 → 3 s 向右走）在网页与 Godot 导出场景里
  逐点对比：脚/头坐标误差 < 0.6 px（3 秒行程），蓄力/释放/破闸数值完全一致。
- `Arc_Room` 的 5 个圆弧（含半圆）逐项对比，姿态支撑法线与坐标一致。

---

## 积木

地形 6 个：实体平台 / 薄棚架 / 井壁 / 裂纹闸门 / 回收站 / 出生点。

地图组件 15 个：实体方块、半透膜、粘性平台、蹦床、单向平台、可破碎板、
冲击压力板、可移动物块、冰面、传送带、缓冲介质、活塞、目标台，以及
**圆弧轨道**（半径模式、1/4 弧 / 半圆、凸面 / 凹面、四个弧心角）和
**对话点**（说话人、多行文本、交互半径、只读一次）。

> 地形薄板 24 px、冰/传送带 16 px、蹦床 18 px、目标台 12 px——和
> `solid_thing.gd` / 各组件 `collision_rect()` 的碰撞厚度一致。

---

## 试玩操作

| 键 | 动作 |
|---|---|
| `A` / `D` | 移动 |
| `S`（按住再松开） | 蓄力 → 释放 |
| `C` | 收杆 / 收回 |
| `Space` | 小跳 |
| `F` | 分离；短按切控制；长按收回 |
| `E` | 和范围内的对话点对话 / 推进 |
| `R` | 重生当前房间 |
| `Shift+R` | 整关重置 |
| `Esc` | 返回编辑 |

试玩只加载**当前房间**；跨房间下落时会自动切换房间视图。闸门按顺序击穿，
全部破坏后踩上回收站通关。

---

## 导出

顶栏「导出 Godot 关卡 (.tscn)」会写出一棵完整的场景：

```
Coilfall (game.gd)
└── Level (level.gd)
    └── Room01 (room.gd, room_cells / checkpoint / title / hint)
        ├── Platform1 …（platform.tscn, cells / kind）
        ├── Gate1 …（gate.tscn, break_energy / title / hint）
        ├── ArcTrack1 …（arc_track.tscn, shape / orientation / mode / radius_cells）
        ├── TalkPoint1 …（talk_point.tscn, speaker / text / radius_cells / one_shot）
        └── … 其它组件场景
```

把 `.tscn` 放进 `level/`，Godot 里双击打开，F6 就能跑；参数会继续留在检查器里可调。
房间按网页里的竖井顺序向下排布（每间房后留 2 格间隙），`room_cells` 是房间局部坐标。

> **调参面板只影响网页预览。** 项目里没有 `game/tuning.gd`，真正生效的数值在
> `player/player.tscn`（角色尺寸、跳跃/分体）和 `rig/coil_rig.gd`（弹簧/移动常量）里；
> 每个滑杆的悬停提示写了对应字段。

---

## 已知限制

- 预览镜头固定显示整间房；`camera_mode` 只写进导出场景，不模拟跟随镜头。
- 没有音效/粒子；视觉只保留辨识所需的手绘占位。
- 与 Godot 一致的近似：可推动箱子与圆弧按外接矩形处理、弹簧不做弧面阻挡。
- 网页存档在 `localStorage`（`coilfall_level_editor_v2`）；换浏览器/清缓存会丢，
  重要关卡请「存档 JSON」或导出 `.tscn`。
- 参数面板改网格相关的派生值会重开当前试玩（组件状态回到初始）。
