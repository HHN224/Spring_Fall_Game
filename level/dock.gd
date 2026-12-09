@tool
extends "res://level/solid_thing.gd"

## 回收站：踩上去且所有闸板都已击穿就算通关。


func _ready() -> void:
	thin = true
	color = Color("7ef2ce")
	super()


func is_dock() -> bool:
	return true


func terrain_kind() -> String:
	return "dock"


## --- 手绘外观 ---------------------------------------------------------------

## 通关点亮状态，由 stage.gd 的 tick 推送（回收站是静态节点）。
var _lit := false


func set_dock_lit(lit: bool) -> void:
	if lit == _lit:
		return
	_lit = lit
	if visual != null:
		visual.request_redraw()


## 回收站：亭子轮廓 + 站名，全通后从钢灰点亮为薄荷绿。
func draw_on(c: CanvasItem) -> void:
	var rect := art_rect(c)
	var base := Vector2(rect.get_center().x, rect.position.y - 2)
	var glow := Palette.MINT if _lit else Palette.EDGE
	var outline := PackedVector2Array([base + Vector2(-96, 0), base + Vector2(-96, -88),
		base + Vector2(-68, -116), base + Vector2(68, -116), base + Vector2(96, -88),
		base + Vector2(96, 0)])
	c.draw_colored_polygon(outline, Color("112c34"))
	c.draw_polyline(outline, glow, 2.0, true)
	c.draw_line(base + Vector2(-69, -87), base + Vector2(69, -87), glow, 3.0)
	c.draw_string(ThemeDB.fallback_font, base + Vector2(-75, -58), "RECOVERY DOCK",
		HORIZONTAL_ALIGNMENT_CENTER, 150, 15, glow)
	c.draw_line(base + Vector2(-63, -13), base + Vector2(63, -13), glow, 2.0)
	# 底座保持普通平台的画法（钢灰实心条）。
	c.draw_rect(Rect2(rect.position + Vector2(0, 6), rect.size), Color("080f17"))
	c.draw_rect(rect, Color("203643"))
	c.draw_line(rect.position, Vector2(rect.end.x, rect.position.y), Palette.EDGE, 2.0)
	for x in range(int(rect.position.x + 12), int(rect.end.x - 8), 27):
		c.draw_line(Vector2(x, rect.position.y + 7), Vector2(x - 4, rect.end.y - 3),
			Color("34505d"))
