@tool
extends SceneTree

## 把房间场景里「一个格子一个节点」的作图节点合并成最少的矩形。
##
## 同事的放置工具是逐格落节点的：画一大片缓冲介质就是几百个节点，
## 每个都带 StaticBody2D + Shape + 自己的 tick，帧率会掉到个位数。
##
## 合并用 `PaintModel.merge_room()`：它按「画笔 + 参数签名」分组，
## 所以每个实例的参数（压力板的 channel/threshold、活塞的 mode/axis…）
## 都会原样保留——联动不会失效，格子覆盖也一格不差。
##
## 用法：
##   godot --headless --path . --script tools/optimize_rooms.gd -- res://level/rooms/My_Room.tscn
## 不带参数时处理 level/rooms/ 下所有房间。

const PaintModel := preload("res://addons/grid_editor/paint_model.gd")
const ROOMS_DIR := "res://level/rooms/"


func _initialize() -> void:
	for path in _targets():
		_optimize(path)
	quit()


func _targets() -> Array[String]:
	var out: Array[String] = []
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("res://") and arg.ends_with(".tscn"):
			out.append(arg)
	if not out.is_empty():
		return out
	var dir := DirAccess.open(ROOMS_DIR)
	if dir == null:
		return out
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if not dir.current_is_dir() and name.ends_with(".tscn"):
			out.append(ROOMS_DIR + name)
		name = dir.get_next()
	dir.list_dir_end()
	return out


func _optimize(path: String) -> void:
	var packed: PackedScene = load(path)
	if packed == null:
		print("  跳过（加载失败）: %s" % path)
		return
	var room: Node2D = packed.instantiate()
	if room == null:
		print("  跳过（实例化失败）: %s" % path)
		return

	var stats := PaintModel.merge_room(room)
	var before := int(stats["before"])
	var after := int(stats["after"])
	if before == 0:
		print("  %-34s 没有作图节点，跳过" % path.get_file())
		room.free()
		return
	if after == 0:
		# 有标记但没有可合并的格子：绝不能写回，否则会把房间清空。
		print("  %-34s 没有可合并的格子，跳过" % path.get_file())
		room.free()
		return
	if after >= before:
		print("  %-34s 已经是合并过的（%d 个），跳过" % [path.get_file(), before])
		room.free()
		return

	# 打包要求每个节点都归场景根所有，否则保存时会丢节点。
	for child in room.get_children():
		child.owner = room
	if room.has_method("fit_room_to_content"):
		room.fit_room_to_content(false)

	var out := PackedScene.new()
	var err := out.pack(room)
	if err != OK:
		print("  %-34s 打包失败 err=%d" % [path.get_file(), err])
		room.free()
		return
	err = ResourceSaver.save(out, path)
	print("  %-34s %d 个节点 → %d 个（%d 格）%s" % [
		path.get_file(), before, after, int(stats["cells"]),
		"" if err == OK else "  保存失败 err=%d" % err])
	room.free()
