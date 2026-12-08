extends Node2D

## 井道背景：网格线 + 房间名。
##
## 平台、闸门、回收站已经是独立的场景节点，自己画自己了，所以这里只剩背景。
## 画在世界坐标；父节点 World 负责相机偏移。

var game: Node2D


## 允许两种用法：代码里 `X.new(game)`，或者在场景里作为节点摆好（这时靠往上找）。
func _init(source: Node2D = null) -> void:
	game = source


func _ready() -> void:
	if game == null:
		game = _find_game()


func _find_game() -> Node2D:
	var node := get_parent()
	while node != null:
		if node.has_method("_scan_level"):
			return node
		node = node.get_parent()
	return null


func _draw() -> void:
	if game == null:
		return
	_draw_grid()
	_draw_room_labels()


func _draw_grid() -> void:
	var cell: int = game.CELL
	var top: int = floori(game.camera.y / cell) * cell
	var left: int = floori(game.camera.x / cell) * cell
	var bottom: int = top + int(game.VIEW_SIZE.y) + cell
	var right: int = left + int(game.VIEW_SIZE.x) + cell
	var line := Color(1.0, 1.0, 1.0, 0.05)
	for y in range(top, bottom, cell):
		draw_line(Vector2(left, y), Vector2(right, y), line, 1.0)
	for x in range(left, right, cell):
		draw_line(Vector2(x, top), Vector2(x, bottom), line, 1.0)


func _draw_room_labels() -> void:
	for i in game.rooms.size():
		var room = game.rooms[i]
		var at: Vector2 = game.room_camera(i) + Vector2(100, 128)
		draw_string(game.font, at, "%02d  %s" % [i + 1, room.title],
			HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(0.53, 0.65, 0.68))
