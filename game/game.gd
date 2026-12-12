extends Node2D

# Prototype question: can moving one body against the other make deliberate
# takeoffs, landings and downward routes interesting across a short shaft?
#
# This file is the orchestrator. It owns the per-frame order (see _advance) and
# the live state; every subsystem it drives is a plain helper script next to it:
#
#   shaft_builder.gd   tile layers -> rectangles + component registry (static)
#   contact_solver.gd  every circle/rect contact, the spring blocker, blocks
#   world_fx.gd        particles, impact rings, screen shake
#   audio_bank.gd      the five synthesised sounds (the only one with state)
#   room_camera.gd     fixed camera frames per room + the blend between them
#   component_bus.gd   pressure-plate channels and breakable groups
#   run_state.gd       gate progress, restart, pause, practice keys
#
# The live state stays on this node (rig, terrain, broken, particles, ...) so the
# art layer, the HUD and the map components keep reading one copy of it.
const Rig := preload("res://rig/coil_rig.gd")
const Geometry := preload("res://collision/geometry.gd")
const Palette := preload("res://ui/palette.gd")
const Hud := preload("res://ui/coil_hud.gd")
const Room := preload("res://level/room.gd")
const ShaftBuilder := preload("res://game/shaft_builder.gd")
const ContactSolver := preload("res://collision/solver.gd")
const WorldFx := preload("res://game/world_fx.gd")
const AudioBank := preload("res://audio/audio_bank.gd")
const RoomCamera := preload("res://game/room_camera.gd")
const ComponentBus := preload("res://game/component_bus.gd")
const RunState := preload("res://game/run_state.gd")
const Stage := preload("res://game/stage.gd")
const VIEW_SIZE := Vector2(792, 552)

## --- 全局镜头设置 -----------------------------------------------------------
## 「怎么跟镜头」是游戏行为，所以默认值放在 gamemod 的 Coilfall 上；
## 房间只有在需要例外时才覆盖（见 room.gd 的 camera_mode）。
##
## 注意：这个工程没有 Camera2D 节点——摄像机是 game.camera 这个 Vector2，
## 每帧把 Viewport/World 反向平移来「移动镜头」（见 stage.gd 的 tick）。
@export_group("摄像机 Camera")

## 默认镜头行为（房间可以覆盖，见 room.gd）。索引和 room.gd 完全一致，
## 房间那边多一个 `inherit_camera` 开关决定要不要用这里。
@export_enum("跟随玩家", "固定取景", "整间房", "整关") var camera_mode := 1
## 跟随的平滑时间（秒）。0 = 硬跟随。
@export_range(0.0, 1.0, 0.01) var camera_smoothing := 0.12
## 默认视野尺寸（像素），房间可以覆盖。
@export var camera_size := Vector2i(792, 552)

@export_group("")
const CELL := Rig.CELL
const ENERGY_SCALE := 1000.0
const MINT := Palette.MINT
const AMBER := Palette.AMBER

var rooms: Array[Room] = []
var gates: Array[Dictionary] = []
var checkpoints: Array[Vector2] = []
var camera := Vector2.ZERO
var camera_start := Vector2.ZERO
var camera_time := 0.0
## 房间切换混合用的完整取景框（位置 + 尺寸）。
var camera_rect_start := Rect2()
## 当前实际覆盖的世界尺寸。整间房 / 整关模式会大于屏幕像素（缩放着看）。
var view_size_now := VIEW_SIZE
var active_room := 0
var support_row := 0
var free_fall := false
var impact_cells := 0

