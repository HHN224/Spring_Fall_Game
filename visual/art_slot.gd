@tool
extends Node2D

## 美术槽 / Art slot
##
## 这里是「外观」，不是「美术」。游戏跑起来只需要一个能看懂位置的占位块，
## 真资源到位之后有两种换法，都不用改任何逻辑代码：
##
##   1. 选中这个节点，把图片拖到 `texture` —— 立即替换掉占位矩形；
##   2. 把这个节点的脚本删掉，换成 Sprite2D / AnimatedSprite2D / 一整套子树。
##
## 约定：从本地原点 (0,0) 画到 (0,0)+size，所以谁用谁设 size 和 position。

@export var texture: Texture2D:
	set(value):
		texture = value
		queue_redraw()
## 占位颜色。没有贴图时用它画块。
@export var color := Color(0.6, 0.8, 0.9, 1.0):
	set(value):
		if color != value:
			color = value
			queue_redraw()
@export var size := Vector2(64, 64):
	set(value):
		if size != value:
			size = value
			queue_redraw()
@export_enum("Rect", "Circle") var shape := 0:
	set(value):
		if shape != value:
			shape = value
			queue_redraw()
## 以节点原点为中心绘制（玩家身体这种），否则从原点向右下画（组件那种）。
@export var centered := false:
	set(value):
		if centered != value:
			centered = value
			queue_redraw()

## 自定义绘制回调。由组件通过 set_draw_fn() 注册：它会在 _draw() 里以
## **本地坐标**（原点 = 组件的左上角）被调用，用来画矢量造型（弹簧、滚轮、
## 吸盘、箭头……），替代掉纯色占位块。
##
## 约定：回调签名 func (c: CanvasItem) -> void，内部直接对 c 调用 draw_*。
## 没有注册时（null），退回下面的纯色块 / 贴图绘制。
var draw_fn: Callable


## 由使用方调用：把外观摆到给定矩形上（本地坐标）。
func configure(rect: Rect2) -> void:
	if size != rect.size:
		size = rect.size
	if position != rect.position:
		position = rect.position


## 由使用方调用：换占位颜色（状态变化时用，造型模式下的兜底色）。
func set_fill(hue: Color) -> void:
	if color != hue:
		color = hue
		queue_redraw()


## 由组件调用：注册自定义造型绘制回调。传 null 回到纯色占位模式。
func set_draw_fn(fn: Callable) -> void:
	# 无变化就提前退出：组件（map_component）在编辑器里每帧 _process 都会调一次
	# paint_visual → set_draw_fn，若每次无条件 queue_redraw，放置 N 个组件后编辑器
	# 每帧就有 N 次无意义重绘，负担随组件数线性累积，长按画笔拖几十格后卡死崩溃。
	# 只有回调真的变了才重绘。
	if draw_fn == fn:
		return
	draw_fn = fn
	queue_redraw()


## 由组件调用：状态变化（按压、伸缩、滚动……）时手动要求重绘一次。
## 和 set_draw_fn 不同，它不判断回调是否变化——组件自己决定「这一刻该重绘了」。
## 不要每帧调用（会退化成全量重绘、拖慢运行时）；只在状态跃迁的那一帧调。
func request_redraw() -> void:
	queue_redraw()


func _draw() -> void:
	var origin := Vector2.ZERO if not centered else -size * 0.5
	if draw_fn.is_valid():
		# 造型模式下组件自己负责画满整个 footprint；这里先把底填平，
		# 避免节点尺寸变化时露出上一帧的残影。
		draw_fn.call(self)
		return
	if texture != null:
		draw_texture_rect(texture, Rect2(origin, size), false)
		return
	if shape == 1:
		draw_circle(origin + size * 0.5, minf(size.x, size.y) * 0.5, color)
	else:
		draw_rect(Rect2(origin, size), color)
