extends Node2D

## 编辑网格（16 px）；和物理能量格（64 px）分开。
const GRID_CELL := 16

## 井道背景：旧网格配色 + 岩屑纹理 + 房间铭牌。
##
## 平台、闸门、回收站已经是独立的场景节点，自己画自己了，所以这里只剩背景。
## 画在世界坐标；父节点 World 由 Camera2D 驱动。

const Palette := preload("res://ui/palette.gd")

var game: Node2D
## 岩屑：(x, y, 长度)。种子固定，每次启动纹理一致。
var _flecks: Array[Vector3] = []


## 允许两种用法：代码里 `X.new(game)`，或者在场景里作为节点摆好（这时靠往上找）。
func _init(source: Node2D = null) -> void:
	game = source


func _ready() -> void:
	if game == null:
		game = _find_game()
	_flecks.clear()
	if game == null or game.rooms.is_empty():
		return
	# 岩屑铺在每个房间的区域里（不再写死主井的坐标范围，任何关卡都有纹理）。
	var random := RandomNumberGenerator.new()
	random.seed = 4312
	for room in game.rooms:
		var region: Rect2 = room.region()
		for i in 56:
			_flecks.append(Vector3(
				random.randf_range(region.position.x + 8.0, region.end.x - 8.0),
				random.randf_range(region.position.y + 8.0, region.end.y - 8.0),
				random.randf_range(0.8, 3.2)))


func _find_game() -> Node2D:
	var node := get_parent()
	while node != null:
		if node.has_method("_scan_level"):
			return node
		node = node.get_parent()
	return null


## 本帧取景覆盖的世界矩形：优先用舞台记录的精确矩形（整间房 / 整关模式
## 下它比屏幕像素大，按 VIEW_SIZE 裁剪会把画好的背景切掉）。
func _view() -> Rect2:
	var stage = game.get("_stage") if game != null else null
	if stage != null and stage._camera_rect.size != Vector2.ZERO:
		return Rect2(stage._camera_rect).grow(12.0)
	var size: Vector2 = stage.viewport.size if stage != null and stage.viewport != null \
		else game.VIEW_SIZE
	return Rect2(game.camera, size).grow(12.0)


func _draw() -> void:
	if game == null:
		return
	var view := _view()
	_draw_grid(view)
	for fleck in _flecks:
		var at := Vector2(fleck.x, fleck.y)
		if view.has_point(at):
			draw_rect(Rect2(at, Vector2(fleck.z, 1.0)),
				Color("2e4953") if fleck.z > 2.8 else Color("192c35"))
	_draw_room_labels(view)


func _draw_grid(view: Rect2) -> void:
	var cell: int = GRID_CELL
	var top: int = floori(view.position.y / cell) * cell
	var left: int = floori(view.position.x / cell) * cell
	var bottom: int = ceili(view.end.y)
	var right: int = ceili(view.end.x)
	for y in range(top, bottom, cell):
		draw_line(Vector2(left, y), Vector2(right, y), Color("243943"))
	for x in range(left, right, cell):
		draw_line(Vector2(x, top), Vector2(x, bottom), Color("223640"))


## 房间铭牌：左上角序号（等宽字）+ 房间名，带底板和左侧亮条。
## 只画取景框内的，避免整关模式下把所有铭牌叠在一张画面里。
func _draw_room_labels(view: Rect2) -> void:
	for i in game.rooms.size():
		var room = game.rooms[i]
		var at: Vector2 = game.room_camera(i) + Vector2(100, 128)
		if not view.grow(-8.0).intersects(Rect2(at, Vector2(200, 40))):
			continue
		var width: float = maxf(141.0, 55.0
			+ game.font.get_string_size(room.title, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x)
		draw_rect(Rect2(at - Vector2(12, 22), Vector2(width, 31)), Color("0c1721"))
		draw_rect(Rect2(at - Vector2(12, 22), Vector2(2, 31)), Color("3b6868"))
		draw_string(game.mono, at - Vector2(0, 1), "%02d" % (i + 1),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Palette.MINT.darkened(0.37))
		draw_string(game.font, at + Vector2(31, 0), room.title,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color("86a6ad"))
