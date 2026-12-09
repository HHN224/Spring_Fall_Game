@tool
extends RefCounted

## One-hit momentum readout shared by breakable components and shaft gates.
## Keep the existing energy thresholds: E = p² / (2m * ENERGY_SCALE).
## This is feedback only, never accumulated damage or a new break rule.
const Palette := preload("res://ui/palette.gd")
const ENERGY_SCALE := 1000.0
const FLASH_TIME := 0.08
const FADE_TIME := 0.42
## Ignore gravity/solver resting contacts (about 4.4 px/s at 240 Hz).
const MIN_HIT_SPEED := 30.0

var ratio := 0.0
var momentum := 0.0
var required_momentum := 0.0
var remaining := 0.0


func show_hit(mass: float, speed: float, energy_needed: float,
		minimum_break_speed := 90.0) -> bool:
	if Engine.is_editor_hint() or mass <= 0.0 or speed < MIN_HIT_SPEED:
		return false
	momentum = mass * speed
	var required_speed := maxf(sqrt(2.0 * maxf(energy_needed, 0.0) * ENERGY_SCALE / mass),
		minimum_break_speed)
	required_momentum = mass * required_speed
	ratio = clampf(momentum / maxf(required_momentum, 0.00001), 0.0, 1.0)
	remaining = FLASH_TIME + FADE_TIME
	return true


func clear() -> void:
	ratio = 0.0
	momentum = 0.0
	required_momentum = 0.0
	remaining = 0.0


## Returns whether the owner needs a repaint (including the final blank frame).
func tick(dt: float) -> bool:
	if remaining <= 0.0:
		return false
	remaining = maxf(remaining - maxf(dt, 0.0), 0.0)
	return true


func alpha() -> float:
	return clampf(remaining / FADE_TIME, 0.0, 1.0)


## Inset on all four sides so it reads as a meter ON the object, not a HUD bar.
static func inset_rect(rect: Rect2) -> Rect2:
	var inset := minf(6.0, minf(rect.size.x, rect.size.y) * 0.15)
	return rect.grow(-inset)


func draw_on(c: CanvasItem, rect: Rect2) -> void:
	if remaining <= 0.0 or Engine.is_editor_hint() or not rect.has_area():
		return
	var box := inset_rect(rect)
	var opacity := alpha()
	var flash := remaining > FADE_TIME
	#c.draw_rect(box, Color(Palette.AMBER, opacity * 0.94))
	c.draw_rect(Rect2(box.position, Vector2(box.size.x * ratio, box.size.y)),
		Color(Palette.AMBER, opacity * 0.82))
	#c.draw_rect(box, Color(Palette.EDGE, opacity), false, 1.0)
	#if box.size.x >= 40.0 and box.size.y >= 13.0:
		#var text := "%d%%" % int(roundf(ratio * 100.0))
		#var font := ThemeDB.fallback_font
		#var font_size := 12
		#var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		#var baseline := box.get_center() + Vector2(-width * 0.5,
			#(font.get_ascent(font_size) - font.get_descent(font_size)) * 0.5)
		#c.draw_string_outline(font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1,
			#font_size, 3, Color(Palette.INK, opacity))
		#c.draw_string(font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1,
			#font_size, Color(Palette.WHITE, opacity))
