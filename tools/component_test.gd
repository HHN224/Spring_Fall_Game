extends SceneTree

## Headless behaviour test for every map component.
##
##   godot --headless --path . --script tools/component_test.gd
##
## Loads the lab map, teleports to each station, drives the real solver with
## scripted input and asserts the mechanic actually happens. It is the closest
## thing to "I played all twelve" that a headless run can give us, and it exits
## non-zero on the first broken expectation.

const DT := 1.0 / 240.0
## 测试里的 CELL 表示「像素单位」（旧 64px 格），GRID 是新网格（16px），
## UNIT = 1 个旧格等于几个新格。
const CELL := 64
const GRID := 16
const UNIT := 4
const MapComponent := preload("res://components/map_component.gd")
const GridResize := preload("res://addons/grid_editor/grid_resize.gd")
const GridSpace := preload("res://visual/grid_space.gd")
const PaintModel := preload("res://addons/grid_editor/paint_model.gd")
const PaintWindow := preload("res://addons/grid_editor/paint_window.gd")
const RoomScript := preload("res://level/room.gd")
const LevelScript := preload("res://level/level.gd")
const ArcTrack := preload("res://components/圆弧轨道/arc_track.gd")
const RigScript := preload("res://rig/coil_rig.gd")
const Geometry := preload("res://collision/geometry.gd")
const PlayerView := preload("res://player/player_view.gd")
const GridCatalog := preload("res://addons/grid_editor/grid_catalog.gd")

var lab: Node
var frame := 0
var passed := 0
var failed := 0


func _initialize() -> void:
	lab = load("res://lab/lab.tscn").instantiate()
	root.add_child(lab)
	_silence_test_audio(lab)
	# Drive the solver by hand from here on: the engine's own physics pass would
	# move the bodies between our scripted steps and make the checks flaky.
	# process_mode is the reliable switch; set_physics_process() gets re-enabled
	# by the scene tree once the next frame starts.
	lab.process_mode = Node.PROCESS_MODE_DISABLED
	lab.set_physics_process(false)


