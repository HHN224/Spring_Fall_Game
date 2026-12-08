@tool
extends PanelContainer

## 底部组件托盘。
##
## 一行按钮，每个按钮 = 组件的**造型缩略图** + **中文名**。点一下选中（高亮），
## 进入/保持放置模式；再点一下取消。造型缩略图不是色块，而是把组件实例的
## `draw_on(c)` 画进一个小的自绘 Control，所以托盘里看到的样子和游戏里一致。
##
## 造型怎么来：把组件的 .tscn 实例化，调用它的 draw_on 画到缩略图上。地形画笔
## （平台/闸门/回收站）没有 draw_on，退化成纯色块 + 名字。

const GridCatalog := preload("res://addons/grid_editor/grid_catalog.gd")
const ArtSlot := preload("res://visual/art_slot.gd")

## 缩略图边长（像素）。
const ICON := 56.0
## 造型在缩略图里占的比例（留边）。
const PAD := 8.0

## 当前选中的画笔 id；空字符串 = 未选中。
var current_id := "":
	set(value):
		if current_id == value:
			return
		current_id = value
		_refresh_selection()

## 画笔变化信号（插件接到后切放置模式、更新预览）。
signal brush_changed(id: String)
## 用户点击「退出放置模式」。
signal placement_cancelled

var _buttons: Dictionary = {}  # id -> Button
var _built := false


func _ready() -> void:
	if not _built:
		_rebuild()


## 重新扫描并重建按钮。组件目录变了、插件重载时调用。
func _rebuild() -> void:
	_built = true
	# 立即 free（不是 queue_free）：编辑器里面板可能被反复挂载/卸载，
	# queue_free 延迟到帧末会留下重叠的旧按钮，导致点击命中错乱、高亮卡死。
	for child in get_children():
		child.free()
	_buttons.clear()

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	scroll.add_child(row)

	# 最前面放一个「橡皮擦」按钮：进入擦除模式，左键清空有组件的格子。
	var eraser := Button.new()
	eraser.custom_minimum_size = Vector2(96, 96)
	eraser.toggle_mode = true
	eraser.focus_mode = Control.FOCUS_NONE
	eraser.tooltip_text = "橡皮擦：左键点击/拖动，清空格子上的组件"
	eraser.pressed.connect(_on_button.bind("__eraser__"))
	eraser.add_child(_make_eraser_icon())
	row.add_child(eraser)
	_buttons["__eraser__"] = eraser

	for spec in GridCatalog.brushes():
		var id := String(spec.id)
		var button := Button.new()
		button.custom_minimum_size = Vector2(96, 96)
		button.toggle_mode = true
		button.focus_mode = Control.FOCUS_NONE
		button.tooltip_text = "%s（%s）" % [String(spec.label), String(spec.group)]
		button.pressed.connect(_on_button.bind(id))
		button.add_child(_make_icon(spec, id))
		row.add_child(button)
		_buttons[id] = button

	# 底部再加一个「退出放置」按钮。
	var done := Button.new()
	done.text = "退出放置"
	done.custom_minimum_size = Vector2(96, 96)
	done.focus_mode = Control.FOCUS_NONE
	done.tooltip_text = "结束放置模式，回到普通选择"
	done.pressed.connect(func() -> void:
		current_id = ""
		placement_cancelled.emit())
	row.add_child(done)


## 造一个「造型 + 名字」的按钮内容。
func _make_icon(spec: Dictionary, id: String) -> Control:
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 2)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var thumb := _Thumb.new()
	thumb.custom_minimum_size = Vector2(ICON, ICON)
	thumb.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	thumb.spec = spec
	thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(thumb)

	var name := Label.new()
	name.text = String(spec.label)
	name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name.add_theme_font_size_override("font_size", 11)
	name.clip_text = true
	name.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(name)

	return box


## 橡皮擦按钮的图标：红色叉 + 「橡皮擦」文字。
func _make_eraser_icon() -> Control:
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 2)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var thumb := _EraserThumb.new()
	thumb.custom_minimum_size = Vector2(ICON, ICON)
	thumb.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(thumb)

	var name := Label.new()
	name.text = "橡皮擦"
	name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name.add_theme_font_size_override("font_size", 11)
	name.clip_text = true
	name.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(name)

	return box


func _on_button(id: String) -> void:
	var pressed: bool = _buttons[id].button_pressed
	# 先更新 current_id 再发信号：插件在信号回调里读 current_id 才能拿到新值。
	current_id = id if pressed else ""
	_refresh_selection()
	if pressed:
		brush_changed.emit(id)
	else:
		placement_cancelled.emit()


## 外部调用：清除选中（插件退出放置模式时同步按钮高亮）。
func clear_selection() -> void:
	current_id = ""
	_refresh_selection()


