extends Node2D

# Prototype question: can moving one body against the other make deliberate
# takeoffs, landings and downward routes interesting across a short shaft?
const Rig := preload("res://coil_rig.gd")
const ShaftArt := preload("res://shaft_art.gd")
const Hud := preload("res://coil_hud.gd")
const MapComponent := preload("res://components/map_component.gd")
const VIEW_SIZE := Vector2(792, 552)
const Room := preload("res://shaft_room.gd")
const CELL := Rig.CELL
const ENERGY_SCALE := 1000.0
const CAMERA_DURATION := 0.23
const CAMERA_MARGIN := 12.0
const MINT := Color("7ef2ce")
const AMBER := Color("ffb476")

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

## --- map components (jam addition) -----------------------------------------
## Every placeable component under ShaftMap, in scene order.
var components: Array[Node] = []
## The dynamic subset (pushable blocks) that needs its own physics pass.
var blocks: Array[Node] = []
## Show component captions in-game (the lab map turns this on).
var show_component_labels := false
## Seconds left on the "the coil is being stopped by a solid platform" feedback.
var spring_blocked := 0.0
var spring_block_at := Vector2.ZERO
## Goal pads (lab maps only) and how many of them the player has touched down on.
var goals: Array[Node] = []


func _ready() -> void:
	font.font_names = PackedStringArray(["Microsoft YaHei", "PingFang SC", "Noto Sans CJK SC", "Arial"])
	mono.font_names = PackedStringArray(["Consolas", "Menlo", "DejaVu Sans Mono"])
	_bind("coil_left", [KEY_A, KEY_LEFT])
	_bind("coil_right", [KEY_D, KEY_RIGHT])
	_bind("coil_charge", [KEY_S, KEY_DOWN])
	_bind("coil_tuck", [KEY_C])
	rig.spring_block = _spring_block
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
	hud = _make_hud()
	add_child(hud)
	rng.randomize()
	_build_audio()
	_reset(true)
	level_loaded = true


## Overridden by the lab so it can swap in its own station readout.
func _make_hud() -> Node2D:
	return Hud.new(self)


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
	for child in $ShaftMap.get_children():
		if not child is TileMapLayer:
			continue  # a map component or a grouping node, collected below
		var layer: TileMapLayer = child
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
	_collect_components()


## Walks ShaftMap (and an optional "Components" child) and registers every
## node that looks like a map component.
func _collect_components() -> void:
	components.clear()
	blocks.clear()
	goals.clear()
	var stack: Array[Node] = [$ShaftMap]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		for child in node.get_children():
			if child.has_method("grid_rect") and child.has_method("draw_on"):
				components.append(child)
				if child.is_dynamic():
					blocks.append(child)
				if child.has_method("is_goal"):
					goals.append(child)
				child.prepare(self)
			else:
				stack.append(child)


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


## World-space area the camera can see, grown a little so that nothing pops in
## at the edge. Everything that is drawn off-screen is skipped: the lab keeps
## thirteen stations alive at once and drawing all of them every frame cost more
## than the whole physics step.
func view_rect() -> Rect2:
	return Rect2(camera, VIEW_SIZE).grow(CELL * 2.0)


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


## Analytic height estimate for design tools only. The collision solver and HUD
## intentionally do not substitute this for the spring's real velocity.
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
	_clear_run()
	_spawn(checkpoint_room)


func _clear_run() -> void:
	free_fall = true
	impact_cells = 0
	particles.clear()
	rings.clear()
	shake = 0.0
	impact_time = 0.0
	impact_score = 0.0
	impact_gate = -1
	impact_broke = false
	for component in components:
		component.reset_state()
	spring_blocked = 0.0
	for block in blocks:
		block.vel = Vector2.ZERO


## Places the rig at a room's checkpoint without touching the gate counter.
func _spawn(room: int) -> void:
	var index := clampi(room, 0, rooms.size() - 1)
	var checkpoint := checkpoints[index]
	rig.place(checkpoint, false)
	support_row = roundi((checkpoint.y + rig.foot.radius) / CELL)
	active_room = _room_at(checkpoint, index)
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
	elif key == KEY_L:
		get_tree().change_scene_to_file("res://lab/lab.tscn")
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
	_tick_world(dt)
	var operating_spring := hold or retract or rig.charging or rig.tucked
	if operating_spring:
		free_fall = false
	elif rig.foot.grounded and absf(rig.foot.vel.y) < 1.0:
		free_fall = true
	rig.step(dt, steer, hold, retract, _on_action, _collide)
	if not rig.last_release.is_empty():
		_report_release(rig.last_release)
		rig.last_release = {}
	_tick_effects(dt)
	_tick_camera(dt)
	shaft.queue_redraw()
	hud.queue_redraw()


