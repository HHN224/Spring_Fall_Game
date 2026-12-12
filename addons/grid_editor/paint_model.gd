extends RefCounted

## 网格作图的纯数据模型：格子 ↔ 节点。
##
## 格子表按**画笔分组**存：`{画笔 id: {格子: true}}`。
## 这一点很关键：同一个格子可能同时有实体墙和冰面（策划往上叠），
## 扁平表「一格一个画笔」会让后画的覆盖先画的，合并时丢格子。
##
## 画笔分两类，用的是同一套模型：
##   - 地形：实心 / 棚架 / 井壁 / 闸门 / 回收站
##   - 组件：13 种地图组件（冰面、粘性平台……）
##
## 因为格子表和节点能互相还原（rasterize / rebuild），关掉编辑器再打开接着画也没问题。
## rebuild 是幂等的：同样的格子集合永远得到同样的节点布局。

const CELL := 16

## 画笔表。
## `kind` 对应 platform.gd 的 Kind 枚举，-1 表示这条画笔不是平台。
## `vmerge` 决定纵向合并：整块/区域型的可以并（实心、缓冲介质…），
## 薄条型的并了会变形（冰面、传送带…），状态型的并了会改玩法（可破碎板、活塞…）。
const BRUSHES := {
	# --- 地形 ---
	"solid": {"vmerge": true, "scene": "res://level/platform.tscn", "kind": 0, "label": "实心地板", "group": "地形", "color": Color(0.23, 0.40, 0.50)},
	"shelf": {"vmerge": true, "scene": "res://level/platform.tscn", "kind": 1, "label": "棚架", "group": "地形", "color": Color(0.30, 0.50, 0.58)},
	"wall": {"vmerge": true, "scene": "res://level/platform.tscn", "kind": 2, "label": "井壁", "group": "地形", "color": Color(0.13, 0.22, 0.28)},
	"gate": {"fixed": true, "scene": "res://level/gate.tscn", "kind": -1, "label": "闸门", "group": "地形", "color": Color(0.85, 0.62, 0.30)},
	"dock": {"fixed": true, "scene": "res://level/dock.tscn", "kind": -1, "label": "回收站", "group": "地形", "color": Color(0.30, 0.72, 0.62)},
	# --- 组件 ---
	"sticky_platform": {"vmerge": true, "scene": "res://components/粘性平台/sticky_platform.tscn", "kind": -1, "label": "粘性平台", "group": "组件", "color": Color(0.55, 0.72, 0.40)},
	"trampoline": {"scene": "res://components/蹦床/trampoline.tscn", "kind": -1, "label": "蹦床", "group": "组件", "color": Color(0.90, 0.45, 0.55)},
	"one_way_platform": {"scene": "res://components/单向平台/one_way_platform.tscn", "kind": -1, "label": "单向平台", "group": "组件", "color": Color(0.45, 0.65, 0.85)},
	"membrane": {"vmerge": true, "scene": "res://components/半透膜/membrane.tscn", "kind": -1, "label": "半透膜", "group": "组件", "color": Color(0.60, 0.50, 0.85)},
	"solid_block": {"vmerge": true, "scene": "res://components/实体平台/solid_block.tscn", "kind": -1, "label": "实体方块", "group": "组件", "color": Color(0.45, 0.50, 0.55)},
	"breakable_platform": {"vmerge": true, "scene": "res://components/可破碎平台/breakable_platform.tscn", "kind": -1, "label": "可破碎板", "group": "组件", "color": Color(0.80, 0.55, 0.35)},
	"impact_plate": {"fixed": true, "scene": "res://components/冲击压力板/impact_plate.tscn", "kind": -1, "label": "冲击压力板", "group": "组件", "color": Color(0.85, 0.35, 0.35)},
	"pushable_block": {"vmerge": true, "scene": "res://components/可移动物块/pushable_block.tscn", "kind": -1, "label": "可移动物块", "group": "组件", "color": Color(0.70, 0.60, 0.35)},
	"ice_floor": {"scene": "res://components/冰面/ice_floor.tscn", "kind": -1, "label": "冰面", "group": "组件", "color": Color(0.60, 0.85, 0.95)},
	"conveyor": {"scene": "res://components/传送带/conveyor.tscn", "kind": -1, "label": "传送带", "group": "组件", "color": Color(0.35, 0.70, 0.75)},
	"damping_medium": {"vmerge": true, "scene": "res://components/缓冲介质/damping_medium.tscn", "kind": -1, "label": "缓冲介质", "group": "组件", "color": Color(0.35, 0.45, 0.70)},
	"piston": {"fixed": true, "scene": "res://components/活塞/piston.tscn", "kind": -1, "label": "活塞", "group": "组件", "color": Color(0.65, 0.65, 0.70)},
	# fixed = 整块组件：一格一格地合并会拆坏它（圆弧会变成一排条、对话点会复制），
	# 所以这类画笔不参与合并/重建，原地保留。
	"圆弧轨道": {"fixed": true, "scene": "res://components/圆弧轨道/arc_track.tscn", "kind": -1, "label": "圆弧轨道", "group": "组件", "color": Color(0.50, 0.62, 0.72)},
	"对话点": {"fixed": true, "scene": "res://components/对话点/talk_point.tscn", "kind": -1, "label": "对话点", "group": "组件", "color": Color(0.62, 0.78, 0.95)},
	"goal_pad": {"fixed": true, "scene": "res://components/目标台/goal_pad.tscn", "kind": -1, "label": "目标台", "group": "组件", "color": Color(0.45, 0.85, 0.55)},
}

