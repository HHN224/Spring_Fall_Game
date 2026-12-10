extends RefCounted

var progress := 0.0
var endpoint := 1.0
var wait_left := 0.0
var powered := false


func reset() -> void:
	progress = 0.0
	endpoint = 1.0
	wait_left = 0.0
	powered = false


func on_channel(game: Node, channel: String, on: bool) -> void:
	powered = on
	if powered:
		return
	# Another plate on the same channel may still be pressed.
	for component in game.components:
		if (component.active and component.channel == channel
				and component.get("triggered") == true):
			powered = true
			return


## Returns the current offset along the path. Solid platforms can veto a step.
func advance(dt: float, travel: Vector2, speed: float, automatic: bool, pause: float,
		allow_move := Callable()) -> Vector2:
	wait_left = maxf(wait_left - dt, 0.0)
	var distance := travel.length()
	if distance == 0.0 or wait_left > 0.0:
		return travel * progress
	var target := endpoint if automatic else (1.0 if powered else 0.0)
	var next := move_toward(progress, target, speed * dt / distance)
	var shift := travel * (next - progress)
	if next != progress and (not allow_move.is_valid() or allow_move.call(shift)):
		progress = next
		if automatic and progress == target:
			endpoint = 1.0 - target
			wait_left = pause
	return travel * progress