var rig := Rig.new()
var terrain: Array[Dictionary] = []
var dock := Rect2()
var broken := 0
var completed := false
@export var finish_on_dock_contact := false
## 网页关卡导出的角色参数。0 让旧场景继续沿用玩家场景和 Rig 的默认值。
@export_range(0.0, 1200.0, 10.0) var split_launch_speed := 0.0
@export_range(0.0, 1400.0, 5.0) var split_air_speed_limit := 0.0
var paused := false
## --- 对话 / 交互（E 键） ---------------------------------------------------
## 离玩家最近、且在交互范围内的对话点（components/对话点）。
var talk_target: Node = null
## 对话框是否打开（打开时 physics 暂停，只接受 E 推进/关闭）。
var dialog_open := false
var dialog_speaker := ""
var dialog_lines: Array[String] = []
var dialog_index := 0
var shake := 0.0
var elapsed := 0.0
var impact_score := 0.0
var impact_time := 0.0
var impact_gate := -1
var impact_broke := false
var particles: Array[Dictionary] = []
var rings: Array[Dictionary] = []
var rng := RandomNumberGenerator.new()
var font := SystemFont.new()
var mono := SystemFont.new()
var hud: Node2D
var level_loaded := false

## --- map components (jam addition) -----------------------------------------
## Every placeable component under Level, in scene order.
var components: Array[Node] = []
## The dynamic subset (pushable blocks) that needs its own physics pass.
var blocks: Array[Node] = []
## Show component captions in-game (the lab map turns this on).
var show_component_labels := false
## Seconds left on "the coil is being stopped by a solid platform" feedback.
var spring_blocked := 0.0
var spring_block_at := Vector2.ZERO
## Goal pads (lab maps only) and how many of them the player has touched down on.
var goals: Array[Node] = []

## --- stage ------------------------------------------------------------------
## The clipped playfield. Built by stage.gd; the map components end up inside it.
var _stage: Stage

## --- subsystems ------------------------------------------------------------
var _solver: ContactSolver
var _fx: WorldFx
var _audio: AudioBank
var _camera: RoomCamera
var _bus: ComponentBus
var _flow: RunState


func _ready() -> void:
	_stage = Stage.new(self)
	_solver = ContactSolver.new(self)
	_fx = WorldFx.new(self)
	_audio = AudioBank.new(self)
	_camera = RoomCamera.new(self)
	_bus = ComponentBus.new(self)
	_flow = RunState.new(self)

	font.font_names = PackedStringArray(["Microsoft YaHei", "PingFang SC", "Noto Sans CJK SC", "Arial"])
	mono.font_names = PackedStringArray(["Consolas", "Menlo", "DejaVu Sans Mono"])
	_bind("coil_left", [KEY_A, KEY_LEFT])
	_bind("coil_right", [KEY_D, KEY_RIGHT])
	_bind("coil_charge", [KEY_S, KEY_DOWN])
	_bind("coil_tuck", [KEY_C])
	rig.spring_block = _spring_block
	rig.reel_path_clear = _reel_path_clear
	if not has_node("Level"):
		_fail_configuration("res://level/shaft_level.tscn could not be loaded, so the shaft is missing.")
		return
	_scan_level()
	if rooms.is_empty():
		# 场景是在运行时才把房间挂进 Level 的（比如动态实例化房间），所以这里等一帧再扫一次。
		await get_tree().process_frame
		_scan_level()
	if rooms.is_empty():
		_fail_configuration("the level contains no rooms; every Room node needs level/room.gd.")
		return
	_build_stage()
	# HUD 也可以在场景里摆好（gamemod/game_mod.tscn 就是这么做的）。
	hud = get_node_or_null("Hud") as Node2D
	if hud == null:
		hud = _make_hud()
		add_child(hud)
	else:
		hud.set("game", self)
		if not hud.visible:
			push_warning("场景里的 Hud 被隐藏了（场景树的眼睛图标），已自动打开")
			hud.visible = true
	rng.randomize()
	_audio.bind(_stage.audio_root())
	_reset(true)
	_stage.tick()
	level_loaded = true
	_report_camera_mode()
	# 启动自检：跑起来先看一眼这行，就知道关卡到底有没有加载、玩家有没有生成。
	print("[关卡] 房间 %d 个 · 玩家 %s · 位置 %s" % [
		rooms.size(),
		"就绪" if _stage.player != null else "缺失",
		_stage.player.position if _stage.player != null else "-"])


