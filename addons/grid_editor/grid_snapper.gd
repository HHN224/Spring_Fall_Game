@tool
extends RefCounted

## 统一的网格吸附工具。
##
## 地图以 64 px 为一个格子（和 level/room.gd、components/map_component.gd 的 CELL
## 完全一致）。放置工具和托盘都要做「屏幕/世界坐标 ↔ 格子坐标」的换算，以前各写
## 各的，现在都走这里，保证吸附规则只有一份。
##
## 两条换算方向：
##   - to_cell(world)   世界像素 → 格子坐标（左下取整，即把像素点落进它所在的格子）
##   - to_world(cell)   格子坐标 → 世界像素（格子左上角）
##
## 组件以「左上角」为锚点写 position，所以 to_world 返回的就是格子左上角像素。

const CELL := 16.0


## 世界像素坐标落在哪个格子（floor，和 tile map 的点击一致）。
static func to_cell(world: Vector2) -> Vector2i:
	return Vector2i(floori(world.x / CELL), floori(world.y / CELL))


## 格子左上角的世界像素坐标。
static func to_world(cell: Vector2i) -> Vector2:
	return Vector2(cell) * CELL


## 把世界像素吸附到最近的格子左上角。
static func snap_world(world: Vector2) -> Vector2:
	return to_world(to_cell(world))


## 把一个像素矩形包住的格子范围（左下取整 → 右上取整）。
## 用于放置时把预览框换算成占用的格子。
static func rect_to_cells(rect: Rect2) -> Rect2i:
	var from := to_cell(rect.position)
	var to := to_cell(rect.end - Vector2(0.001, 0.001))
	return Rect2i(from, to - from + Vector2i.ONE)
