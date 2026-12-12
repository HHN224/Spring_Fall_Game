extends SceneTree

## 组件试验场生成器 / Lab map generator
##
##   godot --headless --path . --script tools/build_lab_map.gd
##
## Writes res://lab/lab_map.tscn: 13 rooms laid out on the same 64 px grid as the
## main shaft, each one a station for a map component (plus a combination room),
## with the shared component nodes already placed and parameterised.
##
## The output is an ordinary scene: open it in the editor, drag the rooms or the
## components around, tune the exported values, and re-run the game. Regenerating
## overwrites the file, so treat the generator as the "reset to factory layout".

## 生成器里的站台数据仍按「1 单位 = 64 px」写，输出时换算成新网格。
const CELL := 64
const GRID := 16
const UNIT_CELLS := 4
const ROOM_W := 12
const ROOM_H := 7
## Each component ships its script and its scene together, so a station is just
## "instantiate components/<folder>/<kind>.tscn". The folders are Chinese for the
## designers; the file names stay ascii so the kind strings in `stations` above
## still work.
const SCENE := "res://components/%s/%s.tscn"
const FOLDER := {
	"sticky_platform": "粘性平台",
	"trampoline": "蹦床",
	"one_way_platform": "单向平台",
	"membrane": "半透膜",
	"solid_block": "实体平台",
	"breakable_platform": "可破碎平台",
	"impact_plate": "冲击压力板",
	"pushable_block": "可移动物块",
	"ice_floor": "冰面",
	"conveyor": "传送带",
	"damping_medium": "缓冲介质",
	"piston": "活塞",
	"goal_pad": "目标台",
	"arc_track": "圆弧轨道",
}
const ROOM := preload("res://level/room.tscn")
const PLATFORM := preload("res://level/platform.tscn")

## Default caption per component kind, so the lab can label everything.
const LABELS := {
	"sticky_platform": "粘性",
	"trampoline": "蹦床",
	"one_way_platform": "单向",
	"membrane": "半透膜",
	"solid_block": "实体",
	"breakable_platform": "裂纹板",
	"impact_plate": "压力板",
	"pushable_block": "物块",
	"ice_floor": "冰面",
	"conveyor": "传送带",
	"damping_medium": "缓冲介质",
	"piston": "活塞",
	"goal_pad": "目标",
	"arc_track": "圆弧",
}

## col, row, title, hint, spawn (room-local cell), parts:
##   [kind, cell position (room-local), cells, extra properties]
var map_root: Node2D
var part_index := 0