const META := "grid_brush"
## 两个基类（solid_thing.gd / map_component.gd）的 `cells` 初值。
##
## 坑：`PackedScene.pack()` 会把「值等于脚本初值」的属性当成默认值**省略**，
## 所以合并出的 2×1 节点在保存后没有 `cells` 行，重新加载时退回场景自己的值
## （冰面 4×1、传送带 3×1…）→ 覆盖的格子变多。合并时避开这个尺寸即可。
const SCRIPT_DEFAULT_CELLS := Vector2i(8, 4)


## 把任意画笔 id 解析成 BRUSHES 里的规范键。
##
## 工程里有两套 id 叫法：
##   - 本文件 / paint_window 用 ascii 键（"damping_medium"）
##   - 同事的 grid_catalog 用**中文目录名**（"缓冲介质"），落进场景的 meta 就是它
## 两边指的其实是同一个场景，所以这里三种写法都认：ascii 键、中文 label、目录名。
static func brush_key(raw: String) -> String:
	if raw == "":
		return ""
	if BRUSHES.has(raw):
		return raw
	for key: String in BRUSHES.keys():
		if String(BRUSHES[key].get("label", "")) == raw:
			return key
	for key: String in BRUSHES.keys():
		var scene := String(BRUSHES[key].get("scene", ""))
		if scene != "" and scene.get_base_dir().get_file() == raw:
			return key
	return ""


## 整块组件：不参与格子级的合并/重建。
##
## 规则：显式 `fixed`，或者**没有 vmerge** 的画笔。
## 没有 vmerge 的包括薄条型（冰面/传送带/蹦床/单向平台…）、状态型（闸门/
## 可破碎板/压力板/活塞/圆弧/对话点/终点线）——它们本来就是「一个组件」，
## 按格子行合并会把它拆成好几条（网格从 64 px 改成 16 px 后尤其明显：
## 原来 1 格高的组件现在 4 格高，按行合并 = 碎成 4 条）。
static func is_fixed(key: String) -> bool:
	return BRUSHES.has(key) and bool(BRUSHES[key].get("fixed", false))


## 薄条/组件型画笔（没有 vmerge）的合并行高 = 组件场景默认高度（格）。
## 例如可破碎板/冰面/传送带默认都是 4 格高：合并时按 4 行一条合并，
## 既能压缩节点数，又不会把一个组件拆成 1 格高的碎条。
static func _band_height(key: String) -> int:
	if not BRUSHES.has(key) or bool(BRUSHES[key].get("vmerge", false)):
		return 1
	return maxi(1, _scene_default_cells(key).y)


