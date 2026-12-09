@tool
extends "res://level/solid_thing.gd"

## 普通平台。Solid 是实心地板，Shelf 是薄棚架，Wall 是井壁（只影响画法和
## 是否算作墙，碰撞都是一个矩形）。

enum Kind { SOLID, SHELF, WALL }

@export_enum("Solid", "Shelf", "Wall") var kind := 0:
	set(value):
		kind = value
		thin = (kind == Kind.SHELF)
		match kind:
			Kind.SHELF: color = Color("2f4a58")
			Kind.WALL: color = Color("1b2f3a")
			_: color = Color("263f4d")
		_refresh()


func terrain_kind() -> String:
	match kind:
		Kind.SHELF: return "shelf"
		Kind.WALL: return "wall"
	return "solid"


func is_platform() -> bool:
	return true


# --- 手绘外观（井道原版画法，移植自旧 shaft_art.gd） -------------------------

## 本地坐标（原点 = 美术槽左上角）。fill 用检查器里的 `color`，所以策划改色
## 外观跟着变；细节线条派生自调色板。
func draw_on(c: CanvasItem) -> void:
	if kind == Kind.WALL:
		_draw_wall(c, art_rect(c))
	else:
		_draw_plate(c, art_rect(c), kind == Kind.SHELF)


## 实心地板 / 薄棚架：投影、描边、斜向划痕；棚架两端加绿色垫条。
func _draw_plate(c: CanvasItem, rect: Rect2, shelf: bool) -> void:
	c.draw_rect(Rect2(rect.position + Vector2(0, 6), rect.size), Color("080f17"))
	c.draw_rect(rect, color)
	c.draw_line(rect.position, Vector2(rect.end.x, rect.position.y), Palette.EDGE, 2.0)
	for x in range(int(rect.position.x + 12), int(rect.end.x - 8), 27):
		c.draw_line(Vector2(x, rect.position.y + 7), Vector2(x - 4, rect.end.y - 3),
			Color("34505d"))
	if shelf:
		var led := Palette.MINT.darkened(0.26)
		c.draw_rect(Rect2(rect.position + Vector2(4, 2), Vector2(12, 2)), led)
		c.draw_rect(Rect2(rect.end - Vector2(16, rect.size.y - 2), Vector2(12, 2)), led)


## 井壁：深色底 + 靠井道内侧的一条亮边 + 每 64 px 一排铆钉。
## 内侧在哪一侧由井壁自己的 x 决定（x < 50 视为左壁）。
func _draw_wall(c: CanvasItem, rect: Rect2) -> void:
	c.draw_rect(rect, color.darkened(0.11))
	var left_wall := stage_position().x < 50.0
	var inner := rect.end.x - 1.0 if left_wall else rect.position.x
	c.draw_line(Vector2(inner, rect.position.y), Vector2(inner, rect.end.y),
		Palette.EDGE, 2.0)
	for y in range(15, int(rect.size.y) - 3, 64):
		c.draw_rect(Rect2(rect.position + Vector2(8, y), Vector2(13, 4)),
			Palette.EDGE.darkened(0.4))
