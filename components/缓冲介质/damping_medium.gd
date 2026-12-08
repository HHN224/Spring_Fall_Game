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
	visual.set_fill(Color(0.55, 0.80, 0.95, 0.12))