## Overridden by the lab so it can swap in its own station readout.
func _make_hud() -> Node2D:
	return Hud.new(self)


## Reported instead of a wall of null-reference errors when the level is absent.
## In practice this only happens before the project has been imported once,
## because the shaft scene then cannot resolve the tile atlas.
func _fail_configuration(reason: String) -> void:
	level_loaded = false
	set_process(false)
	set_physics_process(false)
	push_error("COILFALL cannot start: " + reason + "\n"
		+ "The assets have probably not been imported yet. Run "
		+ "\"godot --headless --path . --import\" once, or just double-click "
		+ "\"试玩.cmd\", which imports automatically. Opening project.godot "
		+ "in the Godot editor also works.")


func _bind(action: StringName, keys: Array) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action)
	for key in keys:
		var event := InputEventKey.new()
		event.physical_keycode = key
		InputMap.action_add_event(action, event)


# --- level construction -----------------------------------------------------

## Bakes the tile layers into flat rectangles and registers every map component.
## The level is authored in the editor and read back here once, so nothing below
## ever queries the TileMap again.
## Reads the level scene tree into flat runtime data: rooms, checkpoints, gates,
## collidable rectangles and map components. Nothing is baked or generated — the
## nodes in `Level` are already the authored truth.
func _scan_level() -> void:
	var built := ShaftBuilder.build($Level, rig.foot.radius)
	terrain = built.terrain
	rooms = built.rooms
	gates = built.gates
	checkpoints = built.checkpoints
	dock = built.dock
	_collect_components()


func _collect_components() -> void:
	var found := ShaftBuilder.collect($Level, self)
	components = found.components
	blocks = found.blocks
	goals = found.goals


## Hands the authored level branches (rooms, walls, bridges and all) to the
## scrolling world. See stage.gd for the node layout.
func _build_stage() -> void:
	_stage.build($Level)
	if split_launch_speed > 0.0:
		rig.split_impulse = split_launch_speed
	if split_air_speed_limit > 0.0:
		rig.split_air_speed_limit = split_air_speed_limit


# --- camera -----------------------------------------------------------------

func room_camera(id: int) -> Vector2:
	return _camera.room_camera(id)


func _room_region(id: int) -> Rect2:
	return _camera.region(id)


# --- run flow ---------------------------------------------------------------

## Analytic height estimate for level design. Impacts use the actual velocity.
func free_fall_energy(mass: float, cells: int) -> float:
	return mass * Rig.GRAVITY * CELL * maxi(cells, 0) / ENERGY_SCALE


func _reset(all_gates: bool) -> void:
	_flow.reset(all_gates)


## Places the rig at a room's checkpoint without touching the gate counter.
func _spawn(room: int) -> void:
	_flow.spawn(room)


func _clear_run() -> void:
	_flow.clear_run()


func _set_paused(value: bool) -> void:
	_flow.set_paused(value)


func _break_gate(gate: int, contact: Vector2, energy: float, cells: int) -> void:
	_flow.break_gate(gate, contact, energy, cells)


func _land(contact: Vector2, speed: float, energy: float, gate: int, cells: int) -> void:
	_flow.land(contact, speed, energy, gate, cells)
	if _stage.player != null:
		_stage.player.play_anim("land")


# --- input and main loop ----------------------------------------------------

func _input(event: InputEvent) -> void:
	if not level_loaded:
		return
	if not (event is InputEventKey) or event.echo:
		return
	var key: Key = event.physical_keycode
	if dialog_open:
		if event.pressed and key == KEY_E:
			_talk()
		return
	if event.pressed and key == KEY_E:
		_talk()
		return
	# F 的短按/长按要区分：按下/松开都交给 _f_key。
	if _f_key(event):
		return
	if not event.pressed:
		return
	if _jump_key(key):
		return
	_flow.handle_key(key, event.shift_pressed)


