extends Node2D

# Prototype question: can moving one body against the other make deliberate
# takeoffs, landings and downward routes interesting across a short shaft?
const Rig := preload("res://coil_rig.gd")
const ShaftArt := preload("res://shaft_art.gd")
const Hud := preload("res://coil_hud.gd")
const VIEW_SIZE := Vector2(792, 552)
const Room := preload("res://shaft_room.gd")
const CELL := Rig.CELL
const ENERGY_SCALE := 1000.0
const CAMERA_DURATION := 0.23
const CAMERA_MARGIN := 12.0

var rooms: Array[Room] = []
var gates: Array[Dictionary] = []
var checkpoints: Array[Vector2] = []
var camera := Vector2.ZERO
var camera_start := Vector2.ZERO
var camera_time := CAMERA_DURATION
var active_room := 0
var support_row := 0
var free_fall := false
var impact_cells := 0

var rig := Rig.new()
var terrain: Array[Dictionary] = []
var dock := Rect2()
var broken := 0
var completed := false
var paused := false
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
var shaft: Node2D
var hud: Node2D
var sounds: Dictionary = {}
var level_loaded := false


func _ready() -> void:
	font.font_names = PackedStringArray(["Microsoft YaHei", "PingFang SC", "Noto Sans CJK SC", "Arial"])
	mono.font_names = PackedStringArray(["Consolas", "Menlo", "DejaVu Sans Mono"])
	_bind("coil_left", [KEY_A, KEY_LEFT])
	_bind("coil_right", [KEY_D, KEY_RIGHT])
	_bind("coil_charge", [KEY_S, KEY_DOWN])
	_bind("coil_tuck", [KEY_C])
	if not has_node("ShaftMap"):
		_fail_configuration("res://shaft_map.tscn could not be loaded, so the shaft is missing.")
		return
	_build_terrain()
	if rooms.is_empty():
		_fail_configuration("the shaft contains no rooms; every layer needs res://shaft_room.gd.")
		return
	$ShaftMap.hide()
	var frame := Control.new()
	frame.position = Vector2(28, 104)
	frame.size = VIEW_SIZE
	frame.clip_contents = true
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(frame)
	shaft = ShaftArt.new(self)
	frame.add_child(shaft)
	hud = Hud.new(self)
	add_child(hud)
	rng.randomize()
	_build_audio()
	_reset(true)
	level_loaded = true


## Reported instead of a wall of null-reference errors when the level is absent.
## In practice this only happens before the project has been imported once,
## because shaft_map.tscn then cannot resolve res://shaft_tiles.png.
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


func _build_terrain() -> void:
	for layer: TileMapLayer in $ShaftMap.get_children():
		var gate := -1
		var origin := layer.position.snapped(Vector2(CELL, CELL))
		if layer is Room:
			rooms.append(layer)
			checkpoints.append(origin + Vector2(layer.checkpoint_cell * CELL) - Vector2(0, rig.foot.radius))
			if layer.get_used_cells_by_id(0, Vector2i(2, 0)).size() > 0:
				gate = gates.size()
				gates.append({"need": layer.break_energy, "name": layer.title,
					"tip": layer.hint.split("\n", false), "y": INF, "room": rooms.size() - 1})
		for tile in 4:
			var cells: Dictionary = {}
			for cell in layer.get_used_cells_by_id(0, Vector2i(tile, 0)):
				cells[cell] = true
			for cell: Vector2i in cells.keys():
				if not cells.has(cell):
					continue
				var width := 1
				while cells.has(cell + Vector2i(width, 0)):
					width += 1
				var height := 1
				if tile == 0:
					while _has_tile_row(cells, cell + Vector2i(0, height), width):
						height += 1
				for row in height:
					for col in width:
						cells.erase(cell + Vector2i(col, row))
				var rect := Rect2(origin + Vector2(cell * CELL), Vector2(width * CELL, height * CELL))
				if tile == 1 or tile == 2:
					rect.size.y = 24
				terrain.append({"rect": rect, "gate": gate if tile == 2 else -1,
					"shelf": tile == 1, "dock": tile == 3, "wall": layer.name == &"Walls" and height > 1})
				if tile == 2:
					gates[gate].y = minf(gates[gate].y, rect.position.y)
				elif tile == 3:
					dock = rect if not dock.has_area() else dock.merge(rect)


func _has_tile_row(cells: Dictionary, start: Vector2i, width: int) -> bool:
	for col in width:
		if not cells.has(start + Vector2i(col, 0)):
			return false
	return true


func room_camera(id: int) -> Vector2:
	var room := rooms[id]
	return room.position.snapped(Vector2(CELL, CELL)) + Vector2(room.camera_cell * CELL)


func _room_region(id: int) -> Rect2:
	var room := rooms[id]
	var bounds := room.room_cells
	return Rect2(room.position.snapped(Vector2(CELL, CELL)) + Vector2(bounds.position * CELL),
		Vector2(bounds.size * CELL))