## One pass over everything that moves before the rig integrates: components
## (pistons, plates, belts) and then the dynamic blocks they may be shoving.
func _tick_world(dt: float) -> void:
	for component in components:
		component.tick(self, dt)
	for block in blocks:
		block.tick_block(self, dt)
		if block.landed_speed > 140.0:
			_block_impact(block)
			block.landed_speed = 0.0


func _report_release(release: Dictionary) -> void:
	var at: Vector2 = release.point
	var reason: String = release.reason
	var hue := AMBER if reason == "snap" else MINT
	_burst(at, hue, 6 if reason != "snap" else 10, 150.0)
	_ring(at, hue, 26.0)
	if reason == "snap":
		_play("land", 0.9)


# --- collision --------------------------------------------------------------

func _collide(body: Rig.Body, allow_impact: bool) -> void:
	if allow_impact:
		# Surface modifiers are re-derived from scratch every step; components
		# re-apply theirs when they are touched below.
		body.traction = 1.0
		body.brake = 1.0
		body.speed_scale = 1.0
		body.carried = Vector2.ZERO
		body.surface = ""
		body.drag = 0.0
		body.gravity_scale = 1.0
	# Components run before the tile geometry: a plate that sits flush in the
	# floor row must see the landing speed before the floor tile eats it.
	_collide_components(body, allow_impact)
	_collide_blocks(body, allow_impact)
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
		if allow_impact and normal.y < -0.55 and body.vel.y > 90.0:
			var row := roundi(rect.position.y / CELL)
			# Grid distance is telemetry only. Never replace the real pre-contact
			# velocity: the spring, drag, and recoil have already changed it.
			var drop := maxi(row - support_row, 0) if body == rig.foot else 0
			var energy := 0.5 * body.mass * body.vel.y * body.vel.y / ENERGY_SCALE
			if gate == broken and gate >= 0 and energy >= gates[gate].need:
				_break_gate(gate, closest, energy, drop)
				body.vel.y *= 0.83
				free_fall = false
				continue
			if body.vel.y > 150.0:
				_land(closest, body.vel.y, energy, gate, drop)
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


## Static map components: same circle/rect maths, but the component decides
## whether it accepts the hit and what happens afterwards.
func _collide_components(body: Rig.Body, allow_impact: bool) -> void:
	for component in components:
		if component.is_dynamic() or not component.active or not component.blocks_bodies():
			continue
		var rect: Rect2 = component.collision_rect()
		var info: Dictionary = component.deepest_contact(body.pos, body.radius,
			component.contact_skin())
		if info.is_empty() or not component.accept_hit(body, info):
			continue
		var normal: Vector2 = info.normal
		var incoming: float = body.vel.dot(normal)
		var contact := _contact_energy(body, rect, normal, incoming, allow_impact)
		info["speed"] = contact.speed
		info["energy"] = contact.energy
		info["drop_cells"] = contact.drop
		info["vel_before"] = body.vel
		info["allow_impact"] = allow_impact
		if allow_impact:
			component.on_impact(self, body, info)
			if not component.blocks_bodies():
				# A shattered board is no longer a wall this very step. Keep the
				# impact velocity and position, as in the Web break-and-continue.
				continue
		body.pos += normal * float(info.penetration)
		if incoming < 0.0:
			var bounce := 0.12 if allow_impact and incoming < -220.0 else 0.0
			# Trampolines supply their own outgoing velocity in on_hit().
			if component.has_method("own_bounce") and component.own_bounce():
				bounce = 0.0
			body.vel -= normal * incoming * (1.0 + bounce)
		if normal.y < -0.65:
			body.grounded = true
			if body == rig.foot:
				support_row = roundi(rect.position.y / CELL)
			_apply_surface(body, component)
		component.on_hit(self, body, info)


