extends RefCounted

## 网格作图的纯数据模型：格子 ↔ 节点。
##
## 作图时插件只维护一张「格子 → 画笔」的表，松手时用这里的 rebuild() 把表
## 变成真正的节点（按行程合并成矩形），所以关卡里留下的仍然是可拖、可改、
## 可换皮的节点。
##
## 画笔分两类，用的是同一套格子模型：
##   - 地形：实心 / 棚架 / 井壁 / 闸门 / 回收站
##   - 组件：13 种地图组件（冰面、粘性平台……）
## 组件按「占满它自己的格子」参与合并：刷 4 格冰面，重建出来就是一块 4 格宽的冰面。
##
## 因为格子表和节点能互相还原（rasterize / rebuild），关掉编辑器再打开接着画也没问题。

const CELL := 64

## 画笔表。`kind` 对应 platform.gd 的 Kind 枚举，-1 表示这条画笔不是平台。
const BRUSHES := {
	# --- 地形 ---
	"solid": {"scene": "res://level/platform.tscn", "kind": 0, "label": "实心地板", "group": "地形", "color": Color(0.23, 0.40, 0.50)},
	"shelf": {"scene": "res://level/platform.tscn", "kind": 1, "label": "棚架", "group": "地形", "color": Color(0.30, 0.50, 0.58)},
	"wall": {"scene": "res://level/platform.tscn", "kind": 2, "label": "井壁", "group": "地形", "color": Color(0.13, 0.22, 0.28)},
	"gate": {"scene": "res://level/gate.tscn", "kind": -1, "label": "闸门", "group": "地形", "color": Color(0.85, 0.62, 0.30)},
	"dock": {"scene": "res://level/dock.tscn", "kind": -1, "label": "回收站", "group": "地形", "color": Color(0.30, 0.72, 0.62)},
	# --- 组件 ---
	"sticky_platform": {"scene": "res://components/粘性平台/sticky_platform.tscn", "kind": -1, "label": "粘性平台", "group": "组件", "color": Color(0.55, 0.72, 0.40)},
	"trampoline": {"scene": "res://components/蹦床/trampoline.tscn", "kind": -1, "label": "蹦床", "group": "组件", "color": Color(0.90, 0.45, 0.55)},
	"one_way_platform": {"scene": "res://components/单向平台/one_way_platform.tscn", "kind": -1, "label": "单向平台", "group": "组件", "color": Color(0.45, 0.65, 0.85)},
	"membrane": {"scene": "res://components/半透膜/membrane.tscn", "kind": -1, "label": "半透膜", "group": "组件", "color": Color(0.60, 0.50, 0.85)},
	"solid_block": {"scene": "res://components/实体平台/solid_block.tscn", "kind": -1, "label": "实体方块", "group": "组件", "color": Color(0.45, 0.50, 0.55)},
	"breakable_platform": {"scene": "res://components/可破碎平台/breakable_platform.tscn", "kind": -1, "label": "可破碎板", "group": "组件", "color": Color(0.80, 0.55, 0.35)},
	"impact_plate": {"scene": "res://components/冲击压力板/impact_plate.tscn", "kind": -1, "label": "冲击压力板", "group": "组件", "color": Color(0.85, 0.35, 0.35)},
	"pushable_block": {"scene": "res://components/可移动物块/pushable_block.tscn", "kind": -1, "label": "可移动物块", "group": "组件", "color": Color(0.70, 0.60, 0.35)},
	"ice_floor": {"scene": "res://components/冰面/ice_floor.tscn", "kind": -1, "label": "冰面", "group": "组件", "color": Color(0.60, 0.85, 0.95)},
	"conveyor": {"scene": "res://components/传送带/conveyor.tscn", "kind": -1, "label": "传送带", "group": "组件", "color": Color(0.35, 0.70, 0.75)},
	"damping_medium": {"scene": "res://components/缓冲介质/damping_medium.tscn", "kind": -1, "label": "缓冲介质", "group": "组件", "color": Color(0.35, 0.45, 0.70)},
	"piston": {"scene": "res://components/活塞/piston.tscn", "kind": -1, "label": "活塞", "group": "组件", "color": Color(0.65, 0.65, 0.70)},
	"goal_pad": {"scene": "res://components/目标台/goal_pad.tscn", "kind": -1, "label": "目标台", "group": "组件", "color": Color(0.45, 0.85, 0.55)},
}

