extends Node2D

const INK := Color("0a111b")
const STEEL := Color("263f4d")
const EDGE := Color("446475")
const PALE := Color("d9f7ed")
const MINT := Color("7ef2ce")
const AMBER := Color("ffb476")

var game: Node2D
var stone: Array[Vector3] = []


func _init(source: Node2D) -> void:
	game = source
	var random := RandomNumberGenerator.new()
	random.seed = 4312
	for i in 280:
		stone.append(Vector3(random.randf_range(59, 736), random.randf_range(45, 1940),
			random.randf_range(0.8, 3.2)))


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, game.VIEW_SIZE), INK)
	var tremor: Vector2 = Vector2(sin(game.shake * 7.0), cos(game.shake * 5.8)) * game.shake * 0.52
	draw_set_transform(-game.camera + tremor)
	# One view rect for the whole pass: the shaft draws five rooms and the lab
	# draws thirteen, and everything outside this box is invisible work.
	var view: Rect2 = game.view_rect()
	_draw_shaft(view)
	for solid in game.terrain:
		if not view.intersects(solid.rect):
			continue
		var gate: int = solid.gate
		if gate >= 0:
			if gate >= game.broken:
				_draw_gate(solid.rect, gate)
		else:
			_draw_platform(solid.rect, solid.shelf, solid.wall)
	game.draw_components(self)
	_draw_effects(view)
	_draw_rig(-game.camera + tremor)


