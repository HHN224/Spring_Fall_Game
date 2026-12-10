@tool
extends Node2D

## 玩家 = 一个场景，不是一个脚本画出来的东西。
##
## 这个节点只做一件事：把 rig/coil_rig.gd 算出来的两个点，同步到子节点上。
##
## **节点是按名字找的，不是按路径找的。** 你可以把 Head 拖到任意分组节点下面
## （Visual 里、Collision 里、甚至新建一个组），只要名字还叫 Head 就能找到；
## 只有当你把名字改掉时才会失效——那样它会在控制台里说清楚缺了哪个。
##
##   Head / Foot            外观与碰撞的挂点。**它们的位置每帧由物理覆盖**，
##                          在这里摆位置没有意义；要挪整体请挪 Player 本身。
##   Head/Art, Foot/Art     外观槽（visual/art_slot.gd），以自身原点为中心画。
##   HeadShape/FootShape    碰撞形状。半径会被求解器真的采用；挂在 Head/Foot
##                          下面就会跟着身体走（挂在别处也行，代码会把它挪过去）。
##   Coil                   弹簧（Line2D）。
##   Animation              AnimationPlayer。加 clip 就能播（见 play_anim）。
##   Audio/<Key>            AudioStreamPlayer。把音频拖进 stream 就换好了。

const Palette := preload("res://ui/palette.gd")
const BodyArt := preload("res://player/body_art.gd")

## 弹簧静止长度与站立中心距之间的固定预压量（保持原手感：66 - 55 = 11）。
const REST_PRELOAD := 11.0

## 跳跃高度 ↔ 杆长的标定（实测线性：竿长每 +1 px，脚部升高 −0.4 px）。
const BASE_LAUNCH_IMPULSE := 1160.0
const JUMP_PER_ROD := 0.4
const JUMP_ANCHOR_HEIGHT := 128.8
const JUMP_ANCHOR_ROD := 76.0
const ROD_MIN_PX := 44.0
const ROD_MAX_PX := 120.0
var _syncing_rod := false
## 运行时在 _ready 里记录场景里 Head/Foot 的摆位：之后 sync 会每帧覆盖节点位置，
## 但「站立距离」必须始终按场景摆位算（重新 setup 时不会被当前物理姿态污染）。
var _layout_head := Vector2.ZERO
var _layout_foot := Vector2.ZERO
var _layout_captured := false

@export_group("角色尺寸")
## 头部宽度（px，外观宽）。碰撞圆半径 = 头部高度 / 2。
@export var head_width := 14.0:
	set(value):
		head_width = maxf(2.0, value)
		_apply_layout()
## 头部高度（px）。碰撞圆半径 = 高度 / 2。
@export var head_height := 7.0:
	set(value):
		head_height = maxf(2.0, value)
		_refresh_radii()
		_apply_layout()
## 脚部宽度（px，外观宽）。碰撞圆半径 = 脚部高度 / 2。
@export var foot_width := 14.0:
	set(value):
		foot_width = maxf(2.0, value)
		_apply_layout()
## 脚部高度（px）。碰撞圆半径 = 高度 / 2。
@export var foot_height := 8.0:
	set(value):
		foot_height = maxf(2.0, value)
		_refresh_radii()
		_apply_layout()
## 站立总高（头脚外沿）。**实际生效的是场景里 Head 与 Foot 节点的距离**：
## 直接拖 Head 就能改；这个值只用于兜底和 [member snap_layout]。
@export var stand_height := 20.0:
	set(value):
		stand_height = maxf(8.0, value)
## 勾一下：把 Head/Foot 按 stand_height 重置成站立姿势（执行完自动弹回）。
@export var snap_layout := false:
	set(value):
		snap_layout = false
		if value:
			_reset_to_exported_height()
## 蹲下总高（蓄满收缩时的头脚外沿）。
@export var crouch_height := 13.0:
	set(value):
		crouch_height = maxf(6.0, value)
		_apply_layout()
## 空中最大伸长（px）：空中弹簧允许比站立中心距再长这么多。
@export var air_max_extension := 12.0

