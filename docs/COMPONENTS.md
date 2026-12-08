# 地图组件手册 · COILFALL 组件试验场

这套组件是给关卡设计师用的「积木」：全部挂在同一个 64 px 地图网格上，在编辑器里拖拽、
调参数、吸附对齐，运行时由 `game/game.gd` 统一收集、统一做碰撞和 tick。

- **试验场**：`lab/lab.tscn`（13 个站点，1–12 号各一个组件，13 号是组合关）
- **生成脚本**：`tools/build_lab_map.gd`（重新生成 `lab/lab_map.tscn`）
- **行为测试**：`tools/component_test.gd`（144 项断言，无头运行）

```bash
# 主井（原有 5 关）
godot --path . 

# 组件试验场
godot --path . lab/lab.tscn

# 回归 + 组件行为测试（全部通过会打印 "144 passed, 0 failed"）
godot --headless --path . --script tools/component_test.gd

# 重新生成试验场（会覆盖 lab/lab_map.tscn）
godot --headless --path . --script tools/build_lab_map.gd
```

游戏内按 **L** 在主井和试验场之间切换。

![组件试验场 13 个站点](lab.png)

---

## 1. 怎么放置组件

每个组件是**一个文件夹**：脚本和场景住在一起，拖那个场景就等于拖这个功能。

```
components/
├── map_component.gd        组件基类（共用）
├── 粘性平台/  sticky_platform.gd / .tscn
├── 蹦床/      trampoline.gd / .tscn
├── 单向平台/  one_way_platform.gd / .tscn
├── 半透膜/    membrane.gd / .tscn
├── 实体平台/  solid_block.gd / .tscn
├── 可破碎平台/ breakable_platform.gd / .tscn
├── 冲击压力板/ impact_plate.gd / .tscn
├── 可移动物块/ pushable_block.gd / .tscn
├── 冰面/      ice_floor.gd / .tscn
├── 传送带/    conveyor.gd / .tscn
├── 缓冲介质/  damping_medium.gd / .tscn
├── 活塞/      piston.gd / .tscn
└── 目标台/    goal_pad.gd / .tscn          （试验场专用）
```

> 文件夹名是中文（给策划看），文件名字保持英文（代码里的 `kind` 字符串和
> 试验场生成器按英文名找场景）。Godot 的 `res://` 路径是 UTF-8，中文目录完全正常。

**放置步骤**

1. 打开 `level/shaft_level.tscn`（或在试验场里打开 `lab/lab_map.tscn`）。
2. 从 FileSystem 面板把 `components/冰面/ice_floor.tscn` 这类场景拖到某个 `Room` 节点下面。
3. 在检查器里改 `cells`（宽 × 高，单位是格），节点会自动吸附到 64 px 网格。
4. 选中节点可以拖动位置；编辑器里会画出半透明的占位框、格线和标签。

**组件会自动注册**，不需要写任何代码：`shaft_builder.collect()` 会递归遍历
关卡树里的所有节点，凡是实现了 `is_map_component()` 的节点都当作组件。
放在 `Room` 节点下面的组件同样有效。

### 组件的节点结构

```
StickyPanel (Node2D)              ← 逻辑与状态：cells / channel / 碰撞回调
├── Visual (Node2D)               ← 外观槽：visual/art_slot.gd
│   └── Collision
│       └── Shape (CollisionShape2D)   ← 碰撞形状，跟着 Visual 走
└── （可选）Rod / 其它子节点        ← 需要多个部件的组件自己加，比如活塞
```

- 组件**不再被别人的画布绘制**。运行时它被挂进 `Viewport/WorldView/World`，
  由世界里的 `Camera2D` 带着走，组件按世界坐标画自己。
- `Visual` 是一个**占位美术槽**：没有贴图时画纯色块，颜色由组件的
  `paint_visual()` 按状态改（触发/破碎/亮起…）。
- **碰撞挂在 `Visual` 下面**：拖表现节点，碰撞跟着走；把 `Visual` 整只换成
  `Sprite2D` 子树，把碰撞节点一起带过去就行。