func _draw_shaft(view: Rect2) -> void:
	var cell: int = game.CELL
	var top: int = floori(game.camera.y / cell) * cell
	var left: int = floori(game.camera.x / cell) * cell
	var bottom: int = top + int(game.VIEW_SIZE.y) + cell
	var right: int = left + int(game.VIEW_SIZE.x) + cell
	for y in range(top, bottom, cell):
		draw_line(Vector2(left, y), Vector2(right, y), Color("243943"), 1.0)
	for x in range(left, right, cell):
		draw_line(Vector2(x, top), Vector2(x, bottom), Color("223640"), 1.0)
	for fleck in stone:
		if fleck.y > game.camera.y and fleck.y < game.camera.y + game.VIEW_SIZE.y:
			draw_rect(Rect2(fleck.x, fleck.y, fleck.z, 1.0), Color("2e4953") if fleck.z > 2.8 else Color("192c35"))
	for i in game.rooms.size():
		var room = game.rooms[i]
		var at: Vector2 = game.room_camera(i) + Vector2(100, 128)
		if not view.intersects(Rect2(at - Vector2(16, 26), Vector2(210, 40))):
			continue
		draw_rect(Rect2(at - Vector2(12, 22), Vector2(141, 31)), Color("0c1721"))
		draw_rect(Rect2(at - Vector2(12, 22), Vector2(2, 31)), Color("3b6868"))
		draw_string(game.mono, at + Vector2(0, -1), "%02d" % (i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 16, MINT.darkened(0.37))
		draw_string(game.font, at + Vector2(31, 0), room.title, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color("86a6ad"))
	_draw_dock(view)


func _draw_dock(view: Rect2) -> void:
	if not game.dock.has_area():
		return
	if not view.intersects(game.dock.grow(160.0)):
		return
	var base := Vector2(game.dock.get_center().x, game.dock.position.y - 2)
	var lit: bool = game.completed
	var glow := MINT if lit else EDGE
	var outline := PackedVector2Array([base + Vector2(-96, 0), base + Vector2(-96, -88),
		base + Vector2(-68, -116), base + Vector2(68, -116), base + Vector2(96, -88), base + Vector2(96, 0)])
	draw_colored_polygon(outline, Color("112c34"))
	draw_polyline(outline, glow, 2, true)
	draw_line(base + Vector2(-69, -87), base + Vector2(69, -87), glow, 3.0)
	draw_string(game.mono, base + Vector2(-75, -58), "RECOVERY DOCK", HORIZONTAL_ALIGNMENT_CENTER, 150, 15, glow)
	draw_line(base + Vector2(-63, -13), base + Vector2(63, -13), glow, 2.0)


func _draw_platform(rect: Rect2, shelf: bool, wall: bool) -> void:
	if wall:
		draw_rect(rect, Color("172a37"))
		var inner := rect.end.x - 1.0 if rect.position.x < 50 else rect.position.x
		draw_line(Vector2(inner, rect.position.y), Vector2(inner, rect.end.y), EDGE, 2.0)
		var start := floori(game.camera.y / 64.0) * 64
		for y in range(start, start + 610, 64):
			draw_rect(Rect2(rect.position.x + 8, y + 15, 13, 4), EDGE.darkened(0.4))
		return
	if rect.end.y < game.camera.y or rect.position.y > game.camera.y + game.VIEW_SIZE.y:
		return
	draw_rect(Rect2(rect.position + Vector2(0, 6), rect.size), Color("080f17"))
	draw_rect(rect, STEEL if shelf else Color("203643"))
	draw_line(rect.position, Vector2(rect.end.x, rect.position.y), EDGE, 2.0)
	for x in range(int(rect.position.x + 12), int(rect.end.x - 8), 27):
		draw_line(Vector2(x, rect.position.y + 7), Vector2(x - 4, rect.end.y - 3), Color("34505d"), 1.0)
	if shelf:
		draw_rect(Rect2(rect.position + Vector2(4, 2), Vector2(12, 2)), MINT.darkened(0.26))
		draw_rect(Rect2(rect.end - Vector2(16, rect.size.y - 2), Vector2(12, 2)), MINT.darkened(0.26))


func _draw_gate(rect: Rect2, id: int) -> void:
	var flash: bool = game.impact_gate == id and not game.impact_broke and game.impact_time > 1.54
	var light := Color("ffe7bc") if flash else AMBER
	var y := rect.position.y
	draw_rect(Rect2(rect.position - Vector2(0, 3), rect.size + Vector2(0, 8)), Color(1.0, 0.55, 0.27, 0.09))
	draw_rect(rect, Color("694338"))
	draw_line(rect.position, Vector2(rect.end.x, y), light, 2.0)
	draw_line(Vector2(rect.position.x, rect.end.y), rect.end, Color("a3654c"), 2.0)
	for i in [0.20, 0.49, 0.77]:
		var x: float = rect.position.x + rect.size.x * i
		var crack := PackedVector2Array([Vector2(x, y + 1), Vector2(x - 8, y + 8),
			Vector2(x + 1, y + 12), Vector2(x - 6, y + 21)])
		draw_polyline(crack, Color("291e25"), 3.0, true)
		draw_line(crack[1], crack[1] + Vector2(-9, 2), Color("291e25"), 2.0)
	for x in [rect.position.x + 10, rect.end.x - 10]:
		draw_circle(Vector2(x, y + 11), 2.7, light)
	if id > 0 and id == game.broken:
		var timing := Vector2(rect.position.x + 10.0, y - 47.0)
		draw_dashed_line(timing, Vector2(rect.end.x - 10.0, timing.y), Color(light, 0.5), 1.0, 6.0)
	var center := rect.get_center().x
	draw_line(Vector2(center - 9, y + 28), Vector2(center, y + 34), light.darkened(0.2), 1.5, true)
	draw_line(Vector2(center, y + 34), Vector2(center + 9, y + 28), light.darkened(0.2), 1.5, true)


func _draw_effects(view: Rect2) -> void:
	for ring in game.rings:
		if not view.has_point(ring.pos):
			continue
		var points := PackedVector2Array()
		var hue: Color = ring.hue
		hue.a = (1.0 - ring.age) * 0.5
		for i in 25:
			var angle := TAU * float(i) / 24.0
			points.append(ring.pos + Vector2(cos(angle), sin(angle) * 0.28) * ring.radius * ring.age)
		draw_polyline(points, hue, 1.4, true)
	for particle in game.particles:
		if not view.has_point(particle.pos):
			continue
		var hue: Color = particle.hue
		hue.a = minf(particle.life / particle.full * 1.5, 1.0)
		draw_rect(Rect2(particle.pos, Vector2.ONE * particle.size), hue)


func _draw_rig(position_offset: Vector2) -> void:
	var rig = game.rig
	var head: Vector2 = rig.head.pos
	var foot: Vector2 = rig.foot.pos
	if rig.charge > 0.02:
		draw_arc(head, 19.0, -PI / 2, -PI / 2 + TAU * rig.charge, 36, AMBER, 1.6, true)
	var axis := (foot - head).normalized()
	var start := head + axis * 11.0
	var end := foot - axis * 11.0
	var orthogonal := (end - start).normalized().orthogonal()
	var hue := MINT.lerp(AMBER, rig.charge)
	if rig.release_glow > 0.0 and rig.air_release:
		hue = AMBER
	# The coil is being stopped by a solid platform: say so with colour.
	if game.spring_blocked > 0.0:
		var snag: Color = Color("ff6a4a").lerp(Color("ffd0a0"), clampf(game.spring_blocked / 0.12, 0.0, 1.0) * 0.3)
		hue = snag
		draw_circle(game.spring_block_at, 5.0 + 4.0 * game.spring_blocked, Color(1.0, 0.42, 0.29, 0.45))
		draw_arc(game.spring_block_at, 8.0 + 6.0 * game.spring_blocked, 0.0, TAU, 12,
			Color(1.0, 0.55, 0.35, 0.8), 1.6, true)
	# Sticky panels pin one end of the coil: show the glue pad and the tension.
	for body in [rig.head, rig.foot]:
		if not body.is_stuck():
			continue
		var stretch: float = (rig.foot.pos - rig.head.pos).length()
		var tension := clampf(stretch / maxf(body.stick_hold, 1.0), 0.0, 1.0)
		var glue: Color = AMBER.lerp(Color("ff6a4a"), tension)
		draw_circle(body.stuck_point, 7.0 + 3.0 * tension, Color(glue, 0.22))
		draw_arc(body.stuck_point, 9.0 + 4.0 * tension, 0.0, TAU, 20, Color(glue, 0.85), 2.0, true)
	var coil := PackedVector2Array([start])
	for i in range(1, 12):
		var across := 10.5 if i % 2 == 0 else -10.5
		coil.append(start.lerp(end, float(i) / 12.0) + orthogonal * across)
	coil.append(end)
	if rig.foot.vel.y > 350.0:
		var trail := minf(rig.foot.vel.y / 12.0, 84.0)
		for side in [-1.0, 1.0]:
			var at := foot + Vector2(side * 26.0, -3)
			draw_line(at, at - Vector2(rig.foot.vel.x * 0.03, trail), Color(hue, 0.32), 2.0, true)
	draw_polyline(coil, Color("08141d"), 7.0, true)
	draw_polyline(coil, hue, 3.4, true)
	draw_set_transform(head + position_offset, 0.0, Vector2(0.62, 13.0 / 16.0))
	head = Vector2.ZERO
	var shell := PackedVector2Array([head + Vector2(-22, -7), head + Vector2(-13, -16),
		head + Vector2(14, -16), head + Vector2(22, -8), head + Vector2(22, 8),
		head + Vector2(14, 16), head + Vector2(-15, 16), head + Vector2(-22, 10)])
	draw_colored_polygon(shell, PALE)
	draw_polyline(shell, Color("f3fff9"), 1.5, true)
	draw_rect(Rect2(head + Vector2(-16, -8), Vector2(32, 15)), Color("102833"))
	var gaze := Vector2(rig.facing * 3.5, 0)
	for x in [-7, 4]:
		draw_rect(Rect2(head + gaze + Vector2(x, -4), Vector2(3, 7)), MINT)
	draw_rect(Rect2(head + Vector2(-21, 9), Vector2(42, 3)), Color("648e8d"))
	draw_set_transform(foot + position_offset, 0.0, Vector2(0.68, 16.0 / 11.0))
	foot = Vector2.ZERO
	var boot := PackedVector2Array([foot + Vector2(-15, -11), foot + Vector2(15, -11),
		foot + Vector2(23, -5), foot + Vector2(23, 7), foot + Vector2(17, 11),
		foot + Vector2(-17, 11), foot + Vector2(-23, 7), foot + Vector2(-23, -5)])
	draw_colored_polygon(boot, Color("adcac7"))
	draw_rect(Rect2(foot + Vector2(-19, 5), Vector2(38, 4)), Color("263e4a"))
	draw_rect(Rect2(foot + Vector2(-10, -4), Vector2(20, 4)), hue)