@export_group("跳跃与分体")
## 满蓄力跳的**脚部升高**（px）。和 [member rod_settle_length] 双向联动。
@export_range(20.0, 300.0, 0.1) var jump_height := 128.8:
	set(value):
		jump_height = value
		if _syncing_rod:
			return
		_syncing_rod = true
		rod_settle_length = clampf(JUMP_ANCHOR_ROD
			- (jump_height - JUMP_ANCHOR_HEIGHT) / JUMP_PER_ROD, ROD_MIN_PX, ROD_MAX_PX)
		_syncing_rod = false
## 起跳后自动收缩到的**杆长**（px）。
@export_range(44.0, 120.0, 0.5) var rod_settle_length := 76.0:
	set(value):
		rod_settle_length = value
		if _syncing_rod:
			return
		_syncing_rod = true
		jump_height = JUMP_ANCHOR_HEIGHT + (JUMP_ANCHOR_ROD - rod_settle_length) * JUMP_PER_ROD
		_syncing_rod = false
## 空中按 C 收杆时收到底的杆长（px）。
@export_range(2.0, 120.0, 0.5) var rod_retract_length := 6.5
## 额外力度倍率。
@export_range(0.5, 2.0, 0.05) var jump_power := 1.0
## 分离（F）时给上半身/下半身「各自方向」的冲量大小（px/s）。
@export_range(80.0, 1200.0, 10.0) var split_impulse := 420.0
## 起跳冲量的体型标定修正；1 = 标准体型的原始冲量（空中砸地力度不受它影响）。
@export var jump_calibration := 1.0

@export_group("伸缩与重力")
## 重力（px/s²）。
@export var gravity := 960.0
## 地面伸缩速度（px/s）：伸缩杆收缩速度。
@export var ground_extend_speed := 100.0
## 空中砸地力度（蓄力释放冲量基准）。
@export var slam_force := 1160.0
## 蓄力速率（每秒增加的蓄力值倍率）。
@export var charge_rate := 3.0

@export_group("移动")
## 步行速度（px/s）。
@export var walk_speed := 235.0
## 地面加速（px/s²）。
@export var ground_accel := 1000.0
## 地面制动（px/s²）。
@export var ground_brake := 3200.0

var game: Node2D = null
var rig = null
## 碰撞圆半径：由「头/脚高度」推出来（宽度只影响外观）。
var head_radius := 3.5
var foot_radius := 4.0

var head: Node2D = null
var foot: Node2D = null
var head_art = null
var foot_art = null
## 头/脚的矢量画家（player/body_art.gd），替代平涂圆块。
var head_painter = null
var foot_painter = null
var coil = null
## 弹簧原来的摆动幅度（分离成绳子时临时调小，合体时恢复）。
var _coil_amplitude := 10.5
var head_shape: CollisionShape2D = null
var foot_shape: CollisionShape2D = null
var animation: AnimationPlayer = null
var audio_root: Node = null


func _ready() -> void:
	_bind_nodes()
	if Engine.is_editor_hint():
		_apply_layout()
	elif head != null and foot != null:
		# 运行时：趁物理还没覆盖节点位置，先把场景摆位记下来。
		_layout_head = head.position
		_layout_foot = foot.position
		_layout_captured = true


## 重新由「头/脚高度」推出碰撞圆半径（宽度只做外观）。
func _refresh_radii() -> void:
	head_radius = maxf(1.0, head_height * 0.5)
	foot_radius = maxf(1.0, foot_height * 0.5)


## 按名字递归找节点：改层级不会坏，只有改名字才会。
func _bind_nodes() -> void:
	head = find_child("Head", true, false) as Node2D
	foot = find_child("Foot", true, false) as Node2D
	coil = find_child("Coil", true, false)
	if coil != null and coil.get("amplitude") != null:
		_coil_amplitude = float(coil.get("amplitude"))
	animation = find_child("Animation", true, false) as AnimationPlayer
	audio_root = find_child("Audio", true, false)
	_refresh_radii()
	head_shape = find_child("HeadShape", true, false) as CollisionShape2D
	foot_shape = find_child("FootShape", true, false) as CollisionShape2D
	head_art = _art_of(head)
	foot_art = _art_of(foot)
	_report_missing()