## 从容器里已有的作图节点还原出格子表：`{画笔 id: {格子: true}}`。
##
## 只认 `BRUSHES` 里登记过的画笔。放置工具会给**所有**放下的节点打
## `grid_brush` 标记（包括出生点标记那种没有 cells 的节点），所以这里
## 必须过滤掉未知画笔，否则会在 `child.cells` 上直接报错。
static func rasterize(container: Node) -> Dictionary:
	var out: Dictionary = {}
	for child in container.get_children():
		if not child.has_meta(META):
			continue
		# 原样保留场景里的 id 写法（可能是中文目录名），重建时照写回去。
		var brush := String(child.get_meta(META))
		var key := brush_key(brush)
		if key == "" or is_fixed(key):
			continue
		if child.get("cells") == null:
			continue
		if not out.has(brush):
			out[brush] = {}
		var set: Dictionary = out[brush]
		var size: Vector2i = child.cells
		var origin := Vector2i(roundi(child.position.x / CELL), roundi(child.position.y / CELL))
		for y in size.y:
			for x in size.x:
				set[origin + Vector2i(x, y)] = true
	return out


## 合并房间：把「一格一个」的作图节点压成最少的矩形，**保留每个实例的参数**。
##
## 这是「合并格子」按钮和 tools/optimize_rooms.gd 真正调用的入口。
## 和 rasterize+rebuild 的区别：这里按「画笔 + 非默认参数」分组，
## 所以压力板的 channel/threshold、活塞的 mode/axis、传送带的方向……
## 都会原样带到合并后的节点上（用 rebuild 会把这些参数全丢掉，
## 联动/机关就失效了）。
##
## 返回 {before, after, cells}，调用方负责 mark_scene_as_unsaved 和保存。
static func merge_room(container: Node) -> Dictionary:
	var before := 0
	var groups: Dictionary = {}      # 签名 -> {brush, key, props, cells}
	for child in container.get_children():
		if not child.has_meta(META):
			continue
		var brush := String(child.get_meta(META))
		var key := brush_key(brush)
		if key == "" or is_fixed(key) or child.get("cells") == null:
			continue
		before += 1
		if brush == "spawn":
			continue
		var props := _instance_props(child, key)
		var signature := _signature(brush, props)
		if not groups.has(signature):
			groups[signature] = {"brush": brush, "key": key, "props": props, "cells": {}}
		var set: Dictionary = groups[signature]["cells"]
		var size: Vector2i = child.cells
		var origin := Vector2i(roundi(child.position.x / CELL), roundi(child.position.y / CELL))
		for y in size.y:
			for x in size.x:
				set[origin + Vector2i(x, y)] = true

	# 先删旧节点（出生点等未知画笔保留）。
	for child in container.get_children():
		if not child.has_meta(META):
			continue
		var old_key := brush_key(String(child.get_meta(META)))
		if old_key == "" or is_fixed(old_key):
			continue
		container.remove_child(child)
		child.queue_free()

	var after := 0
	var total_cells := 0
	for signature: String in groups.keys():
		var group: Dictionary = groups[signature]
		var brush: String = group["brush"]
		var key: String = group["key"]
		var props: Dictionary = group["props"]
		var set: Dictionary = group["cells"]
		if set.is_empty():
			continue
		total_cells += set.size()
		var vertical := bool(BRUSHES[key].get("vmerge", false))
		var band := _band_height(key)
		var scene_default := _scene_default_cells(key)
		for run: Rect2i in runs(set, vertical, band):
			for piece in _split_script_default(run, scene_default):
				var node := _spawn(container, brush, key, piece)
				if node == null:
					continue
				for prop: String in props.keys():
					node.set(prop, props[prop])
				after += 1
	return {"before": before, "after": after, "cells": total_cells}


