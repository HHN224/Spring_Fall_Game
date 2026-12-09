extends RefCounted

## 镜头：决定「现在应该看到世界里的哪一块」。
##
## 四种取景方式（房间可以覆盖 gamemod 上的默认值）：
##   固定取景 用 camera_cell + 视野尺寸框住一块固定区域（井道风格）；
##   跟随玩家 镜头贴着玩家，并夹在房间范围内；
##   整间房   自动缩放，把整个房间装进画面；
##   整关     自动缩放，把整张关卡（所有房间）装进画面。
##
## 状态存在 game 节点上：camera（取景框左上角）、view_size_now（取景框世界尺寸）、
## camera_time（房间切换的 0.23 s 混合进度）。世界渲染在 SubViewport 里，
## 尺寸变化由 stage.set_camera_view() 应用（SubViewport 越大 = 画面缩放越小）。

const CELL := 64
const CAMERA_DURATION := 0.23
const CAMERA_MARGIN := 12.0

## 和 scene 里的枚举序号一致：0=跟随玩家 1=固定取景 2=整间房 3=整关。
const VIEW_FOLLOW := 0
const VIEW_FIXED := 1
const VIEW_ROOM := 2
const VIEW_LEVEL := 3

const RoomScript := preload("res://level/room.gd")

var game: Node2D


func _init(owner_node: Node2D) -> void:
	game = owner_node


## Top-left corner of a room's fixed camera frame, in world pixels.
func room_camera(id: int) -> Vector2:
	var room = game.rooms[id]
	return room.camera_point()


func region(id: int) -> Rect2:
	return game.rooms[id].region()


func room_at(at: Vector2, fallback: int) -> int:
	for i in game.rooms.size():
		if region(i).has_point(at):
			return i
	return fallback


## 房间实际使用的屏幕尺寸（房间覆盖 > gamemod 全局）。
func screen_size(room: Node) -> Vector2:
	return Vector2(room.view_size(game.camera_size))


## 解析最终取景方式：房间勾了 `inherit_camera` 就用 gamemod 上的 camera_mode，
## 否则用房间自己的。两边枚举序号一致，不用换算。
func mode_of(room: Node) -> int:
	if bool(room.inherit_camera):
		return int(game.camera_mode)
	return int(room.camera_mode)


## 整张关卡的总范围（所有房间的并集），「整关」取景用。
func level_bounds() -> Rect2:
	var union := Rect2()
	for i in game.rooms.size():
		var r: Rect2 = region(i)
		union = r if i == 0 else union.merge(r)
	return union


## 当前模式下镜头应该覆盖的世界矩形。
func target_view(room: Node, screen: Vector2) -> Rect2:
	match mode_of(room):
		VIEW_FOLLOW:
			var half := screen * 0.5
			var cell_size := Vector2i(int(screen.x), int(screen.y))
			return Rect2(room.clamp_camera(game.rig.foot.pos - half, cell_size), screen)
		VIEW_ROOM:
			return RoomScript.fit_view(room.region(), screen)
		VIEW_LEVEL:
			return RoomScript.fit_view(level_bounds(), screen)
		_:
			return Rect2(room.camera_point(), screen)


func tick(dt: float) -> void:
	# 走出一间房就切到下一间。
	var area := region(game.active_room)
	if not area.grow(CAMERA_MARGIN).has_point(game.rig.foot.pos):
		var next := room_at(game.rig.foot.pos, game.active_room)
		if next != game.active_room:
			game.active_room = next
			game.camera_rect_start = Rect2(game.camera, game.view_size_now)
			game.camera_time = 0.0

	var room = game.rooms[game.active_room]
	var screen := screen_size(room)
	var target := target_view(room, screen)

	game.camera_time = minf(game.camera_time + dt, CAMERA_DURATION)
	var blend := smoothstep(0.0, CAMERA_DURATION, game.camera_time)
	var view := _lerp_rect(game.camera_rect_start, target, blend)

	if mode_of(room) == VIEW_FOLLOW:
		# 跟随模式不能走「房间切换混合」，否则镜头会跟着断断续续；用时间平滑。
		var smoothing: float = game.camera_smoothing
		if smoothing <= 0.0:
			view = target
		else:
			var t := 1.0 - exp(-dt / smoothing)
			view = Rect2(game.camera.lerp(target.position, clampf(t, 0.0, 1.0)), target.size)

	game.camera = view.position
	game.view_size_now = view.size
	game._stage.set_camera_view(screen, view)


func _lerp_rect(a: Rect2, b: Rect2, t: float) -> Rect2:
	return Rect2(a.position.lerp(b.position, t), a.size.lerp(b.size, t))


## 直接跳到目标取景（出生 / 重开），不做混合。
func snap_to(at: Vector2, fallback: int) -> void:
	game.active_room = room_at(at, fallback)
	var room = game.rooms[game.active_room]
	var screen := screen_size(room)
	var target := target_view(room, screen)
	game.camera_rect_start = target
	game.camera = target.position
	game.view_size_now = target.size
	game.camera_start = target.position
	game.camera_time = CAMERA_DURATION
	game._stage.set_camera_view(screen, target)
