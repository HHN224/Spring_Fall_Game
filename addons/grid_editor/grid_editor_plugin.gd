@tool
extends EditorPlugin

## 网格编辑器插件。
##
## 两件事：
##   1. **缩放手柄**：选中任何带 `cells` 的节点，八个方向的手柄可以按格拉伸。
##   2. **放置模式**（方向 A，非弹窗）：点底部托盘的组件按钮，直接在编辑器 2D
##      视图里摆放地图组件——鼠标移动出半透明预览框（吸附 64 px 格子），左键放下，
##      拖拽连排，Alt 吸管，右键擦除。生成的是真实场景节点，可拖可改。
##
## 托盘（component_palette.gd）列出所有画笔：地形（平台/闸门/回收站）+ 组件
## （自动扫描 components/ 目录）。每个按钮带造型缩略图 + 中文名，点击高亮。

const CELL := 16.0
const HANDLE_SIZE := 7.0
const HIT_RADIUS := 11.0

const DIRECTIONS := [
	Vector2(-1, -1), Vector2(0, -1), Vector2(1, -1),
	Vector2(-1, 0), Vector2(1, 0),
	Vector2(-1, 1), Vector2(0, 1), Vector2(1, 1),
]

const GridResize := preload("res://addons/grid_editor/grid_resize.gd")
const GridCatalog := preload("res://addons/grid_editor/grid_catalog.gd")
const Palette := preload("res://addons/grid_editor/component_palette.gd")
const Placement := preload("res://addons/grid_editor/placement_tool.gd")
const PaintModel := preload("res://addons/grid_editor/paint_model.gd")
const PaintWindow := preload("res://addons/grid_editor/paint_window.gd")

## 房间模板。它被所有关卡当实例用，在里面画等于一次性改掉所有房间，
## 所以放置时要显式警告。
const ROOM_TEMPLATE := "res://level/room.tscn"

# --- 缩放手柄状态 ------------------------------------------------------------

var _target: Node2D = null
var _dragging := false
var _direction := Vector2.ZERO
var _grab_world := Vector2.ZERO
var _start_cells := Vector2i.ONE
var _start_position := Vector2.ZERO

# --- UI / 放置状态 -----------------------------------------------------------

var _panel: Control = null
var _palette: Control = null
var _status: Label = null
var _toolbar_button: Button = null
var _placement: Placement
var _window: Window

# --- 图形化连线 -------------------------------------------------------------
var _link_mode := false
var _link_button: CheckButton = null
## 连线的第一个端点（再点另一个组件就绑定）。
var _link_source: Node2D = null


func _enter_tree() -> void:
	var selection := get_editor_interface().get_selection()
	if not selection.selection_changed.is_connected(_on_selection_changed):
		selection.selection_changed.connect(_on_selection_changed)
	_placement = Placement.new()
	_placement.undo_redo = get_undo_redo()
	_placement.picked.connect(_on_brush_changed)
	scene_changed.connect(_on_edited_scene_changed)
	_build_panel()
	_on_selection_changed()
	# 关键：这两个 API 让插件在「没有选中节点」时也持续收到输入和绘制回调。
	#   - set_input_event_forwarding_always_enabled(): _forward_canvas_gui_input 始终被调用
	#   - set_force_draw_over_forwarding_enabled():   _forward_canvas_force_draw_over_viewport 始终被调用
	# 否则 _handles/_edit 是「上下文编辑器」机制，没选中节点时回调根本不会触发（Godot #75050）。
	set_input_event_forwarding_always_enabled()
	set_force_draw_over_forwarding_enabled()
	print("[网格作图] 插件已加载 · 点底部托盘组件按钮，在 2D 视图里直接放置")


func _exit_tree() -> void:
	if _window != null:
		_window.queue_free()
		_window = null
	if _placement != null:
		_placement.cancel_stroke()
		_placement = null
	if _panel != null:
		remove_control_from_bottom_panel(_panel)
		_panel.queue_free()
		_panel = null
	if _toolbar_button != null:
		remove_control_from_container(CONTAINER_CANVAS_EDITOR_MENU, _toolbar_button)
		_toolbar_button.queue_free()
		_toolbar_button = null


# --- 面板 -------------------------------------------------------------------

