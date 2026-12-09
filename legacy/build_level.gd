extends SceneTree

## 一次性升级工具：把老的瓦片关卡转成节点关卡。
##
##   godot --headless --path . --script tools/build_level.gd
##
## 读 `level/shaft_map.tscn`（五个 TileMapLayer 房间），写出
## `level/shaft_level.tscn`：每个房间一个 Room 节点，房间下面是 Platform /
## Gate / Dock 场景实例。跑完之后关卡就是纯粹的节点树，策划可以直接拖。
##
## 生成物是普通场景，可以继续在编辑器里改；重跑会覆盖，所以把它当「恢复出厂布局」。

const CELL := 64
const PLATFORM := preload("res://level/platform.tscn")
const GATE := preload("res://level/gate.tscn")
const DOCK := preload("res://level/dock.tscn")
const ROOM := preload("res://level/room.tscn")
const ROOM_SCRIPT := "res://level/shaft_room.gd"
const OUTPUT := "res://level/shaft_level.tscn"

var level: Node2D
var counter := 0


func _initialize() -> void:
	var sample: PackedScene = load("res://level/shaft_map.tscn")
	if sample == null:
		push_error("cannot load the legacy tile map")
		quit(1)
		return
	var map := sample.instantiate()

	level = Node2D.new()
	level.name = "ShaftLevel"

	var walls := Node2D.new()
	walls.name = "Walls"
	_attach(level, walls)

	var room_index := 0
	for child in map.get_children():
		if not child is TileMapLayer:
			continue
		var layer: TileMapLayer = child
		var is_room := layer.get_script() != null \
			and String(layer.get_script().resource_path) == ROOM_SCRIPT
		var host: Node2D
		if is_room:
			room_index += 1
			host = ROOM.instantiate()
			host.name = "Room%02d" % room_index
			host.room_cells = layer.room_cells
			host.camera_cell = layer.camera_cell
			host.checkpoint_cell = layer.checkpoint_cell
			host.title = layer.title
			host.hint = layer.hint
			_attach(level, host)
		else:
			host = walls
		_bake(layer, host)

	var packed := PackedScene.new()
	var error := packed.pack(level)
	if error != OK:
		push_error("pack failed: %d" % error)
		quit(1)
		return
	error = ResourceSaver.save(packed, OUTPUT)
	print("saved %s (%d rooms, %d solids) -> %s" % [OUTPUT, room_index, counter,
		"ok" if error == OK else str(error)])
	map.free()
	level.free()
	quit(0 if error == OK else 1)


## 与旧版运行时完全相同的行程合并：把每一段连续的瓦片压成一个矩形。
func _bake(layer: TileMapLayer, host: Node2D) -> void:
	var is_walls: bool = layer.name == &"Walls"
	for tile in 4:
		var cells: Dictionary = {}
		for cell in layer.get_used_cells_by_id(0, Vector2i(tile, 0)):
			cells[cell] = true
		for cell: Vector2i in cells.keys():
			if not cells.has(cell):
				continue
			var width := 1
			while cells.has(cell + Vector2i(width, 0)):
				width += 1
			var height := 1
			if tile == 0:
				while _has_row(cells, cell + Vector2i(0, height), width):
					height += 1
			for row in height:
				for col in width:
					cells.erase(cell + Vector2i(col, row))
			var at := Vector2(cell * CELL)
			var size := Vector2i(width, height)
			match tile:
				2:
					_gate(host, at, size, layer)
				3:
					_dock(host, at, size)
				_:
					_platform(host, at, size, tile == 1, is_walls and height > 1)


func _has_row(cells: Dictionary, start: Vector2i, width: int) -> bool:
	for col in width:
		if not cells.has(start + Vector2i(col, 0)):
			return false
	return true


func _platform(host: Node2D, at: Vector2, size: Vector2i, shelf: bool, wall: bool) -> void:
	var node: Node2D = PLATFORM.instantiate()
	node.name = "P%03d" % _next()
	node.position = at
	node.cells = size
	node.kind = 1 if shelf else (2 if wall else 0)
	_attach(host, node)


func _gate(host: Node2D, at: Vector2, size: Vector2i, layer: TileMapLayer) -> void:
	var node: Node2D = GATE.instantiate()
	node.name = "Gate%02d" % _next()
	node.position = at
	node.cells = size
	node.break_energy = layer.break_energy
	node.title = layer.title
	node.hint = layer.hint
	_attach(host, node)


func _dock(host: Node2D, at: Vector2, size: Vector2i) -> void:
	var node: Node2D = DOCK.instantiate()
	node.name = "Dock%02d" % _next()
	node.position = at
	node.cells = size
	_attach(host, node)


func _next() -> int:
	counter += 1
	return counter


## 只给「我们自己加进去的那个节点」设 owner。
##
## 千万不要递归进实例内部：Platform/ Gate / Dock 的子节点（Visual、Collision、
## Shape）由它们自己的场景负责。如果在这里也把它们标成关卡场景的节点，打包出来
## 就会是「实例 + 显式写死的同名子节点」，加载时撞名并被重命名。
func _attach(parent: Node, child: Node) -> void:
	parent.add_child(child)
	child.owner = level
