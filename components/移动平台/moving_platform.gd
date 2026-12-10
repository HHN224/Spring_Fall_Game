@tool
extends "res://components/map_component.gd"

const GridMotion := preload("res://components/grid_motion.gd")

@export_enum("Automatic", "Channel") var movement_mode := 0
@export_range(-80, 80) var travel_x := 6
@export_range(-80, 80) var travel_y := 0
@export_range(16.0, 600.0, 1.0) var move_speed := 96.0
@export_range(0.0, 4.0, 0.05) var pause_time := 0.3

var motion := GridMotion.new()


func collision_rect() -> Rect2:
	var rect := grid_rect()
	rect.size.y = 10.0
	return rect


func on_channel(g: Node, on: bool) -> void:
	motion.on_channel(g, channel, on)


func reset_state() -> void:
	super.reset_state()
	motion.reset()
	sync_visual()


func tick(g: Node, dt: float) -> void:
	if not active:
		return
	var travel := Vector2(travel_x, travel_y) * CELL
	var allow_move := func(shift: Vector2) -> bool: return _carry(g, shift)
	position = spawn_position + motion.advance(dt, travel, move_speed, movement_mode == 0,
		pause_time, allow_move)
	super.tick(g, dt)


func _on_top(box: Rect2, deck: Rect2, vertical_speed: float) -> bool:
	return (vertical_speed >= -0.01 and absf(box.end.y - deck.position.y) <= 0.75
		and box.position.x < deck.end.x and box.end.x > deck.position.x)


func _clear(box: Rect2, obstacles: Array) -> bool:
	for obstacle: Rect2 in obstacles:
		if box.grow(-0.005).intersects(obstacle):
			return false
	return true


func _body_box(body) -> Rect2:
	return Rect2(body.pos - Vector2.ONE * body.radius, Vector2.ONE * body.radius * 2.0)


func _carry(g: Node, shift: Vector2) -> bool:
	var deck := collision_rect()
	var next := Rect2(deck.position + shift, deck.size)
	var solids: Array = g.block_solids(self)
	var foot = g.rig.foot
	var head = g.rig.head
	var foot_box := _body_box(foot)
	var head_box := _body_box(head)
	var foot_rides: bool = not foot.is_stuck() and _on_top(foot_box, deck, foot.vel.y)
	var head_rides: bool = not head.is_stuck() and (
		_on_top(head_box, deck, head.vel.y) if g.rig.get("split") == true else foot_rides)
	var riders: Array = []
	for block in g.blocks:
		if not block.active or block.frozen:
			continue
		var box: Rect2 = block.grid_rect()
		if _on_top(box, deck, block.vel.y):
			riders.append(block)
			solids.erase(box)
	if not _clear(next, solids):
		return false
	for block in riders:
		var box: Rect2 = block.grid_rect()
		if not _clear(Rect2(box.position + shift, box.size), solids):
			return false
	if not (_clear(Rect2(foot_box.position + shift, foot_box.size), solids) if foot_rides
			else _clear(next, [foot_box])):
		return false
	if not (_clear(Rect2(head_box.position + shift, head_box.size), solids) if head_rides
			else _clear(next, [head_box])):
		return false
	if foot_rides:
		foot.pos += shift
	if head_rides:
		head.pos += shift
	for block in riders:
		block.position += shift
	return true


func draw_on(canvas: CanvasItem) -> void:
	var deck := local_rect()
	plate(canvas, deck, DEEP, ICE)
	top_edge(canvas, deck, ICE)
