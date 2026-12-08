@tool
extends "res://components/map_component.gd"

## 完全实体平台 / Solid block
##
## Blocks the head and the foot *and* the spring that joins them: the rig cannot
## drag its coil through it. This is the only component that sets blocks_spring(),
## so it is the reference for "you cannot cheat here".
##
## Reading the difference on the test map: a membrane of the same size lets the
## head hop over the wall and drags the foot after it, a solid one refuses.

func blocks_spring() -> bool:
	return true


func paint_visual() -> void:
	visual.set_draw_fn(draw_on)


## 造型：铆接钢板 + 竖向肋条 + SOLID 标注。本地坐标（原点=组件左上角）。
func draw_on(c: CanvasItem) -> void:
	var rect := local_grid_rect()
	c.draw_rect(Rect2(rect.position + Vector2(0, 7), rect.size), Color("070d14"))
	c.draw_rect(rect, Color("2b4655"))
	c.draw_rect(rect, EDGE, false, 1.5)
	# 铆接钢板：和竖井墙同族，但更密。
	var inner := rect.grow(-6.0)
	c.draw_rect(inner, Color("223c49"), false, 1.0)
	var step := 18
	var x := inner.position.x + 8.0
	while x < inner.end.x - 4.0:
		c.draw_line(Vector2(x, inner.position.y + 3), Vector2(x, inner.end.y - 3),
			Color(0.16, 0.26, 0.32, 0.55), 1.0)
		x += step
	for corner in [inner.position, Vector2(inner.end.x, inner.position.y),
			Vector2(inner.position.x, inner.end.y), inner.end]:
		var p: Vector2 = corner + Vector2(-3.0, -3.0) if corner.x > inner.get_center().x else corner + Vector2(3.0, 3.0)
		c.draw_circle(p, 2.0, Color("48697a"))
	top_edge(c, rect, Color("6f95a6"), 2.0)
	c.draw_string(ThemeDB.fallback_font, rect.position + Vector2(6, rect.size.y - 7), "SOLID",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.55, 0.72, 0.80, 0.55))
	draw_caption(c, rect.position + Vector2(6, 16), PALE)
