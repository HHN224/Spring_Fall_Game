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
