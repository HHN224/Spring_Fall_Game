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

var game: Node2D = null
var rig = null

var head: Node2D = null
var foot: Node2D = null
var head_art = null
var foot_art = null
## 头/脚的矢量画家（player/body_art.gd），替代平涂圆块。
var head_painter = null
var foot_painter = null
var coil = null
var head_shape: CollisionShape2D = null
var foot_shape: CollisionShape2D = null
var animation: AnimationPlayer = null
var audio_root: Node = null


func _ready() -> void:
	_bind_nodes()


## 按名字递归找节点：改层级不会坏，只有改名字才会。
func _bind_nodes() -> void:
	head = find_child("Head", true, false) as Node2D
	foot = find_child("Foot", true, false) as Node2D
	coil = find_child("Coil", true, false)
	animation = find_child("Animation", true, false) as AnimationPlayer
	audio_root = find_child("Audio", true, false)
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
	# 碰撞形状是尺寸的唯一来源：策划改半径，求解器就按新半径算。
	read_radius(head_shape, rig.head)
	read_radius(foot_shape, rig.foot)
	# 本体手绘：把画家注册到两个美术槽（和组件的 draw_on 是同一套机制）。
	if rig != null:
		head_painter = BodyArt.new()
		head_painter.bind(head_art, false, rig)
		foot_painter = BodyArt.new()
		foot_painter.bind(foot_art, true, rig)
	sync()


## 把形状里的圆半径读进物理体；找不到形状就用 rig 的默认值。
func read_radius(shape_node: CollisionShape2D, body) -> void:
	if shape_node == null or not shape_node.shape is CircleShape2D:
		return
	body.radius = (shape_node.shape as CircleShape2D).radius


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
	_paint(head_art, head_painter, rig.head.radius, Palette.PALE, hue)
	_paint(foot_art, foot_painter, rig.foot.radius, Color("adcac7"), hue)
	if coil != null:
		coil.set_between(head_pos, foot_pos)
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
func _paint(art, painter, radius: float, base: Color, hue: Color) -> void:
	if art == null:
		return
	art.size = Vector2.ONE * radius * 2.0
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