func _build_panel() -> void:
	_panel = VBoxContainer.new()
	_panel.name = "网格作图"

	# 顶栏：状态 + 退出放置。
	var bar := HBoxContainer.new()
	_panel.add_child(bar)

	_status = Label.new()
	_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	bar.add_child(_status)

	bar.add_child(VSeparator.new())

	var merge_button := Button.new()
	merge_button.text = "合并格子"
	merge_button.tooltip_text = "把一格一个的节点合成最少的矩形。\n放置工具是逐格落节点的，画大片区域后点一下，房间就不会卡。"
	merge_button.pressed.connect(_merge_room)
	bar.add_child(merge_button)

	var paint_window_button := Button.new()
	paint_window_button.text = "独立作图窗口"
	paint_window_button.pressed.connect(_open_paint_window)
	bar.add_child(paint_window_button)

	bar.add_child(VSeparator.new())

	_link_button = CheckButton.new()
	_link_button.text = "连线"
	_link_button.tooltip_text = "图形化绑定通道：点第一个组件 → 点第二个组件。\n两者会被设成同一个 channel，不需要再手输名字。"
	_link_button.toggled.connect(_on_link_toggled)
	bar.add_child(_link_button)

	bar.add_child(VSeparator.new())

	var exit_button := Button.new()
	exit_button.text = "退出放置模式"
	exit_button.tooltip_text = "结束放置模式，回到普通选择（快捷键 Esc）"
	exit_button.pressed.connect(_cancel_placement)
	bar.add_child(exit_button)

	# 托盘：造型 + 名字的画笔按钮。
	_palette = Palette.new()
	_palette.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_panel.add_child(_palette)

	add_control_to_bottom_panel(_panel, "网格作图")

	# 2D 视图菜单栏的入口按钮。
	_toolbar_button = Button.new()
	_toolbar_button.text = "网格作图"
	_toolbar_button.tooltip_text = "在 2D 视图里放置地图组件（托盘在底部面板）"
	_toolbar_button.pressed.connect(_focus_palette)
	add_control_to_container(CONTAINER_CANVAS_EDITOR_MENU, _toolbar_button)

	# 托盘信号 → 放置模式。
	_palette.brush_changed.connect(_on_brush_changed)
	_palette.placement_cancelled.connect(_cancel_placement)


func _focus_palette() -> void:
	make_bottom_panel_item_visible(_panel)


func _on_brush_changed(id: String) -> void:
	if _link_mode:
		_on_link_toggled(false)
	_placement.cancel_stroke()
	_placement.brush_id = id
	_palette.select_id(id)
	_update_status()
	update_overlays()


func _cancel_placement() -> void:
	_on_brush_changed("")


func _on_edited_scene_changed(_root: Node) -> void:
	_cancel_placement()


func _open_paint_window() -> void:
	var room := _resolve_room()
	if room == null:
		return
	_cancel_placement()
	if _window == null or not is_instance_valid(_window):
		_window = PaintWindow.new()
		add_child(_window)
	_window.editor = get_editor_interface()
	_window.open(room)


func _count(room: Node) -> int:
	var total := 0
	for child in room.get_children():
		if child.has_meta("grid_brush"):
			total += 1
	return total


func _update_status() -> void:
	if _status == null:
		return
	if _link_mode:
		var source := ""
		if _link_source != null and is_instance_valid(_link_source):
			source = "（起点：%s）" % _link_source.name
		_status.text = "连线 %s｜点两个组件绑定同一通道 · 右键解绑 · Esc 退出" % source
		return
	var room := _resolve_room()
	if room == null:
		_status.text = "先选中一个 Room（单房间场景直接点托盘即可）"
		return
	if _placement != null and not _placement.brush_id.is_empty():
		if _palette.current_id == "__eraser__":
			_status.text = "橡皮擦 ｜ 左键点/拖 清空格子 · Esc 退出"
		else:
			var spec := GridCatalog.find(_palette.current_id)
			var name := String(spec.get("label", _palette.current_id))
			_status.text = "放置：%s ｜ 左键画笔（跟手）· Shift+左键矩形 · Alt 吸管 · 右键擦 · Esc 退出" % name
	else:
		_status.text = "当前房间：%s ｜ 作图节点 %d 个" % [room.name, _count(room)]


func _resolve_room() -> Node2D:
	var selected := get_editor_interface().get_selection().get_selected_nodes()
	if selected.size() >= 1:
		var node: Node = selected[0]
		while node != null:
			if node.has_method("is_room"):
				return node
			node = node.get_parent()
	var root := get_editor_interface().get_edited_scene_root()
	if root != null:
		if root.has_method("is_room"):
			return root
		var only_room: Node2D
		for child in root.find_children("*", "Node2D", true, false):
			if child.has_method("is_room"):
				if only_room != null:
					return null
				only_room = child
		return only_room
	return null


