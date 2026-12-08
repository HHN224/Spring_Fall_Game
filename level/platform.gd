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
