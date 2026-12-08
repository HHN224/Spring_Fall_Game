@tool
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


func paint_visual() -> void:
	visual.set_fill(Color(FILM, 0.30 + 0.12 * sin(clock * pulse_speed)))
