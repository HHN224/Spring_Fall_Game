@tool
extends EditorPlugin

## 网格编辑器插件。
##
## 一部分是**缩放手柄**：选中任何带 `cells` 的节点，八个方向的手柄可以按格拉伸。
##
## 另一部分是**网格作图**：点工具栏/底部面板的「网格作图」会打开一个独立窗口，
## 窗口里有自己的格子画布，左键画、右键擦、松手写回场景节点。
##
## 为什么作图不做在编辑器的 2D 视图里：编辑器画布的鼠标事件没法可靠独占，
## 会同时触发选取/框选/拖动。独立窗口的坐标和输入都归我们自己，从根上不冲突。

const CELL := 64.0
const HANDLE_SIZE := 7.0
const HIT_RADIUS := 11.0

const DIRECTIONS := [
	Vector2(-1, -1), Vector2(0, -1), Vector2(1, -1),
	Vector2(-1, 0), Vector2(1, 0),
	Vector2(-1, 1), Vector2(0, 1), Vector2(1, 1),
]

const GridResize := preload("res://addons/grid_editor/grid_resize.gd")
const PaintWindow := preload("res://addons/grid_editor/paint_window.gd")

## 房间模板。它被所有关卡当实例用，在里面画等于一次性改掉所有房间，
## 所以打开作图窗口时要显式警告。
const ROOM_TEMPLATE := "res://level/room.tscn"

var _target: Node2D = null
var _dragging := false
var _direction := Vector2.ZERO
var _grab_world := Vector2.ZERO
var _start_cells := Vector2i.ONE
var _start_position := Vector2.ZERO

var _panel: Control = null
var _status: Label = null
var _toolbar_button: Button = null
var _window: Window = null


func _enter_tree() -> void:
	var selection := get_editor_interface().get_selection()
	if not selection.selection_changed.is_connected(_on_selection_changed):
		selection.selection_changed.connect(_on_selection_changed)
	_build_panel()
	_on_selection_changed()
	print("[网格作图] 插件已加载 · 点「网格作图」打开独立作图窗口")


func _exit_tree() -> void:
	if _panel != null:
		remove_control_from_bottom_panel(_panel)
		_panel.queue_free()
		_panel = null
	if _toolbar_button != null:
		remove_control_from_container(CONTAINER_CANVAS_EDITOR_MENU, _toolbar_button)
		_toolbar_button.queue_free()
		_toolbar_button = null
	if _window != null:
		_window.queue_free()
		_window = null


# --- 面板 -------------------------------------------------------------------

func _build_panel() -> void:
	_panel = PanelContainer.new()
	_panel.name = "网格作图"
	var row := HBoxContainer.new()
	_panel.add_child(row)

	var open := Button.new()
	open.text = "打开网格作图窗口"
	open.pressed.connect(_open_paint_window)
	row.add_child(open)

	row.add_child(VSeparator.new())
	_status = Label.new()
	_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_status)

	add_control_to_bottom_panel(_panel, "网格作图")

	_toolbar_button = Button.new()
	_toolbar_button.text = "网格作图"
	_toolbar_button.tooltip_text = "打开独立窗口，按 64 px 格子画地形和组件"
	_toolbar_button.pressed.connect(_open_paint_window)
	add_control_to_container(CONTAINER_CANVAS_EDITOR_MENU, _toolbar_button)


func _open_paint_window() -> void:
	var room := _resolve_room()
	if room == null:
		print("[网格作图] 先选中一个 Room 节点（或打开单房间场景）")
		_update_status()
		return
	if _window == null or not is_instance_valid(_window):
		_window = PaintWindow.new()
		add_child(_window)
	_window.editor = get_editor_interface()
	_window.open(room)
	if room.scene_file_path == ROOM_TEMPLATE:
		print("[网格作图] ⚠ 这是房间模板 room.tscn —— 改动会同时出现在所有 Room 实例上！")
		print("[网格作图]   建议先复制成 res://level/rooms/room_01.tscn，再在副本里画。")
	print("[网格作图] 打开作图窗口：房间=%s 已有节点=%d" % [room.name, _count(room)])


func _count(room: Node) -> int:
	var total := 0
	for child in room.get_children():
		if child.has_meta("grid_brush"):
			total += 1
	return total


func _update_status() -> void:
	if _status == null:
		return
	var room := _resolve_room()
	if room == null:
		_status.text = "先选中一个 Room（单房间场景直接点按钮即可）"
		return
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
		for child in root.get_children():
			if child.has_method("is_room"):
				return child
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
	return viewport.get_canvas_transform()


func _to_world(screen_position: Vector2) -> Vector2:
	return _canvas_transform().affine_inverse() * screen_position


func _forward_canvas_gui_input(event: InputEvent) -> bool:
	if not _is_target_valid():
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


func _forward_canvas_draw_over_viewport(overlay: Control) -> void:
	if not _is_target_valid():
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


func _handle_point(rect: Rect2, direction: Vector2) -> Vector2:
	return rect.position + (direction + Vector2.ONE) * 0.5 * rect.size
