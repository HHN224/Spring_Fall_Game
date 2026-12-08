extends RefCounted

## Fixed-camera rooms: the shaft is a stack of authored frames, and the camera
## snaps from one to the next with a short smoothstep blend instead of following
## the foot continuously. A room is entered when the foot leaves the current
## region (plus a small margin, so standing on a ledge does not flicker).
##
## The state lives on the game node (camera / camera_start / camera_time /
## active_room) because the art layer reads `game.camera` directly; this module
## only owns the arithmetic.

const CELL := 64
const CAMERA_DURATION := 0.23
const CAMERA_MARGIN := 12.0

var game: Node2D


func _init(owner_node: Node2D) -> void:
	game = owner_node


## Top-left corner of a room's camera frame, in world pixels.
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


## 把取景框切成当前房间配置的大小。
func apply_view_size() -> void:
	var room = game.rooms[game.active_room]
	game._stage.set_view_size(room.camera_size)


func tick(dt: float) -> void:
	apply_view_size()
	var area := region(game.active_room)
	if not area.grow(CAMERA_MARGIN).has_point(game.rig.foot.pos):
		var next := room_at(game.rig.foot.pos, game.active_room)
		if next != game.active_room:
			game.active_room = next
			game.camera_start = game.camera
			game.camera_time = 0.0
			apply_view_size()

	var room = game.rooms[game.active_room]
	if room.camera_follow:
		# 跟随模式：镜头以玩家为中心，夹在房间范围内，按 smoothing 平滑。
		var target: Vector2 = room.clamp_camera(
			game.rig.foot.pos - Vector2(room.camera_size) * 0.5)
		var smoothing: float = room.camera_smoothing
		if smoothing <= 0.0:
			game.camera = target
		else:
			var t := 1.0 - exp(-dt / smoothing)
			game.camera = game.camera.lerp(target, clampf(t, 0.0, 1.0))
		game.camera_start = game.camera
		game.camera_time = CAMERA_DURATION
		return

	game.camera_time = minf(game.camera_time + dt, CAMERA_DURATION)
	var blend := smoothstep(0.0, CAMERA_DURATION, game.camera_time)
	game.camera = game.camera_start.lerp(room_camera(game.active_room), blend)


## Jump straight to a room's frame (spawn / restart), no blend.
func snap_to(at: Vector2, fallback: int) -> void:
	game.active_room = room_at(at, fallback)
	apply_view_size()
	var room = game.rooms[game.active_room]
	if room.camera_follow:
		game.camera = room.clamp_camera(at - Vector2(room.camera_size) * 0.5)
	else:
		game.camera = room_camera(game.active_room)
	game.camera_start = game.camera
	game.camera_time = CAMERA_DURATION
