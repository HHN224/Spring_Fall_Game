extends RefCounted

## 头部与靴子的矢量画家：由 player_view 注册到两个美术槽（visual/art_slot.gd
## 的 set_draw_fn），替代平涂圆块。画法移植自旧 shaft_art.gd 的 _draw_rig。
##
## 槽以自身原点为中心（centered），所以本地 (0,0) = 身体圆心；比例按槽的
## size（= 半径 × 2）缩放，策划改 CollisionShape2D 半径时外观跟着变。

const Palette := preload("res://ui/palette.gd")

const PALE := Color("d9f7ed")
const MINT := Palette.MINT

var is_boot := false
var rig = null
## 弹簧颜色：蓄力变琥珀、卡簧变红。由 player_view 每帧推送。
var _hue := MINT
var _facing := 1.0
var _art: Node2D = null


func bind(art: Node2D, boot: bool, rig_ref) -> void:
	_art = art
	is_boot = boot
	rig = rig_ref
	if art.has_method("set_draw_fn"):
		art.set_draw_fn(draw)


## 每帧推送姿态相关状态，只有真的变了才要求重绘（本地原点跟随节点移动
## 由引擎处理，不需要重绘）。
func sync(facing: float, hue: Color) -> void:
	if facing == _facing and hue == _hue:
		return
	_facing = facing
	_hue = hue
	if _art != null:
		_art.request_redraw()


func draw(c: CanvasItem) -> void:
	if is_boot:
		_draw_boot(c)
	else:
		_draw_head(c)


## 头：淡色外壳 + 观察窗 + 一对朝向眼睛 + 下颚条。
func _draw_head(c: CanvasItem) -> void:
	var size: Vector2 = _art.size if _art != null else Vector2(26, 26)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2(0.62, 13.0 / 16.0) * (size / 26.0))
	var shell := PackedVector2Array([Vector2(-22, -7), Vector2(-13, -16), Vector2(14, -16),
		Vector2(22, -8), Vector2(22, 8), Vector2(14, 16), Vector2(-15, 16), Vector2(-22, 10)])
	c.draw_colored_polygon(shell, PALE)
	c.draw_polyline(shell, Color("f3fff9"), 1.5, true)
	c.draw_rect(Rect2(Vector2(-16, -8), Vector2(32, 15)), Color("102833"))
	var gaze := Vector2(_facing * 3.5, 0)
	for x in [-7.0, 4.0]:
		c.draw_rect(Rect2(gaze + Vector2(x, -4), Vector2(3, 7)), MINT)
	c.draw_rect(Rect2(Vector2(-21, 9), Vector2(42, 3)), Color("648e8d"))
	c.draw_set_transform(Vector2.ZERO)


## 靴子：灰绿靴身 + 深色鞋底带 + 弹簧色的系带条。
func _draw_boot(c: CanvasItem) -> void:
	var size: Vector2 = _art.size if _art != null else Vector2(32, 32)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2(0.68, 16.0 / 11.0) * (size / 32.0))
	var boot := PackedVector2Array([Vector2(-15, -11), Vector2(15, -11), Vector2(23, -5),
		Vector2(23, 7), Vector2(17, 11), Vector2(-17, 11), Vector2(-23, 7), Vector2(-23, -5)])
	c.draw_colored_polygon(boot, Color("adcac7"))
	c.draw_rect(Rect2(Vector2(-19, 5), Vector2(38, 4)), Color("263e4a"))
	c.draw_rect(Rect2(Vector2(-10, -4), Vector2(20, 4)), _hue)
	c.draw_set_transform(Vector2.ZERO)
