@tool
extends RefCounted

## 放置模式 —— 在编辑器 2D 视图里直接摆放地图组件（方向 A，非弹窗）。
##
## 和旧版「独立作图窗口」最大的不同：这里不抢自己的画布，而是接管编辑器
## 2D 视图的鼠标，在**真正的场景里**预览 + 落地。做法是插件通过
## `_forward_canvas_gui_input` / `_forward_canvas_draw_over_viewport` 两个回调
## 把事件转发给本工具，本工具只负责「算格子、画预览、生成节点」。
##
## 交互（尽量贴近直觉）：
##   - 移动鼠标：跟随一个半透明**预览框**（吸附到 64 px 格子），显示当前画笔造型；
##   - 左键点击：在预览格放一个组件；
##   - 左键按住拖（Shift 不按也行）：连续排（拖到哪排到哪，成矩形/成条）；
##   - Alt + 左键：吸管 —— 点场景里已有的组件，把当前画笔切成它；
##   - 右键点击：擦掉格子上的组件（删除节点）；
##   - Esc：退出放置模式。
##
## 生成的是真实场景节点（带 grid_brush meta + owner），保存 .tscn 后关掉编辑器
## 再打开依然是这些节点，可拖可改。

const CELL := 64.0
const GridSnapper := preload("res://addons/grid_editor/grid_snapper.gd")
const GridCatalog := preload("res://addons/grid_editor/grid_catalog.gd")

## 作图节点标记（和 paint_model.gd 一致，缩放手柄也认它）。
const META := "grid_brush"

## 橡皮擦画笔 id：不是真实组件，点它进入「擦除模式」，左键清空格子。
const ERASER_ID := "__eraser__"

## 预览框颜色。
const PREVIEW_FILL := Color(0.35, 0.95, 1.0, 0.18)
const PREVIEW_EDGE := Color(0.45, 1.0, 0.95, 0.9)

## 画笔变化（吸管触发，反向同步到托盘高亮）。
signal picked(id: String)

var editor: EditorInterface
## 插件设置的刷新回调：指向 EditorPlugin.update_overlays()。
## SubViewport 没有 queue_redraw()，编辑器覆盖层只能靠 update_overlays 刷新。
var on_refresh: Callable = Callable()
## 插件注入的 undo/redo 管理器。get_undo_redo() 是 EditorPlugin 的方法，
## EditorInterface 上没有，所以由插件把自己的实例传进来。
var undo_redo: EditorUndoRedoManager

var _active := false
var _brush := ""          # 当前画笔 id
var _hover_cell := Vector2i.ZERO
var _dragging := false
var _drag_start := Vector2i.ZERO
var _erase := false
var _shift_drag := false          # true=Shift+左键（矩形填充）；false=左键（画笔式跟手）
var _last_paint_cell := Vector2i.ZERO  # 画笔模式上次落子的格子，避免同格重复放置
var _probe: Node2D = null          # 当前画笔的实例化样本（读真实造型尺寸用）
var _probe_brush := ""             # _probe 对应的画笔 id（变了就重新实例化）
# 批量放置：一次左键拖拽（画笔/矩形）的所有节点合并进**一个** undo 动作，
# 而不是每格 commit 一次。这是根治「长按拖拽卡崩」的关键——高频逐格
# commit_action 会在连续 motion 事件里堆积编辑器 UI 刷新，直接卡死。
var _batching := false


## 请求刷新编辑器 2D 视图的覆盖层（预览框）。
func _redraw() -> void:
	if on_refresh.is_valid():
		on_refresh.call()


func is_active() -> bool:
	return _active


## 进入放置模式。
func start(brush_id: String) -> void:
	_active = true
	_brush = brush_id
	_dragging = false
	_erase = false
	_redraw()


## 退出放置模式。
func stop() -> void:
	if _batching:
		_end_batch()
	_active = false
	_dragging = false
	_erase = false
	_redraw()


func set_brush(brush_id: String) -> void:
	_brush = brush_id
	_redraw()


# --- 事件转发（插件把世界坐标交给这里） --------------------------------------
#
# 插件在 _input() 里把「视口屏幕坐标」转成「世界坐标」后，调 handle_pointer_*。
# 这里不做任何坐标转换，收到的一律是世界坐标（单位：像素，1 格 = 64 px）。

