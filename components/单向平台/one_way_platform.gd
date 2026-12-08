@tool
extends "res://components/map_component.gd"

## 单向平台 / One-way platform
##
## Solid only when a body arrives from the chosen side; from the other side the
## body passes straight through. The spring is never blocked (use solid_block.gd
## for that), so this is purely a routing tool.
##
## The collision test is deliberately conservative: the body must be on the solid
## half of the slab *and* moving into it, which stops the classic one-way bug
## where a body rising inside the slab suddenly collides with the far face.

@export_enum("Top", "Bottom", "Left", "Right") var solid_face := 0:
	set(value):
		solid_face = value
		_redraw()


const THICKNESS := 16.0


## Only a thin slab is solid, so the platform reads (and behaves) like the ice
## and belt strips: you pass through it, you stand on its top 16 px.
func collision_rect() -> Rect2:
	var rect := grid_rect()
	var normal := solid_normal()
	if absf(normal.y) > 0.5:
		var height := minf(THICKNESS, rect.size.y)
		var y := rect.position.y if normal.y < 0.0 else rect.end.y - height
		return Rect2(Vector2(rect.position.x, y), Vector2(rect.size.x, height))
	var width := minf(THICKNESS, rect.size.x)
	var x := rect.position.x if normal.x < 0.0 else rect.end.x - width
	return Rect2(Vector2(x, rect.position.y), Vector2(width, rect.size.y))


func solid_normal() -> Vector2:
	match solid_face:
		1: return Vector2.DOWN
		2: return Vector2.LEFT
		3: return Vector2.RIGHT
	return Vector2.UP


func accept_hit(body, info: Dictionary) -> bool:
	var normal: Vector2 = solid_normal()
	var rect := collision_rect()
	var centre: Vector2 = body.pos
	var on_solid_side: bool
	var moving_in: bool
	if absf(normal.y) > 0.5:
		var mid := rect.position.y + rect.size.y * 0.5
		on_solid_side = (centre.y - mid) * normal.y > 0.0
		moving_in = body.vel.dot(normal) <= 0.0
	else:
		var mid := rect.position.x + rect.size.x * 0.5
		on_solid_side = (centre.x - mid) * normal.x > 0.0
		moving_in = body.vel.dot(normal) <= 0.0
	return on_solid_side and moving_in


func surface() -> Dictionary:
	# Only a top-facing platform is something you can stand on.
	return {"name": "one-way"} if solid_face == 0 else {}


func paint_visual() -> void:
	visual.set_draw_fn(draw_on)


## 造型：薄板 + 通行侧的方向箭头。本地坐标（原点=组件左上角）。
func draw_on(c: CanvasItem) -> void:
	var rect := local_grid_rect()
	var normal := solid_normal()
	var slab: Rect2
	if absf(normal.y) > 0.5:
		var height := minf(14.0, rect.size.y)
		slab = Rect2(rect.position, Vector2(rect.size.x, height))
		if normal.y > 0.0:
			slab.position.y = rect.end.y - height
	else:
		var width := minf(14.0, rect.size.x)
		slab = Rect2(rect.position, Vector2(width, rect.size.y))
		if normal.x > 0.0:
			slab.position.x = rect.end.x - width
	c.draw_rect(slab, Color("1d3440"))
	c.draw_rect(slab, EDGE, false, 1.0)
	var lit := MINT.darkened(0.25)
	# 通行侧的箭头表示允许进入的方向。
	var along := Vector2(1, 0) if absf(normal.y) > 0.5 else Vector2(0, 1)
	var across := -normal
	var step := 26.0
	var t := 12.0
	while t < (slab.size.x if absf(normal.y) > 0.5 else slab.size.y) - 8.0:
		var at := slab.position + Vector2(along.x * t, along.y * t) + across * 4.0
		c.draw_line(at, at + normal * 6.0, Color(lit, 0.5), 1.4, true)
		t += step
	draw_caption(c, rect.position + Vector2(6, 15), Color(0.75, 1.0, 0.93, 0.9))