## 外部调用：把高亮切到指定画笔（吸管反向同步用，不触发 brush_changed）。
func select_id(id: String) -> void:
	current_id = id
	_refresh_selection()


## 把高亮同步到按钮的 toggle 状态，并用醒目的边框 + 背景色突出选中项。
func _refresh_selection() -> void:
	for id: String in _buttons.keys():
		var button: Button = _buttons[id]
		var selected: bool = id == current_id
		button.set_pressed_no_signal(selected)
		# 选中：薄荷绿描边 + 亮底；未选中：恢复默认。
		if selected:
			button.add_theme_stylebox_override("normal", _selected_style())
			button.add_theme_stylebox_override("hover", _selected_style())
			button.add_theme_stylebox_override("pressed", _selected_style())
			button.add_theme_color_override("font_color", Color(0.10, 0.16, 0.14))
		else:
			button.remove_theme_stylebox_override("normal")
			button.remove_theme_stylebox_override("hover")
			button.remove_theme_stylebox_override("pressed")
			button.remove_theme_color_override("font_color")


## 选中项的样式盒：薄荷绿粗边框 + 半透明亮底。
func _selected_style() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.55, 1.0, 0.85, 0.22)
	sb.border_color = Color(0.35, 1.0, 0.78, 1.0)
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 4.0
	sb.content_margin_right = 4.0
	sb.content_margin_top = 4.0
	sb.content_margin_bottom = 4.0
	return sb


## 缩略图自绘控件：实例化组件，用 draw_on 画造型。
class _Thumb extends Control:
	var spec: Dictionary = {}
	var _instance: Node2D = null


	func _notification(what: int) -> void:
		if what == NOTIFICATION_READY:
			_prepare()


	## 控件被释放时把缩略图实例一起放掉。
	## 它是「不挂树」的样本节点，不主动 free 就会在编辑器退出时留下
	## StaticBody2D / Shape2D 的 RID 泄漏。
	func _exit_tree() -> void:
		_drop_instance()


	func _drop_instance() -> void:
		if _instance != null and is_instance_valid(_instance):
			_instance.free()
		_instance = null


	func _prepare() -> void:
		_drop_instance()
		# 地形画笔没有 draw_on，直接退回纯色块（在 _draw 里处理）。
		var scene_path := String(spec.get("scene", ""))
		if scene_path == "":
			return
		var packed: PackedScene = load(scene_path)
		if packed == null:
			return
		_instance = packed.instantiate() as Node2D
		if _instance == null:
			return
		# 缩略图统一画 1×1（薄组件靠 local_grid_rect 自动呈现薄条造型）。
		# 不挂树：draw_on 用本地坐标画，position_of() 对「不在树里的节点」
		# 直接返回自身 position（=0），所以 local_grid_rect() 得到 (0,0,size)。
		if _instance.get("cells") != null:
			_instance.set("cells", Vector2i.ONE)
		queue_redraw()


	func _draw() -> void:
		if _instance == null:
			# 纯色兜底。
			var fallback := Color(0.4, 0.6, 0.7)
			draw_rect(Rect2(Vector2.ZERO, size), fallback)
			return
		# 用组件**真实造型尺寸**（local_grid_rect().size）算缩放，而不是 cells*CELL：
		# 薄组件（冰面）会得到「长 64、高 16」的薄条，缩略图按真实比例显示。
		var box := Vector2.ONE * float(GridCatalog.CELL)
		if _instance.has_method("local_grid_rect"):
			var r: Rect2 = _instance.local_grid_rect()
			if r.size.x > 0.0 and r.size.y > 0.0:
				box = r.size
		var scale := minf((size.x - PAD * 2.0) / box.x, (size.y - PAD * 2.0) / box.y)
		scale = minf(scale, 1.0)
		var origin := (size - box * scale) * 0.5
		draw_set_transform(origin, 0.0, Vector2.ONE * scale)
		# 画组件造型：优先 draw_on，否则退回纯色块。
		if _instance.has_method("draw_on"):
			_instance.draw_on(self)
		else:
			draw_rect(Rect2(Vector2.ZERO, box), Color(0.4, 0.6, 0.7))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## 橡皮擦缩略图：画一个红色斜叉 + 边框，示意「清除」。
class _EraserThumb extends Control:
	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.34
		var color := Color(1.0, 0.35, 0.35, 0.95)
		# 圆角方框。
		draw_rect(Rect2(Vector2(6, 6), size - Vector2(12, 12)), Color(1.0, 0.4, 0.4, 0.18), true)
		draw_rect(Rect2(Vector2(6, 6), size - Vector2(12, 12)), color, false, 2.0)
		# 红色斜叉。
		draw_line(c + Vector2(-r, -r), c + Vector2(r, r), color, 3.0)
		draw_line(c + Vector2(-r, r), c + Vector2(r, -r), color, 3.0)