## 鼠标移动：更新悬停格，拖拽时画笔式落子（无 Shift）或矩形填充（Shift）。
func handle_pointer_motion(world: Vector2, shift := false) -> bool:
	if not _active:
		return false
	var cell := GridSnapper.to_cell(world)
	if _dragging:
		if _erase or _is_eraser():
			# 擦除拖动（右键擦除 _erase，或左键+托盘橡皮擦 _is_eraser()）：
			# 连续擦除经过的格子（按格子去重），跟手可拐弯。
			if cell != _last_paint_cell:
				_erase_cell(cell)
				_last_paint_cell = cell
				_hover_cell = cell
				_redraw()
		elif _shift_drag:
			# Shift+左键：矩形填充（从起点到当前格）。
			_fill_rect(_drag_start, cell)
		else:
			# 普通左键：画笔式 —— 鼠标进入新格子就放一个，跟手可拐弯画 L 型。
			if cell != _last_paint_cell:
				_place_at(cell)
				_last_paint_cell = cell
				_hover_cell = cell
				_redraw()
	elif cell != _hover_cell:
		_hover_cell = cell
		_redraw()
	return true


## 鼠标按键：左键放/擦、右键擦、Alt+左键吸管、Shift+左键矩形。
func handle_pointer_button(pressed: bool, button_index: int, world: Vector2, alt: bool, shift := false) -> bool:
	if not _active:
		return false
	var left := button_index == MOUSE_BUTTON_LEFT
	var right := button_index == MOUSE_BUTTON_RIGHT

	if left and pressed:
		if alt:
			# 吸管：切画笔到场景里已有的组件。
			_pick(world)
			return true
		_dragging = true
		_erase = false
		_shift_drag = shift
		# 开始批量放置：这一笔（拖拽）的所有节点合并进一个 undo 动作。
		_begin_batch()
		# 起点格必须用「当前鼠标的世界坐标」换算，不能用 _hover_cell（那是上一次
		# motion 的旧悬停格）。否则按下瞬间鼠标已经进入新格子、但 motion 还没处理
		# 到时，起点会放到旧格上 → 表现为「起点的第一个网格没放置」。
		var start_cell := GridSnapper.to_cell(world)
		_drag_start = start_cell
		_hover_cell = start_cell
		_last_paint_cell = start_cell
		if _is_eraser():
			# 橡皮擦：左键清空格子（不生成节点）。
			_erase_cell(start_cell)
		elif shift:
			# Shift+左键：矩形填充（起点一格起步）。
			_fill_rect(start_cell, start_cell)
		else:
			# 普通左键：画笔式，起点先放一个。
			_place_at(start_cell)
		return true
	elif left and not pressed:
		_dragging = false
		_shift_drag = false
		# 结束批量放置：把这一笔的所有节点一次性 commit 进 undo 历史。
		_end_batch()
		# 场景「未保存」标记在松手时统一标一次（批量期间不逐格标，避免整页刷 UI）。
		editor.mark_scene_as_unsaved()
		return true
	elif right and pressed:
		# 右键擦除：删掉格子上的作图节点。
		_erase = true
		_dragging = true
		_shift_drag = false
		_begin_batch()
		var start_cell := GridSnapper.to_cell(world)
		_drag_start = start_cell
		_hover_cell = start_cell
		_last_paint_cell = start_cell
		_erase_cell(start_cell)
		return true
	elif right and not pressed:
		_dragging = false
		_erase = false
		_end_batch()
		editor.mark_scene_as_unsaved()
		return true
	return false


## Esc 退出放置。
func handle_key(keycode: int) -> bool:
	if not _active:
		return false
	if keycode == KEY_ESCAPE:
		stop()
		return true
	return false


# --- 放置动作 ----------------------------------------------------------------

## 开始一次「批量放置」（一次左键拖拽 = 一笔）。create_action 但不 commit，
## 后续 _place_at/_remove_nodes_in 只累积 do/undo，_end_batch 时一次性 commit。
func _begin_batch() -> void:
	if _batching:
		return
	_batching = true
	var scene_root: Node = editor.get_edited_scene_root()
	undo_redo.create_action("画笔放置", 0, scene_root)


## 结束批量放置：把这一笔累积的所有 add/remove 一次性 commit。
func _end_batch() -> void:
	if not _batching:
		return
	_batching = false
	undo_redo.commit_action()


