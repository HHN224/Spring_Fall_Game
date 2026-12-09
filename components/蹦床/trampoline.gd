@tool
extends "res://components/map_component.gd"

## 蹦床 / Trampoline
##
## Reflects any body that hits it hard enough. The rig's solver already removes
## the incoming velocity component, so the trampoline only has to add the
## outgoing one: restitution × impact, never less than min_launch.
##
## A soft landing (below min_impact) is ignored, otherwise simply standing on the
## pad would bounce the player forever.

@export var bounce := 1.05:
	set(value):
		bounce = maxf(value, 0.0)
		_redraw()
@export var min_launch := 620.0
@export var max_launch := 1500.0
## Impacts slower than this are treated as ordinary ground.
@export var min_impact := 110.0
## Seconds before the pad can fire again.
@export var cooldown := 0.10

var squash := 0.0
var fired_at := -99.0


func own_bounce() -> bool:
	return true


func on_hit(g: Node, body, info: Dictionary) -> void:
	if not bool(info.get("allow_impact", true)):
		return
	if info.speed < min_impact:
		return
	if clock - fired_at < cooldown:
		return
	fired_at = clock
	var launch := clampf(info.speed * bounce, min_launch, max_launch)
	body.vel += info.normal * launch
	squash = 1.0
	if g != null:
		g.burst(info.point, MINT, 7, 210.0)
		g.ring(info.point, MINT, 34.0)
		g.shake_by(2.0 + launch * 0.002)
		g.play("launch", 0.8)


func on_block_hit(g: Node, block, info: Dictionary) -> void:
	if info.speed < min_impact:
		return
	if clock - fired_at < cooldown:
		return
	fired_at = clock
	var launch := clampf(info.speed * bounce, min_launch, max_launch)
	block.vel.y = -launch * signf(-info.normal.y) if absf(info.normal.y) > 0.5 else block.vel.y
	squash = 1.0
	if g != null:
		g.burst(info.point, MINT, 6, 180.0)


func tick(_g: Node, dt: float) -> void:
	super.tick(_g, dt)
	squash = move_toward(squash, 0.0, dt * 5.0)


func reset_state() -> void:
	super.reset_state()
	squash = 0.0


## Flush with the tile grid, so a body resting on it is exactly tangent.
func contact_skin() -> float:
	return 1.0


## Only the mat is solid, so a pad can be laid straight onto the floor grid.
func collision_rect() -> Rect2:
	return Rect2(stage_position(), Vector2(cells.x * CELL, 18))


func surface() -> Dictionary:
	return {"name": "trampoline"}


func paint_visual() -> void:
	visual.set_draw_fn(draw_on)


## 造型：底座 + 锯齿弹簧 + 垫子。本地坐标（原点=组件左上角）。
func draw_on(c: CanvasItem) -> void:
	var rect := local_grid_rect()
	var press := squash * 9.0
	var frame := Rect2(rect.position, Vector2(rect.size.x, rect.size.y))
	c.draw_rect(Rect2(frame.position + Vector2(0, 6), frame.size), Color("070f16"))
	c.draw_rect(frame, Color("13232e"))
	# 垫子下的螺旋弹簧。
	var coils := maxi(2, int(frame.size.x / 30.0))
	for i in coils:
		var x := frame.position.x + (float(i) + 0.5) * frame.size.x / float(coils)
		var top := frame.position.y + 12.0 + press
		var bottom := frame.end.y - 6.0
		var points := PackedVector2Array()
		var segments := 6
		for s in segments + 1:
			var t := float(s) / float(segments)
			points.append(Vector2(x + (3.0 if s % 2 == 0 else -3.0) * sin(t * PI), lerpf(top, bottom, t)))
		c.draw_polyline(points, Color("3f6b78"), 2.0, true)
	var mat := Rect2(frame.position + Vector2(2, 3 + press), Vector2(frame.size.x - 4, 11))
	c.draw_rect(mat, Color("0e2a2c"))
	c.draw_rect(mat, MINT, false, 1.5)
	c.draw_line(mat.position + Vector2(4, 3), Vector2(mat.end.x - 4, mat.position.y + 3), Color(MINT, 0.55), 1.5)
	if squash > 0.05:
		c.draw_rect(mat.grow(2.0 * squash), Color(MINT, 0.25 * squash), false, 2.0)
	top_edge(c, frame, MINT.darkened(0.15), 2.0)
	draw_caption(c, rect.position + Vector2(6, 15), Color(0.75, 1.0, 0.93, 0.9))