# --- 缩放手柄 ---------------------------------------------------------------

func _on_selection_changed() -> void:
	_dragging = false
	_target = null
	var selected := get_editor_interface().get_selection().get_selected_nodes()
	if selected.size() == 1 and selected[0] is Node2D:
		var node: Node2D = selected[0]
		if node.has_method("grid_rect") and node.get("cells") != null:
			_target = node
	_update_status()
	update_overlays()


func _canvas_transform() -> Transform2D:
	var viewport := get_editor_interface().get_editor_viewport_2d()
	if viewport == null:
		return Transform2D.IDENTITY
	# 关键：编辑器把缩放/平移封装在 get_final_transform() 里，get_canvas_transform()
	# 恒为单位矩阵。绘制 overlay（预览框 + 缩放手柄）都必须用 final_transform，
	# 否则会偏移 + 不随缩放（与 placement_tool.gd 里同一结论，Godot 论坛 #75075）。
	return viewport.get_final_transform()


func _to_world(screen_position: Vector2) -> Vector2:
	return _canvas_transform().affine_inverse() * screen_position


## 告诉编辑器「我要接管 2D 视图的输入和绘制」。
##
## 关键：必须**始终返回 true**。如果按节点类型判断（如 `object is Node2D`），
## 那么没选中节点、多选、或选中非 Node2D 时，_forward_canvas_gui_input /
## _forward_canvas_draw_over_viewport 都不会被调用（Godot #103071）。
## 放置模式本来就该在「没选中任何东西」时也能画，所以无条件接管，
## 再在事件处理里自行判断要不要消费。
func _handles(_object: Object) -> bool:
	return true


func _edit(_object: Object) -> void:
	pass


func _forward_canvas_gui_input(event: InputEvent) -> bool:
	if _link_mode:
		return _link_input(event)
	if _placement == null or _placement.brush_id.is_empty():
		return _handle_resize_input(event)
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_cancel_placement()
		return true
	var room := _resolve_room()
	if event is InputEventMouseMotion:
		if _placement.handle_motion(room, _to_world(event.position)):
			update_overlays()
	elif event is InputEventMouseButton and not (event.pressed and Input.is_physical_key_pressed(KEY_SPACE)):
		if _placement.handle_button(room, get_editor_interface().get_edited_scene_root(),
				event, _to_world(event.position)):
			_update_status()
			update_overlays()
			return true
	return false


func _handle_resize_input(event: InputEvent) -> bool:
	if not _is_target_valid():
		return false
	# 放置模式下不处理缩放手柄：避免和放置输入打架。
	if _placement != null and not _placement.brush_id.is_empty():
		return false
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			var hit := _handle_at(_to_world(event.position))
			if hit != Vector2.ZERO:
				_dragging = true
				_direction = hit
				_grab_world = _to_world(event.position)
				_start_cells = _target.get("cells")
				_start_position = _target.position
				return true
		elif _dragging:
			_dragging = false
			get_editor_interface().mark_scene_as_unsaved()
			update_overlays()
			return true
	elif event is InputEventMouseMotion and _dragging:
		_drag_to(_to_world(event.position))
		return true
	return false


func _drag_to(world: Vector2) -> void:
	var steps: Vector2 = ((world - _grab_world) / CELL).round()
	var result := GridResize.apply(_start_cells, _start_position, _direction, steps, int(CELL))
	_target.set("cells", result.cells)
	_target.position = result.position
	update_overlays()


func _handle_at(world: Vector2) -> Vector2:
	if not _is_target_valid():
		return Vector2.ZERO
	var rect: Rect2 = _target.grid_rect()
	for direction in DIRECTIONS:
		if world.distance_to(_handle_point(rect, direction)) <= HIT_RADIUS:
			return direction
	return Vector2.ZERO


func _is_target_valid() -> bool:
	return _target != null and is_instance_valid(_target) and _target.is_inside_tree()