func _fill_rect(a: Vector2i, b: Vector2i) -> void:
	var rect := Rect2i(mini(a.x, b.x), mini(a.y, b.y), absi(b.x - a.x) + 1, absi(b.y - a.y) + 1)
	_hover_cell = b
	# 拖拽时按「每个格子一个组件」铺满；单个组件默认占自己的 cells，但这里
	# 以 1 格为步进，让拖排更像刷格子。落地后由组件自己按 cells 摆放。
	var specs := GridCatalog.brushes()
	var spec := _spec()
	if spec.is_empty():
		return
	# 吸管和普通放置都落成真实节点。
	for y in rect.size.y:
		for x in rect.size.x:
			var cell := rect.position + Vector2i(x, y)
			_place_at(cell)
	_redraw()


func _place_at(cell: Vector2i) -> void:
	var room := _resolve_room()
	if room == null:
		push_warning("[网格作图] 放置失败：找不到 Room 节点（cell=%s）" % cell)
		return
	var spec := _spec()
	if spec.is_empty():
		push_warning("[网格作图] 放置失败：找不到画笔 %s" % _brush)
		return
	var packed: PackedScene = load(String(spec.scene))
	if packed == null:
		push_warning("放置：找不到场景 %s" % spec.scene)
		return
	# 统一按 1×1 放置（和实体方块一致）。薄组件（冰面/传送带）的高由自身
	# grid_rect() 里的 THICKNESS 常量决定，cells 只控制长度，所以 cells=(1,1)
	# 正好得到「长 1 格、高 0.2 格」的薄条，无需特判。
	var cells := Vector2i.ONE
	# 新组件要占的格子范围（cell 是左上角，cells 是宽高）。
	var footprint := Rect2i(cell, cells)
	# 先清掉这些格子上已有的旧组件，保证「新组件替代旧组件」，不叠加。
	_remove_nodes_in(footprint, room)

	# 出生点：一个地图只能有一个。放新的之前，先把房间里已有的出生点全删掉，
	# 这样玩家出生位置永远跟随最新放的那个，不会出现多个出生点互相打架。
	if String(spec.id) == "spawn":
		_remove_spawns_in(room)

	var node: Node2D = packed.instantiate()
	node.name = "%s_%d_%d" % [String(spec.id).replace(" ", "_"), cell.x, cell.y]
	node.position = GridSnapper.to_world(cell)
	if node.get("cells") != null:
		node.set("cells", cells)
	if int(spec.get("kind", -1)) >= 0:
		node.set("kind", int(spec.kind))
	node.set_meta(META, String(spec.id))

	# 编辑器里加节点必须走 undo/redo，并让 owner 指向场景根，否则：
	#   1. 直接 add_child 会被编辑器拒收或加了也不显示；
	#   2. owner 不对，保存 .tscn 时节点不会写进去；
	#   3. undo/redo 无法正确恢复。
	var undo: EditorUndoRedoManager = undo_redo
	var scene_root: Node = editor.get_edited_scene_root()
	var owner_node: Node = scene_root if scene_root != null else room
	# custom_context 显式指定动作归属「当前场景」的 undo 历史。
	if _batching:
		# 批量模式（拖拽中）：只累积 do/undo，不 commit。所有节点在松手时
		# 由 _end_batch() 一次性 commit，只触发一次编辑器 UI 刷新，根治高频
		# 逐格 commit_action 在连续 motion 事件里堆积导致的卡死崩溃。
		undo.add_do_method(room, "add_child", node)
		undo.add_do_method(node, "set_owner", owner_node)
		undo.add_do_reference(node)
		undo.add_undo_method(room, "remove_child", node)
		undo.add_undo_reference(node)
	else:
		undo.create_action("放置 %s" % String(spec.label), 0, scene_root)
		undo.add_do_method(room, "add_child", node)
		undo.add_do_method(node, "set_owner", owner_node)
		undo.add_do_reference(node)
		undo.add_undo_method(room, "remove_child", node)
		undo.add_undo_reference(node)
		undo.commit_action()


