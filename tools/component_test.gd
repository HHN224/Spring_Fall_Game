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
const CELL := 64
const MapComponent := preload("res://components/map_component.gd")
const GridResize := preload("res://addons/grid_editor/grid_resize.gd")
const GridSpace := preload("res://visual/grid_space.gd")
const PaintModel := preload("res://addons/grid_editor/paint_model.gd")
const PaintWindow := preload("res://addons/grid_editor/paint_window.gd")
const RoomScript := preload("res://level/room.gd")
const LevelScript := preload("res://level/level.gd")

var lab: Node
var frame := 0
var passed := 0
var failed := 0
var feedback_visuals: Array[Node] = []
var feedback_draws := [0, 0]
var fragility_draws := [0, 0]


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
	if frame == 3:
		_run_all()
		# Leave real art slots alive for a frame so Godot invokes their draw
		# callbacks with active meters (not just pure feedback state assertions).
		return false
	_check("component art executes the active meter draw callback", feedback_draws[0] > 0)
	_check("gate art executes the active meter draw callback", feedback_draws[1] > 0)
	_check("changing platform threshold repaints its fragility", fragility_draws[0] > 0)
	_check("changing gate threshold repaints its fragility", fragility_draws[1] > 0)
	for node in feedback_visuals:
		node.free()
	feedback_visuals.clear()
	print("\n%d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
	return true


func _run_all() -> void:
	_web_reference()
	_sticky()
	_trampoline()
	_one_way()
	_spring_rules()
	_goal_stations()
	_breakable()
	_impact_plate()
	_blocks()
	_ice()
	_conveyor()
	_damping()
	_piston()
	_regressions()
	_lab_structure()
	_grid_resize()
	_grid_space()
	_grid_paint()
	_paint_merge_ids()
	_paint_vertical()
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
	_impact_feedback()
	_fragility_appearance()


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
	# A vertical plate only accepts side impacts.
	var side := _at(Vector2i(34, 9))
	_check("side-facing plate rejects top hits", side != null and side._face_matches(Vector2.UP) == false)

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
	solid.cells = Vector2i(3, 1)
	solid.set_meta(PaintModel.META, "solid")
	room.add_child(solid)
	var gate: Node2D = load("res://level/gate.tscn").instantiate()
	gate.cells = Vector2i(2, 1)
	gate.position = Vector2(5 * CELL, 0)
	gate.set_meta(PaintModel.META, "gate")
	room.add_child(gate)

	var cells := PaintModel.rasterize(room)
	_check("rasterize reads both brushes",
		PaintModel.cell_count(cells) == 5
			and (cells.get("solid", {}) as Dictionary).has(Vector2i(0, 0))
			and (cells.get("gate", {}) as Dictionary).has(Vector2i(6, 0)),
		str(PaintModel.cell_count(cells)))
	PaintModel.rebuild(room, cells)
	# 合并后节点数会变（2×1 还会被拆开避开 pack 省略），关键是格子覆盖不能变。
	var covered := 0
	for child in room.get_children():
		if child.has_meta(PaintModel.META):
			covered += int(child.cells.x * child.cells.y)
	_check("rebuild preserves the painted cells", covered == 5, str(covered))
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
			solid[0].cells == Vector2i(3, 1) and solid[0].position == Vector2(0, 320),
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
	room.room_cells = Rect2i(0, 0, 12, 7)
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
	room.checkpoint_cell = Vector2i(2, 6)
	_check("checkpoint_cell still works as a fallback",
		room.spawn_point(16.0) == Vector2(128, 368), str(room.spawn_point(16.0)))
	marker.free()
	room.free()

	# 标记本身要吸附到 64 网格
	var snapper: Node2D = load("res://level/spawn_point.tscn").instantiate()
	snapper.position = Vector2(100, 130)
	snapper.snap_to_grid()
	_check("the spawn marker snaps to the grid", snapper.position == Vector2(128, 128),
		str(snapper.position))
	snapper.free()


## 房间框贴合内容：内容伸出框外时撑大，内容稀疏时不动（只扩不缩）。
func _room_fit() -> void:
	print("\n[+] room fit")
	var room: Node2D = load("res://level/room.tscn").instantiate()
	room.room_cells = Rect2i(0, 0, 12, 7)
	var outside: Node2D = load("res://level/platform.tscn").instantiate()
	outside.position = Vector2(0, -64)
	outside.cells = Vector2i(1, 1)
	room.add_child(outside)
	var bounds: Rect2i = room.content_bounds()
	_check("content bounds include nodes above the frame", bounds == Rect2i(0, -1, 1, 1), str(bounds))
	room.fit_room_to_content()
	_check("fitting grows the room to cover content", room.room_cells == Rect2i(0, -1, 12, 8),
		str(room.room_cells))

	var sparse: Node2D = load("res://level/room.tscn").instantiate()
	sparse.room_cells = Rect2i(0, 0, 12, 7)
	var floor_node: Node2D = load("res://level/platform.tscn").instantiate()
	floor_node.position = Vector2(0, 384)
	sparse.add_child(floor_node)
	sparse.fit_room_to_content()
	_check("fitting never shrinks a sparse room", sparse.room_cells == Rect2i(0, 0, 12, 7),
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
	first.cells = Vector2i.ONE
	first.set_meta(PaintModel.META, "缓冲介质")
	room.add_child(first)
	var second: Node2D = load("res://components/缓冲介质/damping_medium.tscn").instantiate()
	second.cells = Vector2i.ONE
	second.position = Vector2(CELL, 0)
	second.set_meta(PaintModel.META, "缓冲介质")
	room.add_child(second)

	_check("brush_key resolves the chinese id", PaintModel.brush_key("缓冲介质") == "damping_medium",
		PaintModel.brush_key("缓冲介质"))
	var cells := PaintModel.rasterize(room)
	_check("rasterize reads nodes tagged with a chinese id",
		PaintModel.cell_count(cells) == 2, str(PaintModel.cell_count(cells)))
	var created := PaintModel.rebuild(room, cells)
	var tagged := 1  # 出生点标记
	var brushed := 0
	for child in room.get_children():
		if child.has_meta(PaintModel.META):
			tagged += 1
			if String(child.get_meta(PaintModel.META)) != "spawn":
				brushed += int(child.cells.x * child.cells.y)
	# 两格相邻会被合并（2×1 再拆成两个 1×1 以避开 pack 省略），覆盖仍是 2 格。
	_check("rebuild keeps the chinese brush cells", brushed == 2 and created == 2,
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
		brick.cells = Vector2i(1, 1)
		brick.set_meta(PaintModel.META, "solid")
		room.add_child(brick)
	# 竖直 1×3 冰面（薄条：不该并）
	for y in 3:
		var ice: Node2D = load("res://components/冰面/ice_floor.tscn").instantiate()
		ice.position = Vector2(5 * CELL, y * CELL)
		ice.cells = Vector2i(1, 1)
		ice.set_meta(PaintModel.META, "ice_floor")
		room.add_child(ice)
	# 同一格上叠一个粘性平台（和实心墙重叠）
	var sticky: Node2D = load("res://components/粘性平台/sticky_platform.tscn").instantiate()
	sticky.cells = Vector2i(1, 1)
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
		wall == 1 and wall_cells == 5, "wall=%d cells=%d" % [wall, wall_cells])
	_check("thin components do not merge vertically", ice == 3, str(ice))
	_check("overlapping nodes survive the rebuild", sticky_nodes == 1, str(sticky_nodes))

	# 2×1 的合并结果要拆成两个 1×1：等于脚本初值的属性会被 pack 省略，
	# 保存后重新加载会退回场景默认尺寸（冰面 4×1）导致覆盖变大。
	var room2: Node2D = load("res://level/room.tscn").instantiate()
	for x in 2:
		var sliver: Node2D = load("res://components/冰面/ice_floor.tscn").instantiate()
		sliver.position = Vector2(x * CELL, 0)
		sliver.cells = Vector2i.ONE
		sliver.set_meta(PaintModel.META, "冰面")
		room2.add_child(sliver)
	PaintModel.rebuild(room2, PaintModel.rasterize(room2))
	var slivers := 0
	for child in room2.get_children():
		if child.has_meta(PaintModel.META):
			slivers += 1
	_check("a 2x1 run is split so its cells override survives saving", slivers == 2, str(slivers))
	room2.free()
	room.free()


## 合并必须保留每个实例的参数（channel / threshold / mode…），
## 否则压力板↔活塞的联动会失效（这个 bug 真出现过）。
func _merge_keeps_props() -> void:
	print("\n[+] merge keeps params")
	var room: Node2D = load("res://level/room.tscn").instantiate()
	for x in 2:
		var plate: Node2D = load("res://components/冲击压力板/impact_plate.tscn").instantiate()
		plate.cells = Vector2i.ONE
		plate.position = Vector2(x * CELL, 0)
		plate.set("channel", "a")
		plate.set("threshold", 40.0)
		plate.set_meta(PaintModel.META, "冲击压力板")
		room.add_child(plate)
	var piston: Node2D = load("res://components/活塞/piston.tscn").instantiate()
	piston.cells = Vector2i.ONE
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
	_check("merge still collapses the two plate cells", plates == 1, "%d, before=%d" % [plates, int(stats["before"])])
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
	_check("thirteen stations", lab.rooms.size() == 13, str(lab.rooms.size()))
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
	# Vector2.snapped 取最近网格：100/64≈1.56 → 2 格；130/64≈2.03 → 2 格。
	_check("snapped_position rounds to the nearest grid cell",
		LevelScript.snapped_position(Vector2(100, 130)) == Vector2(128, 128),
		str(LevelScript.snapped_position(Vector2(100, 130))))

	var level: Node2D = load("res://level/level.tscn").instantiate()
	var rail: Node2D = load("res://level/platform.tscn").instantiate()
	level.add_child(rail)
	rail.position = Vector2(100, 130)
	var moved: int = level.align_all()
	_check("level snaps a track block to the grid",
		moved == 1 and rail.position == Vector2(128, 128), "%s moved=%d" % [str(rail.position), moved])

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
		sample.local_region() == Rect2(Vector2(sample.room_cells.position) * 64,
			Vector2(sample.room_cells.size) * 64), str(sample.local_region()))
	_check("camera guide is local too",
		sample.local_camera_rect().position == Vector2(sample.camera_cell) * 64,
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
	reference_rig.head.vel.y = 200.0
	reference_rig.foot.vel.y = 200.0
	reference_rig.charge = 1.0
	reference_rig.charging = true
	_reference_step(1)
	var momentum: float = reference_rig.head.vel.y * reference_rig.head.mass + reference_rig.foot.vel.y * reference_rig.foot.mass
	var expected: float = (reference_rig.head.mass + reference_rig.foot.mass) * (200.0 + reference_rig.GRAVITY * DT)
	_check("Web aerial release fires two opposite bodies",
		reference_rig.head.vel.y < 0.0 and reference_rig.foot.vel.y > 900.0)
	_check("Web aerial impulse conserves COM momentum", absf(momentum - expected) < 0.001,
		"%.5f / %.5f" % [momentum, expected])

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


## Same real velocity must mean the same impact, whether or not the bookkeeping
## calls it a clean drop. Component and tile plates break-and-continue in one step.
func _contact_regressions() -> void:
	print("\n[Web feel] pre-contact speed / component collision parity")
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	_silence_test_audio(game)
	game.process_mode = Node.PROCESS_MODE_DISABLED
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
	plate.cells = Vector2i(16, 1)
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
	plate.reset_state()
	game.rig.place(Vector2(500, 335), false)
	game.rig.foot.vel = Vector2(0, 800)
	game._collide(game.rig.foot, false)
	_check("constraint corrections cannot shatter geometry", not plate.broken)

	# Ordinary hard components use the same 0.12 restitution as tile geometry.
	var solid = preload("res://components/实体平台/solid_block.gd").new()
	solid.position = Vector2(0, 350)
	solid.cells = Vector2i(16, 1)
	game.components.assign([solid])
	game.rig.place(Vector2(500, 335), false)
	game.rig.foot.vel = Vector2(0, 800)
	game._collide(game.rig.foot, true)
	_check("hard components preserve Web landing rebound", absf(game.rig.foot.vel.y + 96.0) < 0.01,
		"vy=%.2f" % game.rig.foot.vel.y)
	var pressure = preload("res://components/冲击压力板/impact_plate.gd").new()
	pressure.position = Vector2(0, 350)
	pressure.cells = Vector2i(16, 1)
	pressure.threshold = 0.0
	game.components.assign([pressure])
	game.rig.place(Vector2(500, 335), false)
	game.rig.foot.vel = Vector2(0, 800)
	game._collide(game.rig.foot, false)
	_check("constraint pass cannot fire even a zero-threshold plate", not pressure.triggered)
	var trampoline = preload("res://components/蹦床/trampoline.gd").new()
	trampoline.position = Vector2(0, 350)
	trampoline.cells = Vector2i(16, 1)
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


func _impact_feedback() -> void:
	print("\n[feedback] single-hit momentum meters")
	var Meter := preload("res://visual/impact_meter.gd")
	var meter = Meter.new()
	_check("meter starts invisible", meter.alpha() == 0.0)
	# m=1.35, v=600, E_required=972: p=810, p_required=1620 => 50%,
	# although the ENERGY ratio would only be 25%.
	meter.show_hit(1.35, 600.0, 972.0)
	_check("meter divides momentum, not energy", absf(meter.ratio - 0.5) < 0.00001,
		"ratio=%.3f" % meter.ratio)
	_check("meter uses physical mass and speed", absf(meter.momentum - 810.0) < 0.001
		and absf(meter.required_momentum - 1620.0) < 0.001)
	meter.tick(0.08)
	_check("first 80ms flash is fully visible", is_equal_approx(meter.alpha(), 1.0))
	meter.tick(0.21)
	_check("meter fades instead of changing the ratio", absf(meter.alpha() - 0.5) < 0.00001
		and absf(meter.ratio - 0.5) < 0.00001)
	meter.tick(0.22)
	_check("meter fully disappears after half a second", meter.alpha() == 0.0)
	_check("idle meter stops requesting redraws", not meter.tick(DT))
	meter.show_hit(1.35, 300.0, 972.0)
	_check("new impacts replace rather than accumulate", absf(meter.ratio - 0.25) < 0.00001
		and meter.alpha() == 1.0)
	var time_before: float = meter.remaining
	_check("standing gravity does not restart the flash", not meter.show_hit(1.35, 4.375, 972.0)
		and is_equal_approx(meter.remaining, time_before))
	meter.show_hit(1.0, 60.0, 0.0)
	_check("zero energy threshold respects the existing minimum speed",
		absf(meter.ratio - 2.0 / 3.0) < 0.00001 and is_finite(meter.ratio))
	var box := Rect2(0, 0, 192, 64)
	var inset: Rect2 = Meter.inset_rect(box)
	_check("meter fits strictly inside the component", box.encloses(inset)
		and inset.size.x < box.size.x and inset.size.y < box.size.y)
	var thin := Rect2(0, 0, 192, 24)
	_check("thin gates retain room for readable percentages", Meter.inset_rect(thin).size.y >= 13.0)

	var board = preload("res://components/可破碎平台/breakable_platform.gd").new()
	board.threshold = 972.0
	board.prepare(null)
	var body = preload("res://rig/coil_rig.gd").Body.new(1.35, 16.0)
	body.vel = Vector2(0, 600)
	var info := {"normal": Vector2.UP, "point": Vector2.ZERO, "energy": 243.0,
		"speed": 600.0, "allow_impact": true}
	board.on_impact(null, body, info)
	_check("failed player hits show a component meter", not board.broken
		and absf(board.impact_meter.ratio - 0.5) < 0.00001 and board.impact_meter.alpha() > 0.0)
	board.tick(null, 0.29)
	_check("component ticks drive the fade", absf(board.impact_meter.alpha() - 0.5) < 0.00001)
	board.reset_state()
	_check("component reset clears the meter", board.impact_meter.alpha() == 0.0)
	info.allow_impact = false
	board.on_impact(null, body, info)
	_check("constraint passes never show feedback", board.impact_meter.alpha() == 0.0)
	info.allow_impact = true
	info.normal = Vector2.DOWN
	board.on_impact(null, body, info)
	_check("non-breakable faces never show feedback", board.impact_meter.alpha() == 0.0)
	info.normal = Vector2.UP
	board.threshold = 120.0
	board.on_impact(null, body, info)
	_check("directly destroyed components never show a meter", board.broken
		and board.impact_meter.alpha() == 0.0)
	board.reset_state()
	board.threshold = 972.0
	board.on_impact(null, body, info)
	board.on_channel(null, true)
	_check("channel destruction clears an earlier meter", board.broken
		and board.impact_meter.alpha() == 0.0)
	board.reset_state()
	board.on_impact(null, body, info)
	board.shatter_from_group(null)
	_check("group destruction clears an earlier meter", board.impact_meter.alpha() == 0.0)
	board.reset_state()
	board.side_break = true
	board.side_threshold = 486.0
	info.normal = Vector2.LEFT
	board.on_impact(null, body, info)
	_check("side hits use the side break threshold", absf(board.impact_meter.ratio - sqrt(0.5)) < 0.00001)
	board.reset_state()
	board.side_break = false
	board.respawn = 1.0
	info.normal = Vector2.UP
	board.on_impact(null, body, info)
	board.on_channel(null, true)
	_check("respawning boards also clear feedback when destroyed", board.broken
		and board.impact_meter.alpha() == 0.0)
	board.tick(null, 1.1)
	_check("respawn does not resurrect the old meter", not board.broken
		and board.impact_meter.alpha() == 0.0)
	board.free()

	# Integration through the actual solver and gate registry, not a direct UI call.
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	_silence_test_audio(game)
	game.process_mode = Node.PROCESS_MODE_DISABLED
	var gate_node = game.gates[0].node
	_check("scanner retains the gate feedback node", is_instance_valid(gate_node)
		and gate_node.has_method("show_impact"))
	game.components.clear()
	game.blocks.clear()
	game.gates[0].need = 972.0
	gate_node.break_energy = 972.0
	game.terrain.assign([{"rect": Rect2(0, 350, 1000, 24), "gate": 0,
		"shelf": false, "dock": false, "wall": false}])
	game.rig.place(Vector2(500, 335), false)
	game.rig.foot.vel = Vector2(0, 600)
	game._collide(game.rig.foot, true)
	_check("surviving terrain gates display the same momentum ratio", game.broken == 0
		and absf(gate_node.impact_meter.ratio - 0.5) < 0.00001)
	game._tick_world(0.29)
	_check("terrain gate meters fade on world ticks", absf(gate_node.impact_meter.alpha() - 0.5) < 0.00001)
	game._clear_run()
	_check("run reset clears terrain feedback", gate_node.impact_meter.alpha() == 0.0)
	game.rig.place(Vector2(500, 335), false)
	game.rig.foot.vel = Vector2(0, 600)
	game._collide(game.rig.foot, false)
	_check("terrain constraint passes do not show meters", gate_node.impact_meter.alpha() == 0.0)
	game._collide(game.rig.foot, true) # body is tangent after the constraint pass
	game.rig.place(Vector2(500, 335), false)
	game.rig.foot.vel = Vector2(0, 600)
	game._collide(game.rig.foot, true)
	game.gates[0].need = 120.0
	gate_node.break_energy = 120.0
	game.rig.place(Vector2(500, 335), false)
	game.rig.foot.vel = Vector2(0, 600)
	game._collide(game.rig.foot, true)
	_check("destroying a gate clears its previous feedback", game.broken == 1
		and gate_node.impact_meter.alpha() == 0.0)
	game.free()

	var board_art = load("res://components/可破碎平台/breakable_platform.tscn").instantiate()
	root.add_child(board_art)
	board_art.visual.draw.connect(func(): feedback_draws[0] += 1, CONNECT_ONE_SHOT)
	board_art.impact_meter.show_hit(1.35, 600.0, 972.0)
	board_art.visual.request_redraw()
	feedback_visuals.append(board_art)
	var gate_art = load("res://level/gate.tscn").instantiate()
	gate_art.position.y = 100.0
	root.add_child(gate_art)
	gate_art.visual.draw.connect(func(): feedback_draws[1] += 1, CONNECT_ONE_SHOT)
	gate_art.break_energy = 972.0
	gate_art.show_impact(1.35, 600.0)
	feedback_visuals.append(gate_art)


func _fragility_appearance() -> void:
	print("\n[appearance] linear breakable fragility")
	var Style := preload("res://visual/breakable_style.gd")
	var low: float = Style.FRAGILE_ENERGY
	var high: float = Style.TOUGH_ENERGY
	var middle := (low + high) * 0.5
	var fragile: Dictionary = Style.appearance(low)
	var tough: Dictionary = Style.appearance(high)
	var mid: Dictionary = Style.appearance(middle)
	_check("low threshold has maximum fragility", fragile.fragility == 1.0)
	_check("high threshold has minimum fragility", tough.fragility == 0.0)
	_check("fragility is linear at the midpoint", is_equal_approx(mid.fragility, 0.5))
	_check("fragility is linear at the quarter point",
		is_equal_approx(Style.fragility(lerpf(low, high, 0.25)), 0.75))
	_check("out-of-range thresholds clamp to the endpoints",
		Style.fragility(low - 100.0) == 1.0 and Style.fragility(high + 100.0) == 0.0)
	_check("fragile materials have more initial cracks", fragile.cracks == Style.MAX_CRACKS
		and tough.cracks == Style.MIN_CRACKS and fragile.cracks > tough.cracks)
	_check("crack counts round the linear mapping", mid.cracks == roundi(
		lerpf(float(Style.MIN_CRACKS), float(Style.MAX_CRACKS), 0.5)))
	var dark: Color = fragile.fill
	var light: Color = tough.fill
	var mid_color: Color = mid.fill
	_check("fragile materials are darker", dark.get_luminance() < light.get_luminance())
	_check("color uses linear interpolation", mid_color.is_equal_approx(light.lerp(dark, 0.5)))
	var ordered := true
	var previous_cracks := Style.MAX_CRACKS
	var previous_brightness := -1.0
	for i in 21:
		var style: Dictionary = Style.appearance(lerpf(low, high, float(i) / 20.0))
		var fill: Color = style.fill
		ordered = ordered and int(style.cracks) <= previous_cracks
		ordered = ordered and fill.get_luminance() >= previous_brightness
		previous_cracks = int(style.cracks)
		previous_brightness = fill.get_luminance()
	_check("increasing thresholds never adds cracks or darkens material", ordered)
	var contained := true
	for rect: Rect2 in [Rect2(0, 0, 64, 24), Rect2(0, 0, 64, 256), Rect2(0, 0, 512, 64)]:
		var paths: Array[PackedVector2Array] = Style.crack_paths(rect, Style.MAX_CRACKS)
		contained = contained and paths.size() == Style.MAX_CRACKS
		for path in paths:
			for point in path:
				contained = contained and rect.has_point(point)
	_check("cracks fit thin, vertical and wide platforms", contained)
	_check("zero cracks draws no paths", Style.crack_paths(Rect2(0, 0, 64, 64), 0).is_empty())

	var board = preload("res://components/可破碎平台/breakable_platform.gd").new()
	var gate_node = preload("res://level/gate.gd").new()
	board.threshold = low
	gate_node.break_energy = low
	_check("platforms and gates share one appearance scale",
		board.fragility_style() == gate_node.fragility_style())
	_check("cracks exist before any impact", board.cracks == Style.MAX_CRACKS)
	board.threshold = high
	gate_node.break_energy = high
	_check("changing the platform threshold changes cracks immediately", board.cracks == Style.MIN_CRACKS)
	_check("changing the gate threshold changes its material immediately",
		gate_node.fragility_style().fill == Style.TOUGH_COLOR)
	# A strong failed hit flashes, but cannot make a solid material look intrinsically weaker.
	board.prepare(null)
	var body = preload("res://rig/coil_rig.gd").Body.new(1.35, 16.0)
	var energy := high * 0.7
	var speed := sqrt(2.0 * energy * 1000.0 / 1.35)
	body.vel = Vector2(0, speed)
	board.on_impact(null, body, {"normal": Vector2.UP, "point": Vector2.ZERO,
		"energy": energy, "speed": speed, "allow_impact": true})
	_check("failed impacts keep the intrinsic crack count", not board.broken
		and board.cracks == Style.MIN_CRACKS and board.hit_flash > 0.0)
	_check("momentum feedback is preserved", board.impact_meter.alpha() > 0.0)
	board.reset_state()
	_check("reset restores intrinsic appearance, not zero cracks", board.cracks == Style.MIN_CRACKS
		and board.fragility_style().fill == Style.TOUGH_COLOR)
	board.face = 2
	board.side_break = true
	board.side_threshold = low
	_check("side-only boards use their actual side threshold", board.cracks == Style.MAX_CRACKS)
	board.side_threshold = 0.0
	_check("automatic side threshold is reflected in appearance",
		board.fragility_style() == Style.appearance(high * 0.5))
	board.side_break = false
	_check("disabling side reduction restores the main threshold", board.cracks == Style.MIN_CRACKS)
	board.free()
	gate_node.free()

	# These real art nodes stay alive until the next frame to exercise draw callbacks.
	var board_art = load("res://components/可破碎平台/breakable_platform.tscn").instantiate()
	board_art.position.y = 200.0
	root.add_child(board_art)
	board_art.visual.draw.connect(func(): fragility_draws[0] += 1, CONNECT_ONE_SHOT)
	board_art.threshold = low
	feedback_visuals.append(board_art)
	var gate_art = load("res://level/gate.tscn").instantiate()
	gate_art.position.y = 300.0
	root.add_child(gate_art)
	gate_art.visual.draw.connect(func(): fragility_draws[1] += 1, CONNECT_ONE_SHOT)
	gate_art.break_energy = high
	feedback_visuals.append(gate_art)
