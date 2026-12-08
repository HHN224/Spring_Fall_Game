@tool
extends "res://components/map_component.gd"

## 传送带 / Conveyor
##
## A thin strip that adds a constant velocity to whatever rests on it, for the
## bodies and for pushable blocks. The rig's traction step drives the foot
## towards (steer × walk speed + belt speed), so you can fight the belt by
## walking into it, and a crate parked on it rides along.

@export_enum("Left", "Right", "Up", "Down") var direction := 1:
	set(value):
		direction = value
		_redraw()
@export var speed := 190.0:
	set(value):
		speed = value
		_redraw()
## Reverses instead of stopping when its activation channel fires.
@export var reverse_on_channel := true

const THICKNESS := 16.0

var flipped := false


func travel() -> Vector2:
	var dir := Vector2.RIGHT
	match direction:
		0: dir = Vector2.LEFT
		2: dir = Vector2.UP
		3: dir = Vector2.DOWN
	return dir * speed * (-1.0 if flipped else 1.0)


func grid_rect() -> Rect2:
	return Rect2(stage_position(), Vector2(cells.x * CELL, THICKNESS))



## Flush with the tile grid, so a body resting on it is exactly tangent.
func contact_skin() -> float:
	return 1.0


func surface() -> Dictionary:
	return {"name": "conveyor", "carried": travel(), "friction": 0.6}


func on_channel(_g: Node, on: bool) -> void:
	if reverse_on_channel:
		flipped = on


func reset_state() -> void:
	super.reset_state()
	flipped = false


func paint_visual() -> void:
	visual.set_fill(Color("2f4a58").lerp(MINT, 0.25))