var stations := [
	[0, 0, "粘性平台", "头部或脚部碰到琥珀色胶板会被粘住。\n按住 S 蓄力，松开把另一端甩出去；\nC 回收，或朝反方向按 A/D 从墙上揭下来。",
		Vector2i(2, 6), [
			["sticky_platform", Vector2i(2, 1), Vector2i(6, 1), {}],
			["sticky_platform", Vector2i(10, 3), Vector2i(1, 3), {}],
			["solid_block", Vector2i(5, 4), Vector2i(3, 1), {}],
		]],
	[1, 0, "蹦床", "从空中落在苔绿色垫面上会弹到固定高度。\n跳上去顶碎上方那块单向裂纹板。",
		Vector2i(1, 6), [
			["trampoline", Vector2i(1, 6), Vector2i(4, 1), {}],
			["breakable_platform", Vector2i(1, 2), Vector2i(4, 1),
				{"threshold": 170.0, "face": 1}],
			["solid_block", Vector2i(7, 4), Vector2i(4, 1), {}],
		]],
	[2, 0, "单向平台", "从下往上可以直接穿过，\n从上面则会站住。",
		Vector2i(1, 6), [
			["one_way_platform", Vector2i(2, 5), Vector2i(5, 1), {}],
			["one_way_platform", Vector2i(5, 3), Vector2i(5, 1), {}],
		]],
	[0, 1, "半透膜", "膜只挡身体、放行弹簧。\n把头顶过墙顶，按住 C 把脚收过去，\n再落到右边的目标台。",
		Vector2i(1, 6), [
			["membrane", Vector2i(5, 4), Vector2i(1, 2), {}],
			["goal_pad", Vector2i(9, 6), Vector2i(2, 1), {}],
		]],
	[1, 1, "实体平台", "实体连弹簧一起挡：想翻上去，\n线圈会变红并把你卡在墙边。\n从下面走过去，目标台在右边。",
		Vector2i(1, 6), [
			["solid_block", Vector2i(3, 3), Vector2i(5, 1), {}],
			["goal_pad", Vector2i(9, 6), Vector2i(2, 1), {}],
		]],
	[2, 1, "可破碎", "三块阈值不同：120 / 250 / 420。\n自由落体 3 格约 272 能量，\n420 那块要蓄力砸下去。右边竖板从侧面撞。",
		Vector2i(2, 1), [
			["solid_block", Vector2i(1, 1), Vector2i(10, 1), {}],
			["breakable_platform", Vector2i(1, 4), Vector2i(3, 1), {"threshold": 120.0}],
			["breakable_platform", Vector2i(5, 4), Vector2i(3, 1), {"threshold": 250.0}],
			["breakable_platform", Vector2i(9, 4), Vector2i(3, 1), {"threshold": 420.0}],
			["breakable_platform", Vector2i(10, 2), Vector2i(1, 2), {"threshold": 260.0, "face": 2}],
		]],
	[0, 2, "冲击压力板", "踩上圆盘并给出足够冲击，\n就会点亮通道 a。\n活塞弹出、天花板板碎裂。",
		Vector2i(1, 6), [
			["impact_plate", Vector2i(3, 6), Vector2i(2, 1), {"channel": "a", "threshold": 170.0}],
			["piston", Vector2i(8, 6), Vector2i(2, 1),
				{"channel": "a", "axis": 0, "stroke": 3, "mode": 1}],
			["breakable_platform", Vector2i(6, 1), Vector2i(4, 1),
				{"channel": "a", "threshold": 300.0}],
		]],
	[1, 2, "可移动物块", "推它、用头顶它、站上去。\n把台上的箱子推下来，砸碎下面的板。",
		Vector2i(1, 6), [
			["pushable_block", Vector2i(2, 5), Vector2i(1, 1), {"mass": 1.0}],
			["solid_block", Vector2i(3, 4), Vector2i(3, 1), {}],
			["pushable_block", Vector2i(4, 3), Vector2i(1, 1), {"mass": 1.4}],
			["breakable_platform", Vector2i(6, 5), Vector2i(3, 1), {"threshold": 150.0}],
		]],
	[2, 2, "冰面", "摩擦力很低、速度上限更高。\n冲出去以后很难刹车。",
		Vector2i(1, 6), [
			["ice_floor", Vector2i(1, 6), Vector2i(9, 1), {}],
			["solid_block", Vector2i(10, 4), Vector2i(1, 2), {}],
			["pushable_block", Vector2i(3, 5), Vector2i(1, 1), {"mass": 0.8}],
		]],
	[0, 3, "传送带", "站上去会被带走，\n逆着走可以对抗。箱子也会被送走。",
		Vector2i(1, 6), [
			["conveyor", Vector2i(1, 6), Vector2i(4, 1), {"direction": 1, "speed": 210.0}],
			["conveyor", Vector2i(7, 6), Vector2i(4, 1), {"direction": 0, "speed": 210.0}],
			["pushable_block", Vector2i(2, 5), Vector2i(1, 1), {"mass": 1.0}],
		]],
	[1, 3, "缓冲介质", "穿过蓝色介质会迅速掉速，\n重力也被削弱，像在水里。",
		Vector2i(2, 1), [
			["solid_block", Vector2i(1, 1), Vector2i(3, 1), {}],
			["damping_medium", Vector2i(2, 2), Vector2i(7, 5), {"drag": 3.4, "gravity_scale": 0.45}],
		]],
	[2, 3, "活塞", "绿灯亮起时活塞正在伸出。\n被顶起来、被夹住都正常。",
		Vector2i(1, 6), [
			["piston", Vector2i(2, 6), Vector2i(2, 1), {"axis": 0, "stroke": 3, "period": 2.2}],
			["piston", Vector2i(7, 0), Vector2i(2, 1),
				{"axis": 1, "stroke": 3, "period": 2.2, "phase": 0.5}],
		]],
	[0, 4, "圆弧轨道", "走上平台，从凸面圆角坡顺势滑下，正好落进右边的凹面滑道。\n也可以从两块弧面之间的空地直接走进滑道。\n身体会跟着弧面倾斜，倒挂也是自然物理。",
		Vector2i(1, 6), [
			["solid_block", Vector2i(2, 5), Vector2i(1, 1), {}],
			["solid_block", Vector2i(3, 3), Vector2i(2, 1), {}],
			["arc_track", Vector2i(5, 3), Vector2i(3, 3), {"mode": 0, "orientation": 2}],
			["arc_track", Vector2i(9, 4), Vector2i(2, 2), {}],
			["goal_pad", Vector2i(10, 6), Vector2i(2, 1), {}],
		]],
	[1, 4, "组合", "传送带把箱子运进压力板 c，\n压力板击碎天花板并弹出活塞。\n顶上的胶板可以挂住观看。",
		Vector2i(1, 6), [
			["sticky_platform", Vector2i(2, 0), Vector2i(4, 1), {}],
			["conveyor", Vector2i(1, 6), Vector2i(4, 1), {"direction": 1, "speed": 240.0}],
			["pushable_block", Vector2i(2, 5), Vector2i(1, 1), {"mass": 1.2}],
			["impact_plate", Vector2i(7, 6), Vector2i(2, 1), {"channel": "c", "threshold": 120.0}],
			["breakable_platform", Vector2i(6, 1), Vector2i(4, 1),
				{"channel": "c", "threshold": 300.0}],
			["piston", Vector2i(10, 6), Vector2i(2, 1),
				{"channel": "c", "axis": 0, "stroke": 3, "mode": 1}],
		]],
]


