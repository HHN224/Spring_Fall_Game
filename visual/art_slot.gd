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


## 由使用方调用：把外观摆到给定矩形上（本地坐标）。
func configure(rect: Rect2) -> void:
	if size != rect.size:
		size = rect.size
	if position != rect.position:
		position = rect.position


## 由使用方调用：换占位颜色（状态变化时用）。
func set_fill(hue: Color) -> void:
	color = hue


func _draw() -> void:
	var origin := Vector2.ZERO if not centered else -size * 0.5
	if texture != null:
		draw_texture_rect(texture, Rect2(origin, size), false)
		return
	if shape == 1:
		draw_circle(origin + size * 0.5, minf(size.x, size.y) * 0.5, color)
	else:
		draw_rect(Rect2(origin, size), color)
