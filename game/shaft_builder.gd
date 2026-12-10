extends RefCounted

## 关卡扫描器：把场景树里的节点翻译成运行时数据。
##
## 关卡现在是一棵普通节点树（Room → Platform / Gate / Dock / 组件），所以这里
## 只需要"读"，不需要"烘焙瓦片"：
##
##   rooms        Room 节点（镜头、存档点、标题）
##   checkpoints  每个房间的出生点
##   gates        按树顺序排列的闸门（能量、标题、提示）
##   terrain      所有可碰撞矩形（平台 / 闸门 / 回收站）
##   dock         回收站合并后的矩形
##   components   实现了 is_map_component() 的节点
##
## 两个入口都是静态、无状态的：换一关就是把 root 指向另一个场景。

const CELL := 64
const Room := preload("res://level/room.gd")


## `root` 是关卡根节点（通常是 Level），`foot_radius` 用来把出生点贴到地面。
static func build(root: Node, foot_radius: float) -> Dictionary:
	var terrain: Array[Dictionary] = []
	var rooms: Array[Room] = []
	var gates: Array[Dictionary] = []
	var checkpoints: Array[Vector2] = []
	var dock := Rect2()

	for room_node in root.get_children():
		if room_node.has_method("is_room"):
			rooms.append(room_node)
			checkpoints.append(room_node.spawn_point(foot_radius))

	for node in flatten(root):
		if node.has_method("is_gate"):
			var index := gates.size()
			gates.append({"need": node.break_energy, "max": node.max_break_energy, "name": node.title,
				"tip": String(node.hint).split("\n", false),
				"y": node.body_rect().position.y, "room": _room_of(rooms, node)})
			terrain.append(_entry(node, index))
		elif node.has_method("is_dock"):
			var rect: Rect2 = node.body_rect()
			dock = rect if not dock.has_area() else dock.merge(rect)
			terrain.append(_entry(node, -1))
		elif node.has_method("body_rect"):
			terrain.append(_entry(node, -1))

	return {"terrain": terrain, "rooms": rooms, "gates": gates,
		"checkpoints": checkpoints, "dock": dock}


## 深度优先遍历，顺序即作者在场景里的顺序。
static func flatten(root: Node) -> Array[Node]:
	var found: Array[Node] = []
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		var children := node.get_children()
		for i in range(children.size() - 1, -1, -1):
			var child: Node = children[i]
			if child.has_method("body_rect") or child.has_method("is_map_component"):
				found.append(child)
			else:
				stack.append(child)
	return found


static func _entry(node: Node, gate_index: int) -> Dictionary:
	var kind: String = node.terrain_kind() if node.has_method("terrain_kind") else "solid"
	return {"rect": node.body_rect(), "gate": gate_index,
		"shelf": kind == "shelf", "dock": kind == "dock", "wall": kind == "wall"}


## 闸门属于哪个房间：往上找第一个 Room 祖先。
static func _room_of(rooms: Array, node: Node) -> int:
	var cursor: Node = node.get_parent()
	while cursor != null:
		var index := rooms.find(cursor)
		if index >= 0:
			return index
		cursor = cursor.get_parent()
	return rooms.size() - 1


## Returns {components, blocks, goals}. `game` is handed to every component so it
## can call back into the level.
static func collect(root: Node, game: Node) -> Dictionary:
	var components: Array[Node] = []
	var blocks: Array[Node] = []
	var goals: Array[Node] = []
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		for child in node.get_children():
			if child.has_method("is_map_component"):
				components.append(child)
				if child.is_dynamic():
					blocks.append(child)
				if child.has_method("is_goal"):
					goals.append(child)
				child.prepare(game)
			else:
				stack.append(child)
	return {"components": components, "blocks": blocks, "goals": goals}