func _art_of(body: Node) -> Node:
	if body == null:
		return null
	return body.find_child("Art", true, false)


func _report_missing() -> void:
	var missing: Array[String] = []
	if head == null: missing.append("Head")
	if foot == null: missing.append("Foot")
	if head_shape == null: missing.append("HeadShape")
	if foot_shape == null: missing.append("FootShape")
	if not missing.is_empty():
		push_warning("Player: 找不到节点 %s —— 角色会画不出来，但游戏不会崩。"
			% ", ".join(missing))


func setup(game_ref: Node2D) -> void:
	game = game_ref
	rig = game_ref.rig
	# 尺寸的唯一来源 = 本场景导出的四个数值（头/脚半径、站立高、蹲下高）。
	_apply_rig()
	# 本体手绘：把画家注册到两个美术槽（和组件的 draw_on 是同一套机制）。
	if rig != null:
		head_painter = BodyArt.new()
		head_painter.bind(head_art, false, rig)
		foot_painter = BodyArt.new()
		foot_painter.bind(foot_art, true, rig)
	sync()


## 把场景导出的尺寸推给物理体；同时把碰撞形状同步成同样的半径，
## 这样编辑器里看到的头/脚大小 = 实际碰撞大小。
func _apply_rig() -> void:
	if rig == null:
		return
	_refresh_radii()
	var dims := layout_dimensions()
	var max_length: float = float(dims["stand_span"]) + maxf(1.0, air_max_extension)
	rig.configure(head_radius, foot_radius, float(dims["stand_span"]),
		float(dims["rest_length"]), float(dims["min_length"]), max_length)
	# 锁杆范围按弹簧静止长度等比缩放（默认 66 → 44~120，小体型自动缩短）。
	rig.rod_min = float(dims["rest_length"]) * (44.0 / 66.0)
	rig.rod_max = float(dims["rest_length"]) * (120.0 / 66.0)
	# 伸缩与重力 / 移动：策划数值全部推给物理。
	rig.gravity = gravity
	rig.rod_settle_speed = ground_extend_speed
	rig.charge_rate = charge_rate
	rig.walk_speed = walk_speed
	rig.ground_accel = ground_accel
	rig.ground_brake = ground_brake
	# 跳跃 / 伸缩杆接口：杆长、收杆长度、砸地力度。
	rig.rod_settle_length = clampf(rod_settle_length, rig.min_length, rig.rod_max)
	rig.rod_retract_length = clampf(rod_retract_length, rig.min_length, rig.rod_settle_length)
	# 起跳冲量 = 空中砸地力度 × 额外力度 × 体型修正；
	# 「满蓄跳高」仍然通过杆长标定控制（jump_height ↔ rod_settle_length）。
	rig.launch_impulse = slam_force * maxf(0.2, jump_power) * jump_calibration
	rig.slam_impulse = slam_force
	# 小跳不用弹簧，但高度固定是当前正常跳的一半。
	rig.small_jump_speed = rig.small_jump_speed_for(jump_height)
	# 分离力度（策划可调）。
	rig.split_impulse = split_impulse
	_apply_shapes()
	_scale_stroke_look()


## 碰撞形状跟随导出的半径（形状资源复制一份，避免和其它玩家实例共享）。
func _apply_shapes() -> void:
	for entry in [[head_shape, head_radius], [foot_shape, foot_radius]]:
		var shape_node: CollisionShape2D = entry[0]
		var radius: float = entry[1]
		if shape_node == null or not shape_node.shape is CircleShape2D:
			continue
		var circle := shape_node.shape as CircleShape2D
		if not circle.resource_local_to_scene:
			circle = circle.duplicate()
			circle.resource_local_to_scene = true
			shape_node.shape = circle
		circle.radius = radius


## 编辑器预览：同步尺寸、线圈、美术朝向。**不改 Head/Foot 的位置**——
## 那两个节点的距离就是实际生效的站立中心距，拖动即可调整。
func _apply_layout() -> void:
	if not Engine.is_editor_hint():
		return
	if head == null or foot == null:
		_bind_nodes()
	if not is_instance_valid(head) or not is_instance_valid(foot):
		return
	_apply_shapes()
	_scale_stroke_look()
	var layout := standing_layout()
	for entry in [[head_art, Vector2(head_width, head_height)],
			[foot_art, Vector2(foot_width, foot_height)]]:
		var art = entry[0]
		if art != null:
			art.size = entry[1]
			var axis: Vector2 = layout["foot"] - layout["head"]
			if axis.length_squared() > 0.001:
				art.rotation = axis.angle() + PI * 0.5
	_sync_coil_points(layout["head"], layout["foot"])


