@tool
extends "res://components/map_component.gd"

## 对话点 / Talk point
##
## 靠近后按 **E** 对话。组件本身**不参与物理**（blocks_bodies() = false），
## 只是地图上的一个标记；输入、对话框、暂停都由 game 统一处理：
##
##   game._refresh_talk_target()  每帧找最近的、玩家在范围内的对话点
##   game._input()                E 打开 / 推进 / 关闭对话框
##   ui/coil_hud.gd               画提示和对话框
##
## 策划只需要改三个参数：谁在说（speaker）、说什么（text，多行）、
## 玩家离多远能触发（radius_cells）。

## 对话内容：一行一句，支持多行。
@export_multiline var text := "……\n按 E 继续。"
## 说话人名字（显示在对话框标题栏）。
@export var speaker := "旁白"
## 交互半径（格）：玩家**脚部**到组件中心的距离小于它就能对话。
@export_range(1.0, 16.0, 0.5) var radius_cells := 4.0
## 只触发一次：读完一次后不再显示提示（用来放「关键提示」）。
@export var one_shot := false

## 玩家现在是否在范围内（tick 里更新，用于高亮/提示）。
var near := false
## 是否已经读完过（one_shot 用）。
var talked := false


## 对话点不挡身体、不挡弹簧、没有表面效果：它只是标记。
func blocks_bodies() -> bool:
	return false


func blocks_spring() -> bool:
	return false


func surface() -> Dictionary:
	return {}


## 交互半径（像素）。
func interact_radius_px() -> float:
	return maxf(8.0, radius_cells * CELL)


## game 读的对话数据：说话人 + 按行拆好的内容。
func dialog_data() -> Dictionary:
	return {"speaker": speaker, "lines": dialog_lines()}


func dialog_lines() -> Array[String]:
	var lines: Array[String] = []
	for line in text.split("\n"):
		lines.append(String(line))
	while not lines.is_empty() and lines[lines.size() - 1].strip_edges() == "":
		lines.remove_at(lines.size() - 1)
	return lines


func can_talk() -> bool:
	return active and not (one_shot and talked)


## game 开对话时调用；one_shot 的点记录一下。
func mark_talked() -> void:
	if one_shot:
		talked = true
		_redraw()


func reset_state() -> void:
	super.reset_state()
	near = false
	talked = false


func tick(g: Node, dt: float) -> void:
	super.tick(g, dt)
	var inside := false
	if g != null and g.get("rig") != null and not g.get("dialog_open"):
		inside = g.rig.foot.pos.distance_to(center()) <= interact_radius_px()
	if inside != near:
		near = inside
		_redraw()


func paint_visual() -> void:
	if visual != null and visual.has_method("set_draw_fn"):
		visual.set_draw_fn(draw_on)


## 造型：对话气泡 + 三点 + 尾巴；在范围内变亮并显示「E」。
func draw_on(c: CanvasItem) -> void:
	var rect := local_grid_rect()
	var hue: Color = MINT if near else EDGE
	var bubble := Rect2(rect.position + Vector2(6, 2), Vector2(rect.size.x - 12, rect.size.y - 16))
	c.draw_rect(bubble, Color(hue, 0.16 if not near else 0.28))
	c.draw_rect(bubble, hue, false, 1.5 if near else 1.0)
	# 气泡尾巴（指向下方，像在说话）。
	var tail_x := bubble.position.x + 14.0
	var tail_y := bubble.end.y
	var tail := PackedVector2Array([Vector2(tail_x, tail_y),
		Vector2(tail_x + 10.0, tail_y), Vector2(tail_x + 2.0, tail_y + 9.0)])
	c.draw_colored_polygon(tail, Color(hue, 0.45))
	# 三个点：说话中。
	var mid := bubble.get_center()
	for i in 3:
		var dot := mid + Vector2((float(i) - 1.0) * 12.0, -2.0)
		c.draw_circle(dot, 3.0, Color(hue, 0.9))
	# 标题 + 交互提示。
	c.draw_string(ThemeDB.fallback_font, Vector2(rect.position.x + 8, rect.position.y - 6),
		speaker, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(hue, 0.95))
	if near:
		c.draw_string(ThemeDB.fallback_font, Vector2(rect.end.x - 26, rect.position.y - 6),
			"E", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, MINT)
	if one_shot and talked:
		c.draw_string(ThemeDB.fallback_font, Vector2(rect.position.x + 8, rect.end.y - 2),
			"已读", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(EDGE, 0.6))
	draw_caption(c, rect.position + Vector2(8, 14), Color(hue, 0.9))