- 碰撞形状由代码按 `collision_rect()` 同步（`cells` 变了形状跟着变），
  求解器读的仍然是 `collision_rect()`。
- **换美术**：选中 `Visual`，把图片拖进 `texture` → 立即替换占位块；
  或者把 `Visual` 整个换成 `Sprite2D` / `AnimatedSprite2D` 子树。组件代码不用改。
  场景里都自带这个节点；手拖进来的裸节点会在 `_ready()` 时自动补一个。
- 编辑器里显示的是占位框和标签（`map_component._draw()` 只在编辑器里跑），
  运行时才由 `Visual` 显示。

**通用参数**（`components/map_component.gd`）

| 参数 | 说明 |
|---|---|
| `cells` | 组件尺寸，单位是地图格（64 px）。薄面组件（冰、传送带、蹦床）只取顶部 16 px 做碰撞 |
| `channel` | 激活通道名。压力板广播到所有同名的组件；留空表示不参与 |
| `active` | 关掉后不碰撞、不 tick，但仍然会画出来（方便对比） |
| `label` / `show_label` | 组件上的中文小标签；主井默认不显示，试验场里显示 |

---

## 2. 单个组件

### 1) 粘性平台 `sticky_platform.gd`

碰到它的那一个身体会被**钉住**：不受重力、不再移动，另一端照常摆动。

| 参数 | 默认 | 说明 |
|---|---|---|
| `hold` | 208 | 弹簧被拉到多长时胶面「撕开」自动脱落（上限 230） |
| `peel_time` | 0.10 | 贴着竖墙时，朝背离方向按 A/D 多久会揭下来 |

**玩法**
- 悬挂：把头顶到天花板胶板上，脚在下面吊着。
- 借力：钉住时按住 `S` 蓄力，松开——**粘住的那一端在弹射瞬间保持不动**，
  反作用力全部加到自由端上，所以这一下比普通起跳猛得多（测试里脚部下击速度 852 px/s）。
  弹射后胶面会一直吸住，直到弹簧被拉到 `hold` 才会「啪」地放开。
- 回收：按 `C` 立即脱胶并把另一端收回来。
- 从竖墙上「揭下来」：朝背离墙的方向按 A/D 约 0.1 秒。

> 修复记录：早期版本在弹射时会把粘住的一端也一起放开，并且长度约束把修正量施加在
> **被粘住**的一端上，会把它推穿胶面，于是整条弹簧翻过来（头脚倒置）。现在长度约束
> 按 1/m 分配（被粘端视为无限质量、完全不动），并且头与脚之间有实体碰撞，二者不会再
> 互相穿过。

**注意**：钉住是位置锁定，不会沿着胶面滑动，所以它不是绳索物理。

### 2) 蹦床 `trampoline.gd`

| 参数 | 默认 | 说明 |
|---|---|---|
| `bounce` | 1.05 |  restitution，1.0 以上会越弹越高 |
| `min_launch` | 620 | 最低弹射速度（px/s） |
| `max_launch` | 1500 | 上限，防止叠加过头 |
| `min_impact` | 110 | 低于这个冲击速度当作普通地面，站着不会无限弹 |
| `cooldown` | 0.10 | 两次弹射之间的冷却 |

物块也会被弹（`on_block_hit`）。试验场 2 号站在垫子上弹起来顶碎上方的板（`face = Bottom`）。

### 3) 单向平台 `one_way_platform.gd`

| 参数 | 默认 | 说明 |
|---|---|---|
| `solid_face` | Top | 哪一面是实体：Top / Bottom / Left / Right |

体从实体面过来才碰撞，从另一面直接穿过；弹簧永远不挡（要挡弹簧请用实体平台）。
判定同时要求「身体在实体半边」且「正朝平台移动」，避免上升途中被平台另一面卡住的老 bug。

碰撞体是贴着实体面的 **16 px 薄片**（和冰面、传送带一致），所以从下方穿过时不会在
平台内部被弹开。