## Pushable blocks are solid to the rig, but they also take momentum from it and
## carry whoever stands on top.
func _collide_blocks(body: Rig.Body, allow_impact: bool) -> void:
	for block in blocks:
		if not block.active:
			continue
		var rect: Rect2 = block.grid_rect()
		var info: Dictionary = MapComponent.circle_rect(body.pos, body.radius, rect,
			block.contact_skin())
		if info.is_empty():
			continue
		var normal: Vector2 = info.normal
		var incoming: float = body.vel.dot(normal)
		body.pos += normal * float(info.penetration)
		if incoming < 0.0:
			block.push(normal, -incoming, body.mass)
			if absf(normal.x) < 0.5:
				# Vertical contact (landing on it / butting it): stop the body.
				body.vel -= normal * incoming
			# Horizontal contact: keep the walker's speed. The body is pushed
			# out positionally each frame, so it keeps feeding the block while
			# the key is held instead of dying on the first contact.
		if normal.y < -0.65:
			body.grounded = true
			body.carried += block.vel
			body.surface = "block"
			if body == rig.foot:
				support_row = roundi(rect.position.y / CELL)
			if allow_impact and incoming < -240.0:
				_land(info.point, -incoming, 0.5 * body.mass * incoming * incoming / ENERGY_SCALE, -1, 0)


func _contact_energy(body: Rig.Body, rect: Rect2, normal: Vector2, incoming: float,
		allow_impact: bool) -> Dictionary:
	# Positional constraint passes still resolve geometry, but must never fire
	# another impact/launch. In particular they are not an extra source of energy.
	var speed := maxf(-incoming, 0.0) if allow_impact else 0.0
	var energy := 0.5 * body.mass * speed * speed / ENERGY_SCALE
	var drop := 0
	if allow_impact and body == rig.foot and normal.y < -0.55 and body.vel.y > 0.0:
		var row := roundi(rect.position.y / CELL)
		drop = maxi(row - support_row, 0)
	return {"energy": energy, "drop": drop, "speed": speed}


func _apply_surface(body: Rig.Body, component: Node) -> void:
	var data: Dictionary = component.surface()
	if data.is_empty():
		return
	body.traction = float(data.get("traction", 1.0))
	body.brake = float(data.get("brake", 1.0))
	body.speed_scale = float(data.get("speed", 1.0))
	body.carried = data.get("carried", Vector2.ZERO)
	body.surface = String(data.get("name", ""))


## Refuses a body move that would drag the spring through a solid platform.
## The move is only trimmed, never cancelled outright: whatever part of it does
## not drag the coil through the block is kept, so the body slides along the
## platform instead of freezing (freezing read as "the controls died").
func _spring_block(body: Rig.Body, from: Vector2, to: Vector2) -> Vector2:
	var other: Vector2 = rig.head.pos if body == rig.foot else rig.foot.pos
	for component in components:
		if not component.active or component.is_dynamic() or not component.blocks_spring():
			continue
		var hit := false
		var probe: Rect2 = Rect2()
		for piece: Rect2 in component.collision_rects():
			var rect := piece.grow(-3.0)
			if rect.size.x <= 0.0 or rect.size.y <= 0.0:
				continue
			if _segment_rect(to, other, rect) and not _segment_rect(from, other, rect):
				hit = true
				probe = rect
				break
		if not hit:
			continue
		var rect := probe
		spring_blocked = 0.12
		spring_block_at = closest_point_on_segment(other, to, rect)
		var slide_x := Vector2(to.x, from.y)
		if not _segment_rect(slide_x, other, rect):
			to = slide_x
			continue
		var slide_y := Vector2(from.x, to.y)
		if not _segment_rect(slide_y, other, rect):
			to = slide_y
			continue
		to = from
	return to


