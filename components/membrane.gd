extends "res://components/map_component.gd"

## 半透膜 / Semi-permeable membrane
##
## The body cannot pass, the spring can. Mechanically this is what every tile in
## the original map already did (only the two bodies are simulated, the coil is
## just a distance constraint), so the membrane exists to make that rule legible
## and to give level designers a "soft" wall next to solid_block.gd.
##
## The film flexes when a body presses on it and lets the coil through without a
## scratch.

## Pulses the film so it reads as alive even when nothing touches it.
@export var pulse_speed := 2.0


func draw_on(c: CanvasItem) -> void:
	var rect := grid_rect()
	var wave := 0.5 + 0.5 * sin(clock * pulse_speed)
	c.draw_rect(rect, Color(FILM, 0.10 + 0.05 * wave))
	# Film surface: vertical shimmer bands.
	var bands := int(maxf(2.0, rect.size.x / 22.0))
	for i in bands:
		var t := (float(i) + 0.5) / float(bands)
		var x := rect.position.x + rect.size.x * t
		var a := 0.16 + 0.22 * (0.5 + 0.5 * sin(clock * pulse_speed + t * 6.0))
		c.draw_line(Vector2(x, rect.position.y + 3), Vector2(x, rect.end.y - 3), Color(FILM, a), 1.0)
	c.draw_rect(rect, Color(FILM, 0.62 + 0.18 * wave), false, 2.0)
	# A darker inner edge so the film reads against the near-black shaft.
	c.draw_rect(rect.grow(-2.0), Color(FILM, 0.25), false, 1.0)
	# Corner pins.
	for corner in [rect.position, Vector2(rect.end.x, rect.position.y),
			Vector2(rect.position.x, rect.end.y), rect.end]:
		c.draw_circle(corner, 2.4, Color(FILM, 0.75))
	# Two chevrons that hint "the coil goes through".
	var mid := rect.get_center()
	for side in [-1.0, 1.0]:
		var base := mid + Vector2(0, side * 11.0)
		c.draw_line(base + Vector2(-7, 0), base + Vector2(0, -side * 6.0), Color(FILM, 0.35), 1.4, true)
		c.draw_line(base + Vector2(7, 0), base + Vector2(0, -side * 6.0), Color(FILM, 0.35), 1.4, true)
	draw_caption(c, rect.position + Vector2(6, 15), Color(FILM, 0.85))