**把下半身拉上去**：头穿过平台、停在上面之后，先松开蓄力，**隔一小会儿**再按住 `C`——
脚会被收到平台上，头在它上方，落地就是正常站姿。按得太早（同帧）只会让脚吊在平台下方。
修复记录：以前脚会被收过头、翻到头顶上方，现在头脚互为实体、互相挡住，不会再翻。

### 4) 半透膜 `membrane.gd`

| 参数 | 默认 | 说明 |
|---|---|---|
| `pulse_speed` | 2.0 | 膜的呼吸速度（纯视觉） |

挡住身体、放行弹簧。它其实就是原版地图里所有平台一直以来的行为，做成独立组件是为了
**把规则说清楚**：和 `solid_block` 并排放在一起，就能看出「弹簧能否穿过」的差别。
试验场 4 号左边实体、右边膜，同一段跳跃在实体墙前面会被弹簧卡住。

### 5) 完全实体平台 `solid_block.gd`

没有参数。身体和弹簧都挡：`blocks_spring()` 返回 true，`collision/layer_components.gd`
会在每一帧拒绝「把弹簧拽穿实体」的位移。

**实现方式**：这是一个「移动否决」而不是真正的线圈碰撞——如果两端已经在墙的两侧
（极少见），它不会强行把两边推开，只是不让新的穿越发生。

### 6) 可破碎平台 `breakable_platform.gd`

| 参数 | 默认 | 说明 |
|---|---|---|
| `threshold` | 320 | 破碎所需能量（和 HUD 的「破板能量」同一单位） |
| `face` | Top | 接受冲击的面：Top / Bottom / Left / Right / Any |
| `respawn` | 0 | 多少秒后重建，0 = 本局不再出现 |
| `group` | "" | 同名的板会一起碎（留空 = 各自独立） |
| `channel` | "" | 被压力板点亮时直接碎裂 |
| `shatter_time` | 0.45 | **碎裂动画时长**（秒）：碎掉后先播完碎片飞散，再把节点本身从场景里清掉 |

**碎裂状态**

碎掉时先进入「碎裂」状态：木板的碎块向外飞散、旋转、淡出，这时它已经不参与碰撞。
`shatter_time` 播完后**把实例从场景里清掉**（从场景树和物理列表里移除、隐藏），
但对象会被 game 保留下来：玩家按 **R / Shift+R 重开**时放回原位并复位，
所以碎掉的木板会复原，其它被改变的东西也一起复位。设了 `respawn > 0` 的平台例外——它们按重生逻辑走。

**能量单位**：`½mv² / 1000`，或者整格下落 `m·g·64·格数 / 1000`
（脚部一格 = 90.72，所以 3 格 ≈ 272）。阈值不同、朝向不同、独立破碎都支持。

### 7) 冲击压力板 `impact_plate.gd`

| 参数 | 默认 | 说明 |
|---|---|---|
| `trigger_mode` | 冲击 | **触发方式**：`冲击`=能量超过 threshold 才触发（蓄力砸下）；`重量`=被压住就触发（人站上去 / 箱子压住），离开复位 |
| `threshold` | 240 | 触发能量（只在 `冲击` 模式生效）|
| `latching` | true | 触发后保持；false 则 `hold_time` 秒后自动释放 |
| `hold_time` | 2.0 | 非锁存时的保持时间 |
| `foot_only` | false | 只认脚（可以用头顶触发就不要勾） |
| `channel` | "" | 广播的通道名 |

**接线方式**：把板子的 `channel` 和别的组件的 `channel` 填成同一个名字，
板子触发时 `game/game.gd` 的 `activate()` → `component_bus.gd` 会调用那些组件的 `on_channel(on)`。

目前会响应通道的组件：

| 组件 | 收到 `on = true` 时 |
|---|---|
| `piston` | Trigger 模式弹出一次 |
| `conveyor` | 反向（`reverse_on_channel`） |
| `breakable_platform` | 直接碎裂 |
| `impact_plate` | 可以被另一块板串联 |

板子贴地放在地板行即可，碰撞带 1.5 px 的 skin，落地速度不会被地面先吃掉。