func _room_at(at: Vector2, fallback: int) -> int:
	for i in rooms.size():
		if _room_region(i).has_point(at):
			return i
	return fallback


func _tick_camera(dt: float) -> void:
	var region := _room_region(active_room)
	if not region.grow(CAMERA_MARGIN).has_point(rig.foot.pos):
		var next := _room_at(rig.foot.pos, active_room)
		if next != active_room:
			active_room = next
			camera_start = camera
			camera_time = 0.0
	camera_time = minf(camera_time + dt, CAMERA_DURATION)
	var blend := smoothstep(0.0, CAMERA_DURATION, camera_time)
	camera = camera_start.lerp(room_camera(active_room), blend)


func free_fall_energy(mass: float, cells: int) -> float:
	return mass * Rig.GRAVITY * CELL * maxi(cells, 0) / ENERGY_SCALE


func _reset(all_gates: bool) -> void:
	if all_gates:
		broken = 0
		completed = false
		elapsed = 0.0
	var checkpoint_room: int = gates[broken].room if broken < gates.size() else rooms.size() - 1
	if all_gates:
		checkpoint_room = 0
	var checkpoint := checkpoints[checkpoint_room]
	rig.place(checkpoint, false)
	support_row = roundi((checkpoint.y + rig.foot.radius) / CELL)
	free_fall = true
	impact_cells = 0
	particles.clear()
	rings.clear()
	shake = 0.0
	impact_time = 0.0
	impact_score = 0.0
	impact_gate = -1
	active_room = _room_at(checkpoint, 0)
	camera = room_camera(active_room)
	camera_start = camera
	camera_time = CAMERA_DURATION


func _input(event: InputEvent) -> void:
	if not level_loaded:
		return
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var key: Key = event.physical_keycode
	if key == KEY_P:
		_set_paused(not paused)
	elif key == KEY_R:
		_reset(event.shift_pressed)
		_set_paused(false)
	elif key >= KEY_1 and key < KEY_1 + mini(gates.size(), 9):
		broken = key - KEY_1
		completed = false
		elapsed = 0.0
		_reset(false)
		_set_paused(false)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and is_node_ready():
		_set_paused(true)


func _set_paused(value: bool) -> void:
	paused = value
	if paused:
		free_fall = free_fall and not (rig.charging or rig.tucked)
		rig.charging = false
		rig.charge = 0.0
	if hud != null:
		hud.queue_redraw()


func _physics_process(dt: float) -> void:
	if paused or not level_loaded:
		return
	_advance(dt, Input.get_axis("coil_left", "coil_right"),
		Input.is_action_pressed("coil_charge"), Input.is_action_pressed("coil_tuck"))


func _advance(dt: float, steer: float, hold: bool, retract: bool) -> void:
	if not completed:
		elapsed += dt
	var operating_spring := hold or retract or rig.charging or rig.tucked
	if operating_spring:
		free_fall = false
	elif rig.foot.grounded and absf(rig.foot.vel.y) < 1.0:
		free_fall = true
	rig.step(dt, steer, hold, retract, _on_action, _collide)
	_tick_effects(dt)
	_tick_camera(dt)
	shaft.queue_redraw()
	hud.queue_redraw()


func _collide(body: Rig.Body, allow_impact: bool) -> void:
	for solid in terrain:
		var gate: int = solid.gate
		if gate >= 0 and gate < broken:
			continue
		var rect: Rect2 = solid.rect
		var closest := body.pos.clamp(rect.position, rect.end)
		var delta := body.pos - closest
		if delta.length_squared() >= body.radius * body.radius:
			continue
		var distance := delta.length()
		var penetration := body.radius - distance
		var normal := delta.normalized()
		if distance < 0.00001:
			var depths := [body.pos.x - rect.position.x, rect.end.x - body.pos.x,
				body.pos.y - rect.position.y, rect.end.y - body.pos.y]
			var nearest: float = depths.min()
			normal = [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN][depths.find(nearest)]
			penetration = body.radius + nearest
		if allow_impact and normal.y < -0.55 and body.vel.y > 0.0:
			var row := roundi(rect.position.y / CELL)
			var drop := row - support_row if free_fall else 0
			var is_grid_drop := drop > 0 and body == rig.foot
			var energy := 0.5 * body.mass * body.vel.y * body.vel.y / ENERGY_SCALE
			if is_grid_drop:
				energy = free_fall_energy(body.mass, drop)
				body.vel.y = sqrt(2.0 * Rig.GRAVITY * CELL * drop)
			if gate == broken and gate >= 0 and energy >= gates[gate].need:
				_break_gate(gate, closest, energy, drop if is_grid_drop else 0)
				body.vel.y *= 0.83
				free_fall = false
				continue
			if body.vel.y > 150.0:
				_land(closest, body.vel.y, energy, gate, drop if is_grid_drop else 0)
			if body == rig.foot and normal.y < -0.65:
				support_row = row
				if solid.dock and broken == gates.size() and not completed:
					completed = true
					_play("complete", 1.0)
					_burst(closest, Color("7ef2ce"), 26, 290.0)
		body.pos += normal * penetration
		var incoming := body.vel.dot(normal)
		if incoming < 0.0:
			var bounce := 0.12 if allow_impact and incoming < -220.0 else 0.0
			body.vel -= normal * incoming * (1.0 + bounce)
		if normal.y < -0.65:
			body.grounded = true


