@tool
extends "res://components/map_component.gd"

## 玩家从上方落到垫面时弹起的高度（格）。-1 兼容旧场景，按原最低弹速换算。
@export_range(-1.0, 625.0, 0.01) var launch_height := -1.0
## 以下弹性、速度上下限和冲击门槛只用于箱子。
@export var bounce := 1.05:
	set(value):
		bounce = maxf(value, 0.0)
		_redraw()
@export var min_launch := 620.0
@export var max_launch := 1500.0
@export var min_impact := 110.0
## 弹射后再次弹起箱子的冷却时间（秒）。玩家每次重新落垫均可触发。
@export var cooldown := 0.10

var squash := 0.0
var fired_at := -99.0


func own_bounce() -> bool:
	return true


# 圆形脚碰到垫角时，斜法线会把平走转成极小的跳跃，随后误触发弹射。
# 顶面接触统一按水平面解算，侧面和底面仍是普通实体碰撞。
func deepest_contact(centre: Vector2, radius: float, skin := 0.0) -> Dictionary:
	var rect := collision_rect()
	var top := rect.position.y
	var info := circle_rect(centre, radius, rect, skin)
	if info.is_empty():
		# 正好落到切点时也要在本步处理，否则下一步已无法区别落地和平走。
		if centre.y + radius == top and centre.x >= rect.position.x and centre.x <= rect.end.x:
			return {"normal": Vector2.UP, "penetration": 0.0, "point": Vector2(centre.x, top), "inside": false}
	elif info.normal.y < -0.65:
		info.normal = Vector2.UP
		info.penetration = maxf(centre.y + radius - top, 0.0)
	return info


func on_hit(g: Node, body, info: Dictionary) -> void:
	# 只响应从上方跨过垫面的那一步。平走、静止和约束修正都不会触发。
	if not bool(info.get("allow_impact", true)) or info.normal != Vector2.UP:
		return
	if body.previous_bottom >= collision_rect().position.y:
		return
	var rig = g.rig if g != null else null
	var gravity: float = rig.gravity if rig != null else 960.0
	var speed := sqrt(2.0 * gravity * launch_height * CELL) if launch_height >= 0.0 else min_launch
	if speed <= 0.0:
		return
	fired_at = clock
	# 积分先加重力再位移，补偿半步重力。
	var launch := speed + gravity / (2.0 * Engine.physics_ticks_per_second)
	body.vel.y = -launch
	body.trampoline_rise = true
	if rig != null and not rig.split:
		var other = rig.head if body == rig.foot else rig.foot
		if not other.is_stuck():
			other.vel.y = -launch
			other.trampoline_rise = true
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
	fired_at = -99.0
	squash = 0.0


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