### 8) 可移动物块 `pushable_block.gd`

| 参数 | 默认 | 说明 |
|---|---|---|
| `mass` | 1.0 | 质量，影响推动量、压力板/破碎能量 |
| `friction` | 1400 | 地面摩擦（px/s²），越大越难推 |
| `push_scale` | 0.85 | 玩家动量传给箱子的比例 |
| `frozen` | false | 冻结成一个不动的箱子（做装饰或台阶） |

- 走进去就推，**按住方向键会一直推着走**（推力按「速度匹配」而不是一次冲量，
  所以持续接触不会像以前那样推一段就停）。质量越大推得越慢，摩擦也会拖慢它。
- 用头顶它会把它顶起来；站上去会被它带着走。
- 箱子落地速度够大时，会砸碎 `breakable_platform`、触发 `impact_plate`
  （能量按 `½mv²` 算，所以 1.4 质量的箱子从 4 格掉下来 ≈ 382）。
- 箱子之间会互相堆叠，也会被活塞推动、被传送带运走、在冰面上打滑。

### 9) 冰面 `ice_floor.gd`

| 参数 | 默认 | 说明 |
|---|---|---|
| `traction` | 0.5 | 按住方向时的抓地（越小加速越慢） |
| `speed_scale` | 1.5 | 行走速度上限倍率 |
| `block_friction` | 0.05 | 箱子的摩擦倍率 |

松手后制动力只有正常的 6 %，所以会一直滑出去。薄面（16 px），可以直接铺在地板行。

### 10) 传送带 `conveyor.gd`

| 参数 | 默认 | 说明 |
|---|---|---|
| `direction` | Right | Left / Right / Up / Down |
| `speed` | 190 | 皮带速度（px/s） |
| `reverse_on_channel` | true | 收到通道信号时反向，而不是停 |

站在上面会被匀速带走，逆着按方向键可以对抗；箱子也会被运走。
上下方向的皮带只在「站在皮带上」时生效，不是真正的流体。

### 11) 缓冲介质 `damping_medium.gd`

| 参数 | 默认 | 说明 |
|---|---|---|
| `drag` | 3.2 | 每秒吃掉多少比例的速度 |
| `gravity_scale` | 0.45 | 区域内重力倍率（0 = 漂浮，1 = 正常） |
| `affects_blocks` | true | 箱子也减速 |
| `updraft` | 0 | 额外上推力 |

不阻挡移动，只消耗能量：适合做水、泡沫、减速带。

### 12) 活塞 `piston.gd`

| 参数 | 默认 | 说明 |
|---|---|---|
| `axis` | Up | 伸出方向 Up / Down / Left / Right |
| `stroke` | 3 | 行程（格） |
| `period` | 2.4 | 一个完整来回的秒数（Cycle 模式） |
| `phase` | 0.0 | 相位，0.5 可以让两个活塞交替 |
| `mode` | Cycle | Cycle 自动往复 / Trigger 收到通道才弹一次 |
| `power` | 420 | 推开东西的力度 |
| `dwell` | 0.15 | 在两端停顿的比例 |

缸体和活塞杆是**两个独立的实体**（以前用二者的包围盒，导致杆两侧一大片看不见的墙）。
可以把人顶起来、把箱子推到别处、把人夹在天花板上（会挤住但不会掉血）。

### 13) 目标台 `goal_pad.gd`（试验场专用）

| 参数 | 默认 | 说明 |
|---|---|---|
| `caption` | 目标 | 台上方的小字 |

第一具身体落到台面上时会亮起 + 音效 + 粒子，用来给一关一个明确的"到达"目标。
它本身是 12 px 厚的实体条，不会影响物理手感；HUD 会显示本关目标的完成数。

---

## 3. 组合示例（试验场 13 号）

传送带把箱子送进压力板 `c` → 压力板点亮通道 `c`：
天花板上的裂纹板碎裂 + 活塞弹出。顶上的粘性板可以挂住观察。

