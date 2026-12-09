extends SceneTree
func _initialize() -> void:
	var game = load("res://main_big.tscn").instantiate()
	root.add_child(game)
	for i in 40:
		await process_frame
	var level = game.get_node("Level")
	print("关卡脚本=%s 房间数=%d 地形块=%d" % [
		level.get_script().resource_path.get_file() if level.get_script() else "-",
		game.rooms.size(), game.terrain.size()])
	for r in game.rooms:
		print("   %s 区域=%s 镜头mode=%d inherit=%s" % [
			r.name, str(r.region()), int(r.camera_mode), str(r.inherit_camera)])
	var room1 = level.get_node("Room01")
	room1.position = Vector2(5, 7)
	var moved: int = level.align_all()
	print("对齐测试：移动节点=%d Room01.position=%s" % [moved, str(room1.position)])
	var r1: Rect2 = game.rooms[0].region()
	var r2: Rect2 = game.rooms[1].region()
	for spot in [r1.get_center(), r2.get_center()]:
		game.rig.place(spot, false)
		for i in 120:
			await process_frame
		print("玩家在%s → 活动房间=%d 视野=%s 镜头=%s" % [
			str(spot), game.active_room, str(game.view_size_now), str(game.camera)])
	quit()