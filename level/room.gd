@tool
extends Node2D

## 房间：镜头取景框 + 存档点 + 标题。
##
## 子节点放平台、闸门和组件。**所有坐标都是世界坐标**（房间节点保持在原点），
## 这样搬动子节点时不用换算，扫描器也能直接用 position。
##
## 编辑器里会把房间框、相机框和存档点画出来，方便对位。

const CELL := 64
const GridSpace := preload("res://visual/grid_space.gd")

## 房间边界（地图格，绝对坐标）。
@export var room_cells := Rect2i(0, 0, 12, 7):
	set(value):
		room_cells = value
		queue_redraw()
## 相机取景框左上角（地图格）。
@export var camera_cell := Vector2i.ZERO:
	set(value):
		camera_cell = value
		queue_redraw()
## 存档点（地图格，地板那一行的格子）。
@export var checkpoint_cell := Vector2i.ZERO:
	set(value):
		checkpoint_cell = value
		queue_redraw()
## 这个房间的镜头尺寸（像素）。不同房间可以用不同的取景大小。
@export var camera_size := Vector2i(792, 552):
	set(value):
		camera_size = Vector2i(maxi(value.x, 128), maxi(value.y, 128))
		queue_redraw()
## 镜头是否跟随玩家。
## 关掉：房间用 camera_cell 固定取景（井道风格，镜头在房间之间跳）。
## 打开：镜头以玩家为中心，并夹在房间范围内。
@export var camera_follow := false:
	set(value):
		camera_follow = value
		queue_redraw()
## 跟随的平滑时间（秒）。0 表示硬跟随。
@export_range(0.0, 1.0, 0.01) var camera_smoothing := 0.12
@export var title := ""
@export_multiline var hint := ""
## 勾一下：把 room_cells 自动调整到刚好包住房间里所有平台/组件。
## 策划摆完东西发现「框和内容对不上」时，勾它一下就贴合了。
@export var fit_to_content := false:
	set(value):
		fit_to_content = false
		if value and Engine.is_editor_hint():
			fit_room_to_content()


## 房间里所有带 cells 的子节点合起来占的格子范围（相对房间原点）。
func content_bounds() -> Rect2i:
	var have := false
	var union := Rect2()
	var origin := GridSpace.position_of(self)
	for child in get_children():
		if child.get("cells") == null:
			continue
		var node := child as Node2D
		if node == null:
			continue
		var cell_rect := Rect2(GridSpace.position_of(node) - origin,
			Vector2(node.get("cells")) * CELL)
		union = cell_rect if not have else union.merge(cell_rect)
		have = true
	if not have:
		return room_cells
	var from := Vector2i(floori(union.position.x / CELL), floori(union.position.y / CELL))
	var to := Vector2i(ceili(union.end.x / CELL), ceili(union.end.y / CELL))
	return Rect2i(from, to - from)


## 房间框贴合内容：**只扩不缩**。
##
## 内容伸出框外时把框撑大（这就是「房间显示不全」的成因）；内容比框小时
## 保留原来的框——房间范围是策划定的，不该被一个地板节点压成一条线。
## `move_camera` 为真时镜头框也跟着回到房间左上角。
func fit_room_to_content(move_camera := true) -> void:
	var bounds := content_bounds()
	if bounds.size.x > 0 and bounds.size.y > 0:
		var from := Vector2i(mini(room_cells.position.x, bounds.position.x),
			mini(room_cells.position.y, bounds.position.y))
		var to := Vector2i(maxi(room_cells.end.x, bounds.end.x),
			maxi(room_cells.end.y, bounds.end.y))
		room_cells = Rect2i(from, to - from)
	if move_camera:
		camera_cell = room_cells.position


func is_room() -> bool:
	return true


## 房间区域的左上角（物理坐标空间）。
func camera_point() -> Vector2:
	return GridSpace.position_of(self).snapped(Vector2(CELL, CELL)) + Vector2(camera_cell * CELL)


## 存档点（物理坐标空间），脚底贴地。
##
## 优先用房间里摆好的**出生点标记节点**（`level/spawn_point.tscn`，策划拖动它就行）；
## 没有标记时退回 `checkpoint_cell`（填地板那一格）。
func spawn_point(foot_radius: float) -> Vector2:
	var marker := spawn_marker()
	if marker != null:
		return GridSpace.position_of(marker).snapped(Vector2(CELL, CELL)) - Vector2(0, foot_radius)
	return GridSpace.position_of(self).snapped(Vector2(CELL, CELL)) \
		+ Vector2(checkpoint_cell * CELL) - Vector2(0, foot_radius)


## 房间里的出生点标记（可以放在任意层级）。
func spawn_marker() -> Node2D:
	for child in get_children():
		var found := _find_marker(child)
		if found != null:
			return found
	return null


func _find_marker(node: Node) -> Node2D:
	if node.has_method("is_spawn_point"):
		return node as Node2D
	for child in node.get_children():
		var found := _find_marker(child)
		if found != null:
			return found
	return null


func region() -> Rect2:
	var origin := GridSpace.position_of(self).snapped(Vector2(CELL, CELL))
	return Rect2(origin + Vector2(room_cells.position * CELL), Vector2(room_cells.size * CELL))


## 房间的取景框（世界像素）。
func camera_rect() -> Rect2:
	return Rect2(camera_point(), Vector2(camera_size))


## 跟随模式下把镜头左上角夹在房间范围内，别让取景框跑到房间外面。
func clamp_camera(target: Vector2) -> Vector2:
	var area := region()
	var rest := area.size - Vector2(camera_size)
	var at := target
	at.x = clampf(at.x, area.position.x, area.position.x + maxf(rest.x, 0.0))
	at.y = clampf(at.y, area.position.y, area.position.y + maxf(rest.y, 0.0))
	return at


func _draw() -> void:
	if not Engine.is_editor_hint():
		return
	var bounds := region()
	# 网格：让策划看得见自己摆在哪个格子里。
	var line := Color(0.35, 0.75, 0.7, 0.18)
	for x in range(room_cells.position.x, room_cells.end.x + 1):
		var px := float(x * CELL)
		draw_line(Vector2(px, bounds.position.y), Vector2(px, bounds.end.y), line, 1.0)
	for y in range(room_cells.position.y, room_cells.end.y + 1):
		var py := float(y * CELL)
		draw_line(Vector2(bounds.position.x, py), Vector2(bounds.end.x, py), line, 1.0)
	draw_rect(bounds, Color(0.45, 1.0, 0.8, 0.68), false, 1.0)
	var frame_color := Color(0.42, 0.70, 1.0, 0.48) if not camera_follow else Color(1.0, 0.65, 0.35, 0.55)
	draw_rect(camera_rect(), frame_color, false, 1.0)
	# 有出生点标记时由标记自己画，这里不再重复画。
	if spawn_marker() == null:
		draw_circle(spawn_point(16.0) - Vector2(0, 16), 6.0, Color(0.45, 1.0, 0.8, 0.9))
	if title != "":
		draw_string(ThemeDB.fallback_font, bounds.position + Vector2(8, 18), title,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.6, 0.95, 0.85, 0.9))