## 编辑器预览里画弹簧：直接写 Line2D 的 points（不调用脚本方法，
## 避免编辑器脚本重载时撞上占位实例）。运行时仍走 coil.set_between()。
func _sync_coil_points(a: Vector2, b: Vector2) -> void:
	var line := coil as Line2D
	if line == null:
		return
	var count: int = int(line.get("coils")) if line.get("coils") != null else 12
	var amplitude: float = float(line.get("amplitude")) if line.get("amplitude") != null else 10.5
	var inset: float = float(line.get("inset")) if line.get("inset") != null else 11.0
	var span := b - a
	var axis := span.normalized() if span.length_squared() > 0.0001 else Vector2.DOWN
	var ortho := axis.orthogonal()
	var start := a + axis * inset
	var end := b - axis * inset
	var packed := PackedVector2Array([start])
	for i in range(1, count):
		var across := amplitude if i % 2 == 0 else -amplitude
		packed.append(start.lerp(end, float(i) / float(count)) + ortho * across)
	packed.append(end)
	line.points = packed
	var outline := line.get_parent().get_node_or_null("Outline") as Line2D
	if outline != null:
		outline.points = packed


## 按导出的 stand_height 重置 Head/Foot 的位置（编辑器的「归位」按钮）。
func _reset_to_exported_height() -> void:
	if head == null or foot == null:
		_bind_nodes()
	if head == null or foot == null:
		return
	_refresh_radii()
	var span: float = maxf(2.0, stand_height - head_radius - foot_radius)
	head.position = Vector2(0.0, -span)
	foot.position = Vector2.ZERO
	_layout_head = head.position
	_layout_foot = foot.position
	_layout_captured = true
	_apply_layout()


## 编辑器里每帧刷新预览（拖动 Head/Foot 时线圈和美术跟着变）。
func _process(_delta: float) -> void:
	if Engine.is_editor_hint() and is_inside_tree():
		_apply_layout()


## 站立时头/脚中心的本地位置。
## 有 Head/Foot 节点时**以节点位置为准**（拖 Head 就能改站立距离）；
## 没绑定节点时用 stand_height − 两个半径兜底。
func standing_layout() -> Dictionary:
	if _layout_captured and not Engine.is_editor_hint():
		return {"head": _layout_head, "foot": _layout_foot}
	if head != null and foot != null:
		return {"head": head.position, "foot": foot.position}
	var span: float = maxf(2.0, stand_height - head_radius - foot_radius)
	return {"head": Vector2(0.0, -span), "foot": Vector2.ZERO}


## 实际生效的站立中心距（= 场景里 Head 与 Foot 的距离）。
func layout_span() -> float:
	return maxf(4.0, Vector2(standing_layout()["head"]).distance_to(Vector2(standing_layout()["foot"])))


## 由场景布局推出的物理长度：站立中心距 / 弹簧静止长度 / 压缩长度。
func layout_dimensions() -> Dictionary:
	var span := layout_span()
	var crouch: float = maxf(head_radius + foot_radius, crouch_height - head_radius - foot_radius)
	return {"stand_span": span, "rest_length": span + REST_PRELOAD, "min_length": crouch}


## 由「头半径 / 脚半径 / 站立总高 / 蹲下总高」推出物理用的长度。
static func derived_dimensions(head_r: float, foot_r: float, stand_h: float,
		crouch_h: float) -> Dictionary:
	var span: float = maxf(4.0, stand_h - head_r - foot_r)
	var crouch: float = maxf(head_r + foot_r, crouch_h - head_r - foot_r)
	return {"stand_span": span, "rest_length": span + REST_PRELOAD, "min_length": crouch}


