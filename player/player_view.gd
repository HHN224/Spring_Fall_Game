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

var game: Node2D = null
var rig = null

var head: Node2D = null
var foot: Node2D = null
var head_art = null
var foot_art = null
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
	_paint(head_art, rig.head.radius, Palette.PALE)
	_paint(foot_art, rig.foot.radius, Color("adcac7"))
	if coil != null:
		coil.set_between(head_pos, foot_pos)
		coil.default_color = Palette.MINT.lerp(Palette.AMBER, rig.charge)


## 身体节点直接摆放；形状如果没挂在身体下面，就自己跟过去。
func _move(body: Node2D, at: Vector2, shape_node: CollisionShape2D) -> void:
	if body != null:
		body.position = at
	if shape_node != null and body != null and not body.is_ancestor_of(shape_node):
		shape_node.global_position = body.global_position


## 占位块跟着碰撞半径走，所以改 CollisionShape2D 时外观也会跟着变。
## 位置交给场景里摆好的 Art 节点（它自己按 centered 居中）。
func _paint(art, radius: float, base: Color) -> void:
	if art == null:
		return
	art.size = Vector2.ONE * radius * 2.0
	var hue: Color = base.lerp(Palette.AMBER, rig.charge)
	if rig.release_glow > 0.0:
		hue = hue.lerp(Palette.AMBER, clampf(rig.release_glow * 3.0, 0.0, 1.0))
	art.set_fill(hue)


## 有同名 clip 才播，没有就静默——加动画不需要改这里的代码。
func play_anim(clip: String) -> void:
	if animation != null and animation.has_animation(clip):
		animation.play(clip)
