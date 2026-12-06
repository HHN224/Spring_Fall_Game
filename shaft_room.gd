@tool
extends TileMapLayer

## Room boundary in map cells. Crossing it changes the fixed camera frame.
@export var room_cells := Rect2i(0, 0, 12, 7):
	set(value):
		room_cells = value
		queue_redraw()
## Top-left corner of the camera frame in map cells.
@export var camera_cell := Vector2i.ZERO:
	set(value):
		camera_cell = value
		queue_redraw()
## A point at floor level, or an air start if no tile lies below it.
@export var checkpoint_cell := Vector2i.ZERO:
	set(value):
		checkpoint_cell = value
		queue_redraw()
@export var title: String
## All orange tiles painted in this room form one breakable board group.
@export_range(0.0, 5000.0, 1.0, "or_greater") var break_energy := 0.0
@export_multiline var hint: String



func _enter_tree() -> void:
	if Engine.is_editor_hint():
		set_notify_local_transform(true)
		_snap_to_grid()


func _notification(what: int) -> void:
	if what == NOTIFICATION_LOCAL_TRANSFORM_CHANGED and Engine.is_editor_hint():
		_snap_to_grid()


func _snap_to_grid() -> void:
	if tile_set == null:
		return
	var snapped_position := position.snapped(Vector2(tile_set.tile_size))
	if not position.is_equal_approx(snapped_position):
		position = snapped_position


func _draw() -> void:
	if not Engine.is_editor_hint() or tile_set == null:
		return
	var cell := Vector2(tile_set.tile_size)
	var bounds := Rect2(Vector2(room_cells.position) * cell, Vector2(room_cells.size) * cell)
	draw_rect(bounds, Color(0.45, 1.0, 0.8, 0.68), false, 1.0)
	var frame := Rect2(Vector2(camera_cell) * cell, Vector2(792, 552))
	draw_rect(frame, Color(0.42, 0.70, 1.0, 0.48), false, 1.0)
	var spawn := Vector2(checkpoint_cell) * cell
	draw_circle(spawn - Vector2(0, 16), 6, Color(0.45, 1.0, 0.8, 0.9))
