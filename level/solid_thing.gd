@tool
extends Node2D

## 地图上的实体（平台 / 闸门 / 回收站）的共同底座。
##
## 它只描述一件事：这里有一个矩形碰撞体，以及它的外观槽和可见的碰撞形状。
## 关卡扫描器认的就是 body_rect()，所以任何子类都会自动参与碰撞。
##
##   Platform  → 逻辑 + Visual(美术槽) + Collision/CollisionShape2D
##
## cells / thin 是**编写参数**，Collision 里的形状只是跟着它变，方便你在编辑器里
## 看见并选中它。

const CELL := 16
const Palette := preload("res://ui/palette.gd")
const GridSpace := preload("res://visual/grid_space.gd")

## 网格尺寸（一格 64 px）。
@export var cells := Vector2i(8, 4):
	set(value):
		cells = Vector2i(maxi(int(value.x), 1), maxi(int(value.y), 1))
		_refresh()
## 只占顶部 24 px（棚架、闸门、回收站这类薄板）。
@export var thin := false:
	set(value):
		thin = value
		_refresh()
## 占位颜色；有贴图时由美术槽自己覆盖。
@export var color := Color(0.15, 0.25, 0.32, 1.0):
	set(value):
		color = value
		_refresh()

var visual = null
## 形状资源是否已经独立（打包会合并相同子资源，见 _apply_geometry）。
var _shape_owned := false


func _enter_tree() -> void:
	if Engine.is_editor_hint():
		set_notify_transform(true)
		snap_to_grid()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED and Engine.is_editor_hint():
		snap_to_grid()


## 编辑器里拖到哪都吸附到 16 px 网格，和组件、房间用同一套格子。
func snap_to_grid() -> void:
	var snapped := position.snapped(Vector2(CELL, CELL))
	if not position.is_equal_approx(snapped):
		position = snapped


## 整格矩形（编辑器手柄用它画，碰撞用 body_rect()）。
func grid_rect() -> Rect2:
	return Rect2(stage_position(), Vector2(cells) * CELL)


func _ready() -> void:
	_apply_geometry()
	# 编辑器里每帧再对齐一次，保证预览和碰撞永远是同一块矩形。
	set_process(Engine.is_editor_hint())


func _process(_delta: float) -> void:
	if Engine.is_editor_hint():
		_apply_geometry()


## 把美术槽和碰撞形状对齐到 cells 的尺寸。
##
## 依赖 _ready() 是不够的：节点加进场景后 _ready 是**延迟**执行的，编辑器里
## 打开场景的那一瞬间两边可能还没同步。所以 _draw() 里也会调一次（见下），
## 保证「看到的就是对上的」。
func _apply_geometry() -> void:
	var size := Vector2(cells.x * CELL, 24.0 if thin else cells.y * CELL)
	if visual == null:
		visual = get_node_or_null("Visual")
	if visual != null:
		visual.configure(Rect2(Vector2.ZERO, size))
		# 注册外观回调：与 map_component.draw_on() 同构的接入点。基类默认画
		# 平涂占位（和美术槽自己的兜底一致），子类 override 画手绘细节。
		if visual.has_method("set_draw_fn"):
			visual.set_draw_fn(draw_on)
		if visual.get("color") != color:
			visual.set_fill(color)
	# 碰撞挂在 Visual 下面：拖表现，碰撞跟着走。
	var shape_node := find_child("Shape", true, false) as CollisionShape2D
	if shape_node != null and shape_node.shape is RectangleShape2D:
		# 打包会合并相同的子资源，所有平台可能共用同一个形状对象，必须复制一份再改。
		if not _shape_owned:
			shape_node.shape = shape_node.shape.duplicate()
			_shape_owned = true
		var shape := shape_node.shape as RectangleShape2D
		if shape.size != size:
			shape.size = size
		if shape_node.position != size * 0.5:
			shape_node.position = size * 0.5


func _refresh() -> void:
	_apply_geometry()
	queue_redraw()


## 世界坐标下的碰撞矩形。关卡扫描器唯一需要知道的东西。
## 祖先节点（Room、分组）的位移会被累加，所以拖 Room 时碰撞跟着走。
func body_rect() -> Rect2:
	return Rect2(stage_position(), Vector2(cells.x * CELL, 24.0 if thin else cells.y * CELL))


## 自己在美术槽本地坐标里的整格矩形（原点 = 槽左上角，槽已在 (0,0) 摆好）。
func art_rect(c: CanvasItem) -> Rect2:
	return Rect2(Vector2.ZERO, c.size)


## 外观钩子：与 map_component.draw_on() 同构。注册到 Visual（visual/art_slot.gd
## 的 set_draw_fn），在**槽的本地坐标**里画。基类 = 平涂占位，保持原本的样子；
## 平台 / 闸门 / 回收站会 override 画手绘细节。注意 draw_fn 一旦注册，
## 槽就不再自己画底色，所以这里必须画满整个 footprint。
func draw_on(c: CanvasItem) -> void:
	c.draw_rect(art_rect(c), color)


## 自己在物理坐标空间里的位置（相对 World）。
func stage_position() -> Vector2:
	return GridSpace.position_of(self)


## 平台/闸门/回收站的分类，扫描器用它填 terrain 表。
func terrain_kind() -> String:
	return "solid"


## 值没变就不写：编辑器打开场景时也会跑同步，无条件赋值会把场景标脏。
func _draw() -> void:
	if not Engine.is_editor_hint():
		return
	# 画之前再对齐一次：_ready 是延迟执行的，编辑器打开场景的一瞬间可能还没同步。
	_apply_geometry()
	# 只描一圈细线：外观交给 Visual（美术槽），这样编辑器里看到的就是游戏里的样子。
	draw_rect(Rect2(Vector2.ZERO, Vector2(cells.x * CELL, 24.0 if thin else cells.y * CELL)),
		Color(1.0, 1.0, 1.0, 0.18), false, 1.0)