## 编辑器转发画布覆盖层绘制：只画缩放手柄（预览框走 force 层）。
## 放置画笔时隐藏缩放手柄。
func _forward_canvas_draw_over_viewport(overlay: Control) -> void:
	if not _is_target_valid():
		return
	if _placement != null and not _placement.brush_id.is_empty():
		return
	var xform := _canvas_transform()
	var rect: Rect2 = _target.grid_rect()
	var corners := [
		xform * rect.position,
		xform * Vector2(rect.end.x, rect.position.y),
		xform * rect.end,
		xform * Vector2(rect.position.x, rect.end.y),
	]
	var outline := Color(0.35, 0.95, 1.0, 0.85)
	for i in 4:
		overlay.draw_line(corners[i], corners[(i + 1) % 4], outline, 1.0)
	for direction in DIRECTIONS:
		var at: Vector2 = xform * _handle_point(rect, direction)
		overlay.draw_rect(
			Rect2(at - Vector2.ONE * HANDLE_SIZE * 0.5, Vector2.ONE * HANDLE_SIZE),
			Color(0.92, 0.97, 1.0, 1.0))


## 强制绘制层：无论选中状态如何都调用，预览框画在这里最稳。
func _forward_canvas_force_draw_over_viewport(overlay: Control) -> void:
	if _placement != null and not _placement.brush_id.is_empty():
		_placement.draw_overlay(overlay, _resolve_room(), _canvas_transform())
	if _link_mode:
		_draw_links(overlay)


# --- 图形化连线 -------------------------------------------------------------

func _on_link_toggled(pressed: bool) -> void:
	_link_mode = pressed
	_link_source = null
	if pressed and _placement != null:
		# 连线模式和放置模式互斥，避免两个工具抢同一次点击。
		_placement.cancel_stroke()
		_placement.brush_id = ""
		if _palette != null and _palette.has_method("clear_selection"):
			_palette.clear_selection()
	if _link_button != null and _link_button.button_pressed != pressed:
		_link_button.set_pressed_no_signal(pressed)
	print("[网格作图] 连线模式 %s" % ("开：点两个组件绑定通道" if pressed else "关"))
	_update_status()
	update_overlays()


## 连线模式下的鼠标/键盘。返回 true 表示消费掉，不再走放置模式。
func _link_input(event: InputEvent) -> bool:
	if event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and k.keycode == KEY_ESCAPE:
			_on_link_toggled(false)
			return true
		return false
	if event is InputEventMouseButton:
		var b := event as InputEventMouseButton
		if not b.pressed:
			return false
		var mouse := _to_world(b.position)
		if b.button_index == MOUSE_BUTTON_LEFT:
			_link_click(mouse)
			return true
		if b.button_index == MOUSE_BUTTON_RIGHT:
			_link_unbind(mouse)
			return true
	return false


func _link_click(world: Vector2) -> void:
	var node := _component_at(world)
	if node == null:
		_link_source = null
		_update_status()
		update_overlays()
		return
	if _link_source == null or not is_instance_valid(_link_source):
		_link_source = node
		print("[网格作图] 连线起点：%s" % node.name)
		_update_status()
		update_overlays()
		return
	_bind(_link_source, node)


## 把两个组件绑成同一个通道。已有通道就沿用，没有就自动生成一个。
func _bind(a: Node2D, b: Node2D) -> void:
	if a == b:
		return
	var channel := String(a.get("channel"))
	if channel == "":
		channel = String(b.get("channel"))
	if channel == "":
		channel = _next_channel()
	_apply_channel([[a, channel], [b, channel]], "绑定通道 " + channel)
	_link_source = null
	print("[网格作图] 已连线：%s ↔ %s（通道 %s）" % [a.name, b.name, channel])
	_update_status()
	update_overlays()


func _link_unbind(world: Vector2) -> void:
	var node := _component_at(world)
	if node == null:
		return
	var was := String(node.get("channel"))
	if was == "":
		return
	_apply_channel([[node, ""]], "解除连线")
	print("[网格作图] 已解绑：%s（原通道 %s）" % [node.name, was])
	update_overlays()


## 用 UndoRedo 改通道：一次操作里改多个节点也能一步撤销。
func _apply_channel(entries: Array, label: String) -> void:
	var ur := get_undo_redo()
	ur.create_action(label)
	for entry in entries:
		var node: Node = entry[0]
		var value: String = entry[1]
		ur.add_do_property(node, "channel", value)
		ur.add_undo_property(node, "channel", String(node.get("channel")))
	ur.commit_action()
	get_editor_interface().mark_scene_as_unsaved()