## Where to draw the "coil is snagging" spark: the point of the body move that
## is closest to the platform that refused it.
func closest_point_on_segment(a: Vector2, b: Vector2, rect: Rect2) -> Vector2:
	var ab := b - a
	var t := clampf((rect.get_center() - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
	return a + ab * t


func _segment_rect(a: Vector2, b: Vector2, rect: Rect2) -> bool:
	var delta := b - a
	var enter := 0.0
	var exit := 1.0
	for axis in 2:
		var origin: float = a[axis]
		var direction: float = delta[axis]
		var low: float = rect.position[axis]
		var high: float = rect.end[axis]
		if absf(direction) < 0.000001:
			if origin < low or origin > high:
				return false
		else:
			var t1 := (low - origin) / direction
			var t2 := (high - origin) / direction
			if t1 > t2:
				var swap := t1
				t1 = t2
				t2 = swap
			enter = maxf(enter, t1)
			exit = minf(exit, t2)
			if enter > exit:
				return false
	return true


# --- components: blocks, channels, effects ----------------------------------

func _block_impact(block: Node) -> void:
	var energy: float = 0.5 * block.mass * block.landed_speed * block.landed_speed / ENERGY_SCALE
	if energy < 20.0:
		return
	var point: Vector2 = block.landed_at
	for component in components:
		if component == block or component.is_dynamic() or not component.active:
			continue
		var rect: Rect2 = Rect2()
		for piece: Rect2 in component.collision_rects():
			if absf(piece.position.y - (block.position.y + block.size().y)) > 6.0:
				continue
			if block.position.x + block.size().x < piece.position.x or block.position.x > piece.end.x:
				continue
			rect = piece
			break
		if not rect.has_area():
			continue
		component.on_block_hit(self, block, {"normal": Vector2.UP, "energy": energy,
			"speed": block.landed_speed, "point": point, "penetration": 0.0,
			"drop_cells": 0, "vel_before": block.vel})
	var hue := Color("85a9bc")
	_burst(point, hue, 6, block.landed_speed * 0.2)
	if block.landed_speed > 420.0:
		_shake_at(4.0)


## Solid rectangles a falling block has to resolve against.
func block_solids(exclude: Node) -> Array:
	var rects: Array = []
	for solid in terrain:
		var gate: int = solid.gate
		if gate >= 0 and gate < broken:
			continue
		rects.append(solid.rect)
	for component in components:
		if component == exclude or component.is_dynamic():
			continue
		if not component.active or not component.blocks_bodies():
			continue
		for piece: Rect2 in component.collision_rects():
			rects.append(piece)
	for block in blocks:
		if block != exclude and block.active:
			rects.append(block.grid_rect())
	return rects


## The surface a block is standing on, used for belt carry and ice friction.
func surface_below(block: Node) -> Dictionary:
	var bottom: float = block.position.y + block.size().y
	for component in components:
		if component == block or component.is_dynamic() or not component.active:
			continue
		for piece: Rect2 in component.collision_rects():
			if absf(piece.position.y - bottom) > 4.0:
				continue
			if block.position.x + block.size().x < piece.position.x or block.position.x > piece.end.x:
				continue
			return component.surface()
	return {}


## Pressure plates announce on their channel; every component sharing the name
## reacts (pistons fire, belts reverse, breakables shatter, membranes open).
func activate(channel: String, on: bool) -> void:
	if channel == "":
		return
	for component in components:
		if component.channel == channel:
			component.on_channel(self, on)


func break_group(group: String) -> void:
	if group == "":
		return
	for component in components:
		if component.get("group") == group and not component.get("broken"):
			component.shatter_from_group(self)


func shatter(rect: Rect2, hue: Color, at: Vector2) -> void:
	var columns := maxi(3, int(rect.size.x / 18.0))
	for i in columns:
		var x := lerpf(rect.position.x + 6.0, rect.end.x - 6.0, float(i) / float(maxi(columns - 1, 1)))
		_burst(Vector2(x, rect.position.y + 6.0), hue, 3, 340.0)
	_burst(at, Color(1.0, 0.85, 0.65), 8, 240.0)
	_ring(at, hue, 46.0)
	_shake_at(5.0)


# --- public effects API used by components ----------------------------------

func burst(at: Vector2, hue: Color, count: int, speed: float) -> void:
	_burst(at, hue, count, speed)


func ring(at: Vector2, hue: Color, radius: float) -> void:
	_ring(at, hue, radius)


func play(key: String, strength: float) -> void:
	if sounds.has(key):
		_play(key, strength)


func shake_by(amount: float) -> void:
	shake = maxf(shake, amount)


func _shake_at(amount: float) -> void:
	shake = maxf(shake, amount)


func goals_in_room(index: int) -> Array:
	var region := _room_region(index)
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
	return key


func draw_components(canvas: CanvasItem) -> void:
	var view := view_rect()
	for component in components:
		# Same view culling as the terrain: a station you cannot see must not
		# cost a single draw call.
		if not view.intersects(component.grid_rect().grow(CELL * 2.0)):
			continue
		component.draw_on(canvas)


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
	spring_blocked = maxf(spring_blocked - dt, 0.0)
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