const META := "grid_brush"


## 从容器里已有的作图节点还原出格子表（Vector2i -> 画笔 id）。
static func rasterize(container: Node) -> Dictionary:
	var cells: Dictionary = {}
	for child in container.get_children():
		if not child.has_meta(META):
			continue
		var brush := String(child.get_meta(META))
		var size: Vector2i = child.cells
		var origin := Vector2i(roundi(child.position.x / CELL), roundi(child.position.y / CELL))
		for y in size.y:
			for x in size.x:
				cells[origin + Vector2i(x, y)] = brush
	return cells


## 把格子表写成节点。会先删掉上一轮由作图生成的节点，再按行程合并重新生成。
## 返回生成的节点数。
static func rebuild(container: Node, cells: Dictionary) -> int:
	for child in container.get_children():
		if child.has_meta(META):
			container.remove_child(child)
			child.queue_free()

	var by_brush: Dictionary = {}
	for cell: Vector2i in cells.keys():
		var brush: String = cells[cell]
		if not by_brush.has(brush):
			by_brush[brush] = {}
		by_brush[brush][cell] = true

	var created := 0
	for brush: String in by_brush.keys():
		if not BRUSHES.has(brush):
			continue
		# 只有整块地形才做纵向合并；组件按横条切开，免得一个冰面被拉成 4×3。
		var vertical := brush == "solid" or brush == "wall"
		for run: Rect2i in runs(by_brush[brush], vertical):
			var node := _spawn(container, brush, run)
			if node != null:
				created += 1
	return created


static func _spawn(container: Node, brush: String, run: Rect2i) -> Node:
	var spec: Dictionary = BRUSHES[brush]
	var scene: PackedScene = load(spec.scene)
	if scene == null:
		push_warning("网格作图：找不到场景 %s" % spec.scene)
		return null
	var node: Node2D = scene.instantiate()
	node.name = "%s_%d_%d" % [brush.capitalize(), run.position.x, run.position.y]
	node.position = Vector2(run.position) * CELL
	node.set("cells", run.size)
	if int(spec.kind) >= 0:
		node.set("kind", int(spec.kind))
	node.set_meta(META, brush)
	container.add_child(node)
	# owner 必须是场景根，否则保存时节点不会写进 .tscn。
	var root := container.owner if container.owner != null else container.get_tree().edited_scene_root
	if root != null:
		node.owner = root
	return node


## 行程合并：把一堆格子压成尽量少的矩形。
##
## 先横向连成条，`merge_vertical` 为真时再把完全相同的相邻条并成整块。
## 结果只取决于格子集合，所以重建是幂等的（画两次不会得到不同布局）。
static func runs(cells: Dictionary, merge_vertical := true) -> Array[Rect2i]:
	var pending := cells.duplicate()
	var out: Array[Rect2i] = []
	for cell: Vector2i in pending.keys():
		if not pending.has(cell):
			continue
		var width := 1
		while pending.has(cell + Vector2i(width, 0)):
			width += 1
		var height := 1
		if merge_vertical:
			while _has_row(pending, cell + Vector2i(0, height), width):
				height += 1
		for row in height:
			for col in width:
				pending.erase(cell + Vector2i(col, row))
		out.append(Rect2i(cell, Vector2i(width, height)))
	return out


static func _has_row(cells: Dictionary, start: Vector2i, width: int) -> bool:
	for col in width:
		if not cells.has(start + Vector2i(col, 0)):
			return false
	return true