## --- F 键：短按切换控制 / 长按收回 -----------------------------------------
##
## 合体状态：按 F → 分离（立刻生效）。
## 分离状态：短按（< F_HOLD_TIME 就松开）→ 切换控制上半身/下半身；
##           长按（≥ F_HOLD_TIME）→ 开始收回，把不受控制的一半拉回来。
const F_HOLD_TIME := 0.35
var _f_down := false
var _f_hold := 0.0
var _f_triggered := false


func _f_key(event: InputEventKey) -> bool:
	if event.physical_keycode != KEY_F:
		return false
	if event.pressed:
		_f_press()
	else:
		_f_release()
	return true


func _f_press() -> void:
	if rig == null or paused or rig.reeling:
		return
	_f_down = true
	_f_hold = 0.0
	if not rig.split:
		# 合体：直接分离。这一下算「已触发」，松开时不再切换控制。
		_f_triggered = true
		if rig.toggle_split():
			_split_effects()


func _f_release() -> void:
	var triggered := _f_triggered
	_f_down = false
	_f_hold = 0.0
	_f_triggered = false
	if triggered or rig == null or not rig.split or rig.reeling:
		return
	# 短按：切换控制上半身 / 下半身。
	rig.toggle_control()
	var at: Vector2 = rig.head.pos if rig.controlling_upper() else rig.foot.pos
	_ring(at, MINT, 26.0)
	_play("land", 0.4)
	if hud != null:
		hud.queue_redraw()


## 长按计时：由 _advance() 每步推进（暂停/对话时本来就不推进）。
func _tick_f_hold(dt: float) -> void:
	if not _f_down or _f_triggered or rig == null:
		return
	if not rig.split or rig.reeling:
		return
	_f_hold += dt
	if _f_hold >= F_HOLD_TIME:
		_f_triggered = true
		if rig.toggle_split():
			_split_effects()


func _split_effects() -> void:
	if rig == null:
		return
	if rig.split and rig.reeling:
		var mid: Vector2 = (rig.head.pos + rig.foot.pos) * 0.5
		_burst(mid, AMBER, 6, 120.0)
	elif rig.split:
		_burst(rig.head.pos, MINT, 8, 160.0)
		_ring(rig.head.pos, MINT, 34.0)
	else:
		var middle: Vector2 = (rig.head.pos + rig.foot.pos) * 0.5
		_burst(middle, AMBER, 10, 170.0)
		_ring(middle, AMBER, 40.0)
	_play("land", 0.7)
	if hud != null:
		hud.queue_redraw()


## 空格：不用弹簧的小跳。吃掉返回 true。
func _jump_key(key: Key) -> bool:
	if key != KEY_SPACE or rig == null:
		return false
	if rig.small_jump():
		var at: Vector2 = rig.foot.pos
		if rig.split:
			at = rig.head.pos if rig.controlling_upper() else rig.foot.pos
		_burst(at, MINT, 5, 90.0)
		_play("launch", 0.35)
		if hud != null:
			hud.queue_redraw()
	return true



## E 键：没开对话 → 打开最近的对话点；已打开 → 推进 / 最后一句关闭。
func _talk() -> void:
	if not dialog_open:
		if talk_target != null:
			open_dialog(talk_target)
		return
	if dialog_index + 1 >= dialog_lines.size():
		close_dialog()
		return
	dialog_index += 1
	if hud != null:
		hud.queue_redraw()


## 打开一个对话点的对话（数据由组件的 dialog_data() 提供）。
func open_dialog(point: Node) -> void:
	if point == null or not is_instance_valid(point) or not point.has_method("dialog_data"):
		return
	var data: Dictionary = point.dialog_data()
	dialog_speaker = String(data.get("speaker", ""))
	dialog_lines.clear()
	for line in data.get("lines", []):
		dialog_lines.append(String(line))
	dialog_index = 0
	if dialog_lines.is_empty():
		return
	dialog_open = true
	talk_target = null
	if point.has_method("mark_talked"):
		point.mark_talked()
	if hud != null:
		hud.queue_redraw()


