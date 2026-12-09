@tool
extends Window

## 独立的网格作图窗口。
##
## 为什么单独开一个窗口，而不是在编辑器的 2D 视图上画：
## 编辑器画布上的鼠标事件没法可靠地独占（会同时触发选取/框选/拖动），
## 而这里的画布是我们自己的 Control，鼠标只属于它，**和选取从根上不冲突**。
##
## 左侧格子区：左键画、右键擦。工具栏：选画笔、清空、应用到场景。
## 「应用」把格子表写成真正的 Platform / Gate / 组件节点，并标记场景已修改。

const CELL := 16.0
const PaintModel := preload("res://addons/grid_editor/paint_model.gd")

var editor: EditorInterface = null
var room: Node2D = null

var _canvas: Control = null
var _brush_picker: OptionButton = null
var _eraser_toggle: CheckBox = null
var _info: Label = null
var _apply_button: Button = null

var _cells: Dictionary = {}
var _items: Array[String] = []
var _brush := "solid"
var _erasing := false
var _painting := false
var _hover := Vector2i.ZERO
var _origin := Vector2.ZERO
var _cell_px := CELL
var _bounds := Rect2i(0, 0, 12, 7)
## 非空时在信息栏最前面显示警告（例如「这是房间模板」）。
var _warn := ""

const ROOM_TEMPLATE := "res://level/room.tscn"


func _ready() -> void:
	title = "网格作图"
	size = Vector2i(980, 720)
	min_size = Vector2i(560, 420)
	close_requested.connect(hide)
	_build_ui()


func _build_ui() -> void:
	var root := VBoxContainer.new()
	add_child(root)
	# 必须先入树再设全屏锚点，否则父区域还是 0，会缩成 2×2。
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var bar := HBoxContainer.new()
	root.add_child(bar)

	var label := Label.new()
	label.text = "画笔"
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	bar.add_child(label)

	_brush_picker = OptionButton.new()
	var group := ""
	for brush: String in PaintModel.BRUSHES.keys():
		# 整块组件（圆弧/对话点）由组件托盘直接拖放，不作画格子。
		if PaintModel.is_fixed(brush):
			continue
		var g := String(PaintModel.BRUSHES[brush].get("group", ""))
		if g != group:
			if not _items.is_empty():
				_brush_picker.add_separator("— %s —" % g)
				_items.append("")
			group = g
		_brush_picker.add_item(String(PaintModel.BRUSHES[brush].label))
		_items.append(brush)
	_brush_picker.item_selected.connect(_on_brush_selected)
	bar.add_child(_brush_picker)

	_eraser_toggle = CheckBox.new()
	_eraser_toggle.text = "橡皮"
	_eraser_toggle.toggled.connect(func(on: bool) -> void: _erasing = on)
	bar.add_child(_eraser_toggle)

	var clear := Button.new()
	clear.text = "清空"
	clear.tooltip_text = "只清空窗口里的格子，点「应用」才会真正删掉场景里的节点"
	clear.pressed.connect(_on_clear)
	bar.add_child(clear)

	_apply_button = Button.new()
	_apply_button.text = "应用到场景"
	_apply_button.tooltip_text = "把格子写成 Platform / Gate / 组件节点（会替换上一次作图生成的节点）"
	_apply_button.pressed.connect(apply_to_scene)
	bar.add_child(_apply_button)

	_info = Label.new()
	_info.text = ""
	bar.add_child(_info)

	_canvas = Control.new()
	_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_canvas.mouse_filter = Control.MOUSE_FILTER_STOP
	_canvas.clip_contents = true
	_canvas.gui_input.connect(_on_canvas_input)
	_canvas.draw.connect(_on_canvas_draw)
	_canvas.resized.connect(_recompute_layout)
	root.add_child(_canvas)


## 打开窗口并载入某个房间。
func open(target: Node2D) -> void:
	room = target
	_warn = ""
	if room != null and room.scene_file_path == ROOM_TEMPLATE:
		_warn = "⚠ 房间模板，改动会影响所有实例"
	_cells = PaintModel.rasterize(room)
	var size_cells: Vector2i = room.get("room_cells").size
	if size_cells.x <= 0 or size_cells.y <= 0:
		size_cells = Vector2i(12, 7)
	_bounds = Rect2i(-4, -4, size_cells.x + 8, size_cells.y + 8)
	_on_brush_selected(_brush_picker.selected)
	popup_centered(size)
	_recompute_layout()
	_refresh()


func _on_brush_selected(index: int) -> void:
	if index < 0 or index >= _items.size():
		return
	var key := _items[index]
	if key == "":
		return
	_brush = key
	_refresh()


func _on_clear() -> void:
	_cells.clear()
	_refresh()


func _recompute_layout() -> void:
	if _canvas == null:
		return
	_cell_px = clampf(minf(_canvas.size.x / float(_bounds.size.x),
		_canvas.size.y / float(_bounds.size.y)), 6.0, 64.0)
	var grid := Vector2(_bounds.size) * _cell_px
	_origin = ((_canvas.size - grid) * 0.5).floor()
	_refresh()