## 找出 room 下所有「占用 footprint 任一格子」的作图节点，删除它们。
## 放置（替代旧组件）和右键擦除都用它。返回被删掉的节点列表（供 undo 记录）。
func _remove_nodes_in(footprint: Rect2i, room: Node) -> Array:
	# 先收集，再删除：commit_action 会立即 remove_child，边遍历边删会漏节点/越界。
	var to_remove: Array = []
	for child in room.get_children():
		if not child.has_meta(META):
			continue
		var node := child as Node2D
		if node == null:
			continue
		# 该节点占用的格子范围（世界像素 → 格子）。
		var node_cells: Vector2i = node.get("cells") if node.get("cells") != null else Vector2i.ONE
		var node_rect := Rect2i(
			GridSnapper.to_cell(GridSpace_position(node)),
			node_cells)
		# 和新组件占用的格子有交集 → 旧组件要被替代。
		if node_rect.intersects(footprint):
			to_remove.append(node)

	var removed: Array = []
	for node in to_remove:
		var undo: EditorUndoRedoManager = undo_redo
		var scene_root: Node = editor.get_edited_scene_root()
		if _batching:
			# 批量模式：立即把节点移出场景树（真正删除），只累积 undo 供撤销。
			# 不能把 remove_child 延迟到 commit——那样拖拽擦除经过「多格组件」时，
			# 第一格命中它却没真正删掉（还留在树里），第二格又会命中同一个节点，
			# 反复累积 add_do_method(remove_child)，松手 commit 时对已移除的节点
			# 再次 remove_child 直接崩溃（橡皮擦长按卡崩的根因）。
			# 所以这里手动 remove_child，不再 add_do_method(remove_child)。
			room.remove_child(node)
			undo.add_undo_method(room, "add_child", node)
			undo.add_undo_reference(node)
		else:
			# 单击/右键单点：走完整的 create + commit（do 里的 remove_child 由
			# commit_action 同步执行，节点即时移除）。
			undo.create_action("移除 %s" % node.name, 0, scene_root)
			undo.add_do_method(room, "remove_child", node)
			undo.add_undo_method(room, "add_child", node)
			undo.add_undo_reference(node)
			undo.commit_action()
		removed.append(node)
	return removed


## 删除房间里所有「出生点」节点（spawn_point.gd 的 is_spawn_point）。
## 保证一个地图最多一个出生点：放新的之前先清掉旧的。
func _remove_spawns_in(room: Node) -> void:
	var to_remove: Array = []
	for child in room.get_children():
		if child.has_method("is_spawn_point"):
			to_remove.append(child)
	for node in to_remove:
		var undo: EditorUndoRedoManager = undo_redo
		var scene_root: Node = editor.get_edited_scene_root()
		if _batching:
			room.remove_child(node)
			undo.add_undo_method(room, "add_child", node)
			undo.add_undo_reference(node)
		else:
			undo.create_action("移除出生点 %s" % node.name, 0, scene_root)
			undo.add_do_method(room, "remove_child", node)
			undo.add_undo_method(room, "add_child", node)
			undo.add_undo_reference(node)
			undo.commit_action()


func _erase_cell(cell: Vector2i) -> void:
	var room := _resolve_room()
	if room == null:
		return
	# 擦除这个格子：把占用它的作图节点全删掉（一个格子一个组件，正常只有一个）。
	_remove_nodes_in(Rect2i(cell, Vector2i.ONE), room)


## 吸管：把画笔切成场景里这个位置已有的组件。
func _pick(world: Vector2) -> void:
	var room := _resolve_room()
	if room == null:
		return
	for child in room.get_children():
		if not child.has_meta(META):
			continue
		var node := child as Node2D
		var rect := Rect2(GridSpace_position(node), Vector2(node.get("cells")) * CELL)
		if rect.has_point(world):
			var id := String(child.get_meta(META))
			if GridCatalog.find(id).is_empty():
				continue
			_brush = id
			# 通知插件切托盘高亮。
			picked.emit(id)
			_redraw()
			return


# --- 绘制预览 ----------------------------------------------------------------

