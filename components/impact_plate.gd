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
	if not bool(info.get("allow_impact", true)):
		return
	if not _armed():
		return
	if foot_only and g != null and body == g.rig.head:
		return
	_try_fire(g, info.energy, info.point)


func on_block_hit(g: Node, block, info: Dictionary) -> void:
	if _armed():
		_try_fire(g, info.energy, info.point)


func _try_fire(g: Node, energy: float, at: Vector2) -> void:
	pressed = 1.0
	last_value = energy
	if triggered:
		return
	if energy < threshold:
		if energy > threshold * 0.5:
			flash = 0.6
		return
	triggered = true
	release_left = hold_time
	flash = 1.0
	if g != null:
		g.activate(channel, true)
		g.burst(at, MINT, 8, 190.0)
		g.ring(at, MINT, 40.0)
		g.play("break", 0.5)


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
	if triggered and not latching:
		release_left -= dt
		if release_left <= 0.0:
			triggered = false
			if game != null:
				game.activate(channel, false)


func draw_on(c: CanvasItem) -> void:
	var rect := grid_rect()
	var down := pressed * 5.0
	c.draw_rect(Rect2(rect.position + Vector2(0, 3), rect.size), Color("070d13"))
	c.draw_rect(rect, Color("14252f"))
	c.draw_rect(rect, Color("2f4a58"), false, 1.0)
	# The pad itself sinks when it fires.
	var pad := Rect2(rect.position + Vector2(4, 3 + down), rect.size - Vector2(8, 8))
	var hue := MINT if triggered else (Color(AMBER) if flash > 0.0 else EDGE)
	c.draw_rect(pad, Color(hue, 0.16 if not triggered else 0.30))
	c.draw_rect(pad, hue, false, 1.5)
	for i in 3:
		var x := pad.position.x + pad.size.x * (0.3 + 0.2 * i)
		c.draw_line(Vector2(x, pad.position.y + 5), Vector2(x, pad.end.y - 5), Color(hue, 0.55), 2.0)
	c.draw_string(ThemeDB.fallback_font, rect.position + Vector2(6, 13),
		"PLATE %d" % int(threshold), HORIZONTAL_ALIGNMENT_LEFT, -1, 10,
		Color(0.72, 0.95, 0.90, 0.75))
	if channel != "":
		c.draw_string(ThemeDB.fallback_font, rect.position + Vector2(6, 25),
			"→ " + channel, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(MINT, 0.65))
	draw_caption(c, rect.position + Vector2(6, 38), Color(0.75, 1.0, 0.93, 0.9))
