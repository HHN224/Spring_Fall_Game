@tool
extends "res://level/solid_thing.gd"

const ImpactMeter := preload("res://visual/impact_meter.gd")
var impact_meter := ImpactMeter.new()


func show_impact(mass: float, speed: float) -> void:
	if impact_meter.show_hit(mass, speed, break_energy) and visual != null:
		visual.request_redraw()


func tick_impact(dt: float) -> void:
	if impact_meter.tick(dt) and visual != null:
		visual.request_redraw()


func clear_impact() -> void:
	impact_meter.clear()
	if visual != null:
		visual.request_redraw()

## 裂纹闸板：只有落到它上面的冲击能量够大才会碎。
##
## 能量数值和提示文字都写在**这个节点**上，所以调整关卡就是调检查器，
## 不用再翻关卡脚本。

## 击穿所需的冲击能量（HUD 里的「破板能量」，½mv²/1000）。
@export_range(0.0, 5000.0, 1.0, "or_greater") var break_energy := 250.0
## HUD 右侧显示的闸门名。
@export var title := "校准层"
## HUD 右侧的两行操作提示。
@export_multiline var hint := ""


func _ready() -> void:
	thin = true
	color = Color("ffb476")
	super()


func is_gate() -> bool:
	return true


func terrain_kind() -> String:
	return "solid"


## --- 手绘外观与反馈 ---------------------------------------------------------

## 命中闪光（有冲击但没砸穿时短暂提亮）与「下一道闸门」虚线提示。
## 状态由 stage.gd 的 tick 推送（闸门是静态节点，没有自己的 game 引用）。
var _flash := false
var _guide := false


func set_gate_feedback(flash: bool, guide: bool) -> void:
	if flash == _flash and guide == _guide:
		return
	_flash = flash
	_guide = guide
	if visual != null:
		visual.request_redraw()


## 裂纹闸板：暗红底、两道亮缘、三条裂纹、两端铆钉；被砸但没破的那一下
## 提亮，下一道闸门上方画虚线进度提示。
func draw_on(c: CanvasItem) -> void:
	var rect := art_rect(c)
	var light := Color("ffe7bc") if _flash else color
	var y := rect.position.y
	c.draw_rect(Rect2(rect.position - Vector2(0, 3), rect.size + Vector2(0, 8)),
		Color(1.0, 0.55, 0.27, 0.09))
	c.draw_rect(rect, Color("694338"))
	c.draw_line(rect.position, Vector2(rect.end.x, y), light, 2.0)
	c.draw_line(Vector2(rect.position.x, rect.end.y), rect.end, Color("a3654c"), 2.0)
	for offset: float in [0.20, 0.49, 0.77]:
		var x := rect.position.x + rect.size.x * offset
		var crack := PackedVector2Array([Vector2(x, y + 1), Vector2(x - 8, y + 8),
			Vector2(x + 1, y + 12), Vector2(x - 6, y + 21)])
		c.draw_polyline(crack, Color("291e25"), 3.0, true)
		c.draw_line(crack[1], crack[1] + Vector2(-9, 2), Color("291e25"), 2.0, true)
	for x: float in [rect.position.x + 10.0, rect.end.x - 10.0]:
		c.draw_circle(Vector2(x, y + 11), 2.7, light)
	if _guide:
		var timing := rect.position + Vector2(10, -47)
		c.draw_dashed_line(timing, Vector2(rect.end.x - 10, timing.y),
			Color(light, 0.5), 1.0, 6.0)
	var center := Vector2(rect.get_center().x, rect.end.y + 10)
	c.draw_polyline(PackedVector2Array([center + Vector2(-9, -6), center, center + Vector2(9, -6)]),
		light.darkened(0.2), 1.5, true)
	impact_meter.draw_on(c, rect)