## 鼠标下的组件（当前房间内、带 channel 属性、有 grid_rect 的节点）。
func _component_at(world: Vector2) -> Node2D:
	for node in _room_components(_resolve_room()):
		if node.grid_rect().has_point(world):
			return node
	return null


## 房间里的所有可连线组件（递归，跳过没有 channel 的节点）。
func _room_components(room: Node) -> Array[Node2D]:
	var out: Array[Node2D] = []
	if room == null:
		return out
	_collect_components(room, out)
	return out


func _collect_components(node: Node, out: Array[Node2D]) -> void:
	for child in node.get_children():
		if child is Node2D and child.get("channel") != null and child.has_method("grid_rect"):
			out.append(child)
		_collect_components(child, out)


## 找一个没被占用的通道名。
func _next_channel() -> String:
	var used := {}
	for node in _room_components(_resolve_room()):
		var ch := String(node.get("channel"))
		if ch != "":
			used[ch] = true
	for i in range(1, 100):
		var candidate := "ch%d" % i
		if not used.has(candidate):
			return candidate
	return "ch"


## 画现有的连线 + 起点高亮 + 操作提示。
func _draw_links(overlay: Control) -> void:
	var xform := _canvas_transform()
	var groups := {}
	for node in _room_components(_resolve_room()):
		var ch := String(node.get("channel"))
		if ch == "":
			continue
		if not groups.has(ch):
			groups[ch] = []
		groups[ch].append(node)
	for ch: String in groups.keys():
		var list: Array = groups[ch]
		if list.size() < 2:
			continue
		var hue := _channel_color(ch)
		var hub: Node2D = list[0]
		var hub_at: Vector2 = xform * hub.grid_rect().get_center()
		for i in range(1, list.size()):
			var at: Vector2 = xform * (list[i] as Node2D).grid_rect().get_center()
			overlay.draw_line(hub_at, at, hue, 2.0)
			overlay.draw_circle(at, 3.5, hue)
		overlay.draw_circle(hub_at, 4.5, hue)
		overlay.draw_string(ThemeDB.fallback_font, hub_at + Vector2(7, -7), ch,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 12, hue)
	if _link_source != null and is_instance_valid(_link_source):
		var r: Rect2 = _link_source.grid_rect()
		var p0: Vector2 = xform * r.position
		var p1: Vector2 = xform * r.end
		overlay.draw_rect(Rect2(p0, p1 - p0), Color(1.0, 0.85, 0.3), false, 2.0)
	overlay.draw_string(ThemeDB.fallback_font, Vector2(12, 22),
		"连线模式：点第一个组件 → 点第二个组件绑定 ｜ 右键解绑 ｜ Esc 退出",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.6, 1.0, 0.9))


## 通道颜色：同一个通道永远同一个颜色，方便肉眼分辨。
func _channel_color(ch: String) -> Color:
	var h := float(absi(ch.hash()) % 360) / 360.0
	return Color.from_hsv(h, 0.55, 1.0)


func _handle_point(rect: Rect2, direction: Vector2) -> Vector2:
	return rect.position + (direction + Vector2.ONE) * 0.5 * rect.size

## 把当前房间「一格一个」的作图节点合并成最少的矩形。
##
## 放置工具是逐格落节点的：画一大片缓冲介质就是几百个节点（每个都带
## StaticBody2D + Shape + tick），实测能把房间拖到 43 ms/帧。这个按钮按行程
## 合并，同样的画面只剩几十个节点（约 6.9 ms/帧）。
func _merge_room() -> void:
	var room := _resolve_room()
	if room == null:
		push_warning("合并格子：先选中一个 Room（或某个房间场景的根节点）")
		return
	var stats := PaintModel.merge_room(room)
	var before := int(stats["before"])
	var after := int(stats["after"])
	if before == 0 or after == 0:
		print("[网格作图] 合并格子：没有可合并的格子（%d 个标记节点）" % before)
		return
	# 重建出来的节点要挂到场景根下面，保存时才会写进 .tscn。
	var root := get_editor_interface().get_edited_scene_root()
	if root != null:
		for child in room.get_children():
			if child.owner == null:
				child.owner = root
	if room.has_method("fit_room_to_content"):
		room.fit_room_to_content(false)
	get_editor_interface().mark_scene_as_unsaved()
	update_overlays()
	print("[网格作图] 合并格子：%d 个节点 → %d 个（%d 格，参数已保留）" % [before, after, int(stats["cells"])])
	_update_status()