func draw_overlay(overlay: CanvasItem) -> void:
	if not _active:
		return
	if _brush == "":
		return
	var xform := _canvas_transform()

	# 橡皮擦模式：画红色高亮框（1×1 格），表示要清空的格子。
	if _is_eraser():
		var rect := Rect2(GridSnapper.to_world(_hover_cell), Vector2.ONE * CELL)
		var tl := xform * rect.position
		var br := xform * rect.end
		var scr := Rect2(tl, br - tl)
		overlay.draw_rect(scr, Color(1.0, 0.3, 0.3, 0.22))
		overlay.draw_rect(scr, Color(1.0, 0.45, 0.45, 0.95), false, 1.5)
		return

	var spec := _spec()
	if spec.is_empty():
		return
	# 预览框用组件的**真实造型尺寸**（薄组件是长条，普通组件是 1×1 方块），
	# 而不是 cells*CELL，这样冰面显示成「长 1 格、高 0.2 格」的薄条。
	var rect := Rect2(GridSnapper.to_world(_hover_cell), _probe_size())
	var top_left := xform * rect.position
	var bottom_right := xform * rect.end
	var screen_rect := Rect2(top_left, bottom_right - top_left)
	overlay.draw_rect(screen_rect, PREVIEW_FILL)
	overlay.draw_rect(screen_rect, PREVIEW_EDGE, false, 1.5)
	# Shift+左键矩形填充时，把起始格到当前格的范围框出来；画笔模式不需要。
	if _dragging and _shift_drag and not _erase:
		var from := xform * GridSnapper.to_world(_drag_start)
		var to := xform * (GridSnapper.to_world(_hover_cell) + Vector2.ONE * CELL)
		overlay.draw_rect(Rect2(from, to - from), Color(1.0, 0.95, 0.5, 0.25), false, 1.0)


# --- 工具 --------------------------------------------------------------------

func _spec() -> Dictionary:
	return GridCatalog.find(_brush)


## 当前画笔的真实世界尺寸（像素）。实例化组件、cells 统一设 (1,1) 后读它的
## grid_rect().size，这样薄组件（冰面/传送带）会返回「长 64、高 16」的薄条，
## 普通组件返回 64×64。预览框用它画，就能精确贴合实际放下去的造型。
func _probe_size() -> Vector2:
	var spec := _spec()
	if spec.is_empty():
		return Vector2.ONE * CELL
	if _probe_brush != _brush or _probe == null:
		_probe_brush = _brush
		_drop_probe()
		var packed: PackedScene = load(String(spec.scene))
		if packed != null:
			var inst := packed.instantiate() as Node2D
			if inst != null:
				if inst.get("cells") != null:
					inst.set("cells", Vector2i.ONE)
				_probe = inst
	if _probe != null and _probe.has_method("grid_rect"):
		var r: Rect2 = _probe.grid_rect()
		if r.size.x > 0.0 and r.size.y > 0.0:
			return r.size
	return Vector2.ONE * CELL


## 当前是否处于橡皮擦（擦除）模式。
func _is_eraser() -> bool:
	return _brush == ERASER_ID


## 编辑器 2D 视图的「最终变换」（世界 → overlay 屏幕坐标）。
##
## 关键：编辑器把缩放/平移封装在 get_final_transform() 里，get_canvas_transform()
## 一直是单位矩阵（origin=(0,0) scale=(1,1)）。所以绘制 overlay 必须用
## final_transform 把世界坐标转成屏幕坐标，否则预览框会整体偏移 + 不随缩放。
func _canvas_transform() -> Transform2D:
	var vp := editor.get_editor_viewport_2d()
	if vp == null:
		return Transform2D.IDENTITY
	return vp.get_final_transform()


func _resolve_room() -> Node2D:
	var selected := editor.get_selection().get_selected_nodes()
	if selected.size() >= 1:
		var node: Node = selected[0]
		while node != null:
			if node.has_method("is_room"):
				return node
			node = node.get_parent()
	var root := editor.get_edited_scene_root()
	if root != null:
		if root.has_method("is_room"):
			return root
		for child in root.get_children():
			if child.has_method("is_room"):
				return child
	return null


## 节点在物理坐标空间的位置（复用 grid_space 的累加逻辑，避免手写错）。
func GridSpace_position(node: Node2D) -> Vector2:
	var offset := node.position
	var cursor: Node = node.get_parent()
	while cursor != null:
		if cursor is Node2D:
			offset += (cursor as Node2D).position
		cursor = cursor.get_parent()
	return offset

## 释放内部缓存的样本节点。
##
## 本工具是 RefCounted，没有 _exit_tree；插件退出时必须显式调用，
## 否则每次换画笔都会漏掉一个组件实例（连带它的 StaticBody2D / Shape2D）。
func dispose() -> void:
	_drop_probe()


func _drop_probe() -> void:
	if _probe != null and is_instance_valid(_probe):
		_probe.free()
	_probe = null
	_probe_brush = ""