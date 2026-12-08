@tool
extends "res://components/map_component.gd"

## 冰面 / Ice
##
## A thin surface (the top 16 px of the cell) that keeps whatever momentum it is
## given: ground traction drops to ~12 % so the foot slides, and the walking
## speed target rises by half. Drop onto it and you keep going; steer and you
## overshoot. Blocks slide too.

@export_range(0.0, 1.0, 0.01) var traction := 0.5
@export_range(0.5, 2.5, 0.01) var speed_scale := 1.5
@export_range(0.0, 1.0, 0.01) var block_friction := 0.05

const THICKNESS := 16.0


## Collision is the top strip, not the whole cell, so ice can be laid on top of
## the floor without lifting the player a cell up.
func grid_rect() -> Rect2:
	return Rect2(stage_position(), Vector2(cells.x * CELL, THICKNESS))



## Flush with the tile grid, so a body resting on it is exactly tangent.
func contact_skin() -> float:
	return 1.0


func surface() -> Dictionary:
	return {"name": "ice", "traction": traction, "brake": 0.06,
		"speed": speed_scale, "friction": block_friction}


func paint_visual() -> void:
	visual.set_fill(Color(ICE, 0.55))
