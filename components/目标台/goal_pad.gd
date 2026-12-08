@tool
extends "res://components/map_component.gd"

## 目标台 / Goal pad
##
## A lab-only marker: it lights up the first time a body lands on it, so a station
## can say "this is what you were supposed to reach" instead of leaving the player
## to guess. Pure decoration for the physics — it is a thin, solid pad.

const THICKNESS := 12.0

@export var caption := "目标"

var lit := false
var pulse := 0.0


func is_goal() -> bool:
	return true


func collision_rect() -> Rect2:
	return Rect2(stage_position(), Vector2(cells.x * CELL, THICKNESS))


func surface() -> Dictionary:
	return {"name": "goal"}


func on_hit(g: Node, body, info: Dictionary) -> void:
	if lit or info.normal.y > -0.65:
		return
	lit = true
	pulse = 1.0
	if g != null:
		g.burst(center(), MINT, 10, 200.0)
		g.ring(center(), MINT, 46.0)
		g.play("complete", 0.7)


func tick(_g: Node, dt: float) -> void:
	super.tick(_g, dt)
	pulse = move_toward(pulse, 0.0, dt * 1.6)


func reset_state() -> void:
	super.reset_state()
	lit = false
	pulse = 0.0


func paint_visual() -> void:
	visual.set_fill(MINT if lit else EDGE)
