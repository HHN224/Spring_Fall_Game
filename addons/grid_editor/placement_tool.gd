@tool
extends RefCounted

## Stages a stroke in room-local cells and commits it as one editor undo action.
const GridSnapper := preload("res://addons/grid_editor/grid_snapper.gd")
const GridCatalog := preload("res://addons/grid_editor/grid_catalog.gd")
const PaintModel := preload("res://addons/grid_editor/paint_model.gd")
const META := PaintModel.META
const ERASER_ID := "__eraser__"
const PREVIEW := Color(0.45, 0.95, 1.0, 0.8)

signal picked(id: String)

var undo_redo: EditorUndoRedoManager
var brush_id := ""
var _hover := Vector2i.ZERO
var _hovering := false
var _room: Node2D
var _button := MOUSE_BUTTON_NONE
var _erasing := false
var _rectangular := false
var _start := Vector2i.ZERO
var _cells: Dictionary = {}


func cancel_stroke() -> void:
	_button = MOUSE_BUTTON_NONE
	_room = null
	_hovering = false
	_cells.clear()


func handle_motion(room: Node2D, world: Vector2) -> bool:
	if brush_id.is_empty() or room == null:
		return false
	var cell := GridSnapper.to_cell(room.to_local(world))
	if _hovering and cell == _hover:
		return false
	if _button != MOUSE_BUTTON_NONE and room == _room and not _rectangular:
		_add_segment(_hover, cell)
	_hover = cell
	_hovering = true
	return true


func handle_button(room: Node2D, scene: Node, event: InputEventMouseButton, world: Vector2) -> bool:
	var button := event.button_index
	if brush_id.is_empty() or (button != MOUSE_BUTTON_LEFT and button != MOUSE_BUTTON_RIGHT):
		return false
	if not event.pressed:
		if _button != button:
			return false
		if is_instance_valid(_room) and room == _room:
			handle_motion(room, world)
			if _rectangular:
				_fill_rect()
			_apply(scene)
		cancel_stroke()
		return true
	if room == null or _button != MOUSE_BUTTON_NONE or event.ctrl_pressed or event.meta_pressed:
		return false
	_hover = GridSnapper.to_cell(room.to_local(world))
	_hovering = true
	if button == MOUSE_BUTTON_LEFT and event.alt_pressed:
		_pick(room, _hover)
		return true
	_room = room
	_button = button
	_erasing = button == MOUSE_BUTTON_RIGHT or brush_id == ERASER_ID
	_rectangular = button == MOUSE_BUTTON_LEFT and event.shift_pressed and not _erasing
	_start = _hover
	_cells[_start] = true
	return true


func _add_segment(from: Vector2i, to: Vector2i) -> void:
	var delta := (to - from).abs()
	var steps := maxi(delta.x, delta.y)
	for i in range(1, steps + 1):
		var point := Vector2(from).lerp(Vector2(to), float(i) / steps)
		_cells[Vector2i(point.round())] = true


func _stroke_rect() -> Rect2i:
	return Rect2i(_start.min(_hover), (_hover - _start).abs() + Vector2i.ONE)


func _fill_rect() -> void:
	var area := _stroke_rect()
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			_cells[Vector2i(x, y)] = true


func _apply(scene: Node) -> void:
	if scene == null or (_room != scene and not scene.is_ancestor_of(_room)):
		return
	var spec := GridCatalog.find(brush_id)
	var packed: PackedScene
	if not _erasing:
		if spec.is_empty():
			return
		packed = load(String(spec.scene)) as PackedScene
		if packed == null:
			return
	# A spawn stroke moves the one marker to where the cursor was released.
	if not _erasing and brush_id == "spawn":
		_cells = {_hover: true}

	var added: Array[Node2D] = []
	if packed != null:
		for cell: Vector2i in _cells:
			var node := packed.instantiate() as Node2D
			node.name = "%s_%d_%d" % [brush_id, cell.x, cell.y]
			node.position = GridSnapper.to_world(cell)
			if node.get("cells") != null:
				node.set("cells", Vector2i.ONE)
			if int(spec.kind) >= 0:
				node.set("kind", int(spec.kind))
			if brush_id == "蹦床":
				node.set("launch_height", 8.0)
			node.set_meta(META, brush_id)
			added.append(node)

	var removed: Array[Dictionary] = []
	for child in _room.get_children():
		if not child is Node2D or child.owner != scene:
			continue
		if not child.has_meta(META) and not child.has_method("is_spawn_point"):
			continue
		if (not _erasing and brush_id == "spawn" and child.has_method("is_spawn_point")) \
				or _touches_cells(_footprint(child)):
			removed.append({"node": child, "index": child.get_index()})
	if added.is_empty() and removed.is_empty():
		return

	undo_redo.create_action("擦除网格" if _erasing else "放置网格画笔", UndoRedo.MERGE_DISABLE, scene)
	for entry: Dictionary in removed:
		undo_redo.add_do_method(_room, "remove_child", entry.node)
	for node: Node2D in added:
		undo_redo.add_do_method(_room, "add_child", node)
		undo_redo.add_do_method(node, "set_owner", scene)
		undo_redo.add_do_reference(node)
		undo_redo.add_undo_method(_room, "remove_child", node)
	for entry: Dictionary in removed:
		undo_redo.add_undo_method(_room, "add_child", entry.node)
		undo_redo.add_undo_method(entry.node, "set_owner", scene)
		undo_redo.add_undo_method(_room, "move_child", entry.node, entry.index)
		undo_redo.add_undo_reference(entry.node)
	undo_redo.commit_action()


func _touches_cells(area: Rect2i) -> bool:
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			if _cells.has(Vector2i(x, y)):
				return true
	return false


func _footprint(node: Node2D) -> Rect2i:
	var size: Vector2i = node.get("cells") if node.get("cells") is Vector2i else Vector2i.ONE
	return Rect2i(GridSnapper.to_cell(node.position), size)


func _pick(room: Node2D, cell: Vector2i) -> void:
	for child in room.get_children():
		if not child is Node2D or not _footprint(child).has_point(cell):
			continue
		var spec := GridCatalog.find(String(child.get_meta(META, "")))
		if spec.is_empty():
			for brush: Dictionary in GridCatalog.brushes():
				if brush.scene == child.scene_file_path \
						and (int(brush.kind) < 0 or child.get("kind") == brush.kind):
					spec = brush
					break
		if not spec.is_empty():
			picked.emit(spec.id)
			return


func draw_overlay(overlay: Control, room: Node2D, xform: Transform2D) -> void:
	if brush_id.is_empty() or not _hovering or room == null:
		return
	var local_to_overlay := xform * room.global_transform
	if _button == MOUSE_BUTTON_NONE or room != _room:
		_draw_cells(overlay, Rect2i(_hover, Vector2i.ONE), local_to_overlay)
	elif _rectangular:
		_draw_cells(overlay, _stroke_rect(), local_to_overlay)
	else:
		for cell: Vector2i in _cells:
			_draw_cells(overlay, Rect2i(cell, Vector2i.ONE), local_to_overlay)


func _draw_cells(overlay: Control, area: Rect2i, transform: Transform2D) -> void:
	var rect := Rect2(GridSnapper.to_world(area.position), GridSnapper.to_world(area.size))
	var points := PackedVector2Array([
		transform * rect.position,
		transform * Vector2(rect.end.x, rect.position.y),
		transform * rect.end,
		transform * Vector2(rect.position.x, rect.end.y),
	])
	overlay.draw_colored_polygon(points, Color(PREVIEW, 0.15))
	points.append(points[0])
	overlay.draw_polyline(points, PREVIEW, 1.5)
