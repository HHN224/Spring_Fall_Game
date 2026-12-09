@tool
extends Node2D

## 房间：镜头取景框 + 存档点 + 标题。
##
## 子节点放平台、闸门和组件。**所有坐标都是世界坐标**（房间节点保持在原点），
## 这样搬动子节点时不用换算，扫描器也能直接用 position。
##
## 编辑器里会把房间框、相机框和存档点画出来，方便对位。

const CELL := 16
const GridSpace := preload("res://visual/grid_space.gd")

## 房间边界（地图格，绝对坐标）。
@export var room_cells := Rect2i(0, 0, 48, 28):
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
## 是否继承 gamemod 上 Coilfall 的镜头设置（默认继承）。
## 取消勾选后，用下面的 [member camera_mode] 覆盖这个房间。
@export var inherit_camera := true:
	set(value):
		inherit_camera = value
		queue_redraw()
## 镜头行为（`inherit_camera` 关掉时才生效）。
## 索引和 game.gd 的 camera_mode **完全一致**，避免两套序号搞混。
@export_enum("跟随玩家", "固定取景", "整间房", "整关") var camera_mode := 1:
	set(value):
		camera_mode = value
		queue_redraw()
## 视野尺寸覆盖。留 (0,0) = 用 gamemod 上的全局 camera_size。
@export var camera_size_override := Vector2i.ZERO:
	set(value):
		camera_size_override = Vector2i(maxi(value.x, 0), maxi(value.y, 0))
		queue_redraw()
@export var title := ""
@export_multiline var hint := ""

## 编辑器里是否画辅助线（房间范围框 / 镜头取景框 / 网格）。
## 嫌画面花就关掉；出生点标记和房间名不受影响。
@export var show_guides := true:
	set(value):
		show_guides = value
		queue_redraw()


## 编辑器里读不到 gamemod 的全局设置，预览用工程默认视野。
const EDITOR_VIEW := Vector2i(792, 552)


## 这个房间实际用的视野尺寸：有覆盖用覆盖，否则用调用方给的全局值。
func view_size(global_size := EDITOR_VIEW) -> Vector2i:
	if camera_size_override.x > 0 and camera_size_override.y > 0:
		return camera_size_override
	return global_size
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


## 房间边界的**本地**版本（原点 = Room 节点自己）。
##
## 编辑器 `_draw()` 画在本地坐标系里，儿 region() 是世界坐标——房间被摆在
## Level 里（position ≠ 0）以后，直接用世界矩形画会**多偏移一次自己 position**，
## 于是框和本地网格线永远对不上。绘制一律用本地版本。
func local_region() -> Rect2:
	return Rect2(Vector2(room_cells.position * CELL), Vector2(room_cells.size * CELL))


## 取景框的**本地**版本（编辑器绘制用）。
func local_camera_rect() -> Rect2:
	return Rect2(Vector2(camera_cell * CELL), Vector2(view_size()))


## 房间的取景框（世界像素）。
func camera_rect() -> Rect2:
	return Rect2(camera_point(), Vector2(view_size()))


## 把一块世界区域「完整地」装进屏幕：以屏幕宽高比为基准等比缩放，
## 返回镜头应该覆盖的世界矩形（中心对齐区域中心，四周留 margin）。
##
## 尺度限制在 1×（不放大到糊）到 4×（最多缩到 1/4）之间。
static func fit_view(region: Rect2, screen: Vector2, margin := 32.0) -> Rect2:
	var wanted := region.grow(margin)
	var scale := maxf(wanted.size.x / maxf(screen.x, 1.0), wanted.size.y / maxf(screen.y, 1.0))
	scale = clampf(scale, 1.0, 4.0)
	var world := screen * scale
	return Rect2(wanted.get_center() - world * 0.5, world)


## 跟随模式下把镜头左上角夹在房间范围内，别让取景框跑到房间外面。
func clamp_camera(target: Vector2, size := EDITOR_VIEW) -> Vector2:
	var area := region()
	var rest := area.size - Vector2(size)
	var at := target
	at.x = clampf(at.x, area.position.x, area.position.x + maxf(rest.x, 0.0))
	at.y = clampf(at.y, area.position.y, area.position.y + maxf(rest.y, 0.0))
	return at


func _draw() -> void:
	if not Engine.is_editor_hint() or not show_guides:
		return
	# 全部用**本地坐标**画：Room 摆在 Level 的任意位置时，框才不会多偏移一次。
	var bounds := local_region()
	# ① 网格：让策划看得见自己摆在哪个格子里。
	var line := Color(0.35, 0.75, 0.7, 0.18)
	for x in range(room_cells.position.x, room_cells.end.x + 1):
		var px := float(x * CELL)
		draw_line(Vector2(px, bounds.position.y), Vector2(px, bounds.end.y), line, 1.0)
	for y in range(room_cells.position.y, room_cells.end.y + 1):
		var py := float(y * CELL)
		draw_line(Vector2(bounds.position.x, py), Vector2(bounds.end.x, py), line, 1.0)
	# ② 房间范围框（room_cells）：这个房间自己的格子范围，青色。
	draw_rect(bounds, Color(0.45, 1.0, 0.8, 0.68), false, 1.0)
	# ③ 镜头取景框：
	#    固定取景 = 蓝色；整间房 = 橙色；整关 = 黄色；继承全局 = 灰色虚线（看 gamemod）。
	var frame_color := Color(0.42, 0.70, 1.0, 0.48)
	var dashed := false
	if inherit_camera:
		frame_color = Color(0.62, 0.66, 0.72, 0.42)
		dashed = true
	else:
		match int(camera_mode):
			2:
				frame_color = Color(1.0, 0.65, 0.35, 0.55)   # 整间房
			3:
				frame_color = Color(1.0, 0.85, 0.35, 0.55)   # 整关
			_:
				frame_color = Color(0.42, 0.70, 1.0, 0.48)   # 固定取景
	var frame := local_camera_rect()
	if dashed:
		_dashed_rect(frame, frame_color)
	else:
		draw_rect(frame, frame_color, false, 1.0)
	# 有出生点标记时由标记自己画，这里不再重复画。
	if spawn_marker() == null:
		var local_spawn := Vector2(checkpoint_cell * CELL) - Vector2(0, 16)
		draw_circle(local_spawn, 6.0, Color(0.45, 1.0, 0.8, 0.9))
	if title != "":
		draw_string(ThemeDB.fallback_font, bounds.position + Vector2(8, 18), title,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.6, 0.95, 0.85, 0.9))


## 虚线矩形（继承全局时的取景框提示）。
func _dashed_rect(rect: Rect2, color: Color) -> void:
	var a := rect.position
	var b := Vector2(rect.end.x, rect.position.y)
	var c := rect.end
	var d := Vector2(rect.position.x, rect.end.y)
	draw_dashed_line(a, b, color, 1.0, 6.0)
	draw_dashed_line(b, c, color, 1.0, 6.0)
	draw_dashed_line(c, d, color, 1.0, 6.0)
	draw_dashed_line(d, a, color, 1.0, 6.0)