## 每帧由舞台调用：把物理数据刷到节点上。
func sync() -> void:
	if rig == null:
		return
	var head_pos: Vector2 = rig.head.pos
	var foot_pos: Vector2 = rig.foot.pos
	_move(head, head_pos, head_shape)
	_move(foot, foot_pos, foot_shape)
	_tilt(head_art, rig.head)
	_tilt(foot_art, rig.foot)
	var hue := _spring_color()
	_paint(head_art, head_painter, Vector2(head_width, head_height), Palette.PALE, hue)
	_paint(foot_art, foot_painter, Vector2(foot_width, foot_height), Color("adcac7"), hue)
	if coil != null:
		coil.set_between(head_pos, foot_pos)
		if rig.split:
			# 上下半身分离：弹簧变成一根细的「绳子」；收回时变成琥珀色。
			coil.amplitude = 1.5
			coil.default_color = Color("d9a05b") if rig.reeling else Color("9fb3c8")
		else:
			coil.amplitude = _coil_amplitude
			coil.default_color = hue


## 弹簧的整体颜色：被实体挡住时闪红 → 空中释放全琥珀 → 常规蓄力渐变。
func _spring_color() -> Color:
	if game.spring_blocked > 0.0:
		var flash := clampf(game.spring_blocked / 0.12, 0.0, 1.0)
		return Color("ff6a4a").lerp(Color("ffd0a0"), flash * 0.3)
	if rig.release_glow > 0.0 and rig.air_release:
		return Palette.AMBER
	return Palette.MINT.lerp(Palette.AMBER, rig.charge)


## 身体节点直接摆放；形状如果没挂在身体下面，就自己跟过去。
func _move(body: Node2D, at: Vector2, shape_node: CollisionShape2D) -> void:
	if body != null:
		body.position = at
	if shape_node != null and body != null and not body.is_ancestor_of(shape_node):
		shape_node.global_position = body.global_position


## 占位块跟着碰撞半径走，所以改 CollisionShape2D 时外观也会跟着变。
## 有画家时由画家接管外观（平涂色仅作兜底，比如画家缺失的老场景）。
func _paint(art, painter, art_size: Vector2, base: Color, hue: Color) -> void:
	if art == null:
		return
	art.size = art_size
	if painter != null:
		painter.sync(rig.facing, hue)
		return
	var tint: Color = base.lerp(Palette.AMBER, rig.charge)
	if rig.release_glow > 0.0:
		tint = tint.lerp(Palette.AMBER, clampf(rig.release_glow * 3.0, 0.0, 1.0))
	art.set_fill(tint)


## 身体美术跟随**真实的弹簧轴线**（foot.pos − head.pos）——姿态由物理
## 姿态伺服改变（见 rig._align_posture），美术只是如实呈现，不做任何伪造。
## 平面上轴线竖直 → 旋转量为零；曲面上随轴线倾斜/横置/倒置；悬空时
## 轴线由弹簧惯性决定，美术跟着摆动。
func _tilt(art: Node2D, _body) -> void:
	if art == null or rig == null:
		return
	var axis: Vector2 = rig.foot.pos - rig.head.pos
	if axis.length_squared() < 0.001:
		return
	art.rotation = axis.angle() + PI * 0.5


## 有同名 clip 才播，没有就静默——加动画不需要改这里的代码。
func play_anim(clip: String) -> void:
	if animation != null and animation.has_animation(clip):
		animation.play(clip)

## 线圈摆动幅度、线圈/描边粗细按身体高度等比缩放：
## 默认身体站立距离 55 px 时对应 amplitude 10.5 / coil 4 / outline 6.99，
## 缩到 2 格（21 px）时自动变成约 4 / 1.5 / 2.7，不会显得像根粗绳子。
func _scale_stroke_look() -> void:
	var span := layout_span()
	var factor := clampf(span / 55.0, 0.2, 1.6)
	if coil != null:
		_coil_amplitude = 10.5 * factor
		if rig == null or not rig.split:
			coil.amplitude = _coil_amplitude
		if coil.get("width") != null:
			coil.width = maxf(1.2, 4.0 * factor)
	var outline = get_node_or_null("Visual/Outline")
	if outline != null and outline.get("width") != null:
		outline.width = maxf(1.8, 7.0 * factor)