func _initialize() -> void:
	var map := Node2D.new()
	map.name = "LabMap"
	map_root = map

	for index in stations.size():
		var data: Array = stations[index]
		var col: int = data[0]
		var row: int = data[1]
		var ox := col * ROOM_W
		var oy := row * ROOM_H
		var spawn: Vector2i = data[4]

		var room: Node2D = ROOM.instantiate()
		room.name = "Room%02d" % (index + 1)
		room.room_cells = Rect2i(ox * UNIT_CELLS, oy * UNIT_CELLS, ROOM_W * UNIT_CELLS, ROOM_H * UNIT_CELLS)
		room.camera_cell = Vector2i(ox * UNIT_CELLS, oy * UNIT_CELLS)
		room.checkpoint_cell = Vector2i((ox + spawn.x) * UNIT_CELLS, (oy + spawn.y) * UNIT_CELLS)
		room.title = data[2]
		room.hint = data[3]
		_attach(map, room)

		# Shell: floor plus two side walls, open ceiling so launches stay visible.
		_platform(room, "Floor", Vector2i(ox, oy + ROOM_H - 1), Vector2i(ROOM_W, 1))
		_platform(room, "WallLeft", Vector2i(ox, oy), Vector2i(1, ROOM_H - 1))
		_platform(room, "WallRight", Vector2i(ox + ROOM_W - 1, oy), Vector2i(1, ROOM_H - 1))

		for part: Array in data[5]:
			var node = _part(part[0], Vector2i(ox, oy) + part[1], part[2], part[3])
			_attach(room, node)

	var packed := PackedScene.new()
	var error := packed.pack(map)
	if error != OK:
		push_error("pack failed: %d" % error)
		quit(1)
		return
	error = ResourceSaver.save(packed, "res://lab/lab_map.tscn")
	print("saved res://lab/lab_map.tscn (%d stations) -> %s" % [stations.size(),
		"ok" if error == OK else str(error)])
	map.free()
	quit(0 if error == OK else 1)


func _platform(parent: Node, node_name: String, at: Vector2i, size: Vector2i) -> void:
	var node: Node2D = PLATFORM.instantiate()
	node.name = node_name
	node.position = Vector2(at) * CELL
	node.cells = size * UNIT_CELLS
	_attach(parent, node)


## 只给「我们自己加进去的那个节点」设 owner。
##
## 不要递归进实例内部：组件 / 平台场景的子节点（Visual、Rod、Collision、Shape）
## 由它们自己的场景负责。递归标 owner 会打包出「实例 + 同名的显式子节点」，
## 加载时就会报「引入节点的名称与场景中已有的节点冲突」。
func _attach(parent: Node, child: Node) -> void:
	parent.add_child(child)
	child.owner = map_root


func _part(kind: String, at: Vector2i, size: Vector2i, props: Dictionary) -> Node2D:
	var folder: String = FOLDER.get(kind, kind)
	var node: Node2D = load(SCENE % [folder, kind]).instantiate()
	part_index += 1
	node.name = "%s%02d" % [kind.capitalize().replace(" ", ""), part_index]
	node.position = Vector2(at) * CELL
	node.cells = size * UNIT_CELLS
	for key in props:
		node.set(key, props[key])
	if not props.has("label") and LABELS.has(kind):
		node.set("label", LABELS[kind])
	return node