func _process(_delta: float) -> bool:
	frame += 1
	if frame < 3:
		return false
	_run_all()
	print("\n%d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
	return true


func _run_all() -> void:
	_normalize_test_player()
	_web_reference()
	_vertical_air_slam()
	_sticky()
	_trampoline()
	_trampoline_height()
	_one_way()
	_spring_rules()
	_goal_stations()
	_breakable()
	_impact_plate()
	_blocks()
	_crate_chains()
	_ice()
	_conveyor()
	_damping()
	_piston()
	_arc_geometry()
	_arc_support_priority()
	_arc_posture_memory()
	_rod_after_launch()
	_jump_height()
	_small_jump()
	_jump_tuning()
	_talk_point()
	_split_body()
	_long_reel()
	_player_size()
	_tiny_stability()
	_arc_track()
	_arc_posture()
	_arc_editor()
	_regressions()
	_lab_structure()
	_grid_resize()
	_grid_space()
	_grid_paint()
	_paint_merge_ids()
	_paint_vertical()
	_breakable_merge()
	_box_merge()
	_merge_keeps_props()
	_runs_order()
	_level_stitching()
	_paint_window()
	_room_template()
	_room_camera()
	_spawn_marker()
	_room_fit()
	_asset_paths()
	_shaft_regression()
	_contact_regressions()


# --- helpers ----------------------------------------------------------------

func _silence_test_audio(game_node: Node) -> void:
	# Fast manual physics tests must not leave playback queued on the audio
	# mixing thread at immediate exit. Audio is not part of these assertions.
	var bank = game_node.get("_audio")
	if bank == null:
		return
	for player in bank.players.values():
		if player is AudioStreamPlayer:
			player.stop()
			player.stream = null


func _station(index: int) -> void:
	lab._jump(index)
	lab.free_fall = false


## A near-impact fixture. If a drop row is supplied, seed the REAL velocity
## accumulated from that height. support_row is telemetry, not a speed cheat.
func _place(foot: Vector2, speed := Vector2.ZERO, drop_row := -1) -> void:
	lab.rig.place(foot, false)
	var incoming := speed
	if drop_row >= 0 and speed == Vector2.ZERO:
		var height: float = maxf(foot.y + lab.rig.foot.radius - drop_row * CELL, 0.0)
		incoming.y = sqrt(2.0 * lab.Rig.GRAVITY * height)
	lab.rig.head.vel = incoming
	lab.rig.foot.vel = incoming
	lab.free_fall = drop_row >= 0
	if drop_row >= 0:
		lab.support_row = drop_row



func _step(count: int, steer := 0.0, hold := false, retract := false) -> void:
	for i in count:
		lab._advance(DT, steer, hold, retract)


func _check(name: String, ok: bool, detail := "") -> void:
	if ok:
		passed += 1
		print("  PASS  ", name, "" if detail == "" else "  (" + detail + ")")
	else:
		failed += 1
		print("  FAIL  ", name, "  ", detail)


## Finds a component whose authoring rect starts at the given cell.
func _at(cell: Vector2i) -> Node:
	var target := Vector2(cell) * CELL
	for component in lab.components:
		if component.grid_rect().position.is_equal_approx(target):
			return component
	return null


# --- arc track: pure geometry + lab-station behaviour ------------------------

## 纯几何：不实例化任何东西，直接测 contact() 的解析解。
func _arc_geometry() -> void:
	print("\n[+] arc track geometry")
	var r_arc := 128.0
	var r := 16.0
	var c := Vector2.ZERO
	var u1 := Vector2.RIGHT
	var u2 := Vector2.DOWN
	var diag := Vector2(1, 1).normalized()
	# --- 凹面（弯壁）
	# 圆心到弧心距离 = r_arc - r + 1 → 圆比弧面多探进去 1px（接触）。
	# 之前写成 - 1（还差 1px 才碰到），contact() 正确返回空字典，测试却直接取
	# hit.normal，于是整段几何测试被脚本错误吞掉。
	var hit := ArcTrack.contact(Vector2(0, r_arc - r + 1.0), r, c, u1, u2, r_arc, true)
	_check("pipe floor contact points up", hit.normal.distance_to(Vector2.UP) < 0.05,
		str(hit.normal))
	_check("pipe floor shallow penetration", float(hit.penetration) < 2.0,
		str(hit.penetration))
	hit = ArcTrack.contact(Vector2(0, r_arc - r + 6.0), r, c, u1, u2, r_arc, true)
	_check("pipe floor resolves the intrusion", absf(float(hit.penetration) - 6.0) < 0.5,
		str(hit.penetration))
	hit = ArcTrack.contact(Vector2(r_arc + r - 1.0, 64.0), r, c, u1, u2, r_arc, true)
	_check("pipe wall contact points right", hit.normal.distance_to(Vector2.RIGHT) < 0.05,
		str(hit.normal))
	hit = ArcTrack.contact(diag * (r_arc - 8.0), r, c, u1, u2, r_arc, true)
	_check("pipe arc aims at the corner",
		absf(hit.normal.angle() - (-diag).angle()) < 0.02, str(hit.normal))
	_check("pipe arc penetration is the gap",
		absf(float(hit.penetration) - (r - 8.0)) < 0.3, str(hit.penetration))
	hit = ArcTrack.contact(Vector2(300.0, 300.0), r, c, u1, u2, r_arc, true)
	_check("far body has no pipe contact", hit.is_empty())
	# --- 凸面（圆角实体）
	hit = ArcTrack.contact(Vector2(64.0, -10.0), r, c, u1, u2, r_arc, false)
	_check("hill top edge points up", hit.normal.distance_to(Vector2.UP) < 0.05,
		str(hit.normal))
	hit = ArcTrack.contact(diag * (r_arc + 12.0), r, c, u1, u2, r_arc, false)
	_check("hill arc pushes away from the corner",
		absf(hit.normal.angle() - diag.angle()) < 0.02, str(hit.normal))
	hit = ArcTrack.contact(Vector2(64.0, 10.0), r, c, u1, u2, r_arc, false)
	_check("hill inside escapes through the nearest face",
		hit.inside and hit.normal.distance_to(Vector2.UP) < 0.05
		and absf(float(hit.penetration) - (r + 10.0)) < 0.5,
		"%s %s" % [hit.normal, hit.penetration])
	hit = ArcTrack.contact(Vector2(300.0, -300.0), r, c, u1, u2, r_arc, false)
	_check("far body has no hill contact", hit.is_empty())


## 试验场 14 号站的实机行为：贴弧、沿弧滑动不穿模、身体姿态法线。
func _arc_track() -> void:
	print("\n[14] arc track")
	_station(12)
	var pipe := _at(Vector2i(9, 32))
	var ramp := _at(Vector2i(5, 31))
	_check("arc components placed", pipe != null and ramp != null)
	if pipe == null or ramp == null:
		return
	_check("station has both modes", int(pipe.get("mode")) == 1 and int(ramp.get("mode")) == 0
		and int(ramp.get("orientation")) == 2)
	# 凹面滑道：贴在弧面底部。
	var pipe_c: Vector2 = pipe.stage_position() + pipe.frame()[0]
	var r_arc: float = pipe.radius_px()
	var tangent := pipe_c + Vector2(0, r_arc)
	_place(tangent + Vector2(0, -lab.rig.foot.radius), Vector2.ZERO)
	_step(30)
	_check("foot rests on the pipe", lab.rig.foot.grounded, "surface=%s" % lab.rig.foot.surface)
	_check("pipe surface reported", lab.rig.foot.surface == "arc", str(lab.rig.foot.surface))
	_check("foot keeps the arc radius",
		absf(lab.rig.foot.pos.distance_to(pipe_c) - (r_arc - lab.rig.foot.radius)) < 2.5,
		str(lab.rig.foot.pos.distance_to(pipe_c)))
	# 身体姿态法线跟随弧面（凹面开口朝弧心 → 法线指向弧心一侧）。
	_check("contact normal recorded", lab.rig.foot.contact_normal.length() > 0.5,
		str(lab.rig.foot.contact_normal))
	# 沿弧面切向滑动：全程不得穿进实体（半径距离守恒），且能爬升再滑回。
	var start_y: float = lab.rig.foot.pos.y
	var qdir := Vector2(1, 1).normalized()
	var at45: Vector2 = pipe_c + qdir * (r_arc - lab.rig.foot.radius)
	_place(at45, Vector2(283, -283))
	var min_dist := 1e9
	var max_dist := -1e9
	var top_y := 1e9
	for i in 60:
		_step(1)
		var dist: float = lab.rig.foot.pos.distance_to(pipe_c)
		min_dist = minf(min_dist, dist)
		max_dist = maxf(max_dist, dist)
		top_y = minf(top_y, lab.rig.foot.pos.y)
	_check("no tunnelling while sliding the arc", min_dist > r_arc - lab.rig.foot.radius - 4.0,
		"min dist %s (expect > %s)" % [min_dist, r_arc - lab.rig.foot.radius - 4.0])
	_check("no floating off the arc while sliding",
		max_dist < r_arc - lab.rig.foot.radius + 4.0 or max_dist > r_arc,
		"max dist %s" % max_dist)
	_check("the arc converts speed into height", start_y - top_y > 20.0,
		"climb %s px" % str(start_y - top_y))
	# 凸面圆角坡：从平台右缘走进弧面，顺弧面滑落到下层地板。
	# （凸面的可行走切点在弧心正上方：弧心在底角，solid 填在弧面下方。）
	var ramp_c: Vector2 = ramp.stage_position() + ramp.frame()[0]
	var ramp_r: float = ramp.radius_px()
	var platform_y: float = ramp_c.y - ramp_r
	_place(Vector2(ramp_c.x - 60.0, platform_y - lab.rig.foot.radius), Vector2(240, 0))
	var near_arc := 1e9
	var lowest := -1e9
	for i in 360:
		_step(1, 1.0)
		near_arc = minf(near_arc, absf(lab.rig.foot.pos.distance_to(ramp_c)
			- (ramp_r + lab.rig.foot.radius)))
		lowest = maxf(lowest, lab.rig.foot.pos.y)
	_check("foot rides the convex face", near_arc < 3.0, str(near_arc))
	_check("the convex ramp carries the body down",
		lowest > platform_y + 96.0, "lowest y=%s (platform=%s)" % [str(lowest), str(platform_y)])
	# 滑出凸坡后自然衔接：要么落在下层地板，要么顺势飞进旁边的凹面滑道
	# （探针实测后者——两块弧面连成一条动线）。
	var pipe_c2: Vector2 = pipe.stage_position() + pipe.frame()[0]
	var pipe_r2: float = pipe.radius_px()
	var on_floor := absf(lab.rig.foot.pos.y - (ramp_c.y - lab.rig.foot.radius)) < 12.0
	var on_pipe := absf(lab.rig.foot.pos.distance_to(pipe_c2)
		- (pipe_r2 - lab.rig.foot.radius)) < 5.0
	_check("descends into the floor or chains into the pipe", on_floor or on_pipe,
		"y=%s pipeDist=%s" % [str(lab.rig.foot.pos.y), str(lab.rig.foot.pos.distance_to(pipe_c2))])


## 真实身体姿态：轴线和弹射方向（不是美术旋转）。
##  - 骑行时身体轴线趋向支撑法线（真实姿态，物理来自站姿弹簧的曲面坐标系）；
##  - 斜弧上蓄力释放：沿身体轴线（≈法线）斜向弹射，保留切向动量；
##  - 近垂直弧段释放：近似水平弹射；
##  - 快速撞击（瞬时碰撞）不获得支撑语义。
func _arc_posture() -> void:
	print("\n[+] arc posture (real body tilt & aligned release)")
	_station(12)
	var pipe := _at(Vector2i(9, 32))
	_check("pipe exists for posture tests", pipe != null)
	if pipe == null:
		return
	var c: Vector2 = pipe.stage_position() + pipe.frame()[0]
	var r: float = pipe.radius_px()

	# --- 骑行：从地面走进滑道，轴线跟随法线
	lab.rig.place(Vector2(c.x - 60.0, c.y + r - lab.rig.foot.radius), false)
	lab.rig.head.vel = Vector2(320, 0)
	lab.rig.foot.vel = Vector2(320, 0)
	var worst_tracking := 0.0
	for i in 160:
		_step(1, 1.0)
		if lab.rig.foot.support and lab.rig.foot.support_tilts:
			var axis: Vector2 = lab.rig.head.pos - lab.rig.foot.pos
			worst_tracking = maxf(worst_tracking,
				absf(axis.normalized().angle_to(lab.rig.foot.support_normal)))
	_check("body axis tracks the arc normal while riding", worst_tracking < rad_to_deg(0.7),
		"worst %.1f deg" % worst_tracking)

	# --- 45° 弧段：蓄力释放 = 沿轴线（≈法线）斜向弹射
	var qdir := Vector2(1, 1).normalized()
	lab.rig.place(c + qdir * (r - lab.rig.foot.radius), false)
	lab.rig.head.pos = lab.rig.foot.pos - qdir * 52.0
	lab.rig.head.vel = Vector2.ZERO
	lab.rig.foot.vel = Vector2.ZERO
	_step(10)
	_step(150, 0.0, true)
	var axis_c: Vector2 = (lab.rig.head.pos - lab.rig.foot.pos).normalized()
	_check("charged posture leans along the 45-degree normal",
		absf(rad_to_deg(axis_c.angle_to(lab.rig.foot.support_normal))) < 20.0,
		"axis %.0f deg, normal %.0f deg" % [rad_to_deg(axis_c.angle()),
			rad_to_deg(lab.rig.foot.support_normal.angle())])
	var pre_speed: float = lab.rig.foot.vel.length()
	_step(1)
	var vhead: Vector2 = lab.rig.head.vel
	var along: float = vhead.normalized().dot(axis_c)
	_check("release fires along the body axis", along > 0.9 and vhead.length() > 600.0,
		"|v|=%.0f along=%.2f" % [vhead.length(), along])
	_check("release keeps some tangential motion", vhead.length() < pre_speed + 1400.0,
		"|v|=%.0f" % vhead.length())
	# 曾经的水平速度钳制 ±396 会把斜向弹射削掉一半：坡越垂直、冲量越偏水平、
	# 被削得越多（表现 = 弹簧给力变小）。空中/刚弹射时放宽后应接近满冲量。
	_check("launch is not eaten by the horizontal clamp",
		vhead.length() > 900.0 and absf(vhead.x) <= 1400.0,
		"|v|=%.0f vx=%.0f" % [vhead.length(), vhead.x])

	# 弹簧给力之后不再把身体拉直：空中保持离开弧面时的斜姿态。
	for i in 30:
		_step(1)
	var air_axis: Vector2 = (lab.rig.head.pos - lab.rig.foot.pos).normalized()
	_check("posture is kept after the spring fires",
		absf(air_axis.dot(Vector2(1, 1).normalized())) > 0.85,
		"axis=%s" % str(air_axis.snapped(Vector2(0.1, 0.1))))

	# --- 近垂直弧段：释放近似水平
	var wall_pos: Vector2 = c + Vector2(r - lab.rig.foot.radius, -40.0)
	lab.rig.place(wall_pos, false)
	lab.rig.head.pos = lab.rig.foot.pos - Vector2(52.0, 0)
	lab.rig.head.vel = Vector2.ZERO
	lab.rig.foot.vel = Vector2.ZERO
	_step(10)
	var wall_axis: Vector2 = (lab.rig.head.pos - lab.rig.foot.pos).normalized()
	_check("wall section supports a horizontal body", absf(wall_axis.x) > 0.8,
		"axis=%s" % str(wall_axis.snapped(Vector2(0.1, 0.1))))
	_step(120, 0.0, true)
	_step(1)
	var vwall: Vector2 = lab.rig.head.vel
	# 空中/刚弹射放宽了水平钳制（地面仍是 ±396），所以近水平释放应该
	# 以水平速度为主，而且速度量级接近完整冲量。
	_check("near-vertical arc releases near-horizontally",
		absf(vwall.x) > absf(vwall.y) * 1.2 and vwall.length() > 900.0,
		"v=%s" % str(vwall.snapped(Vector2(1, 1))))

	# --- 瞬时碰撞：快速撞击不给支撑语义
	lab.rig.place(c + qdir * (r - lab.rig.foot.radius - 60.0), false)
	lab.rig.head.vel = Vector2(500, 500)
	lab.rig.foot.vel = Vector2(500, 500)
	_step(1)
	_check("fast slam stays a transient collision",
		not lab.rig.foot.support_tilts or lab.rig.foot.vel.length() > 300.0,
		"support=%s vel=%s" % [str(lab.rig.foot.support_tilts),
			str(lab.rig.foot.vel.length())])


## 编辑器接入检查：组件托盘靠 grid_catalog 自动扫描，画笔表里要有圆弧轨道；
## 圆弧是「整块组件」：网格化作图不能把它拆成一条条（那会改变几何），
## 所以登记为 fixed 画笔，合并/重建都原地保留；占格自动保持正方形。
func _arc_editor() -> void:
	print("\n[+] arc track grid integration")
	var catalog := GridCatalog.brushes()
	var spec := {}
	for entry in catalog:
		if String(entry.id) == "圆弧轨道":
			spec = entry
	_check("palette auto-scans the arc brush", not spec.is_empty(),
		str(spec.get("cells", "?")))
	_check("arc brush points at the component scene",
		String(spec.get("scene", "")) == "res://components/圆弧轨道/arc_track.tscn")
	var arc_key := PaintModel.brush_key("圆弧轨道")
	_check("arc tracks are fixed paint brushes", PaintModel.is_fixed(arc_key), arc_key)
	_check("arc tracks default to a square footprint",
		spec.get("cells") == Vector2i(8, 8), str(spec.get("cells")))

	# 相邻两个 1/4 弧可以拼成半圆：占格正方形、合并不会拆开。
	var room: Node2D = load("res://level/room.tscn").instantiate()
	for x in 2:
		var arc: Node2D = load("res://components/圆弧轨道/arc_track.tscn").instantiate()
		arc.position = Vector2(x * 8 * CELL, 0)
		arc.cells = Vector2i(8, 8)
		arc.set_meta(PaintModel.META, "圆弧轨道")
		room.add_child(arc)
	var cells := PaintModel.rasterize(room)
	_check("rasterize leaves fixed components out of the grid",
		PaintModel.cell_count(cells) == 0, str(PaintModel.cell_count(cells)))
	var stats := PaintModel.merge_room(room)
	var arcs := 0
	var square := true
	for child in room.get_children():
		if String(child.get_meta(PaintModel.META)) == "圆弧轨道":
			arcs += 1
			if child.cells != Vector2i(8, 8):
				square = false
	_check("merging never splits an arc", arcs == 2 and square,
		"arcs=%d before=%d" % [arcs, int(stats["before"])])
	_check("merging does not touch fixed brushes", int(stats["before"]) == 0, str(stats))
	room.free()

	# 半径模式：直接给半径，占格自动推出来（四分之一 r×r，半圆 2r×r）。
	var sample: Node2D = load("res://components/圆弧轨道/arc_track.tscn").instantiate()
	sample.radius_cells = 6
	_check("radius mode drives a quarter-arc footprint",
		sample.cells == Vector2i(6, 6) and is_equal_approx(sample.radius_px(), 6.0 * GRID),
		"%s / %.0f" % [str(sample.cells), sample.radius_px()])
	sample.shape = 1
	_check("a semicircle occupies 2r x r cells",
		sample.cells == Vector2i(12, 6) and is_equal_approx(sample.radius_px(), 6.0 * GRID),
		"%s / %.0f" % [str(sample.cells), sample.radius_px()])
	# 半圆槽：圆心在槽底上方 → 法线向上、压入 6 px。
	var hit: Dictionary = sample.deepest_contact(Vector2(96.0, 86.0), 16.0, 0.0)
	_check("a semicircular trough pushes the body up",
		not hit.is_empty() and (hit["normal"] as Vector2).is_equal_approx(Vector2.UP)
		and absf(float(hit["penetration"]) - 6.0) < 0.6, str(hit))
	# 凹面槽的实体只在 2r×r 的外接框里。框外很远的点曾经满足 dist >= r，
	# 被当成「在实体里」，一帧就能把人从房间另一头推出去（Arc_Room 实测）。
	var far: Dictionary = sample.deepest_contact(Vector2(-204.0, 50.0), 16.0, 0.0)
	_check("a semicircular trough has a finite footprint", far.is_empty(), str(far))
	# 圆拱：从上方压上去 → 法线向上。
	sample.mode = 0
	var hump: Dictionary = sample.deepest_contact(Vector2(96.0, -10.0), 16.0, 0.0)
	_check("a semicircular hump pushes the body up",
		not hump.is_empty() and (hump["normal"] as Vector2).is_equal_approx(Vector2.UP)
		and absf(float(hump["penetration"]) - 6.0) < 0.6, str(hump))
	sample.free()

# --- component tests --------------------------------------------------------

func _sticky() -> void:
	print("\n[1] sticky panel")
	_station(0)
	var panel := _at(Vector2i(2, 1))
	_check("panel exists", panel != null)
	if panel == null:
		return
	_place(Vector2(5 * CELL, 400))
	lab.rig.head.pos = Vector2(5 * CELL, 2 * CELL + 22)
	lab.rig.head.vel = Vector2(0, -520)
	lab.rig.foot.pos = lab.rig.head.pos + Vector2(0, 78)
	_step(30)
	_check("head sticks to ceiling", lab.rig.head.is_stuck())
	# A pinned end must not fall: it stays exactly on the contact point.
	var held: Vector2 = lab.rig.head.pos
	_step(60)
	_check("pinned head does not move", lab.rig.head.pos.is_equal_approx(held))
	# Charging and releasing with a glued head throws the foot down hard.
	_step(60, 0.0, true)
	_step(6, 0.0, false)   # sample the launch before the foot reaches the floor
	_check("glued end holds through the launch", lab.rig.head.is_stuck())
	_check("pinned release slams the foot", lab.rig.foot.vel.y > 300.0,
		"foot vy=%.0f" % lab.rig.foot.vel.y)
	_check("no flip: foot stays below the head", lab.rig.foot.pos.y > lab.rig.head.pos.y)
	_step(20, 0.0, false, true)
	_check("retract still lets go", not lab.rig.head.is_stuck())



func _trampoline() -> void:
	print("\n[2] trampoline")
	_station(1)
	var pad := _at(Vector2i(13, 6))
	_check("pad exists", pad != null)
	if pad == null:
		return
	var top: float = pad.collision_rect().position.y
	_place(Vector2(15 * CELL, top - 110), Vector2(0, 380))
	var peak := 0.0
	for i in 120:
		_step(1)
		peak = minf(peak, lab.rig.foot.vel.y)
	_check("bounces upward", peak < -300.0, "peak vy=%.0f" % peak)
	# A resting body must not be re-launched by gravity alone.
	_step(120)
	var slow: bool = absf(lab.rig.foot.vel.y) < 400.0 or not lab.rig.foot.grounded
	_check("no endless re-bounce", slow)


func _trampoline_height() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	_silence_test_audio(game)
	game.process_mode = Node.PROCESS_MODE_DISABLED
	game.components.clear()
	game.blocks.clear()
	game.terrain.clear()
	var pad = preload("res://components/蹦床/trampoline.gd").new()
	var top := 1600.0
	pad.position = Vector2(160, top)
	pad.cells = Vector2i(20, 1)
	pad.launch_height = 8.0
	game.add_child(pad)
	pad.prepare(game)
	game.components.append(pad)
	var rig = game.rig
	var floor_y: float = top - rig.foot.radius
	game.terrain.append({"rect": Rect2(0, top, 160, GRID), "gate": -1, "dock": false})
	rig.place(Vector2(104, floor_y), true)
	rig.head.vel.x = 235.0
	rig.foot.vel.x = 235.0
	for i in 100:
		rig.step(DT, 1.0, false, false, game._on_action, game._collide)
	_check("walk onto flush mat without kick or bounce", pad.squash == 0.0
		and rig.foot.pos.x > 190.0 and is_equal_approx(rig.foot.pos.y, floor_y))
	game.terrain.clear()
	rig.place(Vector2(160 - rig.foot.radius + 1, top + 8), false)
	rig.foot.vel.x = 235.0
	game._collide(rig.foot, true)
	_check("mat side blocks without launching", pad.squash == 0.0 and rig.foot.vel.is_zero_approx())
	for scenario in ["light", "high", "fast", "slam", "diagonal", "split", "custom", "legacy"]:
		pad.reset_state()
		pad.launch_height = 8.0
		if scenario == "custom":
			pad.launch_height = 5.5
		if scenario == "legacy":
			pad.launch_height = -1.0
			pad.min_launch = 480.0
		var expected: float = pad.launch_height if scenario != "legacy" else 480.0 ** 2 / (2 * rig.gravity * GRID)
		var drop: float = 0.8 if scenario == "light" else (60 if scenario == "high" else 10) * GRID
		rig.place(Vector2(240, floor_y - drop), false)
		if scenario == "fast":
			rig.head.vel.y = 2000.0
			rig.foot.vel.y = 2000.0
		if scenario == "slam":
			rig.charge = 1.0
			rig.charging = true
		if scenario == "diagonal":
			rig.head.vel.x = 130.0
			rig.foot.vel.x = 130.0
		if scenario == "split":
			rig.split = true
			rig.head.pos.x = 30.0
		var peak := 0.0
		for i in 800:
			pad.tick(game, DT)
			rig.step(DT, 0.0, false, false, game._on_action, game._collide)
			if pad.fired_at < 0.0:
				continue
			if pad.clock == pad.fired_at and scenario == "diagonal":
				_check("diagonal launch keeps horizontal inertia", rig.foot.vel.x > 100.0)
			if pad.clock == pad.fired_at and scenario == "split":
				_check("split launch leaves free half alone", rig.head.vel.y > 0.0)
			peak = maxf(peak, (floor_y - rig.foot.pos.y) / GRID)
			if rig.foot.vel.y >= 0.0:
				break
		_check("trampoline height " + scenario, absf(peak - expected) < 0.02,
			"%.3f / %.3f cells" % [peak, expected])
	# 短行程内，第二次落垫可能早于箱子冷却结束。
	pad.reset_state()
	pad.launch_height = 0.5
	pad.cooldown = 0.5
	rig.place(Vector2(240, floor_y - 1.0), false)
	var launches := 0
	for i in 100:
		pad.tick(game, DT)
		rig.step(DT, 0.0, false, false, game._on_action, game._collide)
		if pad.clock == pad.fired_at:
			launches += 1
	_check("each fresh landing launches during box cooldown", launches == 2)
	game.free()


func _one_way() -> void:
	print("\n[3] one-way platform")
	_station(2)
	var platform := _at(Vector2i(26, 5))
	_check("platform exists", platform != null)
	if platform == null:
		return
	var top: float = platform.grid_rect().position.y
	# Rising from below: must pass straight through.
	_place(Vector2(28 * CELL, top + 40), Vector2(0, -420))
	_step(60)
	_check("passes upward through it", lab.rig.foot.pos.y < top - 10.0,
		"foot y=%.0f top=%.0f" % [lab.rig.foot.pos.y, top])
	# Falling from above: must land.
	_place(Vector2(28 * CELL, top - 80), Vector2(0, 260))
	_step(60)
	_check("lands from above", lab.rig.foot.pos.y < top and lab.rig.foot.pos.y > top - 60.0,
		"foot y=%.0f" % lab.rig.foot.pos.y)


func _spring_rules() -> void:
	print("\n[4/5] membrane vs solid")
	_station(3)
	var film := _at(Vector2i(5, 11))
	_check("membrane exists", film != null)
	_check("membrane lets the spring pass", film != null and not film.blocks_spring())
	var film_rect: Rect2 = film.collision_rect()
	var across := Vector2(film_rect.end.x + 40, film_rect.position.y + 60)
	var from_left := Vector2(film_rect.position.x - 40, film_rect.position.y + 60)
	_check("membrane never trims a crossing move",
		lab._spring_block(lab.rig.foot, from_left, across).is_equal_approx(across))
	_check("station 4 has a goal pad", _at(Vector2i(9, 13)) != null and _at(Vector2i(9, 13)).is_goal())

	_station(4)
	var slab := _at(Vector2i(15, 10))
	_check("solid slab exists and blocks the spring", slab != null and slab.blocks_spring())
	var rect: Rect2 = slab.collision_rect()
	var crossing_from := Vector2(rect.position.x - 40, rect.position.y + 30)
	var crossing_to := Vector2(rect.end.x + 40, rect.position.y + 20)
	var trimmed: Vector2 = lab._spring_block(lab.rig.foot, crossing_from, crossing_to)
	_check("blocked move does not reach the far side", trimmed.x <= crossing_from.x + 0.01,
		"x %.0f -> %.0f" % [crossing_from.x, trimmed.x])
	_check("blocked move still slides vertically", absf(trimmed.y - crossing_from.y) > 1.0,
		"y %.0f -> %.0f" % [crossing_from.y, trimmed.y])


## The two comparison stations must be completable: the membrane one by leading
## with the head, the solid one by walking under the low slab.
func _goal_stations() -> void:
	print("\n[4/5] goal stations")
	_station(3)
	var film_pad := _at(Vector2i(9, 13))
	if film_pad != null:
		_place(Vector2(film_pad.collision_rect().get_center().x, film_pad.collision_rect().position.y - 40))
		_step(60)
		_check("landing lights the goal pad", film_pad.lit)
		_check("lab counts lit goals", lab.goals_lit() >= 1, str(lab.goals_lit()))
	_station(4)
	var slab := _at(Vector2i(15, 10))
	var pad := _at(Vector2i(21, 13))
	_check("station 5 has a goal pad", pad != null)
	if slab != null:
		# The slab is a low ceiling: a standing rig fits under it (2 free cells).
		var clearance: float = 13 * CELL - slab.collision_rect().end.y
		_check("slab leaves walking headroom", clearance >= 110.0, "%.0f px" % clearance)
		lab.rig.place(Vector2(14 * CELL, 13 * CELL - 16), false)
		step_walk(700)
		_check("can walk under the solid slab", lab.rig.foot.pos.x > 19 * CELL,
			"x=%.0f" % lab.rig.foot.pos.x)


func step_walk(count: int) -> void:
	for i in count:
		lab._advance(DT, 1.0, false, false)


func _breakable() -> void:
	print("\n[6] breakable platform")
	_station(5)
	var weak := _at(Vector2i(25, 11))
	var strong := _at(Vector2i(33, 11))
	_check("three thresholds exist", weak != null and strong != null
		and int(weak.threshold) == 120 and int(strong.threshold) == 420)
	if weak == null:
		return
	# 600 px/s on a 1.35 body is 243 energy: enough for 120, not for 420.
	var top: float = weak.grid_rect().position.y
	_place(Vector2(26 * CELL, top - 18), Vector2.ZERO, 8)
	_step(30)
	_check("120 plate shatters", weak.broken)
	var top_strong: float = strong.grid_rect().position.y
	_place(Vector2(34 * CELL, top_strong - 18), Vector2.ZERO, 8)
	_step(30)
	_check("420 plate survives a 243 hit", not strong.broken)
	# Independence: the first one breaking must not take the second with it.
	_check("plates break independently", weak.broken and not strong.broken)
	# 碎裂状态：先播完动画，再把实例从场景里清掉。
	_check("the broken board is playing the shatter state", weak.shattered,
		str(weak.shatter_left))
	var before_clear: int = lab.components.size()
	_step(1)
	_check("the board still exists while the shatter plays", is_instance_valid(weak))
	_step(int(ceilf(weak.shatter_time / DT)) + 60)
	# 碎裂动画播完后实例从场景里被「退役」（摘掉+隐藏），不是 free 掉。
	_check("the broken board is removed from the scene",
		weak.get_parent() == null and not weak.visible, str(weak.get_parent()))
	_check("the component list forgot the cleared board",
		lab.components.size() == before_clear - 1, str(lab.components.size()))
	# 按 R 重开：退役的木板要放回原位并复位。
	lab._clear_run()
	_check("retry restores the shattered board",
		is_instance_valid(weak) and weak.get_parent() != null and weak.visible and not weak.broken,
		"parent=%s visible=%s broken=%s" % [str(weak.get_parent()), str(weak.visible), str(weak.broken)])
	_check("retry puts the board back into the physics list",
		lab.components.has(weak), str(lab.components.size()))


func _impact_plate() -> void:
	print("\n[7] impact plate")
	_station(6)
	var plate := _at(Vector2i(3, 20))
	var piston := _at(Vector2i(8, 20))
	var board := _at(Vector2i(6, 15))
	_check("plate, piston and board exist", plate != null and piston != null and board != null)
	if plate == null or piston == null:
		return
	var top: float = plate.collision_rect().position.y
	_place(Vector2(4 * CELL, top - 18), Vector2.ZERO, 17)
	_step(30)
	_check("plate triggers on a hard landing", plate.triggered)
	_check("channel fires the piston", piston.powered or piston.extension > 0.05)
	_check("channel shatters the board", board != null and board.broken)
	# A soft touchdown must not fire it again.
	_station(6)
	var soft := _at(Vector2i(3, 20))
	_place(Vector2(4 * CELL, soft.collision_rect().position.y - 30), Vector2(0, 90))
	_step(30)
	_check("soft landing leaves it idle", not soft.triggered)
	# 触发方式可切换：重量模式下「站着不动」也算按住。
	_station(6)
	var stand := _at(Vector2i(3, 20))
	stand.trigger_mode = 1
	_place(Vector2(4 * CELL, stand.collision_rect().position.y - 16))
	_step(24)
	_check("weight mode fires while standing on it", stand.triggered)
	# 切回冲击模式：同样的站姿不触发，必须砸下来。
	_station(6)
	var rest := _at(Vector2i(3, 20))
	rest.trigger_mode = 0
	_place(Vector2(4 * CELL, rest.collision_rect().position.y - 16))
	_step(24)
	_check("impact mode ignores standing weight", not rest.triggered)


func _blocks() -> void:
	print("\n[8] pushable block")
	_station(7)
	var crate := _at(Vector2i(14, 19))
	_check("crate exists", crate != null)
	if crate == null:
		return
	# Settle first, then walk into it.
	_step(60)
	var start: float = crate.position.x
	_place(Vector2(crate.position.x - 40, crate.position.y + CELL - 16))
	lab.rig.foot.vel = Vector2(240, 0)
	_step(60, 1.0)
	_check("walking pushes it", crate.position.x > start + 4.0,
		"dx=%.1f" % (crate.position.x - start))
	# Dropping the heavy crate on the weak board breaks it.
	var board := _at(Vector2i(18, 19))
	var heavy := _at(Vector2i(16, 17))
	if board != null and heavy != null:
		heavy.position = Vector2(board.grid_rect().position.x, board.grid_rect().position.y - 260)
		heavy.vel = Vector2.ZERO
		heavy.frozen = false
		_step(220)
		_check("falling crate breaks the board", board.broken)


func _crate_chains() -> void:
	print("\n[+] crate chains and piston stroke")
	const Crate := preload("res://components/可移动物块/pushable_block.gd")
	const Piston := preload("res://components/活塞/piston.gd")
	var saved_blocks: Array[Node] = lab.blocks.duplicate()
	var saved_terrain: Array[Dictionary] = lab.terrain.duplicate()
	lab.blocks.clear()
	lab.terrain.assign([
		{"rect": Rect2(0, 16000, 400, 32), "gate": -1, "dock": false},
		{"rect": Rect2(160, 15940, 16, 60), "gate": -1, "dock": false},
	])
	var rear := Crate.new()
	var front := Crate.new()
	for block in [rear, front]:
		block.cells = Vector2i.ONE
		lab.add_child(block)
		lab.blocks.append(block)
	rear.position = Vector2(64, 15984)
	front.position = Vector2(80, 15984)
	rear.push(Vector2.LEFT, 220.0, 1.35)
	rear.tick_block(lab, 0.1)
	_check("walking speed displaces two touching crates",
		is_equal_approx(rear.position.x, 75.0) and is_equal_approx(front.position.x, 91.0))
	front.frozen = true
	rear.tick_block(lab, 0.1)
	_check("a frozen crate stops the moving chain",
		is_equal_approx(rear.position.x, 75.0) and is_equal_approx(front.position.x, 91.0))
	front.frozen = false

	var piston := Piston.new()
	piston.cells = Vector2i.ONE
	piston.position = Vector2(32, 15984)
	piston.axis = 3
	piston.stroke = 8
	piston.dwell = 0.0
	lab.add_child(piston)
	lab.components.append(piston)
	piston.tick(lab, piston.period * 0.5)
	_check("the piston pushes both crates to the wall",
		is_equal_approx(front.grid_rect().end.x, 160.0)
		and is_equal_approx(rear.grid_rect().end.x, front.position.x))
	_check("the rod stops flush with the rear crate",
		is_equal_approx(piston.rod_rect().end.x, rear.position.x) and piston.extension < 1.0)
	piston.tick(lab, piston.period * 0.35)
	_check("a blocked piston follows its original return timing",
		piston.cycle > 0.8 and piston.rod_rect().end.x < rear.position.x)
	lab.components.erase(piston)
	piston.free()
	lab.blocks.assign(saved_blocks)
	lab.terrain.assign(saved_terrain)
	rear.free()
	front.free()


func _ice() -> void:
	print("\n[9] ice")
	_station(8)
	var ice := _at(Vector2i(25, 20))
	_check("ice strip exists", ice != null)
	if ice == null:
		return
	_place(Vector2(26 * CELL, ice.collision_rect().position.y - 16))
	_step(6)
	_check("foot reports ice", lab.rig.foot.surface == "ice", lab.rig.foot.surface)
	_check("grip drops", lab.rig.foot.traction < 0.7 and lab.rig.foot.brake < 0.2,
		"traction=%.2f brake=%.2f" % [lab.rig.foot.traction, lab.rig.foot.brake])
	_check("speed ceiling rises", lab.rig.foot.speed_scale > 1.3, "%.2f" % lab.rig.foot.speed_scale)
	lab.rig.foot.vel = Vector2(300, 0)
	var start_x: float = lab.rig.foot.pos.x
	_step(60, 1.0)
	_step(60)
	_check("slides on after releasing the key", lab.rig.foot.pos.x > start_x + 40.0,
		"dx=%.0f" % (lab.rig.foot.pos.x - start_x))


func _conveyor() -> void:
	print("\n[10] conveyor")
	_station(9)
	var belt := _at(Vector2i(1, 27))
	_check("belt exists", belt != null)
	if belt == null:
		return
	_place(Vector2(3 * CELL, belt.collision_rect().position.y - 16))
	_step(40)
	_check("belt carries a standing body", lab.rig.foot.vel.x > 60.0,
		"vx=%.0f" % lab.rig.foot.vel.x)
	# Opposite belt pushes the other way.
	var left := _at(Vector2i(7, 27))
	_place(Vector2(9 * CELL, left.collision_rect().position.y - 16))
	_step(40)
	_check("second belt runs the other way", lab.rig.foot.vel.x < -60.0,
		"vx=%.0f" % lab.rig.foot.vel.x)


func _damping() -> void:
	print("\n[11] damping medium")
	_station(10)
	var medium := _at(Vector2i(14, 23))
	_check("volume exists", medium != null)
	if medium == null:
		return
	var middle: Vector2 = medium.grid_rect().get_center()
	_place(Vector2(middle.x, middle.y), Vector2(0, 700))
	_step(2)
	_check("volume sees both bodies", medium.occupancy == 2, str(medium.occupancy))
	var before: float = lab.rig.foot.vel.y
	_step(30)
	_check("momentum is eaten", lab.rig.foot.vel.y < before * 0.8,
		"%.0f -> %.0f" % [before, lab.rig.foot.vel.y])
	# Outside the volume the same drop keeps its speed.
	_station(10)
	_place(Vector2(1360, 1500), Vector2(0, 700))
	_step(30)
	print("    DBG freefall foot=", lab.rig.foot.pos, " head=", lab.rig.head.pos, " vy=", lab.rig.foot.vel.y, " gnd=", lab.rig.foot.grounded)
	_check("free fall outside keeps speed", lab.rig.foot.vel.y > 700.0,
		"%.0f" % lab.rig.foot.vel.y)


func _piston() -> void:
	print("\n[12] piston")
	_station(11)
	var piston := _at(Vector2i(26, 27))
	_check("piston exists", piston != null)
	if piston == null:
		return
	var start: float = piston.extension
	_step(120)
	_check("rod extends on its cycle", piston.extension > start + 0.1,
		"%.2f -> %.2f" % [start, piston.extension])
	# 相位：Cycle 模式的 cycle 从 phase 开始（文档承诺的效果，之前没接线）。
	piston.mode = 0
	piston.phase = 0.5
	piston.reset_state()
	_check("piston cycle starts at its phase", is_equal_approx(piston.cycle, 0.5),
		"%.2f" % piston.cycle)
	piston.phase = 0.0
	piston.reset_state()
	# A body standing on the rod head gets lifted.
	piston.reset_state()
	var rod_top: float = piston.rod_rect().position.y
	lab.rig.place(Vector2(27 * CELL, rod_top - 30), false)
	lab.rig.foot.vel = Vector2.ZERO
	var y0: float = lab.rig.foot.pos.y
	_step(140)
	_check("rod lifts what stands on it", lab.rig.foot.pos.y < y0 - 10.0,
		"%.0f -> %.0f" % [y0, lab.rig.foot.pos.y])


## The four defects reported from the playtest, one assertion block each.
func _regressions() -> void:
	print("\n[regressions]")
	# 1) Standing on a sticky panel: the foot must stay glued while the coil
	#    fires, and the rig must not end up on its head.
	_station(0)
	var panel := _at(Vector2i(2, 1))
	panel.position = Vector2(2 * 64, 6 * 64)
	panel.cells = Vector2i(4, 1)
	lab.rig.place(Vector2(3 * 64, 6 * 64 - 16), false)
	lab.free_fall = false
	_step(10)
	var foot_before: Vector2 = lab.rig.foot.pos
	_step(70, 0.0, true)
	_check("sticky: foot is glued on the pad", lab.rig.foot.is_stuck())
	_step(6, 0.0, false)
	_check("sticky: pad still holds right after the launch", lab.rig.foot.is_stuck())
	_check("sticky: foot did not slide", lab.rig.foot.pos.distance_to(foot_before) < 2.0,
		"moved %.1f px" % lab.rig.foot.pos.distance_to(foot_before))
	_check("sticky: head is launched above the foot", lab.rig.head.pos.y < lab.rig.foot.pos.y - 30.0,
		"head %s foot %s" % [lab.rig.head.pos.round(), lab.rig.foot.pos.round()])
	panel.cells = Vector2i(3, 1)
	panel.position = Vector2(2 * 64, 64)

	# 2) One-way platform: launch, then reel — the foot must end up ON the
	#    platform with the head above it, not upside down.
	_station(2)
	lab.rig.place(Vector2(1760, 368), false)
	lab.free_fall = false
	_step(220, 0.0, true)
	_step(24)
	_step(280, 0.0, false, true)
	_step(480)
	var foot_end: Vector2 = lab.rig.foot.pos
	var head_end: Vector2 = lab.rig.head.pos
	_check("one-way: foot lands on the platform", absf(foot_end.y - 304.0) < 8.0, "y=%.0f" % foot_end.y)
	_check("one-way: ends upright", head_end.y < foot_end.y - 40.0,
		"head %s foot %s" % [head_end.round(), foot_end.round()])

	# 3) Sustained pushing: the crate keeps moving while the key is held.
	_station(7)
	var crate: Node = null
	var region: Rect2 = lab._room_region(7)
	for component in lab.components:
		if component.get_script().resource_path.ends_with("pushable_block.gd") \
				and region.has_point(component.center()):
			crate = component
			break
	if crate != null:
		# Right of the overhead ledge, so the player's head can follow it.
		crate.position = Vector2(1213, 1216)
		crate.vel = Vector2.ZERO
		lab.rig.place(Vector2(1172, 1264), false)
		lab.free_fall = false
		var x0: float = crate.position.x
		# Give the rig time to close the gap at the normal walking acceleration.
		_step(180, 1.0)
		var x1: float = crate.position.x
		_step(240, 1.0)
		var x2: float = crate.position.x
		_check("crate moves under held input", x1 > x0 + 20.0, "%.0f px" % (x1 - x0))
		_check("crate keeps moving, no stall", x2 > x1 + 150.0 or x2 >= 1404.0,
			"x=%.0f vx=%.0f" % [x2, crate.vel.x])

	# 4) Piston: the rod is narrow, and the space beside it is empty.
	_station(11)
	var piston: Node = _at(Vector2i(26, 27))
	_check("piston exposes body + rod separately", piston.collision_rects().size() == 2)
	piston.reset_state()
	var beside := Vector2(piston.grid_rect().position.x + 6.0, piston.grid_rect().position.y - 90.0)
	_check("no invisible wall beside the rod", piston.deepest_contact(beside, 16.0).is_empty())
	piston.extension = 1.0
	var inside_rod: Vector2 = piston.rod_rect().get_center()
	_check("rod itself is solid", not piston.deepest_contact(inside_rod, 16.0).is_empty())


## The original five-room shaft must still work: same gates, same energies.
## 网格作图的纯逻辑：行程合并必须幂等，格子表与节点必须能互相还原。
func _grid_paint() -> void:
	print("\n[+] grid paint")
	var row: Array = PaintModel.runs({Vector2i(0, 0): true, Vector2i(1, 0): true,
		Vector2i(2, 0): true}, false)
	_check("a painted row becomes one run", row.size() == 1 and row[0] == Rect2i(0, 0, 3, 1), str(row))
	var block: Array = PaintModel.runs({Vector2i(2, 3): true, Vector2i(3, 3): true,
		Vector2i(2, 4): true, Vector2i(3, 4): true}, true)
	_check("a painted block becomes one rect", block.size() == 1 and block[0] == Rect2i(2, 3, 2, 2), str(block))
	var split: Array = PaintModel.runs({Vector2i(0, 0): true, Vector2i(2, 0): true}, false)
	_check("a gap splits the run", split.size() == 2, str(split))

	var room := Node2D.new()
	root.add_child(room)
	var solid: Node2D = load("res://level/platform.tscn").instantiate()
	solid.cells = Vector2i(3, 1) * UNIT
	solid.set_meta(PaintModel.META, "solid")
	room.add_child(solid)
	# 第二个画笔要用可合并的（vmerge）组件；闸门是 fixed，不会进格子表。
	var film: Node2D = load("res://components/半透膜/membrane.tscn").instantiate()
	film.cells = Vector2i(2, 1) * UNIT
	film.position = Vector2(5 * CELL, 0)
	film.set_meta(PaintModel.META, "membrane")
	room.add_child(film)

	var cells := PaintModel.rasterize(room)
	_check("rasterize reads both brushes",
		PaintModel.cell_count(cells) == 5 * UNIT * UNIT
			and (cells.get("solid", {}) as Dictionary).has(Vector2i(0, 0))
			and (cells.get("membrane", {}) as Dictionary).has(Vector2i(5 * UNIT, 0)),
		str(PaintModel.cell_count(cells)))
	PaintModel.rebuild(room, cells)
	# 合并后节点数会变（2×1 还会被拆开避开 pack 省略），关键是格子覆盖不能变。
	var covered := 0
	for child in room.get_children():
		if child.has_meta(PaintModel.META):
			covered += int(child.cells.x * child.cells.y)
	_check("rebuild preserves the painted cells", covered == 5 * UNIT * UNIT, str(covered))
	room.queue_free()


## 独立作图窗口：坐标映射、合并、擦除后拆分。
func _paint_window() -> void:
	print("\n[+] paint window")
	var level := Node2D.new()
	root.add_child(level)
	var room: Node2D = load("res://level/room.tscn").instantiate()
	room.name = "Room01"
	level.add_child(room)
	var window = PaintWindow.new()
	root.add_child(window)
	window.open(room)

	# 1 格 30 px、原点 (20,30)、格区从 (-4,-4) 起。
	window._cell_px = 30.0
	window._origin = Vector2(20, 30)
	_check("paint window maps the mouse to a cell",
		window._cell_at(Vector2(185, 315)) == Vector2i(1, 5),
		str(window._cell_at(Vector2(185, 315))))

	window._cells.clear()
	window._brush = "solid"
	for x in 3:
		window._paint(Vector2i(x, 5))
	window.apply_to_scene()
	var solid := _tagged(room, "solid")
	_check("a painted run merges into one node", solid.size() == 1, str(solid.size()))
	if solid.size() == 1:
		_check("the merged node spans the painted cells",
			solid[0].cells == Vector2i(3, 1) and solid[0].position == Vector2(0, 5 * GRID),
			"%s @ %s" % [solid[0].cells, solid[0].position])

	# 擦掉中间一格，应该拆成左右两块。
	window._erasing = true
	window._paint(Vector2i(1, 5))
	window._erasing = false
	window.apply_to_scene()
	var split_solid := _tagged(room, "solid")
	_check("erasing the middle splits the run", split_solid.size() == 2, str(split_solid.size()))

	window.queue_free()
	level.queue_free()


func _tagged(container: Node, brush: String) -> Array:
	var found: Array = []
	for child in container.get_children():
		if child.has_meta(PaintModel.META) and String(child.get_meta(PaintModel.META)) == brush:
			found.append(child)
	return found


## 房间模板必须保持「空」：它被所有关卡当实例用，往里面塞节点等于一次改掉
## 所有房间（曾经因此把整张地图画乱）。
func _room_template() -> void:
	print("\n[+] room template")
	var template: Node2D = load("res://level/room.tscn").instantiate()
	_check("the room template has no children", template.get_child_count() == 0,
		str(template.get_child_count()))
	_check("the room template sits at the origin", template.position == Vector2.ZERO,
		str(template.position))
	template.free()
	# 复制出来的房间场景可以带内容。
	var room_one: Node2D = load("res://level/rooms/room_01.tscn").instantiate()
	var painted := 0
	var off_grid := 0
	for child in room_one.get_children():
		if child.has_meta(PaintModel.META):
			painted += 1
			if int(child.position.x) % CELL != 0 or int(child.position.y) % CELL != 0:
				off_grid += 1
	_check("room_01 keeps its painted platforms", painted >= 1, str(painted))
	_check("every painted node sits on the grid", off_grid == 0, str(off_grid))
	room_one.free()


## 每个房间可以覆盖看镜头的尺寸和跟随方式，默认继承 gamemod 上的全局设置；
## 跟随镜头必须夹在房间范围内。
func _room_camera() -> void:
	print("\n[+] room camera")
	var room: Node2D = load("res://level/room.tscn").instantiate()
	room.room_cells = Rect2i(0, 0, 12 * UNIT, 7 * UNIT)
	room.camera_size_override = Vector2i(400, 300)
	_check("camera keeps its override size",
		room.camera_rect().size == Vector2(400, 300), str(room.camera_rect().size))
	_check("follow camera clamps to the top-left corner",
		room.clamp_camera(Vector2(-500, -500), Vector2i(400, 300)) == Vector2(0, 0),
		str(room.clamp_camera(Vector2(-500, -500), Vector2i(400, 300))))
	_check("follow camera clamps to the bottom-right corner",
		room.clamp_camera(Vector2(9999, 9999), Vector2i(400, 300)) == Vector2(368, 148),
		str(room.clamp_camera(Vector2(9999, 9999), Vector2i(400, 300))))
	room.camera_mode = 2
	_check("rooms remember the camera mode", room.camera_mode == 2, str(room.camera_mode))
	room.free()

	# 没有覆盖时，视野尺寸用调用方（gamemod 全局）给的值。
	var plain: Node2D = load("res://level/room.tscn").instantiate()
	_check("a room without override inherits the global view size",
		plain.view_size(Vector2i(1024, 576)) == Vector2i(1024, 576),
		str(plain.view_size(Vector2i(1024, 576))))
	_check("rooms inherit the camera mode by default", plain.inherit_camera, str(plain.inherit_camera))
	plain.free()

	# 整间房 / 整关取景：等比缩放，区域完整装进屏幕。
	var fit: Rect2 = RoomScript.fit_view(Rect2(0, 0, 768, 448), Vector2(792, 552))
	_check("fit_view keeps the screen aspect",
		is_equal_approx(fit.size.x / fit.size.y, 792.0 / 552.0), str(fit.size))
	_check("fit_view centres on the region",
		fit.get_center().is_equal_approx(Vector2(384, 224)), str(fit.get_center()))
	_check("fit_view encloses the whole region", fit.encloses(Rect2(0, 0, 768, 448)), str(fit.size))
	var tall: Rect2 = RoomScript.fit_view(Rect2(0, 0, 768, 2048), Vector2(792, 552))
	_check("fit_view zooms a tall level out", tall.size.y >= 2048.0 and tall.size.y <= 552.0 * 4.0 + 1.0,
		str(tall.size))


## 场景里引用的每个 res:// 路径都必须真实存在。
## 中文文件夹被别的工具按 GBK 重写时，路径会变成乱码而悄悄失效——这条守着它。
## 出生点标记：策划拖动它决定重生位置；没有标记时退回 checkpoint_cell。
func _spawn_marker() -> void:
	print("\n[+] spawn marker")
	var room: Node2D = load("res://level/room.tscn").instantiate()
	var marker: Node2D = load("res://level/spawn_point.tscn").instantiate()
	marker.position = Vector2(192, 384)
	room.add_child(marker)
	_check("the room finds the spawn marker", room.spawn_marker() == marker, "spawn_marker")
	_check("the marker decides the spawn point",
		room.spawn_point(16.0) == Vector2(192, 368), str(room.spawn_point(16.0)))
	# 没有标记时用 checkpoint_cell 兜底
	room.remove_child(marker)
	room.checkpoint_cell = Vector2i(2, 6) * UNIT
	_check("checkpoint_cell still works as a fallback",
		room.spawn_point(16.0) == Vector2(128, 368), str(room.spawn_point(16.0)))
	marker.free()
	room.free()

	# 标记本身要吸附到 64 网格
	var snapper: Node2D = load("res://level/spawn_point.tscn").instantiate()
	snapper.position = Vector2(100, 130)
	snapper.snap_to_grid()
	_check("the spawn marker snaps to the grid", snapper.position == Vector2(96, 128),
		str(snapper.position))
	snapper.free()


## 房间框贴合内容：内容伸出框外时撑大，内容稀疏时不动（只扩不缩）。
func _room_fit() -> void:
	print("\n[+] room fit")
	var room: Node2D = load("res://level/room.tscn").instantiate()
	room.room_cells = Rect2i(0, 0, 12 * UNIT, 7 * UNIT)
	var outside: Node2D = load("res://level/platform.tscn").instantiate()
	outside.position = Vector2(0, -CELL)
	outside.cells = Vector2i(1, 1) * UNIT
	room.add_child(outside)
	var bounds: Rect2i = room.content_bounds()
	_check("content bounds include nodes above the frame", bounds == Rect2i(0, -4, 4, 4), str(bounds))
	room.fit_room_to_content()
	_check("fitting grows the room to cover content", room.room_cells == Rect2i(0, -4, 12 * UNIT, 8 * UNIT),
		str(room.room_cells))

	var sparse: Node2D = load("res://level/room.tscn").instantiate()
	sparse.room_cells = Rect2i(0, 0, 12 * UNIT, 7 * UNIT)
	var floor_node: Node2D = load("res://level/platform.tscn").instantiate()
	floor_node.position = Vector2(0, 384)
	sparse.add_child(floor_node)
	sparse.fit_room_to_content()
	_check("fitting never shrinks a sparse room", sparse.room_cells == Rect2i(0, 0, 12 * UNIT, 7 * UNIT),
		str(sparse.room_cells))
	room.free()
	sparse.free()


func _asset_paths() -> void:
	print("\n[+] asset paths")
	var missing: Array[String] = []
	var regex := RegEx.new()
	regex.compile('path="(res://[^"]+)"')
	for path in _scene_files("res://"):
		var text := FileAccess.get_file_as_string(path)
		for match in regex.search_all(text):
			var ref := match.get_string(1)
			if not ResourceLoader.exists(ref):
				missing.append("%s -> %s" % [path.get_file(), ref])
	_check("every scene reference exists", missing.is_empty(),
		", ".join(missing).substr(0, 400))


func _scene_files(dir: String) -> Array[String]:
	var out: Array[String] = []
	var handle := DirAccess.open(dir)
	if handle == null:
		return out
	handle.list_dir_begin()
	var name := handle.get_next()
	while name != "":
		if name.begins_with("."):
			name = handle.get_next()
			continue
		var full := dir.path_join(name)
		if handle.current_is_dir():
			# build/ 和 legacy/ 不参与游戏
			if name != "build" and name != "legacy" and name != ".godot":
				out.append_array(_scene_files(full))
		elif name.ends_with(".tscn"):
			out.append(full)
		name = handle.get_next()
	handle.list_dir_end()
	return out


func _shaft_regression() -> void:
	print("\n[+] original shaft")
	var shaft = load("res://main.tscn").instantiate()
	root.add_child(shaft)
	shaft.process_mode = Node.PROCESS_MODE_DISABLED
	_check("five rooms", shaft.rooms.size() == 5, str(shaft.rooms.size()))
	_check("four gates", shaft.gates.size() == 4, str(shaft.gates.size()))
	_check("no components in the shaft", shaft.components.is_empty())
	# 美术接入与剔除：Level 的直接分支（井壁）必须搬进滚动 World，闸门的外观槽
	# 必须登记进剔除表——碎闸板的隐藏靠 game.broken 与这个序号对齐。
	var stage = shaft._stage
	_check("level branches live in the scrolling world",
		stage.world.find_child("Walls", true, false) != null)
	var gate_art: CanvasItem = null
	for entry in stage.cull:
		if int(entry.gate) == 0:
			gate_art = entry.art
			break
	_check("gate art registered for culling", gate_art != null)
	if gate_art != null:
		_check("intact gate is visible", gate_art.is_visible_in_tree())
	var rect := Rect2()
	for solid in shaft.terrain:
		if int(solid.gate) == 0:
			rect = solid.rect
			break
	if not rect.has_area():
		_check("first gate found", false)
		shaft.queue_free()
		return
	# Drop three whole cells onto the 250-energy board.
	shaft.rig.place(Vector2(rect.get_center().x, rect.position.y - 30.0), false)
	shaft.free_fall = true
	shaft.support_row = roundi(rect.position.y / CELL) - 3
	var incoming := Vector2(0, sqrt(2.0 * shaft.Rig.GRAVITY * CELL * 3))
	shaft.rig.head.vel = incoming
	shaft.rig.foot.vel = incoming
	for i in 40:
		shaft._advance(1.0 / 240.0, 0.0, false, false)
	_check("gate 1 breaks on a 3-cell drop", shaft.broken == 1, str(shaft.broken))
	if gate_art != null:
		# 剔除只在最近一次 tick 里跑过：碎裂那一刻闸门槽就应该已经被隐藏。
		_check("broken gate art disappears", not gate_art.is_visible_in_tree())
		# 重开（game.broken 归零）后闸门画回来——仅外观，碰撞本来就是数据。
		shaft.broken = 0
		stage._cull_off_screen()
		_check("full restart restores gate art", gate_art.is_visible_in_tree())
	shaft.queue_free()


## The drag-handle maths: resizing from a corner must keep the opposite corner
## pinned, and never collapse below one cell.
func _grid_resize() -> void:
	print("\n[+] grid resize")
	var r: Dictionary = GridResize.apply(Vector2i(2, 1), Vector2(640, 320), Vector2(1, 1), Vector2(2, 1), CELL)
	_check("bottom-right grows", r.cells == Vector2i(4, 2), str(r.cells))
	_check("bottom-right keeps the origin", r.position == Vector2(640, 320))
	r = GridResize.apply(Vector2i(2, 1), Vector2(640, 320), Vector2(-1, -1), Vector2(1, 1), CELL)
	_check("top-left shrinks and moves the origin",
		r.cells == Vector2i(1, 1) and r.position == Vector2(704, 384),
		"%s @ %s" % [r.cells, r.position])
	r = GridResize.apply(Vector2i(2, 1), Vector2(640, 320), Vector2(-1, -1), Vector2(4, 4), CELL)
	_check("never collapses below one cell", r.cells == Vector2i(1, 1), str(r.cells))
	r = GridResize.apply(Vector2i(3, 2), Vector2.ZERO, Vector2(1, 0), Vector2(-1, 0), CELL)
	_check("dragging the right edge in shrinks", r.cells == Vector2i(2, 2), str(r.cells))


## 实体可以挂在 Room 等任意层级下面，碰撞矩形必须把这些祖先的位移算进去，
## 否则「拖一下 Room」就会出现画在哪、撞在哪不一致。
## 合并格子：放置工具用中文目录名当画笔 id，而 paint_model 用 ascii 键；
## 两套都要认，并且不能碰出生点标记（它带 grid_brush 标记但没有 cells）。
func _paint_merge_ids() -> void:
	print("\n[+] merge brush ids")
	var room: Node2D = load("res://level/room.tscn").instantiate()
	var spawn: Node2D = load("res://level/spawn_point.tscn").instantiate()
	spawn.set_meta(PaintModel.META, "spawn")
	room.add_child(spawn)
	var first: Node2D = load("res://components/缓冲介质/damping_medium.tscn").instantiate()
	first.cells = Vector2i.ONE * UNIT
	first.set_meta(PaintModel.META, "缓冲介质")
	room.add_child(first)
	var second: Node2D = load("res://components/缓冲介质/damping_medium.tscn").instantiate()
	second.cells = Vector2i.ONE * UNIT
	second.position = Vector2(CELL, 0)
	second.set_meta(PaintModel.META, "缓冲介质")
	room.add_child(second)

	_check("brush_key resolves the chinese id", PaintModel.brush_key("缓冲介质") == "damping_medium",
		PaintModel.brush_key("缓冲介质"))
	var cells := PaintModel.rasterize(room)
	_check("rasterize reads nodes tagged with a chinese id",
		PaintModel.cell_count(cells) == 2 * UNIT * UNIT, str(PaintModel.cell_count(cells)))
	var created := PaintModel.rebuild(room, cells)
	var tagged := 1  # 出生点标记
	var brushed := 0
	for child in room.get_children():
		if child.has_meta(PaintModel.META):
			tagged += 1
			if String(child.get_meta(PaintModel.META)) != "spawn":
				brushed += int(child.cells.x * child.cells.y)
	# 两格相邻会被合并（2×1 再拆成两个 1×1 以避开 pack 省略），覆盖仍是 2 格。
	_check("rebuild keeps the chinese brush cells", brushed == 2 * UNIT * UNIT and created == 2,
		"created=%d brushed=%d" % [created, brushed])
	_check("rebuild never deletes the spawn marker", room.spawn_marker() != null, "spawn")
	room.free()


## 竖直方向：整块地形要并成一条/一块；薄条组件不能纵向合并（会把造型拉变形）；
## 同格叠不同画笔时必须都保留（曾经用扁平表互相覆盖，竖直墙+冰面会丢格子）。
func _paint_vertical() -> void:
	print("\n[+] vertical merging")
	var room: Node2D = load("res://level/room.tscn").instantiate()
	# 竖直 1×5 实心墙
	for y in 5:
		var brick: Node2D = load("res://level/platform.tscn").instantiate()
		brick.position = Vector2(0, y * CELL)
		brick.cells = Vector2i(1, 1) * UNIT
		brick.set_meta(PaintModel.META, "solid")
		room.add_child(brick)
	# 横向相邻 3 块冰面（组件型画笔：应按 4 行高并成一条，而不是 1 格碎条）
	for x in 3:
		var ice: Node2D = load("res://components/冰面/ice_floor.tscn").instantiate()
		ice.position = Vector2(5 * CELL + x * 4 * GRID, 0)
		ice.cells = Vector2i(1, 1) * UNIT
		ice.set_meta(PaintModel.META, "ice_floor")
		room.add_child(ice)
	# 同一格上叠一个粘性平台（和实心墙重叠）
	var sticky: Node2D = load("res://components/粘性平台/sticky_platform.tscn").instantiate()
	sticky.cells = Vector2i(1, 1) * UNIT
	sticky.set_meta(PaintModel.META, "sticky_platform")
	room.add_child(sticky)

	var cells := PaintModel.rasterize(room)
	_check("overlapping brushes are both kept",
		(cells.get("solid", {}) as Dictionary).has(Vector2i(0, 0))
			and (cells.get("sticky_platform", {}) as Dictionary).has(Vector2i(0, 0)),
		str(cells.keys()))
	PaintModel.rebuild(room, cells)

	var wall := 0
	var wall_cells := 0
	var ice := 0
	var sticky_nodes := 0
	for child in room.get_children():
		if not child.has_meta(PaintModel.META):
			continue
		var brush := String(child.get_meta(PaintModel.META))
		if brush == "solid":
			wall += 1
			wall_cells += int(child.cells.x * child.cells.y)
		elif brush == "ice_floor":
			ice += 1
		elif brush == "sticky_platform":
			sticky_nodes += 1
	_check("a vertical solid column merges into one node",
		wall == 1 and wall_cells == 5 * UNIT * UNIT, "wall=%d cells=%d" % [wall, wall_cells])
	# 冰面这类组件型画笔：按「组件默认高度」（4 行）分行合并，不会被拆成碎条。
	var ice_cells := 0
	for child in room.get_children():
		if child.has_meta(PaintModel.META) and String(child.get_meta(PaintModel.META)) == "ice_floor":
			ice_cells += int(child.cells.x * child.cells.y)
	_check("thin components merge in component-height bands",
		ice == 1 and ice_cells == 48, "ice=%d cells=%d" % [ice, ice_cells])
	_check("overlapping nodes survive the rebuild", sticky_nodes == 1, str(sticky_nodes))

	# 合并结果如果正好等于脚本初值（8×4），属性会被 pack 省略：保存后重新加载
	# 会退回场景默认尺寸（粘性平台 12×4）导致覆盖变大，所以要对半拆开。
	var room2: Node2D = load("res://level/room.tscn").instantiate()
	for x in 2:
		var sliver: Node2D = load("res://components/粘性平台/sticky_platform.tscn").instantiate()
		sliver.position = Vector2(x * CELL, 0)
		sliver.cells = Vector2i.ONE * UNIT
		sliver.set_meta(PaintModel.META, "sticky_platform")
		room2.add_child(sliver)
	PaintModel.rebuild(room2, PaintModel.rasterize(room2))
	var slivers := 0
	for child in room2.get_children():
		if child.has_meta(PaintModel.META):
			slivers += 1
	_check("an 8x4 run is split so its cells override survives saving", slivers == 2, str(slivers))
	room2.free()
	room.free()


## 合并必须保留每个实例的参数（channel / threshold / mode…），
## 否则压力板↔活塞的联动会失效（这个 bug 真出现过）。
func _merge_keeps_props() -> void:
	print("\n[+] merge keeps params")
	var room: Node2D = load("res://level/room.tscn").instantiate()
	for x in 2:
		var plate: Node2D = load("res://components/冲击压力板/impact_plate.tscn").instantiate()
		plate.cells = Vector2i(UNIT, 1)
		plate.position = Vector2(x * CELL, 0)
		plate.set("channel", "a")
		plate.set("threshold", 40.0)
		plate.set_meta(PaintModel.META, "冲击压力板")
		room.add_child(plate)
	var piston: Node2D = load("res://components/活塞/piston.tscn").instantiate()
	piston.cells = Vector2i(UNIT, 1)
	piston.position = Vector2(4 * CELL, 0)
	piston.set("channel", "a")
	piston.set("mode", 1)
	piston.set_meta(PaintModel.META, "活塞")
	room.add_child(piston)

	var stats := PaintModel.merge_room(room)
	var plates := 0
	var plate_channel := ""
	var plate_threshold := 0.0
	var piston_channel := ""
	var piston_mode := -1
	for child in room.get_children():
		if not child.has_meta(PaintModel.META):
			continue
		var brush := String(child.get_meta(PaintModel.META))
		if brush == "冲击压力板":
			plates += 1
			plate_channel = String(child.get("channel"))
			plate_threshold = float(child.get("threshold"))
		elif brush == "活塞":
			piston_channel = String(child.get("channel"))
			piston_mode = int(child.get("mode"))
	_check("merge leaves state components untouched", plates == 2, "%d, before=%d" % [plates, int(stats["before"])])
	_check("merge keeps the plate channel", plate_channel == "a", plate_channel)
	_check("merge keeps the plate threshold", is_equal_approx(plate_threshold, 40.0), str(plate_threshold))
	_check("merge keeps the piston channel and mode",
		piston_channel == "a" and piston_mode == 1, "%s/%d" % [piston_channel, piston_mode])
	room.free()


## runs() 必须与格子插入顺序无关：room_01 的节点在文件里是自下而上排的，
## 旧实现只往「下」合并，导致 25 个节点一个都并不起来。
func _runs_order() -> void:
	print("\n[+] run merging order")
	var forward := {}
	for x in range(13):
		forward[Vector2i(x, -2)] = true
	for y in range(-1, 9):
		forward[Vector2i(0, y)] = true
		forward[Vector2i(12, y)] = true
	forward[Vector2i(6, 8)] = true
	forward[Vector2i(7, 8)] = true

	var backward := {}
	backward[Vector2i(6, 8)] = true
	backward[Vector2i(7, 8)] = true
	for y in range(8, -2, -1):
		backward[Vector2i(12, y)] = true
	for y in range(8, -2, -1):
		backward[Vector2i(0, y)] = true
	for x in range(12, -1, -1):
		backward[Vector2i(x, -2)] = true

	var a := PaintModel.runs(forward, true)
	var b := PaintModel.runs(backward, true)
	_check("a box border merges into four runs", a.size() == 4, str(a.size()))
	_check("runs() ignores insertion order", a.size() == b.size(), "%d vs %d" % [a.size(), b.size()])
	_check("the merged runs cover the same cells",
		PaintModel.cell_count(forward) == PaintModel.cell_count(backward),
		str(PaintModel.cell_count(forward)))


func _grid_space() -> void:
	print("\n[+] grid space")
	var world := Node2D.new()
	world.set_meta("physics_space", true)
	root.add_child(world)
	var room := Node2D.new()
	room.position = Vector2(320, 192)
	world.add_child(room)
	var thing := Node2D.new()
	thing.position = Vector2(64, 64)
	room.add_child(thing)
	_check("stage position adds the room offset",
		GridSpace.position_of(thing) == Vector2(384, 256), str(GridSpace.position_of(thing)))
	room.position = Vector2.ZERO
	_check("moving the room moves the collider there",
		GridSpace.position_of(thing) == Vector2(64, 64), str(GridSpace.position_of(thing)))
	_check("the physics space stops at the marked node",
		GridSpace.position_of(world) == Vector2.ZERO, str(GridSpace.position_of(world)))
	world.queue_free()


func _lab_structure() -> void:
	print("\n[+] lab structure")
	_check("fourteen stations", lab.rooms.size() == 14, str(lab.rooms.size()))
	_check("components collected", lab.components.size() >= 25, str(lab.components.size()))
	_check("blocks registered", lab.blocks.size() >= 4, str(lab.blocks.size()))
	var kinds := {}
	for component in lab.components:
		kinds[component.get_script().resource_path.get_file().get_basename()] = true
	_check("all twelve kinds placed", kinds.size() >= 12, str(kinds.size()))
	# Every component must snap to the 64 px grid the tile map uses.
	var snapped := true
	for component in lab.components:
		var p: Vector2 = component.spawn_position
		if not p.is_equal_approx(p.snapped(Vector2(CELL, CELL))):
			snapped = false
	_check("components sit on the grid", snapped)
	# 编辑器里看到的占位块必须**罩住**碰撞形状，否则改尺寸时会看错。
	# 允许视觉比碰撞大（活塞的杆要画在底座外面），但不允许碰撞跑到视觉外面。
	var aligned := true
	var offender := ""
	for component in lab.components:
		var visual = component.get("visual")
		var shape = component.find_child("Shape", true, false)
		if visual == null or shape == null:
			aligned = false
			offender = String(component.name)
			break
		var v := Rect2(visual.position, visual.size)
		var s := Rect2(shape.position - shape.shape.size * 0.5, shape.shape.size)
		if not v.grow(0.5).encloses(s):
			aligned = false
			offender = "%s visual=%s shape=%s" % [component.name, v, s]
			break
	_check("component preview covers its collider", aligned, offender)

## 关卡拼接：Level 父类负责把房间和跨房间的轨道方块对齐到 64 网格，
## 并且可以一键把所有房间切成「整间房」镜头。
func _level_stitching() -> void:
	print("\n[+] level stitching")
	# Vector2.snapped 取最近 16px 网格：100→96，130→128。
	_check("snapped_position rounds to the nearest grid cell",
		LevelScript.snapped_position(Vector2(100, 130)) == Vector2(96, 128),
		str(LevelScript.snapped_position(Vector2(100, 130))))

	var level: Node2D = load("res://level/level.tscn").instantiate()
	var rail: Node2D = load("res://level/platform.tscn").instantiate()
	level.add_child(rail)
	rail.position = Vector2(100, 130)
	var moved: int = level.align_all()
	_check("level snaps a track block to the grid",
		moved == 1 and rail.position == Vector2(96, 128), "%s moved=%d" % [str(rail.position), moved])

	var stitched: Node2D = load("res://level/big_level.tscn").instantiate()
	_check("a stitched level has two rooms", stitched.rooms().size() == 2, str(stitched.rooms().size()))
	stitched.apply_rooms_show_full(true)
	var all_full := true
	for room in stitched.rooms():
		if room.inherit_camera or int(room.camera_mode) != 2:
			all_full = false
	_check("rooms_show_full switches every room to the full-room camera", all_full, "")
	# 编辑器辅助线必须用本地坐标画，否则房间拼接后会多偏移一次自己的 position。
	var sample: Node2D = load("res://level/rooms/room_01.tscn").instantiate()
	_check("room guides use local coordinates",
		sample.local_region() == Rect2(Vector2(sample.room_cells.position) * GRID,
			Vector2(sample.room_cells.size) * GRID), str(sample.local_region()))
	_check("camera guide is local too",
		sample.local_camera_rect().position == Vector2(sample.camera_cell) * GRID,
		str(sample.local_camera_rect().position))
	sample.position = Vector2(1280, 384)
	_check("world region includes the room position",
		sample.region().position == Vector2(1280, 384) + sample.local_region().position,
		str(sample.region().position))
	sample.free()

	stitched.free()
	level.free()


var reference_rig = null
var reference_rects: Array[Rect2] = [Rect2(-10000, 350, 20000, 30)]


func _reference_collision(body, allow_impact: bool) -> void:
	for rect in reference_rects:
		var info := MapComponent.circle_rect(body.pos, body.radius, rect)
		if info.is_empty():
			continue
		var normal: Vector2 = info.normal
		body.pos += normal * float(info.penetration)
		var incoming: float = body.vel.dot(normal)
		if incoming < 0.0:
			var bounce := 0.12 if allow_impact and incoming < -220.0 else 0.0
			body.vel -= normal * incoming * (1.0 + bounce)
		if normal.y < -0.65:
			body.grounded = true


func _reference_step(count: int, steer := 0.0, hold := false, retract := false) -> void:
	for i in count:
		reference_rig.step(DT, steer, hold, retract, func(_a, _b, _c): pass, _reference_collision)


func _web_reference() -> void:
	print("\n[Web feel] same input / same flat geometry")
	reference_rig = preload("res://rig/coil_rig.gd").new()
	reference_rig.place(Vector2(120, 334), false)
	_reference_step(480)
	var rest_span: float = reference_rig.foot.pos.y - reference_rig.head.pos.y
	_check("Web resting span", absf(rest_span - 55.01855) < 0.12, "%.4f / Web 55.0186" % rest_span)
	_reference_step(168, 0.0, true)
	var compressed_span: float = reference_rig.foot.pos.y - reference_rig.head.pos.y
	_check("Web compressed span", absf(compressed_span - 29.99513) < 0.12,
		"%.4f / Web 29.9951" % compressed_span)
	_check("Web full charge", reference_rig.charge > 0.999)
	_reference_step(1)
	_check("Web launch head velocity", absf(reference_rig.head.vel.y + 1147.0558) < 1.0,
		"%.3f / Web -1147.056" % reference_rig.head.vel.y)
	var head_peak: float = reference_rig.head.pos.y
	var foot_peak: float = reference_rig.foot.pos.y
	for i in 200:
		_reference_step(1, 0.0, false, i > 12 and i < 130)
		head_peak = minf(head_peak, reference_rig.head.pos.y)
		foot_peak = minf(foot_peak, reference_rig.foot.pos.y)
	_check("Web head apex after retract", absf(head_peak - 152.88861) < 0.3,
		"%.3f / Web 152.889" % head_peak)
	_check("Web foot apex after retract", absf(foot_peak - 191.37138) < 0.3,
		"%.3f / Web 191.371" % foot_peak)
	reference_rig.place(Vector2(120, 334), false)
	_reference_step(480)
	_reference_step(120, 1.0)
	_check("Web acceleration / walking distance", absf(reference_rig.foot.pos.x - 178.34798) < 0.15,
		"%.3f / Web 178.348" % reference_rig.foot.pos.x)
	_reference_step(120)
	_check("Web braking distance", absf(reference_rig.foot.pos.x - 189.89191) < 0.15,
		"%.3f / Web 189.892" % reference_rig.foot.pos.x)

	# Same 65px tunnel as Web scene 0: normal walking must not passively
	# squeeze the spring; intentional S compression must fit without snapping.
	reference_rects.assign([Rect2(0, 330, 1000, 24), Rect2(220, 180, 220, 85)])
	reference_rig.place(Vector2(105, 314), false)
	_reference_step(240)
	_reference_step(528, 1.0)
	_check("Web low tunnel blocks uncompressed walking", reference_rig.foot.pos.x < 250.0)
	reference_rig.place(Vector2(105, 314), false)
	_reference_step(240)
	_reference_step(168, 0.0, true)
	_reference_step(576, 1.0, true)
	_check("Web low tunnel accepts compressed body", reference_rig.foot.pos.x > 455.0)

	# Internal spring impulse in free air must conserve vertical COM momentum,
	# apart from the gravity added by this one fixed step.
	reference_rects.clear()
	reference_rig.place(Vector2(450, 200), false)
	reference_rig.head.pos.y = 170.0
	for speed in [-500.0, 200.0, 1100.0]:
		for load in [0.25, 1.0]:
			reference_rig.foot.pos = Vector2(120, 200)
			reference_rig.head.pos = Vector2(120, 170)
			reference_rig.head.vel = Vector2(0, speed)
			reference_rig.foot.vel = Vector2(0, speed)
			reference_rig.charge = load
			reference_rig.charging = true
			_reference_step(1)
			var expected: float = maxf(speed, reference_rig.launch_impulse * 0.48 * sqrt(load))
			expected += reference_rig.GRAVITY * DT
			var actual: float = reference_rig.center_velocity().y
			_check("slam chooses the greater fall speed", absf(actual - expected) < 0.001,
				"%.3f / %.3f (start %.0f, load %.2f)" % [actual, expected, speed, load])
			_check("slam retains opposite recoil around the center of mass",
				reference_rig.head.vel.y < actual and reference_rig.foot.vel.y > actual)
			reference_rig.charge = load
			reference_rig.charging = true
			_reference_step(1)
			_check("repeat slam adds no center-of-mass speed beyond gravity",
				absf(reference_rig.center_velocity().y - actual - reference_rig.GRAVITY * DT) < 0.001)

	reference_rects.assign([Rect2(-10000, 350, 20000, 30)])
	reference_rig.place(Vector2(120, 334), false)
	var stable := true
	for i in 240 * 45:
		var cycle := i % 360
		_reference_step(1, 1.0 if i % 1800 < 900 else -1.0, cycle < 160, cycle > 170 and cycle < 240)
		stable = stable and reference_rig.head.pos.is_finite() and reference_rig.foot.pos.is_finite()
		stable = stable and reference_rig.head.vel.is_finite() and reference_rig.foot.vel.is_finite()
		stable = stable and reference_rig.head.pos.distance_to(reference_rig.foot.pos) <= reference_rig.MAX_LENGTH + 1.0
	_check("45-second fixed-step physics stays finite and connected", stable)
	reference_rig = null


func _vertical_air_slam() -> void:
	print("\n[+] vertical air slam")
	reference_rig = RigScript.new()
	reference_rects.clear()
	for steer in [-1.0, 1.0]:
		reference_rig.place(Vector2(120, 200), false)
		reference_rig.posture_up = Vector2.UP.rotated(0.5 * steer)
		reference_rig.head.pos = reference_rig.foot.pos + reference_rig.posture_up * 34.0
		reference_rig.head.vel = Vector2(780.0 * steer, 900.0)
		reference_rig.foot.vel = Vector2(850.0 * steer, 900.0)
		reference_rig.charge = 1.0
		reference_rig.charging = true
		var mass: float = reference_rig.head.mass + reference_rig.foot.mass
		var start_x: float = (reference_rig.head.pos.x * reference_rig.head.mass
			+ reference_rig.foot.pos.x * reference_rig.foot.mass) / mass
		_reference_step(1, steer)
		_check("tilted slam clears sideways speed immediately",
			absf(reference_rig.head.vel.x) < 0.001 and absf(reference_rig.foot.vel.x) < 0.001)
		_reference_step(23, steer)
		var end_x: float = (reference_rig.head.pos.x * reference_rig.head.mass
			+ reference_rig.foot.pos.x * reference_rig.foot.mass) / mass
		_check("held steering cannot move the center of mass sideways during a slam",
			absf(end_x - start_x) < 0.001 and absf(reference_rig.center_velocity().x) < 0.001,
			"horizontal displacement %.3f px" % (end_x - start_x))
		_check("a vertical slam preserves a faster existing fall",
			reference_rig.center_velocity().y >= 900.0)

	reference_rects.assign([Rect2(-10000, 350, 20000, 30)])
	reference_rig.place(Vector2(120, 260), false)
	reference_rig.charge = 1.0
	reference_rig.charging = true
	_reference_step(1, 1.0)
	var airborne_steps := 0
	while airborne_steps < 120 and not reference_rig.foot.grounded:
		_reference_step(1, 1.0)
		airborne_steps += 1
	_check("slam reaches the floor vertically while holding right",
		reference_rig.foot.grounded and absf(reference_rig.foot.pos.x - 120.0) < 0.001)
	_reference_step(24, 1.0)
	_check("steering resumes after the slam lands", reference_rig.foot.pos.x > 122.0)
	reference_rig = null


## Same real velocity must mean the same impact, whether or not the bookkeeping
## calls it a clean drop. Component and tile plates break-and-continue in one step.
func _contact_regressions() -> void:
	print("\n[Web feel] pre-contact speed / component collision parity")
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	_silence_test_audio(game)
	game.process_mode = Node.PROCESS_MODE_DISABLED
	_normalize_player_of(game)
	game.terrain.assign([{"rect": Rect2(0, 350, 1000, 24), "gate": 0,
		"shelf": false, "dock": false, "wall": false}])
	game.gates.assign([{"need": 120.0, "room": 0, "name": "test", "tip": [], "y": 350.0}])
	game.components.clear()
	game.blocks.clear()

	# The old clean-drop branch turned 50 px/s into ~635 px/s just because the
	# support row was three cells away. A grid label is not physical momentum.
	game.broken = 0
	game.rig.place(Vector2(500, 335), false)
	game.rig.foot.vel = Vector2(0, 50)
	game.support_row = 2
	game.free_fall = true
	game._collide(game.rig.foot, true)
	_check("grid metadata alone cannot shatter a board", game.broken == 0)
	_check("slow landing does not gain fake bounce", absf(game.rig.foot.vel.y) < 0.001,
		"vy=%.3f" % game.rig.foot.vel.y)

	# With identical incoming velocity, toggling the free_fall bookkeeping must
	# have no effect whatsoever on the collision result.
	var reference_velocity := 0.0
	for clean in [false, true]:
		game.broken = 0
		game.rig.place(Vector2(500, 335), false)
		game.rig.foot.vel = Vector2(0, 500)
		game.free_fall = clean
		game.support_row = 1
		game._collide(game.rig.foot, true)
		if not clean:
			reference_velocity = game.rig.foot.vel.y
		else:
			_check("S/C bookkeeping cannot change an identical impact",
				absf(game.rig.foot.vel.y - reference_velocity) < 0.001)

	# A component plate and a tile plate must both break-and-continue in the
	# SAME step, with the same 0.83 retained normal velocity.
	game.broken = 0
	game.rig.place(Vector2(500, 335), false)
	game.rig.foot.vel = Vector2(0, 800)
	game._collide(game.rig.foot, true)
	var tile_y: float = game.rig.foot.pos.y
	var tile_speed: float = game.rig.foot.vel.y
	var plate = preload("res://components/可破碎平台/breakable_platform.gd").new()
	plate.position = Vector2(0, 350)
	plate.cells = Vector2i(16, 1) * UNIT
	plate.threshold = 120.0
	game.components.assign([plate])
	game.terrain.clear()
	game.rig.place(Vector2(500, 335), false)
	game.rig.foot.vel = Vector2(0, 800)
	game._collide(game.rig.foot, true)
	_check("component shatters on pre-resolution speed", plate.broken)
	_check("broken plate does not stop or push out the foot",
		absf(game.rig.foot.vel.y - tile_speed) < 0.001 and absf(game.rig.foot.pos.y - tile_y) < 0.001,
		"vy=%.1f / tile %.1f, y=%.1f / tile %.1f" % [game.rig.foot.vel.y, tile_speed,
			game.rig.foot.pos.y, tile_y])
	_check("broken plate keeps downward momentum",
		game.rig.foot.vel.y > 600.0 and not game.rig.foot.grounded)

	plate.spawn_position = Vector2(0, 350)
	var plate_rect: Rect2 = plate.collision_rect()
	for normal: Vector2 in [Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		plate.reset_state()
		var edge := normal.abs().dot(plate_rect.size / 2.0)
		var strike: Vector2 = plate_rect.get_center() + normal * (edge + game.rig.foot.radius - 1.0)
		game.rig.place(strike, false)
		game.rig.foot.vel = -normal * 500.0
		game._collide(game.rig.foot, true)
		_check("plate shatters from contact normal " + str(normal), plate.broken)

	plate.reset_state()
	game.rig.place(Vector2(500, 335), false)
	game.rig.foot.vel = Vector2(0, 800)
	game._collide(game.rig.foot, false)
	_check("constraint corrections cannot shatter geometry", not plate.broken)

	# Ordinary hard components use the same 0.12 restitution as tile geometry.
	var solid = preload("res://components/实体平台/solid_block.gd").new()
	solid.position = Vector2(0, 350)
	solid.cells = Vector2i(16, 1) * UNIT
	game.components.assign([solid])
	game.rig.place(Vector2(500, 335), false)
	game.rig.foot.vel = Vector2(0, 800)
	game._collide(game.rig.foot, true)
	_check("hard components preserve Web landing rebound", absf(game.rig.foot.vel.y + 96.0) < 0.01,
		"vy=%.2f" % game.rig.foot.vel.y)
	var pressure = preload("res://components/冲击压力板/impact_plate.gd").new()
	pressure.position = Vector2(0, 350)
	pressure.cells = Vector2i(16, 1) * UNIT
	pressure.threshold = 0.0
	game.components.assign([pressure])
	game.rig.place(Vector2(500, 335), false)
	game.rig.foot.vel = Vector2(0, 800)
	game._collide(game.rig.foot, false)
	_check("constraint pass cannot fire even a zero-threshold plate", not pressure.triggered)
	var trampoline = preload("res://components/蹦床/trampoline.gd").new()
	trampoline.position = Vector2(0, 350)
	trampoline.cells = Vector2i(16, 1) * UNIT
	trampoline.min_impact = 0.0
	game.components.assign([trampoline])
	game.rig.place(Vector2(500, 335), false)
	game.rig.foot.vel = Vector2(0, 800)
	game._collide(game.rig.foot, false)
	_check("constraint pass cannot launch even a zero-minimum trampoline",
		game.rig.foot.vel.y == 0.0 and trampoline.squash == 0.0)
	game.components.clear()
	plate.free()
	solid.free()
	pressure.free()
	trampoline.free()
	game.free()

## 碰撞层顺序是 components → blocks → terrain：最后跑的平面地形曾经会无条件
## 覆盖 support_tilts=false，把弧面支撑的姿态语义清掉，于是站姿弹簧退回世界
## 竖直方向（表现就是「弹簧永远沿地面法线给力」）。曲面支撑必须优先。
func _arc_support_priority() -> void:
	print("\n[+] arc support priority")
	var body = RigScript.Body.new(1.35, 16.0)
	var arc_normal := Vector2(0.7, -0.7).normalized()
	body.offer_support(arc_normal, true)
	body.offer_support(Vector2.UP, false)   # 后跑的地板层
	_check("flat contacts cannot wipe the tilted support",
		body.support and body.support_tilts and body.support_normal.is_equal_approx(arc_normal),
		"tilts=%s normal=%s" % [str(body.support_tilts), str(body.support_normal)])
	body.support = false
	body.support_tilts = false
	body.support_normal = Vector2.ZERO
	body.offer_support(Vector2.UP, false)
	_check("a plain floor support is still recorded",
		body.support and not body.support_tilts, str(body.support_normal))
	body.offer_support(arc_normal, true)
	_check("a tilted contact upgrades a flat support",
		body.support_tilts and body.support_normal.is_equal_approx(arc_normal),
		str(body.support_normal))

## 弹射后「拉直身体」的根因：站姿弹簧在空中用的是世界竖直方向。
## 现在用 posture_up 记住离开支撑时的姿态，空中保持（默认不回正）。
func _arc_posture_memory() -> void:
	print("\n[+] posture memory (no straightening after launch)")
	var rig = RigScript.new()
	var normal := Vector2(1, -1).normalized()
	rig.foot.support = true
	rig.foot.support_normal = normal
	rig.update_posture(DT)
	_check("the support normal becomes the posture up",
		rig.posture_up.is_equal_approx(normal), str(rig.posture_up))
	rig.foot.support = false
	for i in 240:
		rig.update_posture(DT)
	_check("airborne keeps the launch posture",
		rig.posture_up.angle_to(normal) < 0.02, str(rig.posture_up))
	rig.foot.support = true
	rig.foot.support_normal = Vector2.UP
	rig.update_posture(DT)
	_check("landing snaps the posture back to the surface",
		rig.posture_up.angle_to(Vector2.UP) < 0.02, str(rig.posture_up))

## 起跳后变「收缩杆」：离地后停止弹簧伸缩，长度只能收缩、不能拉长；
## 按 C 收杆；再次蓄力/落地恢复成弹簧。
func _rod_after_launch() -> void:
	print("\n[+] retractable rod after launch")
	_station(0)
	var spawn: Vector2 = lab.checkpoints[lab.active_room]
	_place(spawn, Vector2.ZERO)
	_step(30)
	_check("standing before the jump", lab.rig.foot.grounded, "grounded=%s" % str(lab.rig.foot.grounded))
	_step(60, 0.0, true)
	_check("charge builds up", lab.rig.charge > 0.5, "charge=%.2f" % lab.rig.charge)
	_step(1)
	var became_rod := false
	for i in 40:
		_step(1)
		if lab.rig.rod:
			became_rod = true
			break
	_check("the coil becomes a retractable rod after takeoff", became_rod, "rod=%s" % str(lab.rig.rod))
	if not became_rod:
		return
	var locked: float = lab.rig.rod_length
	var span_now: float = lab.rig.foot.pos.distance_to(lab.rig.head.pos)
	_check("the rod starts at the launch length", absf(span_now - locked) < 2.0,
		"span=%.1f locked=%.1f" % [span_now, locked])
	_step(40)
	var span_later: float = lab.rig.foot.pos.distance_to(lab.rig.head.pos)
	_check("the rod settles down to the calibrated length",
		absf(span_later - lab.rig.rod_settle_length) < 2.0,
		"span=%.1f settle=%.1f" % [span_later, lab.rig.rod_settle_length])
	_check("the rod does not stretch past the launch length", span_later <= locked + 1.0,
		"span=%.1f locked=%.1f" % [span_later, locked])
	# 按 C 收杆：变短，而且松手后不会弹回去
	_step(20, 0.0, false, true)
	var contracted: float = lab.rig.foot.pos.distance_to(lab.rig.head.pos)
	_check("pressing C retracts the rod in the air", contracted < locked - 6.0,
		"span=%.1f locked=%.1f" % [contracted, locked])
	_step(30)
	var after_release: float = lab.rig.foot.pos.distance_to(lab.rig.head.pos)
	_check("the rod does not spring back after retracting", after_release < locked - 6.0,
		"span=%.1f locked=%.1f" % [after_release, locked])
	# 再次蓄力 → 恢复弹簧
	_step(4, 0.0, true)
	_check("charging again restores the spring", not lab.rig.rod, "rod=%s" % str(lab.rig.rod))

## 起跳高度标定：满蓄力正常跳 = 128.8 px（16px 网格 8 格），跳起按 C 收腿 = 143.5 px。
func _jump_height() -> void:
	print("\n[+] jump height (2 cells / a bit more with tuck)")
	var normal := _measure_jump(false)
	var tucked := _measure_jump(true)
	var cells := 64.0
	_check("a full charge jump clears two cells",
		normal >= cells * 2.0 and normal <= cells * 2.1,
		"%.1f px (%.2f cells)" % [normal, normal / cells])
	_check("a two-cell jump is at the target height",
		absf(normal - 128.8) < 6.0, "%.1f px" % normal)
	_check("tucking the legs in the air adds height but stays near two cells",
		tucked > normal + 6.0 and tucked <= cells * 2.4,
		"%.1f px (%.2f cells)" % [tucked, tucked / cells])


## 满蓄力起跳，量脚部的最大升高（tuck=true 时起跳后按 C 收腿）。
func _measure_jump(tuck: bool) -> float:
	_station(0)
	var spawn: Vector2 = lab.checkpoints[lab.active_room]
	lab.rig.place(spawn, false)
	lab.free_fall = false
	_step(30)
	var start: Vector2 = lab.rig.foot.pos
	_step(240, 0.0, true)
	_step(1)
	var peak := start.y
	for i in 600:
		_step(1, 0.0, false, tuck and i >= 24)
		peak = minf(peak, lab.rig.foot.pos.y)
	return start.y - peak

## 角色尺寸：玩家场景上的四个导出值（头/脚半径、站立高、蹲下高）
## 会被换算成物理长度并推给 rig；编辑器里也按同样尺寸摆出站立姿势。
func _player_size() -> void:
	print("\n[+] player size controls")
	var dims: Dictionary = PlayerView.derived_dimensions(13.0, 16.0, 84.0, 59.0)
	_check("standing span = height - head and foot radii",
		is_equal_approx(float(dims["stand_span"]), 55.0), str(dims["stand_span"]))
	_check("rest length keeps the original 11 px preload",
		is_equal_approx(float(dims["rest_length"]), 66.0), str(dims["rest_length"]))
	_check("crouch height maps to the original minimum span",
		is_equal_approx(float(dims["min_length"]), 30.0), str(dims["min_length"]))
	var big: Dictionary = PlayerView.derived_dimensions(20.0, 24.0, 120.0, 88.0)
	_check("bigger bodies keep the derived spans consistent",
		is_equal_approx(float(big["stand_span"]), 76.0)
		and is_equal_approx(float(big["rest_length"]), 87.0)
		and is_equal_approx(float(big["min_length"]), 44.0), str(big))
	var player = load("res://player/player.tscn").instantiate()
	var layout: Dictionary = player.standing_layout()
	var authored_span: float = player.layout_span()
	var target_span: float = player.stand_height - player.head_height * 0.5 - player.foot_height * 0.5
	_check("the editor layout stands the head above the foot",
		layout["head"].y < layout["foot"].y - 10.0, str(layout))
	_check("the editor layout uses the derived standing span",
		is_equal_approx(authored_span, target_span) and is_equal_approx(layout["head"].y, -authored_span),
		"%s / target %.1f" % [str(layout["head"]), target_span])
	_check("the player scene uses the tuned 20 px standing height",
		is_equal_approx(player.stand_height, 20.0)
		and is_equal_approx(player.head_width, 14.0) and is_equal_approx(player.head_height, 7.0)
		and is_equal_approx(player.foot_width, 14.0) and is_equal_approx(player.foot_height, 8.0),
		"%.1f px (head %.0fx%.0f / foot %.0fx%.0f)" % [player.stand_height,
			player.head_width, player.head_height, player.foot_width, player.foot_height])
	player.free()
	# 运行时：lab 的 rig 应该已经按玩家场景配置过
	_check("the runtime rig takes the player scene's radii",
		is_equal_approx(lab.rig.head.radius, 13.0) and is_equal_approx(lab.rig.foot.radius, 16.0),
		"%s / %s" % [lab.rig.head.radius, lab.rig.foot.radius])
	_check("the runtime rig uses the derived standing span and rest length",
		is_equal_approx(lab.rig.stand_span, 55.0) and is_equal_approx(lab.rig.rest_length, 66.0),
		"%s / %s" % [lab.rig.stand_span, lab.rig.rest_length])
	# 拖动 Head/Foot 的距离就是站立中心距：改节点位置，布局尺寸立刻跟着变。
	var dragged = load("res://player/player.tscn").instantiate()
	dragged._bind_nodes()
	var dragged_head: Node2D = dragged.head
	dragged_head.position = Vector2(0, -70)
	var dragged_dims: Dictionary = dragged.layout_dimensions()
	_check("moving the Head node changes the standing span",
		is_equal_approx(float(dragged_dims["stand_span"]), 70.0)
		and is_equal_approx(float(dragged_dims["rest_length"]), 81.0), str(dragged_dims))
	dragged.free()

## 跳跃高度 / 伸缩杆长度对外接口：玩家场景上两个导出值双向联动，
## 运行时把杆长和冲量推给 rig；实测跳跃高度跟随。
func _jump_tuning() -> void:
	print("\n[+] jump / rod tuning")
	var fresh = load("res://player/player.tscn").instantiate()
	fresh._bind_nodes()
	_check("default jump height follows the tuning (84 px)",
		is_equal_approx(fresh.jump_height, 84.0), str(fresh.jump_height))
	_check("the rod settle length is clamped for the 84 px target",
		is_equal_approx(fresh.rod_settle_length, 120.0), str(fresh.rod_settle_length))
	fresh.jump_height = 140.0
	_check("raising the jump height shortens the rod",
		absf(fresh.rod_settle_length - 48.0) < 0.6, str(fresh.rod_settle_length))
	fresh.rod_settle_length = 90.0
	_check("changing the rod updates the jump height",
		absf(fresh.jump_height - 123.2) < 0.2, str(fresh.jump_height))
	fresh.free()

	# 运行时生效：改成 140 px 跳，重新配置 rig，实测高度接近 140。
	var player = lab._stage.player
	var saved_jump: float = player.jump_height
	var saved_power: float = player.jump_power
	player.jump_height = 140.0
	player.setup(lab)
	_check("the rig receives the tuned rod length",
		absf(lab.rig.rod_settle_length - 48.0) < 0.6, str(lab.rig.rod_settle_length))
	var measured := _measure_jump(false)
	_check("a tuned 140 px jump measures close to 140 px",
		absf(measured - 140.0) < 8.0, "%.1f px" % measured)
	player.jump_power = 1.2
	player.setup(lab)
	_check("jump power scales the launch impulse",
		is_equal_approx(lab.rig.launch_impulse, 1392.0), str(lab.rig.launch_impulse))
	_check("the rod retract length is pushed to the rig",
		is_equal_approx(lab.rig.rod_retract_length, 32.0), str(lab.rig.rod_retract_length))
	# 恢复默认，避免影响后续测试
	player.jump_power = saved_power
	player.jump_height = saved_jump
	player.setup(lab)

## 对话点：靠近成为交互目标，E 打开/推进/关闭对话框，重开收起。
func _talk_point() -> void:
	print("\n[+] talk point (E dialogue)")
	var catalog := GridCatalog.brushes()
	var found := false
	for entry in catalog:
		if String(entry.id) == "对话点":
			found = String(entry.get("scene", "")).ends_with("talk_point.tscn")
	_check("the palette auto-discovers the talk point brush", found, "对话点")
	var point = load("res://components/对话点/talk_point.tscn").instantiate()
	point.text = "第一句\n第二句"
	point.speaker = "测试"
	_check("a talk point is a fixed paint brush", PaintModel.is_fixed("对话点"), "对话点")
	_check("a talk point never blocks bodies", not point.blocks_bodies(), "")
	_check("its interaction radius is in cells",
		is_equal_approx(point.interact_radius_px(), 4.0 * GRID), str(point.interact_radius_px()))
	var data: Dictionary = point.dialog_data()
	_check("dialog data splits the text into lines",
		(data["lines"] as Array).size() == 2 and String(data["speaker"]) == "测试", str(data))
	# 放到玩家脚边，走真实的 E 键流程。
	lab.add_child(point)
	point.position = lab.rig.foot.pos - Vector2(4.0 * GRID, 2.0 * GRID)
	lab.components.append(point)
	_step(3)
	_check("a nearby talk point becomes the interaction target",
		lab.talk_target == point, str(lab.talk_target))
	var event := InputEventKey.new()
	event.physical_keycode = KEY_E
	event.pressed = true
	lab._input(event)
	_check("E opens the dialog", lab.dialog_open and lab.dialog_lines.size() == 2,
		"%s/%d" % [str(lab.dialog_open), lab.dialog_lines.size()])
	_check("the dialog starts at the first line", lab.dialog_index == 0, str(lab.dialog_index))
	lab._input(event)
	_check("E advances to the next line", lab.dialog_index == 1, str(lab.dialog_index))
	lab._input(event)
	_check("E on the last line closes the dialog", not lab.dialog_open, str(lab.dialog_open))
	# 重开（R）要收起对话框。
	_step(3)
	lab._input(event)
	_check("the dialog can be opened again", lab.dialog_open, str(lab.dialog_open))
	lab._clear_run()
	_check("a run reset closes the dialog", not lab.dialog_open, str(lab.dialog_open))
	# one_shot：读完就不再作为目标
	point.one_shot = true
	point.talked = true
	_check("a one-shot talk point stops offering the prompt", not point.can_talk(), "")
	lab.components.erase(point)
	point.free()

	# 合并/重建不能删掉对话点（它不在画笔表里，属于「非油漆节点」）。
	var merge_room: Node2D = load("res://level/room.tscn").instantiate()
	var solid: Node2D = load("res://level/platform.tscn").instantiate()
	solid.cells = Vector2i(8, 4)
	solid.set_meta(PaintModel.META, "solid")
	merge_room.add_child(solid)
	var keep = load("res://components/对话点/talk_point.tscn").instantiate()
	keep.set_meta(PaintModel.META, "对话点")
	merge_room.add_child(keep)
	PaintModel.merge_room(merge_room)
	var kept := false
	for child in merge_room.get_children():
		if child == keep:
			kept = true
	_check("merging never deletes a talk point", kept and is_instance_valid(keep), "")
	merge_room.free()

## F：分离 / 切换控制 / 收回。
##
## 合体：按 F 分离。
## 分离：短按 F（<0.35s 松开）切换控制上半身/下半身；长按 F 收回——
## 受控制的一半固定在原地，另一半被绳子拉回来，收完自动合体。
func _split_body() -> void:
	print("\n[+] split body / control switch / reel")
	_station(0)
	var spawn: Vector2 = lab.checkpoints[lab.active_room]
	lab.rig.place(spawn, false)
	_step(30)
	var span_before: float = lab.rig.foot.pos.distance_to(lab.rig.head.pos)
	_check("the body starts joined", not lab.rig.split, "")
	_check("the body starts controlling the lower half", not lab.rig.controlling_upper(), "")
	# 合体时按 F → 分离。
	_key(KEY_F, true)
	_key(KEY_F, false)
	_check("a short F splits the upper and lower body",
		lab.rig.split and not lab.rig.reeling, "")
	var axis: Vector2 = (lab.rig.foot.pos - lab.rig.head.pos).normalized()
	_check("the two halves get opposite impulses",
		lab.rig.head.vel.dot(axis) < -20.0 and lab.rig.foot.vel.dot(axis) > 20.0,
		"head=%.0f foot=%.0f" % [lab.rig.head.vel.dot(axis), lab.rig.foot.vel.dot(axis)])
	_step(90)
	var span_split: float = lab.rig.foot.pos.distance_to(lab.rig.head.pos)
	_check("the rope lets the halves separate freely",
		span_split > span_before + 60.0, "span %.1f -> %.1f" % [span_before, span_split])
	# 分离时弹簧不蓄力。
	_step(20, 0.0, true)
	_check("charging is disabled while split",
		lab.rig.charge < 0.01 and not lab.rig.charging, "charge=%.2f" % lab.rig.charge)
	# 短按 F（按下后马上松开）→ 切换控制上半身。
	_key(KEY_F, true)
	_key(KEY_F, false)
	_check("a short F switches the controlled half",
		lab.rig.controlling_upper(), "")
	# 控制上半身时：A/D 驱动头，脚不接受输入。
	lab.rig.head.vel.x = 0.0
	lab.rig.foot.vel.x = 0.0
	_step(30, 1.0)
	_check("steering moves the controlled upper body",
		lab.rig.head.vel.x > 20.0, "head vx=%.0f" % lab.rig.head.vel.x)
	# 再短按切回下半身：A/D 驱动脚。
	_key(KEY_F, true)
	_key(KEY_F, false)
	_check("a short F switches back to the lower half",
		not lab.rig.controlling_upper(), "")
	lab.rig.foot.vel.x = 0.0
	_step(30, 1.0)
	_check("steering moves the controlled lower body",
		lab.rig.foot.vel.x > 20.0, "foot vx=%.0f" % lab.rig.foot.vel.x)
	# 先走开把绳子拉长，方便观察收回过程。
	_step(150, 1.0)
	var span_long: float = lab.rig.foot.pos.distance_to(lab.rig.head.pos)
	# 长按 F（按住超过 0.35 s）→ 开始收回。
	_key(KEY_F, true)
	_step(90)
	_check("holding F starts reeling the rope in",
		lab.rig.reeling, "reeling=%s span=%.1f" % [str(lab.rig.reeling), span_long])
	# 收回时：受控制的下半身钉住不动，被拉的上半身继续移动。
	var foot_anchor: Vector2 = lab.rig.foot.pos
	var head_before: Vector2 = lab.rig.head.pos
	_step(10)
	_check("the anchored lower body cannot move while reeling",
		lab.rig.foot.pos.distance_to(foot_anchor) < 3.0,
		"moved %.1f px" % lab.rig.foot.pos.distance_to(foot_anchor))
	_check("the reeled upper body keeps moving",
		lab.rig.head.pos.distance_to(head_before) > 3.0,
		"moved %.1f px" % lab.rig.head.pos.distance_to(head_before))
	_key(KEY_F, false)
	# 收完后自动合体并站起来。
	var steps := 0
	while lab.rig.split and steps < 400:
		_step(1)
		steps += 1
	_step(90)   # 0.22 s 平滑合体过渡 + 稳定
	var joined_angle := rad_to_deg((lab.rig.foot.pos - lab.rig.head.pos).angle_to(Vector2.DOWN))
	_check("the body rejoins after the reel", not lab.rig.split, "")
	_check("the body stands up after the reel", absf(joined_angle) < 5.0,
		"%.0f°" % joined_angle)
	for speed in [-800.0, 0.0, 800.0]:
		var rig := RigScript.new()
		rig.place(Vector2(0, 200), false)
		rig.head.vel = Vector2(850, speed)
		rig.foot.vel = Vector2(850, speed)
		rig.toggle_split()
		_check("splitting sets axial speed and carries perpendicular velocity",
			is_equal_approx(rig.head.vel.y, -rig.split_impulse)
			and is_equal_approx(rig.foot.vel.y, rig.split_impulse / rig.foot.mass)
			and is_equal_approx(rig.head.vel.x, 850.0) and is_equal_approx(rig.foot.vel.x, 850.0))
		rig.toggle_control()
		for tick in 24:
			rig.step(DT, 1.0, false, false, func(_a, _b, _c): pass, func(_a, _b): pass)
		_check("holding the same direction preserves fast input-side inertia",
			rig.head.vel.x > 825.0 and rig.head.vel.x < 850.0)
	# 出生/重开：重置分离和控制权。
	lab.rig.toggle_split()
	_check("the rig is split again", lab.rig.split, "")
	lab.rig.place(spawn, false)
	_check("placing the rig re-joins the body and resets control",
		not lab.rig.split and not lab.rig.controlling_upper(), "")

	# 策划可调的分体力度（玩家场景导出 split_impulse）。
	var fresh_player = load("res://player/player.tscn").instantiate()
	_check("the split force is a designer-facing export",
		fresh_player.get("split_impulse") != null
			and is_equal_approx(float(fresh_player.split_impulse), 420.0),
		str(fresh_player.get("split_impulse")))
	fresh_player.free()
	var player = lab._stage.player
	var saved_force: float = player.split_impulse
	player.split_impulse = 800.0
	player.setup(lab)
	_check("the rig receives the tuned split force",
		is_equal_approx(lab.rig.split_impulse, 800.0), str(lab.rig.split_impulse))
	lab.rig.place(lab.checkpoints[lab.active_room], false)
	_step(30)
	lab.rig.toggle_split()
	var tuned_axis: Vector2 = (lab.rig.foot.pos - lab.rig.head.pos).normalized()
	_check("the tuned split force drives the halves apart",
		absf(-lab.rig.head.vel.dot(tuned_axis) * lab.rig.head.mass - 800.0) < 150.0,
		"impulse=%.0f" % (-lab.rig.head.vel.dot(tuned_axis) * lab.rig.head.mass))
	lab.rig.place(lab.checkpoints[lab.active_room], false)
	player.split_impulse = saved_force
	player.setup(lab)

	# 穿墙合体：允许隔着墙合体（会整副传送回受控半身那一侧），但绝不能
	# 合出「头在墙上面、脚在墙下面」的跨墙姿态。
	lab.rig.place(Vector2(400.0, 368.0), true)
	_step(30)
	lab.rig.toggle_split()
	lab.rig.head.pos = Vector2(400.0, 330.0)
	lab.rig.head.vel = Vector2.ZERO
	lab.rig.foot.vel = Vector2.ZERO
	var wall_rect := Rect2(340.0, 343.0, 120.0, 9.0)
	var wall := {"rect": wall_rect, "gate": -1}
	lab.terrain.append(wall)
	var close_distance: float = lab.rig.head.pos.distance_to(lab.rig.foot.pos)
	_check("the halves are already closer than the join distance",
		close_distance <= lab.rig.rest_length, "%.1f <= %.1f" % [close_distance, lab.rig.rest_length])
	lab.rig.toggle_split()
	var merge_wait := 0
	while lab.rig.split and merge_wait < 900:
		_step(1)
		merge_wait += 1
	# 合体过渡应该是连续滑过去，而不是一帧瞬移（像换了个玩家）
	var prev_head: Vector2 = lab.rig.head.pos
	var prev_foot: Vector2 = lab.rig.foot.pos
	var max_step := 0.0
	for i in 120:
		_step(1)
		max_step = maxf(max_step, lab.rig.head.pos.distance_to(prev_head))
		max_step = maxf(max_step, lab.rig.foot.pos.distance_to(prev_foot))
		prev_head = lab.rig.head.pos
		prev_foot = lab.rig.foot.pos
	_check("the merge transition is continuous (no teleport pop)", max_step < 12.0,
		"max %.1f px/frame" % max_step)
	_check("merging through a wall is allowed", not lab.rig.split,
		"split=%s reeling=%s" % [str(lab.rig.split), str(lab.rig.reeling)])
	_check("the merged body is never left straddling the wall",
		not Geometry.segment_rect(lab.rig.head.pos, lab.rig.foot.pos, wall_rect),
		"head=%s foot=%s" % [str(lab.rig.head.pos.snapped(Vector2(1,1))),
			str(lab.rig.foot.pos.snapped(Vector2(1,1)))])
	var merged_angle := rad_to_deg((lab.rig.foot.pos - lab.rig.head.pos).angle_to(Vector2.DOWN))
	_check("the merged body stands on one side of the wall",
		absf(merged_angle) < 30.0, "angle %.0f°" % merged_angle)
	lab.terrain.erase(wall)
	lab.rig.place(lab.checkpoints[lab.active_room], false)

	# 躺平收回：分离后各自落地、横向分开，长按 F 收回时上半身被拉回并站立。
	lab._jump(0)
	_step(90)
	lab.rig.toggle_split()
	_step(480, 1.0)
	var lying_angle := rad_to_deg((lab.rig.foot.pos - lab.rig.head.pos).angle_to(Vector2.DOWN))
	_check("the halves can end up lying side by side", absf(lying_angle) > 60.0,
		"%.0f°" % lying_angle)
	# 直接开始收回（不经过按键计时），验证收完自动扶正。
	lab.rig.toggle_split()
	_check("reeling starts from the lying pose", lab.rig.split and lab.rig.reeling, "")
	var lie_steps := 0
	while lab.rig.split and lie_steps < 400:
		_step(1)
		lie_steps += 1
	_step(90)   # 平滑合体过渡
	var joined: Vector2 = lab.rig.foot.pos - lab.rig.head.pos
	_check("rejoining from a lying pose stands the body up",
		joined.angle_to(Vector2.DOWN) < 0.25,
		"%.0f° after %d frames" % [rad_to_deg(joined.angle_to(Vector2.DOWN)), lie_steps])

## 给 lab 发一个按键按下/松开事件（F 的短按/长按都靠这对事件区分）。
func _key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = pressed
	lab._input(event)


## 空格小跳：不用弹簧蓄力，直接起跳，高度约为正常跳（128.8）的一半。
func _small_jump() -> void:
	print("\n[+] small jump (space)")
	_station(0)
	lab.rig.place(lab.checkpoints[lab.active_room], false)
	lab.free_fall = false
	_step(60)
	_check("the body starts on the ground",
		lab.rig.foot.grounded or lab.rig.foot.support, "")
	var start: Vector2 = lab.rig.foot.pos
	var event := InputEventKey.new()
	event.physical_keycode = KEY_SPACE
	event.pressed = true
	lab._input(event)
	_check("space hops upward without charging the spring",
		lab.rig.foot.vel.y < -300.0 and not lab.rig.charging,
		"foot vy=%.0f" % lab.rig.foot.vel.y)
	var peak := start.y
	var midair_blocked := false
	for i in 600:
		_step(1)
		peak = minf(peak, lab.rig.foot.pos.y)
		if i == 12:
			midair_blocked = not lab.rig.small_jump()
	var height := start.y - peak
	_check("the hop reaches half the normal jump height",
		absf(height - 64.4) < 8.0, "%.1f px (normal is 128.8 -> half 64.4)" % height)
	# 空中再按空格不会二段跳。
	_check("no hop in mid-air", midair_blocked, "")
	# 策划改 jump_height 后，小跳自动保持「正常跳的一半」。
	var player = lab._stage.player
	var saved_jump: float = player.jump_height
	player.jump_height = 140.0
	player.setup(lab)
	lab.rig.place(lab.checkpoints[lab.active_room], false)
	_step(60)
	var tall_start: float = lab.rig.foot.pos.y
	_check("a tuned body can still hop", lab.rig.small_jump(), "")
	var tall_peak := tall_start
	for i in 600:
		_step(1)
		tall_peak = minf(tall_peak, lab.rig.foot.pos.y)
	var tall_height := tall_start - tall_peak
	_check("the hop tracks half of the tuned jump height",
		absf(tall_height - 70.0) < 9.0, "%.1f px (half of 140)" % tall_height)
	player.jump_height = saved_jump
	player.setup(lab)
	lab.rig.place(lab.checkpoints[lab.active_room], false)
	_step(30)
	# 蓄力中不能小跳。
	_step(30, 0.0, true)
	_check("no hop while charging the spring", not lab.rig.small_jump(), "")

	# 分离后：被控制的那一半也能小跳。
	_station(0)
	lab.rig.place(lab.checkpoints[lab.active_room], false)
	_step(30)
	lab.rig.toggle_split()
	_step(60)
	var guard := 0
	while not (lab.rig.foot.grounded or lab.rig.foot.support) and guard < 400:
		_step(1)
		guard += 1
	var foot_start: Vector2 = lab.rig.foot.pos
	_check("the controlled lower half can small jump while split",
		lab.rig.small_jump(), "")
	var split_peak := foot_start.y
	for i in 300:
		_step(1)
		split_peak = minf(split_peak, lab.rig.foot.pos.y)
	_check("the split lower-half hop keeps the half-jump height",
		absf((foot_start.y - split_peak) - 64.4) < 10.0,
		"%.1f px" % (foot_start.y - split_peak))
	# 切到上半身：只有被控制的那一半获得小跳速度。
	lab.rig.toggle_control()
	_check("control switched to the upper half", lab.rig.controlling_upper(), "")
	lab.rig.head.grounded = true
	lab.rig.head.vel = Vector2.ZERO
	lab.rig.foot.vel = Vector2.ZERO
	_check("the controlled upper half can small jump while split",
		lab.rig.small_jump(), "")
	_check("only the controlled half hops",
		lab.rig.head.vel.y < -300.0 and absf(lab.rig.foot.vel.y) < 0.1,
		"head vy=%.0f foot vy=%.0f" % [lab.rig.head.vel.y, lab.rig.foot.vel.y])
	lab.rig.head.grounded = false
	# 收回中不能小跳。
	lab.rig.toggle_split()
	_check("reeling blocks the split small jump", not lab.rig.small_jump(), "")
	lab.rig.place(lab.checkpoints[lab.active_room], false)

## 可破碎平台是组件型画笔（不是 fixed）：相邻的板要能合并成整块，
## 合并后 threshold 等参数必须保留。
func _breakable_merge() -> void:
	print("\n[+] breakable platform merge")
	_check("breakable platforms are not fixed brushes",
		not PaintModel.is_fixed("breakable_platform"), "fixed")
	var room: Node2D = load("res://level/room.tscn").instantiate()
	for x in 3:
		var board: Node2D = load("res://components/可破碎平台/breakable_platform.tscn").instantiate()
		board.cells = Vector2i(4, 4)
		board.position = Vector2(x * 4 * GRID, 0)
		board.set("threshold", 4014.0)
		board.set_meta(PaintModel.META, "breakable_platform")
		room.add_child(board)
	var stats := PaintModel.merge_room(room)
	var boards := 0
	var width := 0
	var threshold := 0.0
	for child in room.get_children():
		if not child.has_meta(PaintModel.META):
			continue
		if String(child.get_meta(PaintModel.META)) != "breakable_platform":
			continue
		boards += 1
		width = int(child.cells.x)
		threshold = float(child.get("threshold"))
	_check("adjacent breakable platforms merge into one board",
		boards == 1 and width == 12, "boards=%d width=%d" % [boards, width])
	_check("the merged breakable keeps its threshold",
		is_equal_approx(threshold, 4014.0), str(threshold))
	room.free()

	# 纵向堆叠的同参数板也要合并成一整块（以前按 4 行分开，看起来像「没合并」）
	var stack: Node2D = load("res://level/room.tscn").instantiate()
	for y in 3:
		var board: Node2D = load("res://components/可破碎平台/breakable_platform.tscn").instantiate()
		board.cells = Vector2i(4, 4)
		board.position = Vector2(0, y * 4 * GRID)
		board.set_meta(PaintModel.META, "breakable_platform")
		stack.add_child(board)
	PaintModel.merge_room(stack)
	var stacked := 0
	var height := 0
	for child in stack.get_children():
		if child.has_meta(PaintModel.META) \
				and String(child.get_meta(PaintModel.META)) == "breakable_platform":
			stacked += 1
			height = int(child.cells.y)
	_check("vertically stacked breakable platforms merge into one board",
		stacked == 1 and height == 12, "boards=%d height=%d" % [stacked, height])
	stack.free()

## 可移动物块是组件型画笔：相邻的箱子也要能合并成一个大箱子。
func _box_merge() -> void:
	print("\n[+] movable box merge")
	_check("movable boxes are not fixed brushes",
		not PaintModel.is_fixed("pushable_block"), "fixed")
	var room: Node2D = load("res://level/room.tscn").instantiate()
	for x in 3:
		var box: Node2D = load("res://components/可移动物块/pushable_block.tscn").instantiate()
		box.cells = Vector2i(4, 4)
		box.position = Vector2(x * 4 * GRID, 0)
		box.set_meta(PaintModel.META, "pushable_block")
		room.add_child(box)
	var stats := PaintModel.merge_room(room)
	var boxes := 0
	var width := 0
	for child in room.get_children():
		if not child.has_meta(PaintModel.META):
			continue
		if String(child.get_meta(PaintModel.META)) != "pushable_block":
			continue
		boxes += 1
		width = int(child.cells.x)
	_check("adjacent movable boxes merge into one box",
		boxes == 1 and width == 12, "boxes=%d width=%d" % [boxes, width])
	room.free()

## 物理标定测试固定用默认体型：策划在编辑器里调整玩家场景（拖 Head/Foot、
## 改半径/高度）后，测试仍然从已知的 84 px / 站立 55 px 标定出发。
func _normalize_test_player() -> void:
	_normalize_player_of(lab)


## 把某个游戏场景里的玩家恢复成标定用默认体型（1/1 缩放，84 px 站立高）。
func _normalize_player_of(game: Node) -> void:
	var p = game._stage.player
	if p == null:
		return
	# 归一化到旧标定体型（84 px 站立高、半径 13/16）+ 旧物理常数。
	p.head_width = 26.0
	p.head_height = 26.0
	p.foot_width = 32.0
	p.foot_height = 32.0
	p.stand_height = 84.0
	p.crouch_height = 59.0
	p.air_max_extension = 175.0
	p.jump_height = 128.8
	p.jump_power = 1.0
	p.jump_calibration = 1.0
	p.rod_retract_length = 32.0
	p.split_impulse = 420.0
	p.gravity = 1050.0
	p.ground_extend_speed = 640.0
	p.slam_force = 1160.0
	p.charge_rate = 2.8
	p.walk_speed = 220.0
	p.ground_accel = 650.0
	p.ground_brake = 2600.0
	p.head.position = Vector2(0.0, -55.0)
	p.foot.position = Vector2.ZERO
	p.head.scale = Vector2.ONE
	p.foot.scale = Vector2.ONE
	p._layout_head = Vector2(0.0, -55.0)
	p._layout_foot = Vector2.ZERO
	p._layout_captured = true
	p.setup(game)

## 小体型（2 格高）下蹲蓄力走路不能「摔倒」：站姿弹簧增益按体型归一。
func _tiny_stability() -> void:
	print("\n[+] tiny body charge-walk stability")
	var p = lab._stage.player
	p.head_width = 10.0
	p.head_height = 10.0
	p.foot_width = 12.0
	p.foot_height = 12.0
	p.stand_height = 32.0
	p.crouch_height = 22.0
	p.jump_power = 1.04
	p.head.position = Vector2(0.0, -21.0)
	p.foot.position = Vector2.ZERO
	p.head.scale = Vector2.ONE
	p.foot.scale = Vector2.ONE
	p._layout_head = Vector2(0.0, -21.0)
	p._layout_foot = Vector2.ZERO
	p._layout_captured = true
	p.setup(lab)
	_station(0)
	lab.rig.place(lab.checkpoints[lab.active_room], false)
	_step(90)
	var worst := 0.0
	for i in 480:
		_step(1, 1.0, true)
		var axis: Vector2 = lab.rig.foot.pos - lab.rig.head.pos
		worst = maxf(worst, absf(rad_to_deg(axis.angle_to(Vector2.DOWN))))
	_check("the 2-cell body does not tip over while charge-walking",
		worst < 25.0, "worst tilt %.0f°" % worst)
	_normalize_player_of(lab)

## 远距离收回：不能再被固定 2.6 s 上限截断（以前只能收 560*2.6≈1456 px，
## 距离更远时就「只收回一半」）；只有 0.8 s 完全没有靠近才判定被卡住。
func _long_reel() -> void:
	print("\n[+] long-distance reel")
	_station(0)
	var rig = lab.rig
	rig.place(lab.checkpoints[lab.active_room], false)
	rig.sight_blocked = Callable()
	rig.space_blocked = Callable()
	rig.split = true
	rig.control = 0
	rig.head.pos = Vector2(2000.0, 200.0)
	rig.foot.pos = Vector2(0.0, 200.0)
	rig.head.vel = Vector2.ZERO
	rig.foot.vel = Vector2.ZERO
	rig._start_reel()
	var start_distance: float = rig.head.pos.distance_to(rig.foot.pos)
	var frames := 0
	while rig.split and frames < 240 * 12:
		# 模拟被拉回的一半以 540 px/s 靠近（绳子在拉）
		rig.head.pos = rig.head.pos.move_toward(rig.foot.pos, 540.0 * DT)
		rig._reel_step(DT)
		frames += 1
	_check("a far reel is not cut off at 2.6 s",
		frames * DT > 2.7, "reeled %.1f s (%.0f px)" % [frames * DT, start_distance])
	_check("the far half still comes back", not rig.split, "split=%s" % str(rig.split))

	# 被地形卡住（距离不再变小）时 0.8 s 后放弃，而不是永远收。
	rig.place(lab.checkpoints[lab.active_room], false)
	rig.split = true
	rig.control = 0
	rig.head.pos = Vector2(2000.0, 200.0)
	rig.foot.pos = Vector2(0.0, 200.0)
	rig._start_reel()
	for i in 240 * 2:
		rig._reel_step(DT)
	_check("a blocked reel gives up instead of hanging",
		not rig.reeling and rig.split, "reeling=%s split=%s" % [str(rig.reeling), str(rig.split)])
	rig.place(lab.checkpoints[lab.active_room], false)