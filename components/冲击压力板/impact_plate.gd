@tool
extends "res://components/map_component.gd"

## 冲击压力板 / Impact pressure plate
##
## Watches the energy of whatever lands on it (head, foot or a pushable block).
## Above [member threshold] it fires its [member channel]: every component on the
## map that shares the name gets on_channel() and can react (pistons fire, belts
## reverse, breakables shatter, membranes open).
##
## A plate is also solid, so it can be a step; the trigger is the impact, not the
## weight, which keeps the "charge and drop" language of the original game.

@export_range(0.0, 4000.0, 1.0, "or_greater") var threshold := 240.0
## Latching plates stay on; otherwise they release after [member hold_time].
@export var latching := true
@export_range(0.05, 10.0, 0.05) var hold_time := 2.0
## Ignores the head so a plate can be reserved for foot slams.
@export var foot_only := false
## 触发方式，可切换：
##   冲击 —— 只有能量超过 threshold 才触发（蓄力砸下），站着不动不算。
##   重量 —— 东西压在上面就触发（身体站上去、箱子压住），离开复位。
@export_enum("冲击", "重量") var trigger_mode := 0

var pressed := 0.0
var triggered := false
var release_left := 0.0
var last_value := 0.0
var flash := 0.0


func contact_skin() -> float:
	return 1.5


func _armed() -> bool:
	return active


func on_hit(g: Node, body, info: Dictionary) -> void:
	if trigger_mode == 1 or not bool(info.get("allow_impact", true)) or not _armed():
		return
	if foot_only and g != null and body == g.rig.head:
		return
	_try_fire(g, info.energy, info.point)


func on_block_hit(g: Node, block, info: Dictionary) -> void:
	if trigger_mode == 0 and _armed():
		_try_fire(g, info.energy, info.point)


## 有没有东西**压在**板子上：箱子，或者玩家自己的脚/头。
func _weight_pressed() -> bool:
	return _block_pressing() or _body_pressing()


## 玩家身体是否踩在板面上（脚/头贴着板顶、水平有重叠）。
func _body_pressing() -> bool:
	if game == null:
		return false
	var top := grid_rect().position.y
	var x0 := grid_rect().position.x
	var x1 := grid_rect().end.x
	var bodies := [game.rig.foot]
	if not foot_only:
		bodies.append(game.rig.head)
	for body in bodies:
		if body == null:
			continue
		var bottom: float = body.pos.y + body.radius
		if absf(bottom - top) > 4.0:
			continue
		if body.pos.x - body.radius >= x1 or body.pos.x + body.radius <= x0:
			continue
		return true
	return false


## 有没有箱子（可移动物块）压在这个板上：箱底贴着板顶、水平范围有重叠。
func _block_pressing() -> bool:
	if game == null:
		return false
	var top := grid_rect().position.y
	for block in game.blocks:
		if not block.active or block.frozen:
			continue
		var bottom: float = block.stage_position().y + block.size().y
		if absf(bottom - top) > 6.0:
			continue
		var x0: float = block.stage_position().x
		var x1: float = x0 + block.size().x
		if x1 <= grid_rect().position.x or x0 >= grid_rect().end.x:
			continue
		return true
	return false


func _try_fire(g: Node, energy: float, at: Vector2) -> void:
	pressed = 1.0
	last_value = energy
	if triggered:
		return
	# 冲击触发：能量要够 threshold。重量模式的「压住」走 tick() 的 _weight_pressed()。
	if energy < threshold:
		if energy > threshold * 0.5:
			flash = 0.6
		return
	_trigger_fire(g, at)


func reset_state() -> void:
	super.reset_state()
	pressed = 0.0
	triggered = false
	release_left = 0.0
	last_value = 0.0
	flash = 0.0


func tick(_g: Node, dt: float) -> void:
	super.tick(_g, dt)
	pressed = move_toward(pressed, 0.0, dt * 2.5)
	flash = move_toward(flash, 0.0, dt * 3.0)
	# 视觉状态在变（按压下沉动画、闪烁、触发变色）时才重绘；静止时零开销。
	if (pressed > 0.0 or flash > 0.0 or triggered) and visual != null:
		visual.request_redraw()
	# 重量模式：箱子压住、或身体站上去都算「按住」，不依赖冲击力。
	if trigger_mode == 1 and active and _weight_pressed():
		if not triggered:
			_trigger_fire(_g, center())
		pressed = 1.0
		release_left = hold_time
		return
	if not triggered:
		return
	# 复位时机分两种：
	#   锁存(latching)：玩家/箱子彻底离开压力板（pressed 归零）后解锁，下次踩又能触发；
	#   非锁存：按 hold_time 定时释放。
	if latching:
		if trigger_mode == 1 and pressed <= 0.0:
			triggered = false
			if game != null:
				game.activate(channel, false)
	else:
		release_left -= dt
		if release_left <= 0.0:
			triggered = false
			if game != null:
				game.activate(channel, false)


func _trigger_fire(g: Node, at: Vector2) -> void:
	triggered = true
	release_left = hold_time
	flash = 1.0
	if g != null:
		g.activate(channel, true)
		g.burst(at, MINT, 8, 190.0)
		g.ring(at, MINT, 40.0)
		g.play("break", 0.5)


func paint_visual() -> void:
	visual.set_draw_fn(draw_on)


## 造型：沉底按钮 + 竖线 + 阈值与连线标注。本地坐标（原点=组件左上角）。
func draw_on(c: CanvasItem) -> void:
	var rect := local_grid_rect()
	# 触发时按钮明显下沉，压住状态一眼可见。
	var down := pressed * 9.0
	c.draw_rect(Rect2(rect.position + Vector2(0, 3), rect.size), Color("070d13"))
	c.draw_rect(rect, Color("14252f"))
	c.draw_rect(rect, Color("2f4a58"), false, 1.0)
	# 触发时按钮下沉。
	var pad := Rect2(rect.position + Vector2(4, 3 + down), rect.size - Vector2(8, 8))
	var hue := MINT if triggered else (Color(AMBER) if flash > 0.0 else EDGE)
	# 触发/被压时：按钮填充更亮更实，边框加粗，一眼能看出「被压住了」。
	var fill_a := 0.16 if not triggered else 0.62
	var edge_w := 1.5 if not triggered else 2.5
	c.draw_rect(pad, Color(hue, fill_a))
	c.draw_rect(pad, hue, false, edge_w)
	for i in 3:
		var x := pad.position.x + pad.size.x * (0.3 + 0.2 * i)
		c.draw_line(Vector2(x, pad.position.y + 5), Vector2(x, pad.end.y - 5), Color(hue, 0.55 if not triggered else 0.95), 2.0)
	c.draw_string(ThemeDB.fallback_font, rect.position + Vector2(6, 13),
		"PLATE %d" % int(threshold), HORIZONTAL_ALIGNMENT_LEFT, -1, 10,
		Color(0.72, 0.95, 0.90, 0.75))
	# 被压住时在标题下方加一行醒目的状态提示。
	if triggered:
		c.draw_string(ThemeDB.fallback_font, rect.position + Vector2(6, 27),
			"▸ 已压下", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(MINT, 0.95))
	if channel != "":
		c.draw_string(ThemeDB.fallback_font, rect.position + Vector2(6, 39),
			"→ " + channel, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(MINT, 0.65))
	draw_caption(c, rect.position + Vector2(6, 51), Color(0.75, 1.0, 0.93, 0.9))