## 节点上「和画笔默认值不同」的属性（channel / threshold / mode …）。
## cells 和 kind 由合并逻辑自己按画笔决定，所以排除。
static func _instance_props(node: Node, key: String) -> Dictionary:
	var props: Dictionary = {}
	var scene: PackedScene = load(BRUSHES[key].scene)
	if scene == null:
		return props
	var baseline: Node = scene.instantiate()
	for info in node.get_property_list():
		var usage: int = info.usage
		if not (usage & PROPERTY_USAGE_STORAGE):
			continue
		var name := String(info.name)
		if name in ["cells", "kind", "script", "position", "rotation", "scale",
				"skew", "z_index", "z_as_relative", "visible", "modulate",
				"self_modulate", "show_behind_parent", "texture_repeat",
				"material", "light_mask", "visibility_layer", "process_mode"]:
			continue
		var value = node.get(name)
		if typeof(value) == TYPE_OBJECT:
			continue
		if value == baseline.get(name):
			continue
		props[name] = value
	baseline.free()
	return props


static func _signature(brush: String, props: Dictionary) -> String:
	var keys: Array = props.keys()
	keys.sort()
	var parts := PackedStringArray()
	for k: String in keys:
		parts.append("%s=%s" % [k, var_to_str(props[k])])
	return brush + "|" + ";".join(parts)


## 把格子表写成节点。会先删掉上一轮由作图生成的节点，再按行程合并重新生成。
## 返回生成的节点数。**只删认得出来的画笔格**，出生点标记之类的节点原样保留。
##
## 兼容旧的扁平表（`{格子: 画笔 id}`）：会自动转成分组格式，老调用方不用改。
static func rebuild(container: Node, cells: Dictionary) -> int:
	var grouped := _normalize(cells)
	for child in container.get_children():
		if not child.has_meta(META):
			continue
		var old_key := brush_key(String(child.get_meta(META)))
		if old_key == "" or is_fixed(old_key):
			continue
		container.remove_child(child)
		child.queue_free()

	var created := 0
	for brush: String in grouped.keys():
		var key := brush_key(brush)
		if key == "" or is_fixed(key):
			continue
		var set: Dictionary = grouped[brush]
		if set.is_empty():
			continue
		# 纵向合并按画笔分别配置（BRUSHES 里的 `vmerge`）：
		#   整块/区域型的（实心、缓冲介质、半透膜…）竖直堆叠要并成一块；
		#   薄条型的（冰面、传送带、蹦床、闸门…）纵向合并会把造型拉变形；
		#   状态型的（可破碎板、可移动物块、活塞）合并会改变玩法。
		var vertical := bool(BRUSHES[key].get("vmerge", false))
		var band := _band_height(key)
		var scene_default := _scene_default_cells(key)
		for run: Rect2i in runs(set, vertical, band):
			for piece in _split_script_default(run, scene_default):
				var node := _spawn(container, brush, key, piece)
				if node != null:
					if key == "trampoline":
						node.set("launch_height", 8.0)
					created += 1
	return created


## 合并结果如果正好等于脚本初值（现在是 8×4），对半拆开。
## 这样保存时 `cells` 一定会作为覆盖写出来，重新加载不会退回场景默认尺寸。
static func _split_script_default(run: Rect2i, scene_default: Vector2i) -> Array[Rect2i]:
	var out: Array[Rect2i] = []
	if run.size != SCRIPT_DEFAULT_CELLS or scene_default == SCRIPT_DEFAULT_CELLS:
		out.append(run)
		return out
	# 2×1 → 1×1 + 1×1（和旧行为一致）；8×4 → 4×4 + 4×4。
	var half := maxi(run.size.x / 2, 1)
	out.append(Rect2i(run.position, Vector2i(half, run.size.y)))
	out.append(Rect2i(run.position + Vector2i(half, 0), Vector2i(run.size.x - half, run.size.y)))
	return out


