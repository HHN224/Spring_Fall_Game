@tool
extends "res://components/map_component.gd"

## 可移动物块 / Pushable block
##
## A dynamic body in the same custom solver as the rig: it falls, stacks, and
## gets shoved by the head, the foot, pistons and belts. Stand on it and it
## carries you; hit it from below and it pops up; drop it hard enough and it
## breaks a breakable platform or fires a plate (its energy is mass × speed,
## so a heavy crate hits far harder than the player).
##
## It is deliberately an axis-aligned box that never rotates: predictable
## stacking matters far more here than tumbling.

## Mass used for momentum transfer and impact energy.
@export var mass := 1.0
## Ground friction in px/s²: high values stop it almost immediately.
@export var friction := 1400.0
## How much of the player's momentum is transferred when pushing.
@export_range(0.0, 1.5, 0.05) var push_scale := 0.85
## A crate can be frozen in the editor to act as a loose decoration.
@export var frozen := false

var vel := Vector2.ZERO
var grounded := false
## Speed of the last landing, read (and cleared) by the level to fire impacts.
var landed_speed := 0.0
var landed_at := Vector2.ZERO


func is_dynamic() -> bool:
	return true


func blocks_bodies() -> bool:
	return active


func blocks_spring() -> bool:
	return false


func surface() -> Dictionary:
	return {"name": "block"}


func size() -> Vector2:
	return Vector2(cells) * CELL


func centre() -> Vector2:
	return stage_position() + size() * 0.5


## Called by the level every physics step.
func reset_state() -> void:
	super.reset_state()
	vel = Vector2.ZERO
	grounded = false
	landed_speed = 0.0


func tick_block(g: Node, dt: float) -> void:
	clock += dt
	if frozen or not active:
		return
	var below: Dictionary = g.surface_below(self)
	vel.y += 1050.0 * dt
	var friction_here := friction * float(below.get("friction", 1.0))
	if grounded and friction_here > 0.0:
		vel.x = move_toward(vel.x, 0.0, friction_here * dt)
	if below.has("carried"):
		var carry: Vector2 = below["carried"]
		vel.x = move_toward(vel.x, carry.x, 900.0 * dt)
		vel.y = move_toward(vel.y, carry.y, 900.0 * dt)
	vel.x = clampf(vel.x, -520.0, 520.0)
	vel.y = clampf(vel.y, -1800.0, 2200.0)
	_sweep(g, dt)


func _sweep(g: Node, dt: float) -> void:
	var was_grounded := grounded
	grounded = false
	var dx := vel.x * dt
	if dx != 0.0:
		var advanced: float = g.move_block_chain(
			grid_rect(), Vector2(signf(dx), 0), absf(dx), self, null, dt)
		vel.x = signf(dx) * advanced / dt
	# 竖向跌落和堆叠沿用原来的着地与冲击解算。
	var solids: Array = g.block_solids(self)
	var origin := stage_position() - position
	var dy := vel.y * dt
	var fall_speed := vel.y
	if dy != 0.0:
		position.y += dy
		var mine := grid_rect()
		for rect: Rect2 in solids:
			if _vertical_overlap(mine, rect):
				if dy > 0.0:
					position.y = rect.position.y - size().y - origin.y
					grounded = true
					landed_speed = maxf(fall_speed, landed_speed)
					landed_at = Vector2(centre().x, rect.position.y)
					if fall_speed > 260.0:
						g.burst(Vector2(centre().x, rect.end.y), Color("85a9bc"), 4, 90.0)
				else:
					position.y = rect.end.y - origin.y
				vel.y = 0.0
				mine = grid_rect()
	if not grounded and not was_grounded:
		grounded = false
	# Settle on top of another crate / platform.
	if not grounded:
		var probe := Rect2(stage_position() + Vector2(0, 1), size())
		for rect: Rect2 in solids:
			if _vertical_overlap(probe, rect):
				grounded = true
				landed_speed = maxf(landed_speed, absf(vel.y))
				landed_at = Vector2(centre().x, rect.position.y)
				break


## A neighbouring crate can be flush up to floating-point error after a sweep.
## Only a real overlap across X can support a crate or block its vertical travel.
func _vertical_overlap(mine: Rect2, obstacle: Rect2) -> bool:
	return mine.grow_individual(-0.001, 0.0, -0.001, 0.0).intersects(obstacle)


## Push from a body contact. `normal` points from the block towards the body.
## Drive the block up to (never past) the speed of whatever is pushing it.
##
## Impulses are the wrong model here: the pusher's velocity is cancelled by the
## contact every frame, so an impulse-per-contact push decays to nothing and the
## block stalls after a few centimetres. Matching *speed* instead keeps feeding
## it while the player keeps walking, and still lets mass and friction decide how
## hard it is to shift.
func push(normal: Vector2, speed: float, body_mass: float) -> void:
	if frozen or not active:
		return
	var direction := -normal
	var share := body_mass / maxf(mass, 0.25) * push_scale
	# Vertical shoves from below are damped, otherwise the crate rockets away.
	if normal.y > 0.5:
		share *= 0.65
	var target := minf(speed * share, speed)
	var along := vel.dot(direction)
	if target > along:
		vel += direction * (target - along)


func paint_visual() -> void:
	visual.set_draw_fn(draw_on)


## 造型：木箱 + 交叉对角纹理 + 质量标注。本地坐标（原点=组件左上角）。
func draw_on(c: CanvasItem) -> void:
	var rect := local_grid_rect()
	c.draw_rect(Rect2(rect.position + Vector2(0, 5), rect.size), Color("070d14"))
	c.draw_rect(rect, Color("4a3a28"))
	c.draw_rect(rect, Color("b08254"), false, 2.0)
	var inner := rect.grow(-5.0)
	c.draw_line(inner.position, inner.end, Color("8a6340"), 2.0, true)
	c.draw_line(Vector2(inner.end.x, inner.position.y), Vector2(inner.position.x, inner.end.y),
		Color("8a6340"), 2.0, true)
	c.draw_rect(inner, Color("c69467"), false, 1.0)
	# 质量芯片。
	c.draw_string(ThemeDB.fallback_font, rect.position + Vector2(7, rect.size.y - 7),
		"%.1f" % mass, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1.0, 0.92, 0.78, 0.8))
	if frozen:
		c.draw_rect(rect, Color(0.6, 0.9, 1.0, 0.10), true, 0.0)
	draw_caption(c, rect.position + Vector2(7, 15), Color(1.0, 0.92, 0.78, 0.9))
