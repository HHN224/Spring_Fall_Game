@tool
extends Node2D

## 出生点标记。
##
## 策划直接把这个节点拖到「地板那一格」，玩家就会在这一格正上方出生——
## 不用记格坐标，也不容易填进墙里。
##
## 位置吸附到 64 px 网格；它标的是**地板格子**，脚底会落在这个格子的上沿。

const CELL := 64


func is_spawn_point() -> bool:
	return true


func _enter_tree() -> void:
	if Engine.is_editor_hint():
		snap_to_grid()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED and Engine.is_editor_hint():
		snap_to_grid()


func snap_to_grid() -> void:
	var snapped := position.snapped(Vector2(CELL, CELL))
	if position != snapped:
		position = snapped


func _draw() -> void:
	if not Engine.is_editor_hint():
		return
	var cell := Rect2(Vector2.ZERO, Vector2(CELL, CELL))
	draw_rect(cell, Color(0.45, 1.0, 0.8, 0.10))
	draw_rect(cell, Color(0.45, 1.0, 0.8, 0.55), false, 1.0)
	# 小圆点是脚落地的位置（格子上沿往上一个脚半径）。
	draw_circle(Vector2(0, -16), 7.0, Color(0.45, 1.0, 0.8, 0.85))
	draw_string(ThemeDB.fallback_font, Vector2(6, 20), "出生", HORIZONTAL_ALIGNMENT_LEFT,
		-1, 12, Color(0.45, 1.0, 0.8, 0.9))