func close_dialog() -> void:
	if not dialog_open:
		return
	dialog_open = false
	dialog_lines.clear()
	dialog_index = 0
	dialog_speaker = ""
	if hud != null:
		hud.queue_redraw()


## 每帧刷新「可以对话」的目标：最近的、玩家在范围内的对话点。
func _refresh_talk_target() -> void:
	talk_target = null
	if dialog_open or rig == null:
		return
	var foot := rig.foot.pos
	var best := INF
	for component in components:
		if not is_instance_valid(component) or not component.has_method("dialog_data"):
			continue
		if component.has_method("can_talk") and not component.can_talk():
			continue
		var distance: float = foot.distance_to(component.center())
		if distance <= float(component.interact_radius_px()) and distance < best:
			best = distance
			talk_target = component


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and is_node_ready():
		_set_paused(true)


func _physics_process(dt: float) -> void:
	if paused or not level_loaded or dialog_open:
		return
	_advance(dt, Input.get_axis("coil_left", "coil_right"),
		Input.is_action_pressed("coil_charge"), Input.is_action_pressed("coil_tuck"))


## 收回/合体的视线检测：线段被固体（地形砖/实体组件）挡住吗？
## 用来避免「隔着墙把头和脚合到一起」。单向平台不算墙。
func _sight_blocked(from: Vector2, to: Vector2, radius: float) -> bool:
	if from.distance_squared_to(to) < 0.25:
		return false
	var grow := maxf(radius, 1.0)
	for solid in terrain:
		var gate: int = solid.gate
		if gate >= 0 and gate < broken:
			continue
		if Geometry.segment_rect(from, to, (solid.rect as Rect2).grow(grow)):
			return true
	for component in components:
		if not is_instance_valid(component) or not component.active:
			continue
		if component.is_dynamic() or not component.blocks_bodies():
			continue
		if component.has_method("solid_normal"):
			continue
		for rect: Rect2 in component.collision_rects():
			if Geometry.segment_rect(from, to, rect.grow(grow)):
				return true
	for block in blocks:
		if block.active and Geometry.segment_rect(from, to, block.grid_rect().grow(grow)):
			return true
	return false


func _reel_path_clear(body: Rig.Body, target: Vector2) -> bool:
	var samples := maxi(1, ceili(body.pos.distance_to(target) / minf(2.0, body.radius)))
	for i in range(samples + 1):
		var at := body.pos.lerp(target, float(i) / samples)
		for solid in terrain:
			if solid.gate >= 0 and solid.gate < broken:
				continue
			if _reel_intersects(body, at, solid.rect):
				return false
		for block in blocks:
			if block.active and _reel_intersects(body, at, block.grid_rect()):
				return false
		for component in components:
			if component.is_dynamic() or not component.active or not component.blocks_bodies():
				continue
			# 单向板仍允许途经，合体的最终落点需要离开板面。
			if i < samples and component.has_method("solid_normal"):
				continue
			var contact: Dictionary = component.deepest_contact(at, body.radius)
			if float(contact.get("penetration", 0.0)) > 0.02:
				return false
	return true


func _reel_intersects(body: Rig.Body, at: Vector2, rect: Rect2) -> bool:
	var closest := at.clamp(rect.position, rect.end)
	return at.distance_squared_to(closest) < pow(maxf(body.radius - 0.02, 0.0), 2.0)


## 点是否被固体占据（收回完成时挑选「整副身体」的落点用）。
func _space_blocked(pos: Vector2, radius: float) -> bool:
	var r2 := radius * radius
	for solid in terrain:
		var gate: int = solid.gate
		if gate >= 0 and gate < broken:
			continue
		var rect: Rect2 = solid.rect
		if pos.distance_squared_to(pos.clamp(rect.position, rect.end)) < r2:
			return true
	for component in components:
		if not is_instance_valid(component) or not component.active:
			continue
		if component.is_dynamic() or not component.blocks_bodies():
			continue
		for rect: Rect2 in component.collision_rects():
			if pos.distance_squared_to(pos.clamp(rect.position, rect.end)) < r2:
				return true
	return false


