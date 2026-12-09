@tool
extends "res://components/map_component.gd"

## 传送带 / Conveyor
##
## A thin strip that adds a constant velocity to whatever rests on it, for the
## bodies and for pushable blocks. The rig's traction step drives the foot
## towards (steer × walk speed + belt speed), so you can fight the belt by
## walking into it, and a crate parked on it rides along.

@export_enum("Left", "Right", "Up", "Down") var direction := 1:
	set(value):
		direction = value
		_redraw()
@export var speed := 190.0:
	set(value):
		speed = value
		_redraw()
## Reverses instead of stopping when its activation channel fires.
@export var reverse_on_channel := true

const THICKNESS := 16.0

var flipped := false


func travel() -> Vector2:
	var dir := Vector2.RIGHT
	match direction:
		0: dir = Vector2.LEFT
		2: dir = Vector2.UP
		3: dir = Vector2.DOWN
	return dir * speed * (-1.0 if flipped else 1.0)


func grid_rect() -> Rect2:
	return Rect2(stage_position(), Vector2(cells.x * CELL, THICKNESS))



## Flush with the tile grid, so a body resting on it is exactly tangent.
func contact_skin() -> float:
	return 1.0


func surface() -> Dictionary:
	return {"name": "conveyor", "carried": travel(), "friction": 0.6}


func on_channel(_g: Node, on: bool) -> void:
	if reverse_on_channel:
		flipped = on


func reset_state() -> void:
	super.reset_state()
	flipped = false


## 箭头相位随 clock 流动，必须让外观槽跟着重绘；被剔除隐藏的（不在取景框
## 里）跳过，离屏的传送带不产生重绘开销。
func tick(g: Node, dt: float) -> void:
	super.tick(g, dt)
	if visual != null and visual.is_visible_in_tree():
		visual.request_redraw()


func paint_visual() -> void:
	visual.set_draw_fn(draw_on)


## 造型：深色条 + 滚轮 + 流动箭头。本地坐标（原点=组件左上角）。
func draw_on(c: CanvasItem) -> void:
	var rect := local_grid_rect()
	var dir := travel().normalized()
	if dir == Vector2.ZERO:
		dir = Vector2.RIGHT
	c.draw_rect(rect, Color("101c24"))
	c.draw_rect(rect, Color("2f4a58"), false, 1.0)
	# 滚轮。
	var x := rect.position.x + 8.0
	while x < rect.end.x - 4.0:
		c.draw_circle(Vector2(x, rect.get_center().y), 2.6, Color("3d5a68"))
		x += 16.0
	# 流动箭头，方向一眼可辨。
	var phase := fmod(clock * (speed / 90.0) * (1.0 if not flipped else -1.0), 28.0)
	var at := rect.position.x + phase
	while at < rect.end.x:
		if at > rect.position.x + 4.0:
			var base := Vector2(at, rect.get_center().y)
			c.draw_line(base + Vector2(-5 * signf(dir.x), -5), base + Vector2(0, 0), Color(MINT, 0.75), 1.6, true)
			c.draw_line(base + Vector2(0, 0), base + Vector2(-5 * signf(dir.x), 5), Color(MINT, 0.75), 1.6, true)
		at += 28.0
	c.draw_line(rect.position + Vector2(0, 1), Vector2(rect.end.x, rect.position.y + 1), Color(MINT, 0.55), 1.0)
	draw_caption(c, Vector2(rect.position.x + 6, rect.end.y - 4), Color(0.75, 1.0, 0.93, 0.9))