func _break_gate(gate: int, contact: Vector2, energy: float, cells: int) -> void:
	broken = gate + 1
	impact_score = energy
	impact_cells = cells
	impact_time = 2.0
	impact_gate = gate
	impact_broke = true
	shake = 10.0
	for solid in terrain:
		if solid.gate == gate:
			var rect: Rect2 = solid.rect
			for i in 10:
				var x := lerpf(rect.position.x + 8.0, rect.end.x - 8.0, float(i) / 9.0)
				_burst(Vector2(x, rect.position.y + 7.0), Color("ffad68"), 3, 385.0)
	_ring(contact, Color("ffbf81"), 86.0)
	_play("break", 1.0)


func _land(contact: Vector2, speed: float, energy: float, gate: int, cells: int) -> void:
	if gate >= 0 or cells > 0:
		impact_score = energy
		impact_cells = cells
		impact_time = 1.7
		impact_gate = gate
		impact_broke = false
	var hue := Color("ffad68") if gate >= 0 else Color("85a9bc")
	_burst(contact, hue, 5 if speed < 520.0 else 12, speed * 0.30)
	if speed > 450.0:
		shake = clampf(speed / 185.0, 2.0, 6.0)
		_ring(contact, hue, 52.0)
	_play("land", lerpf(0.55, 1.0, clampf(speed / 820.0, 0.0, 1.0)))


func _on_action(action: String, at: Vector2, amount: float) -> void:
	var hue := Color("7ef2ce") if action == "launch" else Color("ffbf81")
	_burst(at + Vector2(0, 8), hue, 6, 145.0)
	_ring(at, hue, 29.0)
	_play(action, lerpf(0.76, 1.0, amount))


func _burst(at: Vector2, hue: Color, count: int, speed: float) -> void:
	for i in count:
		var direction := Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.1, 0.35))
		var life := rng.randf_range(0.24, 0.68)
		particles.append({"pos": at, "vel": direction * rng.randf_range(speed * 0.4, speed),
			"life": life, "full": life, "size": rng.randf_range(1.8, 5.5), "hue": hue})


func _ring(at: Vector2, hue: Color, radius: float) -> void:
	rings.append({"pos": at, "age": 0.0, "hue": hue, "radius": radius})


func _tick_effects(dt: float) -> void:
	impact_time = maxf(impact_time - dt, 0.0)
	shake = move_toward(shake, 0.0, 50.0 * dt)
	for i in range(particles.size() - 1, -1, -1):
		var particle := particles[i]
		particle.life -= dt
		if particle.life <= 0.0:
			particles.remove_at(i)
		else:
			particle.vel.y += 660.0 * dt
			particle.pos += particle.vel * dt
	for i in range(rings.size() - 1, -1, -1):
		rings[i].age += dt * 3.7
		if rings[i].age >= 1.0:
			rings.remove_at(i)


func _build_audio() -> void:
	_make_sound("launch", 0.16, 190.0, 610.0, 0.1)
	_make_sound("slam", 0.16, 280.0, 80.0, 0.29)
	_make_sound("land", 0.11, 93.0, 48.0, 0.53)
	_make_sound("break", 0.31, 103.0, 54.0, 0.65)
	_make_sound("complete", 0.50, 380.0, 720.0, 0.03)


func _make_sound(key: String, length: float, start: float, end: float, grit: float) -> void:
	const RATE := 22050
	var count := int(length * RATE)
	var data := PackedByteArray()
	data.resize(count * 2)
	var phase := 0.0
	for i in count:
		var t := float(i) / float(count)
		phase += TAU * lerpf(start, end, t) / RATE
		var envelope := minf(float(i) / 80.0, 1.0) * pow(1.0 - t, 2.3)
		var sample := lerpf(sin(phase), rng.randf_range(-1.0, 1.0), grit) * envelope
		data.encode_s16(i * 2, int(sample * 14500.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.data = data
	var audio := AudioStreamPlayer.new()
	audio.stream = stream
	audio.max_polyphony = 2
	add_child(audio)
	sounds[key] = audio


func _play(key: String, strength: float) -> void:
	var audio: AudioStreamPlayer = sounds[key]
	audio.volume_db = linear_to_db(strength * 0.54)
	audio.play()