func _advance(dt: float, steer: float, hold: bool, retract: bool) -> void:
	_tick_f_hold(dt)
	if not completed:
		elapsed += dt
	_tick_world(dt)
	var operating_spring := hold or retract or rig.charging or rig.tucked
	if operating_spring:
		free_fall = false
	elif rig.foot.grounded and absf(rig.foot.vel.y) < 1.0:
		free_fall = true
	rig.sight_blocked = _sight_blocked
	rig.space_blocked = _space_blocked
	rig.step(dt, steer, hold, retract, _on_action, _collide)
	if not rig.last_release.is_empty():
		_report_release(rig.last_release)
		rig.last_release = {}
	_fx.tick(dt)
	_camera.tick(dt)
	_stage.tick()
	hud.queue_redraw()


## One pass over everything that moves before the rig integrates: components
## (pistons, plates, belts) and then the dynamic blocks they may be shoving.
func _tick_world(dt: float) -> void:
	# 快照遍历：组件在自己的 tick 里可能请求移除自己（可破碎平台碎裂后清除实例），
	# 直接遍历原数组会踩坏 for 循环。
	for component in components.duplicate():
		if is_instance_valid(component) and components.has(component):
			component.tick(self, dt)
	for block in blocks:
		block.tick_block(self, dt)
		if block.landed_speed > 140.0:
			_solver.block_impact(block)
			block.landed_speed = 0.0
	_refresh_talk_target()


# --- 碎裂/清除的组件：退役与复原 -------------------------------------------
#
## 碎裂后要「清掉实例」的组件（比如可破碎平台）不会真的 free：从场景和物理
## 列表里摘下来、隐藏，记录原父节点和位置。按 R / Shift+R 重开时原样放回并
## reset_state()，所以碎掉的木板会复原，其它被改变的东西也一起复位。
var retired_components: Array = []


