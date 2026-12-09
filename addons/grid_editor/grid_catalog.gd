@tool
extends RefCounted

## 画笔登记表 —— 放置模式和托盘共用的「画笔清单」唯一来源。
##
## 组件画笔**自动扫描** `res://components/` 目录：每个子目录是一个组件，
## 目录里的 `*.tscn` 就是它的场景。于是：
##   - 组员以后新增一个组件，只要放进 components/ 一个中文目录 + 一个 .tscn，
##     这里不用改一行代码，托盘和放置模式自动多一个按钮；
##   - 中文名直接取目录名（组员已经把目录名起成了中文）；
##   - 造型不靠色块，靠组件自己的 `draw_on(c)`（第一阶段已移植），托盘和预览
##     都能画出和游戏里一致的样子。
##
## 地形画笔（实心/棚架/井壁/闸门/回收站）不是 components 目录下的组件，
## 走 level/ 下的 scene，这里手工登记，和组件画笔放进同一张表。

const CELL := 16
const GridSnapper := preload("res://addons/grid_editor/grid_snapper.gd")

## 组件目录。扫描它下面每个含 .tscn 的子目录。
const COMPONENTS_DIR := "res://components/"

## 地形画笔。`kind` 对应 platform.gd 的 Kind 枚举；-1 表示不是平台。
## 按用户要求精简：实心地板/井壁统一为「实体方块」，删掉棚架/闸门，
## 回收站改名「终点线」。
const TERRAIN := [
	{"id": "solid", "scene": "res://level/platform.tscn", "kind": 0,
		"label": "实体方块", "group": "地形"},
	{"id": "dock", "scene": "res://level/dock.tscn", "kind": -1,
		"label": "终点线", "group": "地形"},
	{"id": "spawn", "scene": "res://level/spawn_point.tscn", "kind": -1,
		"label": "出生点", "group": "地形"},
]

## 组件画笔：自动扫描结果缓存（字典 id -> spec）。第一次 build() 时填充。
static var _components: Dictionary = {}
static var _built := false


## 画笔项字典的字段：
##   id      String  唯一键（组件用目录名，地形用 "solid" 等）
##   scene   String  场景路径
##   kind    int     平台枚举；组件/非平台为 -1
##   label   String  托盘显示名（组件 = 中文目录名）
##   group   String  "地形" 或 "组件"
##   cells   Vector2i 默认占格（组件从 tscn 读，地形默认 (1,1)）
##   icon    Texture2D  可选，托盘缩略图（这里保留给后续真美术资源）

## 刷新：重扫 components 目录。编辑器里目录变了调用一次即可。
static func refresh() -> void:
	_components.clear()
	_built = false


## 扫描 components/，返回 {id: spec}。结果缓存在 _components。
static func scan_components() -> Dictionary:
	if _built:
		return _components
	_built = true
	var dir := DirAccess.open(COMPONENTS_DIR)
	if dir == null:
		push_warning("网格作图：打不开组件目录 %s" % COMPONENTS_DIR)
		return _components
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if not dir.current_is_dir() or entry.begins_with("."):
			entry = dir.get_next()
			continue
		var spec := _scan_component_dir(entry)
		if not spec.is_empty():
			_components[String(spec.id)] = spec
		entry = dir.get_next()
	dir.list_dir_end()
	return _components


## 扫描单个组件子目录，读出它的 .tscn 场景路径、默认 cells、中文名。
static func _scan_component_dir(dirname: String) -> Dictionary:
	var sub := DirAccess.open(COMPONENTS_DIR.path_join(dirname))
	if sub == null:
		return {}
	var scene := ""
	sub.list_dir_begin()
	var e := sub.get_next()
	while e != "":
		if e.ends_with(".tscn") and not sub.current_is_dir():
			scene = COMPONENTS_DIR.path_join(dirname).path_join(e)
			break
		e = sub.get_next()
	sub.list_dir_end()
	if scene == "":
		return {}
	var cells := _read_default_cells(scene)
	return {
		"id": dirname,
		"scene": scene,
		"kind": -1,
		"label": dirname,
		"group": "组件",
		"cells": cells,
	}


## 从 .tscn 文本里读根节点的 cells 默认值，读不到就 (1,1)。
static func _read_default_cells(scene: String) -> Vector2i:
	var f := FileAccess.open(scene, FileAccess.READ)
	if f == null:
		return Vector2i.ONE
	var text := f.get_as_text()
	f.close()
	var re := RegEx.new()
	re.compile("cells\\s*=\\s*Vector2i\\(\\s*(\\d+)\\s*,\\s*(\\d+)\\s*\\)")
	var m := re.search(text)
	if m == null:
		return Vector2i.ONE
	return Vector2i(int(m.get_string(1)), int(m.get_string(2)))


## 完整画笔表（地形 + 组件），按「组 → 名字」排好序。
## 托盘和放置工具都调这个拿清单，保证两边看到的是同一份。
static func brushes() -> Array:
	var out: Array = []
	for terrain in TERRAIN:
		var spec: Dictionary = terrain.duplicate()
		if not spec.has("cells"):
			spec["cells"] = Vector2i.ONE
		out.append(spec)
	for id: String in scan_components().keys():
		out.append(scan_components()[id])
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ga := String(a.group)
		var gb := String(b.group)
		if ga != gb:
			return ga < gb
		return String(a.label) < String(b.label))
	return out


## 按 id 查画笔。找不到返回空字典。
static func find(id: String) -> Dictionary:
	for spec in brushes():
		if String(spec.id) == id:
			return spec
	return {}
