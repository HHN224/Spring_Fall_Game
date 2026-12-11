@tool
extends "res://components/map_component.gd"

## 活塞 / Piston
##
## A cylinder anchored to its own cell, with a rod that extends along
## [member axis]. Everything that ends up inside the swept rectangle is pushed
## out along the rod direction, so it can lift the rig, shove a crate, or pin the
## player against a ceiling.
##
## In Cycle mode it breathes on its own clock (period + phase let a designer
## make a pair alternate). In Trigger mode it stays retracted and extends once
## every time its channel fires.

@export_enum("Up", "Down", "Left", "Right") var axis := 0:
	set(value):
		axis = value
		_redraw()
## How far the rod travels, in grid cells.
@export_range(1, 32, 1) var stroke := 12
## Seconds for a full out-and-back cycle (Cycle mode only).
@export_range(0.4, 8.0, 0.1) var period := 2.4
## Cycle offset, 0..1. Two pistons 0.5 apart alternate.
@export_range(0.0, 1.0, 0.01) var phase := 0.0
@export_enum("Cycle", "Trigger", "Hold") var mode := 0
## How hard a moving rod shoves, in px/s of added velocity.
@export var power := 420.0
## Hold the rod extended for this fraction of the cycle (0 = pure triangle).
@export_range(0.0, 0.8, 0.05) var dwell := 0.15

var extension := 0.0
var cycle := 0.0
var powered := true
var last_extension := 0.0


func axis_dir() -> Vector2:
	match axis:
		0: return Vector2.UP
		1: return Vector2.DOWN
		2: return Vector2.LEFT
		3: return Vector2.RIGHT
	return Vector2.UP


func travel() -> float:
	return float(stroke) * CELL * extension


func rod_rect(at_extension := -1.0) -> Rect2:
	var base := grid_rect()
	var dir := axis_dir()
	var length := travel() if at_extension < 0.0 else float(stroke) * CELL * at_extension
	var t := maxf(length, 2.0)
	if absf(dir.y) > 0.5:
		var width := minf(base.size.x, 46.0)
		var x := base.get_center().x - width * 0.5
		var y := base.position.y - t if dir.y < 0.0 else base.end.y
		return Rect2(Vector2(x, y), Vector2(width, t))
	var height := minf(base.size.y, 46.0)
	var y := base.get_center().y - height * 0.5
	var x := base.position.x - t if dir.x < 0.0 else base.end.x
	return Rect2(Vector2(x, y), Vector2(t, height))


## Cylinder and rod are separate solids. Merging them into one Rect2 (the old
## behaviour) gave the whole stroke the full width of the base, which blocked the
## player in empty-looking space beside the rod.
func collision_rects() -> Array:
	return [grid_rect(), rod_rect()]


func collision_rect() -> Rect2:
	# 返回底座，而不是杆：这个单数版本被 _sync_shape()（Godot 原生碰撞体）
	# 和 local_rect() 用来定位。如果返回 rod_rect()（杆，axis=Up 时在底座上方），
	# Godot 的 StaticBody2D 碰撞形状就会被放到底座上方，形成「看不到的空气墙」。
	# 真正的碰撞由 collision_rects()（底座 + 杆两个矩形）交给自定义求解器处理。
	return grid_rect()


## 视觉槽覆盖「底座 + 伸缩杆」的完整包围盒。
##
## 关键：杆伸出时（axis=Up）会伸到底座**上方**（世界 y 更小）。如果像以前那样
## 只返回底座 grid_rect()，Visual 槽的 size 就只盖住底座，而 draw_on() 把杆画在
## 底座上方的**负 y 区域**，落在 Visual 槽的尺寸之外，Godot 重绘时这部分会被丢掉，
## 结果就是「杆看不见、活塞像隐形了一样」。
##
## 这里返回底座 ∪ 杆的包围盒（本地坐标，左上角可能为负 y），让 Visual 槽把
## 整根杆也包进去；draw_on() 再统一平移到包围盒左上角，所有坐标都落在正 y。
func local_rect() -> Rect2:
	var box := grid_rect().merge(rod_rect())
	box.position -= stage_position()
	return box


func head_rect() -> Rect2:
	var rect := rod_rect()
	var plate := 14.0
	if absf(axis_dir().y) > 0.5:
		var y := rect.position.y if axis_dir().y < 0.0 else rect.end.y - plate
		return Rect2(Vector2(rect.position.x, y), Vector2(rect.size.x, plate))
	var x := rect.position.x if axis_dir().x < 0.0 else rect.end.x - plate
	return Rect2(Vector2(x, rect.position.y), Vector2(plate, rect.size.y))


func on_channel(_g: Node, on: bool) -> void:
	powered = on
	if mode == 1 and on:
		cycle = 0.0