func _refresh() -> void:
	if _canvas != null:
		_canvas.queue_redraw()
	if _info != null:
		_info.text = "%s编辑：%s ｜ 格子：%d ｜ 作图节点：%d" % [
			(_warn + " ") if _warn != "" else "",
			room.scene_file_path if room != null else "—",
			PaintModel.cell_count(_cells),
			_count_painted()]


func _count_painted() -> int:
	if room == null:
		return 0
	var total := 0
	for child in room.get_children():
		if child.has_meta(PaintModel.META):
			total += 1
	return total


func _cell_at(position: Vector2) -> Vector2i:
	var local := (position - _origin) / _cell_px
	return Vector2i(floori(local.x), floori(local.y)) + _bounds.position


func _on_canvas_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		var left: bool = mouse.button_index == MOUSE_BUTTON_LEFT
		var right: bool = mouse.button_index == MOUSE_BUTTON_RIGHT
		if not left and not right:
			return
		_hover = _cell_at(mouse.position)
		if mouse.pressed:
			_painting = true
			_erasing = right
			_paint(_hover)
		elif _painting:
			_painting = false
			_erasing = _eraser_toggle.button_pressed
			apply_to_scene()
		_refresh()
		_canvas.accept_event()
	elif event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		var cell := _cell_at(motion.position)
		if _painting:
			_paint_line(_hover, cell)
			_hover = cell
			_refresh()
		elif cell != _hover:
			_hover = cell
			_refresh()


## 格子表按画笔分组：`{画笔: {格子: true}}`，同一格可以同时有墙和冰面。
func _paint(cell: Vector2i) -> void:
	if not _bounds.has_point(cell):
		return
	if _erasing:
		# 橡皮擦清掉这一格上的所有画笔。
		for brush in _cells.keys():
			(_cells[brush] as Dictionary).erase(cell)
	else:
		if not _cells.has(_brush):
			_cells[_brush] = {}
		(_cells[_brush] as Dictionary)[cell] = true


func _paint_line(from: Vector2i, to: Vector2i) -> void:
	var delta := to - from
	var steps := maxi(absi(delta.x), absi(delta.y))
	if steps == 0:
		_paint(to)
		return
	for i in steps + 1:
		var t := float(i) / float(steps)
		_paint(from + Vector2i(roundi(delta.x * t), roundi(delta.y * t)))


## 把格子表写成场景节点。这是唯一会碰场景的操作。
func apply_to_scene() -> void:
	if room == null or not is_instance_valid(room):
		return
	var created := PaintModel.rebuild(room, _cells)
	# 画到房间框外面时把框撑大（只扩不缩），免得「房间显示不全」。
	if room.has_method("fit_room_to_content"):
		room.fit_room_to_content(false)
	if editor != null:
		editor.mark_scene_as_unsaved()
	print("[网格作图] 已应用：%d 个节点（%d 格）" % [created, PaintModel.cell_count(_cells)])
	_refresh()


func _on_canvas_draw() -> void:
	var font := ThemeDB.fallback_font
	# 背板
	_canvas.draw_rect(Rect2(Vector2.ZERO, _canvas.size), Color(0.08, 0.10, 0.13))
	# 房间边框
	var room_rect := Rect2((Vector2(0, 0) - Vector2(_bounds.position)) * _cell_px + _origin,
		Vector2(room.get("room_cells").size if room != null else Vector2i(12, 7)) * _cell_px)
	_canvas.draw_rect(room_rect, Color(0.20, 0.26, 0.32))
	# 格子线
	for x in _bounds.size.x + 1:
		var px := _origin.x + x * _cell_px
		_canvas.draw_line(Vector2(px, _origin.y),
			Vector2(px, _origin.y + _bounds.size.y * _cell_px), Color(1, 1, 1, 0.07), 1.0)
	for y in _bounds.size.y + 1:
		var py := _origin.y + y * _cell_px
		_canvas.draw_line(Vector2(_origin.x, py),
			Vector2(_origin.x + _bounds.size.x * _cell_px, py), Color(1, 1, 1, 0.07), 1.0)
	# 已画的格子（按画笔分组）
	for brush: String in _cells.keys():
		var color: Color = PaintModel.BRUSHES.get(PaintModel.brush_key(brush), {}).get(
			"color", Color(0.4, 0.6, 0.7))
		var set: Dictionary = _cells[brush]
		for cell: Vector2i in set.keys():
			var at := (Vector2(cell) - Vector2(_bounds.position)) * _cell_px + _origin
			_canvas.draw_rect(
				Rect2(at + Vector2.ONE, Vector2(_cell_px, _cell_px) - Vector2.ONE * 2.0), color)
	# 鼠标格
	var hover_at := (Vector2(_hover) - Vector2(_bounds.position)) * _cell_px + _origin
	_canvas.draw_rect(Rect2(hover_at, Vector2(_cell_px, _cell_px)),
		Color(1.0, 0.95, 0.5, 0.9), false, 1.5)
	# 提示
	if room == null:
		_canvas.draw_string(font, Vector2(12, _canvas.size.y - 12),
			"没有可作图的 Room —— 请先在场景里选中一个 Room 再打开本窗口",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1.0, 0.6, 0.5))