## 把一个组件从运行中的场景里「退役」：摘掉、隐藏、从物理列表移除。
func retire_component(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	components.erase(node)
	var parent := node.get_parent()
	var index := node.get_index() if parent != null else -1
	if parent != null:
		parent.remove_child(node)
	var item := node as CanvasItem
	if item != null:
		item.visible = false
	if node.get("active") != null:
		node.set("active", false)
	retired_components.append({"node": node, "parent": parent, "index": index})


## 重开时把退役的组件放回原位并复位。`clear_run()` 会先调它。
func restore_retired_components() -> void:
	for record in retired_components:
		var node: Node = record["node"]
		var parent: Node = record["parent"]
		if not is_instance_valid(node):
			continue
		if parent != null and is_instance_valid(parent) and node.get_parent() == null:
			parent.add_child(node)
			parent.move_child(node, clampi(int(record["index"]), 0, parent.get_child_count() - 1))
		if node.get("active") != null:
			node.set("active", true)
		if node.has_method("reset_state"):
			node.reset_state()
		var item := node as CanvasItem
		if item != null:
			item.visible = true
		if not components.has(node):
			components.append(node)
	retired_components.clear()


func _exit_tree() -> void:
	# Retired components no longer have a parent to release them on scene exit.
	for record in retired_components:
		var node: Node = record["node"]
		if is_instance_valid(node):
			node.free()
	retired_components.clear()


func _report_release(release: Dictionary) -> void:
	var at: Vector2 = release.point
	var reason: String = release.reason
	var hue := AMBER if reason == "snap" else MINT
	_burst(at, hue, 6 if reason != "snap" else 10, 150.0)
	_ring(at, hue, 26.0)
	if reason == "snap":
		_play("land", 0.9)


# --- collision (the rig calls these; the solver does the work) --------------

func _collide(body: Rig.Body, allow_impact: bool) -> void:
	_solver.collide(body, allow_impact)


func _spring_block(body: Rig.Body, from: Vector2, to: Vector2) -> Vector2:
	return _solver.spring_block(body, from, to)


## Solid rectangles a falling block has to resolve against (pushable_block calls this).
func block_solids(exclude: Node) -> Array:
	return _solver.block_solids(exclude)


## Sweep a crate chain along one axis, stopping at any hard obstacle.
func move_block_chain(origin: Rect2, direction: Vector2, distance: float,
		driver: Node = null, piston: Node = null, dt := 0.0) -> float:
	return _solver.move_block_chain(origin, direction, distance, driver, piston, dt)


## The surface a block is standing on (pushable_block calls this).
func surface_below(block: Node) -> Dictionary:
	return _solver.surface_below(block)


# --- components: channels and effects ---------------------------------------

## Pressure plates announce on their channel; every component sharing the name
## reacts (pistons fire, belts reverse, breakables shatter, membranes open).
func activate(channel: String, on: bool) -> void:
	_bus.activate(channel, on)


func break_group(group: String) -> void:
	_bus.break_group(group)


func shatter(rect: Rect2, hue: Color, at: Vector2) -> void:
	_fx.shatter(rect, hue, at)


# --- public effects API used by components ----------------------------------

func burst(at: Vector2, hue: Color, count: int, speed: float) -> void:
	_fx.burst(at, hue, count, speed)


func ring(at: Vector2, hue: Color, radius: float) -> void:
	_fx.ring(at, hue, radius)


func play(key: String, strength: float) -> void:
	_audio.play(key, strength)


func shake_by(amount: float) -> void:
	shake = maxf(shake, amount)


## Internal spellings, kept so the level's own call sites read the same as the
## component-facing API above.
func _burst(at: Vector2, hue: Color, count: int, speed: float) -> void:
	_fx.burst(at, hue, count, speed)


func _ring(at: Vector2, hue: Color, radius: float) -> void:
	_fx.ring(at, hue, radius)


func _play(key: String, strength: float) -> void:
	_audio.play_raw(key, strength)


# --- queries used by the HUD ------------------------------------------------

func goals_in_room(index: int) -> Array:
	var region: Rect2 = _room_region(index)
	var found: Array = []
	for goal in goals:
		if region.has_point(goal.center()):
			found.append(goal)
	return found


func goals_lit(only_room := -1) -> int:
	var subset: Array = goals if only_room < 0 else goals_in_room(only_room)
	var lit := 0
	for goal in subset:
		if goal.lit:
			lit += 1
	return lit


func surface_title(key: String) -> String:
	match key:
		"ice": return "冰面"
		"conveyor": return "传送带"
		"block": return "物块"
		"one-way": return "单向平台"
		"breakable": return "裂纹板"
		"trampoline": return "蹦床"
		"solid": return "实体"
		"membrane": return "半透膜"
		"arc": return "圆弧轨道"
	return key


func _on_action(action: String, at: Vector2, amount: float) -> void:
	var hue := Color("7ef2ce") if action == "launch" else Color("ffbf81")
	_burst(at + Vector2(0, 8), hue, 6, 145.0)
	_ring(at, hue, 29.0)
	_play(action, lerpf(0.76, 1.0, amount))
	if _stage.player != null:
		_stage.player.play_anim(action)

## 启动时把「全局 / 房间 / 实际」镜头模式打出来，方便排查为什么没生效。
func _report_camera_mode() -> void:
	if rooms.is_empty():
		return
	var names: Array[String] = ["跟随玩家", "固定取景", "整间房", "整关"]
	var room: Room = rooms[active_room]
	var room_part: String = "继承"
	if not bool(room.inherit_camera):
		room_part = names[clampi(int(room.camera_mode), 0, 3)]
	print("[镜头] 全局=%s ｜ 房间「%s」=%s → 实际=%s" % [
		names[clampi(int(camera_mode), 0, 3)], room.name, room_part,
		names[_camera.mode_of(room)]])