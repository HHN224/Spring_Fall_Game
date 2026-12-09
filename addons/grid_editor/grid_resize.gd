extends RefCounted

## 手柄拖拽的纯数学。插件用它，回归测试也用它——所以「拖多一格会怎样」
## 是可以被断言的，而不是靠手点。

## 根据起始状态、手柄方向、鼠标移动了几格，算出新的 cells 和原点。
##
##   direction  (-1..1, -1..1)，(-1,-1) 是左上角， (1,1) 是右下角
##   steps      鼠标位移换算成格数（可正可负）
##
## 右/下方向只改尺寸；左/上方向在改尺寸的同时移动原点，所以对角保持不动。
static func apply(start_cells: Vector2i, start_position: Vector2, direction: Vector2,
		steps: Vector2, cell: int) -> Dictionary:
	var cells := start_cells
	var origin := start_position
	if direction.x > 0.0:
		cells.x = start_cells.x + int(steps.x)
	elif direction.x < 0.0:
		cells.x = start_cells.x - int(steps.x)
		origin.x = start_position.x + steps.x * cell
	if direction.y > 0.0:
		cells.y = start_cells.y + int(steps.y)
	elif direction.y < 0.0:
		cells.y = start_cells.y - int(steps.y)
		origin.y = start_position.y + steps.y * cell
	return {"cells": Vector2i(maxi(cells.x, 1), maxi(cells.y, 1)), "position": origin}
