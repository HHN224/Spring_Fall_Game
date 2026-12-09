@tool
extends "res://components/map_component.gd"

## 粘性平台 / Sticky panel
##
## Whatever part of the rig touches it first sticks: the head for hanging, the
## foot for springboard takeoffs. While pinned the body ignores gravity and the
## spring pulls on the free end only, so the two classic moves are:
##
##   hang     jump/launch the head into a ceiling panel, then let the foot dangle
##   borrow   charge S while pinned, release: the whole reaction goes into the
##            free body instead of being shared, so the launch is much stronger
##   reel     hold C to release and pull the free end in
##
## Three ways to let go: the verbs above, steering away from a *vertical* panel
## (peel), or stretching the spring past [member hold] (snap).

## Maximum spring stretch in pixels before the pin rips off (max rig length 230).
@export_range(40.0, 240.0, 1.0) var hold := 208.0
## Peel a wall by holding the stick away from it for this many seconds.
@export var peel_time := 0.10
## Draw a suction pulse when something attaches.
var flash := 0.0

var grabs := 0


func on_hit(g: Node, body, info: Dictionary) -> void:
	if not active:
		return
	if g == null or g.rig == null:
		return
	if g.rig.stick(body, body.pos, info.normal, self, hold):
		grabs += 1
		flash = 1.0
		g.burst(body.pos, AMBER, 5, 120.0)
		g.play("land", 0.5)


func reset_state() -> void:
	super.reset_state()
	flash = 0.0


func tick(_g: Node, dt: float) -> void:
	super.tick(_g, dt)
	flash = move_toward(flash, 0.0, dt * 3.0)


func paint_visual() -> void:
	visual.set_draw_fn(draw_on)


## 造型：深棕底 + 蜂窝吸盘阵列。本地坐标（原点=组件左上角）。
func draw_on(c: CanvasItem) -> void:
	var rect := local_grid_rect()
	c.draw_rect(Rect2(rect.position + Vector2(0, 5), rect.size), Color("0a0f13"))
	c.draw_rect(rect, Color("2a2118"))
	c.draw_rect(rect, Color("6b4a2c"), false, 1.5)
	# 蜂窝吸盘。
	var step := 22.0
	var y := rect.position.y + 12.0
	while y < rect.end.y - 6.0:
		var x := rect.position.x + 12.0
		while x < rect.end.x - 6.0:
			var glow := 0.45 + 0.35 * sin(clock * 2.2 + x * 0.05 + y * 0.04)
			c.draw_circle(Vector2(x, y), 3.4, Color(AMBER, 0.16 * glow))
			c.draw_circle(Vector2(x, y), 2.2, Color(AMBER, 0.45 + 0.25 * glow))
			x += step
		y += step
	c.draw_rect(rect, Color(AMBER, 0.16 + 0.25 * flash), false, 2.0)
	top_edge(c, rect, Color(AMBER, 0.75), 2.0)
	draw_caption(c, rect.position + Vector2(6, 14), Color(1.0, 0.82, 0.6, 0.9))
