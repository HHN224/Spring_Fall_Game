@tool
extends "res://components/缓冲介质/damping_medium.gd"

const GridMotion := preload("res://components/grid_motion.gd")

@export_enum("Automatic", "Channel") var movement_mode := 0
@export_range(-80, 80) var travel_x := 6
@export_range(-80, 80) var travel_y := 0
@export_range(16.0, 600.0, 1.0) var move_speed := 96.0
@export_range(0.0, 4.0, 0.05) var pause_time := 0.3

var motion := GridMotion.new()


# The volume uses grid_rect() for drag and has no collision surfaces.
func collision_rects() -> Array:
	return []


func on_channel(g: Node, on: bool) -> void:
	motion.on_channel(g, channel, on)


func reset_state() -> void:
	super.reset_state()
	motion.reset()
	occupancy = 0


func tick(g: Node, dt: float) -> void:
	if active:
		var travel := Vector2(travel_x, travel_y) * CELL
		position = spawn_position + motion.advance(dt, travel, move_speed, movement_mode == 0, pause_time)
	super.tick(g, dt)
