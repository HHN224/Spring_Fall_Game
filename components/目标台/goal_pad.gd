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
	visual.set_draw_fn(draw_on)


## 造型：绿边垫 + 向下的 V 形箭头 + 点亮光圈。本地坐标（原点=组件左上角）。
func draw_on(c: CanvasItem) -> void:
	var rect := local_grid_rect()
	var hue := MINT if lit else EDGE
	if lit:
		var glow := 0.10 + 0.08 * sin(clock * 2.4)
		c.draw_rect(Rect2(rect.position - Vector2(0, 18), Vector2(rect.size.x, 30)), Color(MINT, glow))
	c.draw_rect(rect, Color(hue, 0.30 if lit else 0.12))
	c.draw_rect(rect, hue, false, 2.0 if lit else 1.0)
	# 指向垫子的向下箭头："落到这里"。
	for i in cells.x:
		var x := rect.position.x + (float(i) + 0.5) * CELL
		var y := rect.position.y - 10.0 - pulse * 6.0
		c.draw_line(Vector2(x - 6, y), Vector2(x, y + 8), Color(hue, 0.8), 2.0, true)
		c.draw_line(Vector2(x + 6, y), Vector2(x, y + 8), Color(hue, 0.8), 2.0, true)
	c.draw_string(ThemeDB.fallback_font, Vector2(rect.position.x + 6, rect.position.y - 16), caption,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(hue, 0.95))
	if lit and pulse > 0.0:
		c.draw_circle(local_grid_rect().get_center(), 18.0 + 40.0 * (1.0 - pulse), Color(MINT, 0.35 * pulse))