这类接线只需要两件事：**同一个 `channel` 名字**，以及组件实现了 `on_channel()`。
要加新的可被激活的组件，实现 `on_channel(game, on)` 即可，不用改 `game/game.gd`。

---

## 4. 已知问题 / 还没做的

1. **弹簧不是刚体**：线圈本身没有碰撞盒，`solid_block` 用的是「修剪位移」的办法：
   被挡时只保留不穿越的那一部分（贴着平台滑动，不会整帧冻结），并在 HUD 显示
   「弹簧被实体挡住」、线圈变成橙红色。如果两端已经被塞到墙的两侧，它不会把两边弹开。
2. **粘性是位置锁定**：不会沿胶面滑动、也不会摆动（不是绳索）。张力超过 `hold` 会撕开。
3. **箱子不转**：轴对齐的盒子，没有旋转和翻倒。堆叠稳定，但被挤在墙角时可能有 1–2 px 抖动。
4. **竖直传送带是近似的**：只在身体踩在皮带上时施加速度，不是区域流场。想实现「上升气流」
   请用 `damping_medium.updraft`。
5. **活塞挤压无伤害**：被夹住只会被挤住；推力过大时会把身体挤出去（位置修正），可能穿模。
6. **缓冲介质不作用于弹簧**：只改两端身体和箱子的速度。
7. **试验场 13 号站只能用 TAB 切到**：数字键只到 `=`（12 号）。
8. **组件标签用系统 fallback 字体**：macOS 上中文正常；如果换到没有中文字体的机器，
   标签可能显示成方块（游戏 HUD 用的是 SystemFont 回退链，不受影响）。
9. **头与脚现在是实体**：线圈不能折到 29 px 以内，收脚时脚会顶到头顶而不是穿过去。
   这是为了防止头脚倒置，也是以后做倾斜/滚动的基础；`MIN_LENGTH` 是 35，正常操作碰不到。
10. **破碎板的 `respawn` 在按 R / 换站时会被重置**（`reset_state()` 会恢复成未破碎）。
11. **`_spring_block` 的判定会缩 3 px**，极细的斜向穿越仍可能漏过。
12. **第 4 / 5 站是对照关**：4 号是「膜墙可以翻过去」，5 号是「实体低板只能从下面走」。
    我最初把 5 号摆成几块够不到的悬空平台，是很差的关卡表达，已经改掉了。

---

## 5. 代码地图

