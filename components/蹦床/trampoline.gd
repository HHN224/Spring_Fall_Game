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
	visual.set_fill(MINT.lerp(Color.WHITE, squash * 0.5))