func prepare(g: Node) -> void:
	super.prepare(g)
	powered = mode == 0
	# Cycle 模式的相位：文档里一直这么描述，但之前 tick() 从 0 开始，
	# phase 实际没有任何效果。这里在装关/重开时把 cycle 落在相位上。
	cycle = fmod(phase, 1.0) if mode == 0 else 0.0


func reset_state() -> void:
	super.reset_state()
	extension = 0.0
	last_extension = 0.0
	# 重开时回到相位起点，而不是永远从 0 开始（否则两个「相位差 0.5」的
	# 活塞在 Cycle 模式下永远不会交替）。
	cycle = fmod(phase, 1.0) if mode == 0 else 0.0
	powered = mode == 0


func tick(g: Node, dt: float) -> void:
	super.tick(g, dt)
	if not active:
		return
	last_extension = extension
	if mode == 2:
		cycle = move_toward(cycle, 1.0 if powered else 0.0, dt / period)
		extension = smoothstep(0.0, 1.0, cycle)
	else:
		if mode == 0:
			cycle = fmod(cycle + dt / period, 1.0)
		elif powered:
			cycle = minf(cycle + dt / period, 1.0)
		var raw := 1.0 - absf(2.0 * cycle - 1.0)
		var t := clampf((raw - dwell * 0.5) / maxf(1.0 - dwell, 0.05), 0.0, 1.0)
		extension = smoothstep(0.0, 1.0, t)
	if g == null:
		return
	if extension > last_extension:
		var stroke_px := float(stroke) * CELL
		var old_length := maxf(last_extension * stroke_px, 2.0)
		var advance := extension * stroke_px - old_length
		if advance > 0.0:
			var allowed: float = g.move_block_chain(rod_rect(last_extension), axis_dir(), advance, null, self)
			extension = (old_length + allowed) / stroke_px
	# 杆在动（extension 变化）时才重绘；伸出/缩回到位后静止，零开销。
	if visual != null and not is_equal_approx(extension, last_extension):
		visual.request_redraw()
	var speed := absf(extension - last_extension) / maxf(dt, 0.0001) * float(stroke) * CELL
	_shove(g, speed, dt)


func _shove(g: Node, speed: float, _dt: float) -> void:
	var strength := minf(power * 0.35 + speed * 0.08, 520.0)
	for body in [g.rig.head, g.rig.foot]:
		if body.is_stuck():
			continue
		var info: Dictionary = deepest_contact(body.pos, body.radius)
		if info.is_empty():
			continue
		body.pos += info.normal * info.penetration
		var v: float = body.vel.dot(info.normal)
		if v < 0.0:
			body.vel -= info.normal * v
		body.vel += info.normal * strength * 0.05
		if extension > last_extension:
			body.vel += axis_dir() * minf(strength * 0.05, 26.0)


func paint_visual() -> void:
	visual.set_draw_fn(draw_on)


## 造型：底座 + 伸缩杆 + 端头板 + 压力灯。本地坐标（原点=包围盒左上角）。
## rod_rect()/head_rect()/grid_rect() 都是世界坐标，这里统一平移到包围盒左上角，
## 保证杆（可能伸到底座上方）也落在正坐标区域、能被 Visual 槽完整绘制。
func draw_on(c: CanvasItem) -> void:
	var origin := stage_position() + local_rect().position
	var base := grid_rect()
	base.position -= origin
	var rod := rod_rect()
	rod.position -= origin
	c.draw_rect(rod, Color("2e4a58"))
	c.draw_rect(rod, Color("6f95a6"), false, 1.0)
	if absf(axis_dir().x) > 0.5:
		var mid := rod.get_center().y
		c.draw_line(Vector2(rod.position.x + 3, mid), Vector2(rod.end.x - 3, mid), Color("9fc2ce", 0.5), 2.0)
	else:
		var mid := rod.get_center().x
		c.draw_line(Vector2(mid, rod.position.y + 3), Vector2(mid, rod.end.y - 3), Color("9fc2ce", 0.5), 2.0)
	var plate := head_rect()
	plate.position -= origin
	var hue := MINT if extension > 0.6 else EDGE
	c.draw_rect(plate, Color("213b47"))
	c.draw_rect(plate, hue, false, 2.0)
	c.draw_rect(plate.grow(-4.0), Color(hue, 0.22))
	c.draw_rect(base, Color("243c49"))
	c.draw_rect(base, EDGE, false, 1.5)
	# 缸体上的压力灯。
	var lights := 4
	for i in lights:
		var t := float(i) / float(lights - 1)
		var pos := base.get_center()
		if absf(axis_dir().y) > 0.5:
			pos = Vector2(base.get_center().x, base.position.y + base.size.y * t)
		else:
			pos = Vector2(base.position.x + base.size.x * t, base.get_center().y)
		var lit := extension > t
		c.draw_circle(pos, 2.6, Color(MINT, 0.8) if lit else Color("34505d"))
	draw_caption(c, base.position + Vector2(6, 14), Color(0.75, 1.0, 0.93, 0.9))