## 画笔场景自己的默认 cells（用于判断 2×1 会不会被 pack 省略）。
static func _scene_default_cells(key: String) -> Vector2i:
	var scene: PackedScene = load(BRUSHES[key].scene)
	if scene == null:
		return SCRIPT_DEFAULT_CELLS
	var probe: Node = scene.instantiate()
	var value: Vector2i = SCRIPT_DEFAULT_CELLS
	if probe.get("cells") != null:
		value = probe.cells
	probe.free()
	return value


## 扁平表 -> 分组表。已经是分组表就原样返回（复制一层）。
static func _normalize(cells: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key in cells.keys():
		var value = cells[key]
		if value is Dictionary:
			# 分组表
			if not out.has(String(key)):
				out[String(key)] = {}
			var src: Dictionary = value
			var dst: Dictionary = out[String(key)]
			for cell: Vector2i in src.keys():
				dst[cell] = true
		else:
			# 扁平表：key 是格子，value 是画笔 id
			var brush := String(value)
			if not out.has(brush):
				out[brush] = {}
			out[brush][key] = true
	return out


## 格子总数（日志、测试用）。
static func cell_count(cells: Dictionary) -> int:
	var total := 0
	for key in cells.keys():
		var value = cells[key]
		if value is Dictionary:
			total += (value as Dictionary).size()
		else:
			total += 1
	return total


## `brush` 是写回场景的原始 id（可能是中文目录名），`key` 是 BRUSHES 的规范键。
static func _spawn(container: Node, brush: String, key: String, run: Rect2i) -> Node:
	var spec: Dictionary = BRUSHES[key]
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
	# 这个函数也会被「节点不在树里」的工具脚本调用，那时根本没有 tree。
	var root: Node = container.owner
	if root == null and container.is_inside_tree():
		var tree := container.get_tree()
		if tree != null:
			root = tree.edited_scene_root
	if root != null and root != node:
		node.owner = root
	return node


## 行程合并：把一堆格子压成尽量少的矩形。
##
## 先横向连成条，`merge_vertical` 为真时再把完全相同的相邻条并成整块。
##
## **先按 (y, x) 排序再扫**：纵向合并只往「下」长，如果按字典原始插入顺序
## 扫到的是最下面那格，它下面没格子就各自成条——同样的格子集合因为节点在
## 文件里的先后顺序不同，会得到 25 个节点而不是 4 个（不幂等）。
## 排序之后结果只取决于格子集合本身。
static func runs(cells: Dictionary, merge_vertical := true, band := 1) -> Array[Rect2i]:
	# 非 vmerge 的组件型画笔：按「组件默认高度」分行合并，避免拆成 1 格碎条。
	if not merge_vertical and band > 1:
		var by_band: Dictionary = {}
		for cell: Vector2i in cells.keys():
			var y0 := floori(float(cell.y) / float(band)) * band
			if not by_band.has(y0):
				by_band[y0] = {}
			(by_band[y0] as Dictionary)[cell] = true
		var band_out: Array[Rect2i] = []
		var band_keys: Array = by_band.keys()
		band_keys.sort()
		for y0 in band_keys:
			var rows := runs(by_band[y0], false, 1)
			rows.sort_custom(func(a: Rect2i, b: Rect2i) -> bool:
				if a.position.y != b.position.y:
					return a.position.y < b.position.y
				return a.position.x < b.position.x)
			var open: Dictionary = {}
			var prev_y := -1000000
			for row in rows:
				# 同一行可能有多个横向 run（中间有洞）：它们不算「换行」。
				if row.position.y > prev_y + 1:
					open.clear()
				prev_y = row.position.y
				var key := "%d:%d" % [row.position.x, row.size.x]
				if open.has(key):
					var idx: int = open[key]
					var rect: Rect2i = band_out[idx]
					rect.size.y += 1
					band_out[idx] = rect
				else:
					band_out.append(row)
					open[key] = band_out.size() - 1
		return band_out
	var pending := cells.duplicate()
	var keys: Array = pending.keys()
	keys.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		if a.y != b.y:
			return a.y < b.y
		return a.x < b.x)
	var out: Array[Rect2i] = []
	for cell: Vector2i in keys:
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