| 文件 | 作用 |
|---|---|
| `components/map_component.gd` | 组件基类：网格吸附、碰撞回调、美术槽同步、`on_channel`、`reset_state()` |
| `components/<类型>/<类型>.gd` | 12 个组件的逻辑 |
| `components/<类型>/<类型>.tscn` | 12 个组件的场景（根 + `Visual`），**拖这个进关卡** |
| `visual/art_slot.gd` | 美术槽：纯色/贴图占位，换资源只改这里 |
| `player/player.tscn` | 玩家场景：Visual / Collision / Animation / Audio 四组子节点 |
| `player/player_view.gd` | 把 rig 的两个点同步到子节点；读碰撞圆半径 |
| `player/coil_line.gd` | 弹簧折线（Line2D） |
| `lab/lab.gd` | 试验场控制器（继承 `game/game.gd`，只管换站和 HUD） |
| `lab/lab_hud.gd` | 站点列表 + 实时遥测面板 |
| `lab/lab_map.tscn` | 13 个房间，由生成脚本写出 |
| `tools/build_lab_map.gd` | 试验场生成器（`--script` 运行，实例化组件场景） |
| `tools/component_test.gd` | 144 项行为/回归断言 |
| `tools/screenshot.gd` | 渲染任意场景到 PNG（用于改动前后的像素对比） |
| `tools/lab_tour.tscn` | 截图用驱动场景（每 2.5 秒换一站） |
| `game/game.gd` | 主循环编排；状态、按帧顺序、对外 API |
| `game/stage.gd` | 搭舞台 + 滚动 + 同步玩家 |
| `game/shaft_builder.gd` | 瓦片层 → 矩形 + 组件注册（静态，无状态） |
| `game/world_fx.gd` | 粒子、冲击环、屏幕震动的数据 |
| `level/fx_art.gd` | 粒子、冲击环的绘制占位 |
| `game/room_camera.gd` | 房间固定镜头与 0.23 s 混合 |
| `game/component_bus.gd` | 压力板通道广播、成组碎裂 |
| `game/run_state.gd` | 闸门进度、重开、暂停、练习键 |
| `collision/solver.gd` | 碰撞层调度：组件 → 物块 → 地形 |
| `collision/layer_components.gd` | 静态组件的碰撞 + 弹簧阻挡 |
| `collision/layer_blocks.gd` | 可移动物块、物块冲击与查询 |
| `collision/layer_terrain.gd` | 关卡里的矩形碰撞、裂纹闸板、落地能量 |
| `collision/geometry.gd` | 线段/矩形数学（静态） |
| `audio/audio_bank.gd` | 按名字绑定 `AudioStreamPlayer` 节点并播放（不再合成） |
| `ui/palette.gd` | 全局色板（唯一来源） |
| `level/shaft_level.tscn` | 关卡本体：5 个 Room，每个下面挂 Platform / Gate / Dock / 组件 |
| `level/room.tscn/.gd` | 房间：镜头框、存档点、标题 |
| `level/platform.tscn/.gd` | 平台（实心 / 棚架 / 井壁） |
| `level/gate.tscn/.gd` | 裂纹闸板：能量与提示文字是节点上的导出参数 |
| `level/dock.tscn/.gd` | 回收站 |
| `level/solid_thing.gd` | 上述三种实体的共同底座：`cells` / `thin` / `body_rect()` |
| `legacy/` | 瓦片版关卡的存档（被 `.gdignore` 隐藏，不参与游戏） |
| `rig/coil_rig.gd` | 双体弹簧；`traction/brake/carried/drag/gravity_scale` 与粘附状态 |

**关卡数据完全在场景里**：5 个房间、4 道闸门（250 / 650 / 790 / 925）都是
`level/shaft_level.tscn` 里的节点，回归测试会验证它们仍然能按原来的能量击穿。

---

## 6. 网格编辑（拖拽缩放）

关卡是一张 **64 px 的网格**，所有实体都吸附在上面。

### 拖拽手柄

`addons/grid_editor/` 是一个**只在编辑器里生效的插件**（打包进游戏时不存在）。
选中任何一个带 `cells` 属性的节点——平台、闸门、回收站、12 个组件都算——
2D 视图里会出现八个白色方块手柄：

| 拖哪里 | 效果 |
|---|---|
| 右边 / 下边 | 只改尺寸，左上角不动 |
| 左边 / 上边 | 改尺寸同时移动节点，**对角保持不动** |
| 角上 | 两个方向一起 |

- 每次拖动吸附一格（64 px），最小一格，拖不成负数。
- 拖动过程中 `cells` 实时变，检查器同步刷新。
- 关掉插件（项目设置 → 插件）游戏照常跑，只是没有手柄。

手柄的数学在 `addons/grid_editor/grid_resize.gd` 里，是纯函数，所以
`tools/component_test.gd` 里有 5 条断言在测它（"never collapses below one cell" 之类），
不靠手点。

### 网格吸附

- 组件、平台、闸门、回收站拖到哪都会吸附到 64 px 网格（`snap_to_grid()`，
  只在编辑器里跑，运行时不动坐标）。
- `Room` 节点在编辑器里会画出自己的**格子线**、镜头框和存档点，方便对位。
- 尺寸参数 `cells` 是**格数**，不是像素。`thin` 表示只有顶部 24 px 参与碰撞
  （棚架、闸门、回收站、冰面、传送带都是这种薄板）。

### 改尺寸会发生什么

`cells` 一变，`Visual` 的占位块和挂在它下面的 `Collision/Shape` 立刻跟着变。
碰撞求解器读的是 `body_rect()` / `collision_rect()`，所以**改格子就是改碰撞**，
没有第二处需要同步。
