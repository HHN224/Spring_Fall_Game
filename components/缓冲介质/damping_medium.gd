@tool
extends "res://components/map_component.gd"

## 缓冲介质 / Damping medium
##
## A volume you can stand in: every body and block inside loses momentum at
## [member drag] per second, and gravity is scaled so the volume can read as
## water, foam or drag. It never blocks movement, it only eats energy, which
## makes it the natural brake for the shaft's falling sections.

## Fraction of velocity removed per second (1.0 ≈ half in 0.7 s).
@export_range(0.0, 12.0, 0.1) var drag := 3.2
## Gravity multiplier inside the volume: 0 = floating, 1 = unchanged.
@export_range(-1.0, 2.0, 0.05) var gravity_scale := 0.45
## Blocks get the same treatment.
@export var affects_blocks := true
## Extra upward push (a gentle updraft to slow the fall further).
@export var updraft := 0.0

var occupancy := 0


## A medium you can stand in: it eats momentum, it never blocks movement.
func blocks_bodies() -> bool:
	return false


func tick(g: Node, dt: float) -> void:
	super.tick(g, dt)
	if not active or g == null:
		return
	var rect := grid_rect()
	occupancy = 0
	for body in [g.rig.head, g.rig.foot]:
		if rect.has_point(body.pos):
			body.drag = maxf(body.drag, drag)
			body.gravity_scale = gravity_scale
			if updraft > 0.0:
				body.vel.y -= updraft * dt * 60.0
			occupancy += 1
	if affects_blocks:
		for block in g.blocks:
			if rect.intersects(block.grid_rect()):
				block.vel /= 1.0 + drag * 0.35 * dt
				block.vel.y += 1050.0 * (gravity_scale - 1.0) * dt


func paint_visual() -> void:
	visual.set_draw_fn(draw_on)


## 造型：半透明体积 + 水平分层 + 下沉微粒。本地坐标（原点=组件左上角）。
func draw_on(c: CanvasItem) -> void:
	var rect := local_grid_rect()
	var tint := Color(0.55, 0.80, 0.95, 0.13)
	c.draw_rect(rect, tint)
	# 柔和的水平分层。
	for i in 6:
		var y := rect.position.y + rect.size.y * (float(i) + 0.5) / 6.0
		var a := 0.05 + 0.03 * sin(clock * 1.4 + i)
		c.draw_line(Vector2(rect.position.x + 3, y), Vector2(rect.end.x - 3, y), Color(0.75, 0.92, 1.0, a), 6.0)
	# 缓慢下沉的悬浮微粒。
	var step := 34.0
	var x := rect.position.x + 17.0
	var n := 0
	while x < rect.end.x - 8.0:
		var drift := fmod(clock * 9.0 + n * 23.0, rect.size.y)
		var y2 := rect.position.y + drift
		c.draw_circle(Vector2(x, y2), 1.4, Color(0.8, 0.94, 1.0, 0.25))
		x += step
		n += 1
	c.draw_rect(rect, Color(0.56, 0.85, 1.0, 0.45), false, 1.0)
	c.draw_string(ThemeDB.fallback_font, rect.position + Vector2(6, 14),
		"DRAG %.1f" % drag, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.8, 0.95, 1.0, 0.7))
	draw_caption(c, rect.position + Vector2(6, 27), Color(0.8, 0.95, 1.0, 0.9))
