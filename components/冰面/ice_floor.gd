@tool
extends "res://components/map_component.gd"

## 冰面 / Ice
##
## A thin surface (the top 16 px of the cell) that keeps whatever momentum it is
## given: ground traction drops to ~12 % so the foot slides, and the walking
## speed target rises by half. Drop onto it and you keep going; steer and you
## overshoot. Blocks slide too.

@export_range(0.0, 1.0, 0.01) var traction := 0.15
@export_range(0.5, 2.5, 0.01) var speed_scale := 1.5
@export_range(0.0, 1.0, 0.01) var block_friction := 0.02

const THICKNESS := 16.0


## Collision is the top strip, not the whole cell, so ice can be laid on top of
## the floor without lifting the player a cell up.
func grid_rect() -> Rect2:
	return Rect2(stage_position(), Vector2(cells.x * CELL, THICKNESS))



## Flush with the tile grid, so a body resting on it is exactly tangent.
func contact_skin() -> float:
	return 1.0


func surface() -> Dictionary:
	return {"name": "ice", "traction": traction, "brake": 0.02,
		"speed": speed_scale, "friction": block_friction}


func paint_visual() -> void:
	visual.set_draw_fn(draw_on)


## 造型：浅蓝条 + 白色高光 + 闪烁冰晶。本地坐标（原点=组件左上角）。
func draw_on(c: CanvasItem) -> void:
	var rect := local_grid_rect()
	c.draw_rect(rect, Color(ICE, 0.20))
	c.draw_rect(rect, Color(ICE, 0.75), false, 1.0)
	c.draw_line(rect.position + Vector2(2, 2), Vector2(rect.end.x - 2, rect.position.y + 2),
		Color(1.0, 1.0, 1.0, 0.55), 1.2)
	# 缓慢闪烁的冰晶，不靠文字也能认出来。
	var step := 46.0
	var x := rect.position.x + 14.0
	while x < rect.end.x - 8.0:
		var phase := fmod(clock * 0.4 + x * 0.013, 1.0)
		var a := sin(phase * TAU) * 0.5 + 0.5
		c.draw_line(Vector2(x - 3, rect.position.y + 9), Vector2(x + 3, rect.position.y + 5),
			Color(1.0, 1.0, 1.0, 0.10 + 0.28 * a), 1.2, true)
		x += step
	draw_caption(c, Vector2(rect.position.x + 6, rect.end.y - 4), Color(0.85, 0.95, 1.0, 0.9))
