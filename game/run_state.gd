extends RefCounted

## Run progression: which gate is next, where a restart drops you, and what the
## HUD is allowed to say about the last impact.
##
## The shaft is broken gate by gate, so `broken` is both "how many are down" and
## "the index of the one you are facing" — the level is linear, and collapsing
## those two into one integer is what lets a restart land in the right room.
##
## State lives on the game node; this module only moves it.

const CELL := 64

var game: Node2D


func _init(owner_node: Node2D) -> void:
	game = owner_node


## all_gates = true means "start the whole shaft over" (Shift+R), false means
## "put me back at the room I am working on" (R).
func reset(all_gates: bool) -> void:
	if all_gates:
		game.broken = 0
		game.completed = false
		game.elapsed = 0.0
	var checkpoint_room: int = game.gates[game.broken].room \
		if game.broken < game.gates.size() else game.rooms.size() - 1
	if all_gates:
		checkpoint_room = 0
	clear_run()
	spawn(checkpoint_room)


## Everything transient dies with the run: particles, impact readout, component
## state, block velocities.
func clear_run() -> void:
	game.free_fall = true
	game.impact_cells = 0
	game._fx.clear()
	game.shake = 0.0
	game.impact_time = 0.0
	game.impact_score = 0.0
	game.impact_gate = -1
	game.impact_broke = false
	for gate in game.gates:
		var gate_node: Node = gate.get("node")
		if is_instance_valid(gate_node) and gate_node.has_method("clear_impact"):
			gate_node.clear_impact()
	# 先把碎裂后被清掉的组件放回原位，再统一 reset，重开时木板才会复原。
	game.restore_retired_components()
	for component in game.components:
		component.reset_state()
	game.spring_blocked = 0.0
	for block in game.blocks:
		block.vel = Vector2.ZERO


## Places the rig at a room's checkpoint without touching the gate counter.
func spawn(room: int) -> void:
	var index := clampi(room, 0, game.rooms.size() - 1)
	var checkpoint: Vector2 = game.checkpoints[index]
	if _inside_solid(checkpoint):
		push_warning("重生点 %s 落在实心块里：请在 Room 节点上把 checkpoint_cell "
			% str(checkpoint)
			+ "设成地板那一格（否则玩家会卡住或弹飞）")
	game.rig.place(checkpoint, false)
	game.support_row = roundi((checkpoint.y + game.rig.foot.radius) / CELL)
	game._camera.snap_to(checkpoint, index)


func _inside_solid(at: Vector2) -> bool:
	for solid in game.terrain:
		if solid.rect.has_point(at):
			return true
	return false


func break_gate(gate: int, contact: Vector2, energy: float, cells: int) -> void:
	var gate_node: Node = game.gates[gate].get("node")
	if is_instance_valid(gate_node) and gate_node.has_method("clear_impact"):
		gate_node.clear_impact()
	game.broken = gate + 1
	game.impact_score = energy
	game.impact_cells = cells
	game.impact_time = 2.0
	game.impact_gate = gate
	game.impact_broke = true
	game.shake = 10.0
	for solid in game.terrain:
		if solid.gate == gate:
			var rect: Rect2 = solid.rect
			for i in 10:
				var x := lerpf(rect.position.x + 8.0, rect.end.x - 8.0, float(i) / 9.0)
				game._burst(Vector2(x, rect.position.y + 7.0), Color("ffad68"), 3, 385.0)
	game._ring(contact, Color("ffbf81"), 86.0)
	game._play("break", 1.0)


func land(contact: Vector2, speed: float, energy: float, gate: int, cells: int) -> void:
	if gate >= 0 or cells > 0:
		game.impact_score = energy
		game.impact_cells = cells
		game.impact_time = 1.7
		game.impact_gate = gate
		game.impact_broke = false
	var hue := Color("ffad68") if gate >= 0 else Color("85a9bc")
	game._burst(contact, hue, 5 if speed < 520.0 else 12, speed * 0.30)
	if speed > 450.0:
		game.shake = clampf(speed / 185.0, 2.0, 6.0)
		game._ring(contact, hue, 52.0)
	game._play("land", lerpf(0.55, 1.0, clampf(speed / 820.0, 0.0, 1.0)))


func set_paused(value: bool) -> void:
	game.paused = value
	if game.paused:
		game.free_fall = game.free_fall and not (game.rig.charging or game.rig.tucked)
		game.rig.charging = false
		game.rig.charge = 0.0
	if game.hud != null:
		game.hud.queue_redraw()


## Practice keys: R / Shift+R / 1-5 / P / L.
func handle_key(key: Key, shift: bool) -> void:
	if key == KEY_P:
		set_paused(not game.paused)
	elif key == KEY_R:
		reset(shift)
		set_paused(false)
	elif key == KEY_L:
		game.get_tree().change_scene_to_file("res://lab/lab.tscn")
	elif key >= KEY_1 and key < KEY_1 + mini(game.gates.size(), 9):
		game.broken = key - KEY_1
		game.completed = false
		game.elapsed = 0.0
		reset(false)
		set_paused(false)
