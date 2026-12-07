extends Node

## Screenshot driver: walks the lab stations so a plain `--write-movie` run shows
## every component. Not part of the game; used to review the lab visuals.

const HOLD := 2.5

var lab: Node
var index := 0
var clock := 0.0


func _ready() -> void:
	lab = get_tree().current_scene.get_node_or_null("Lab")
	if lab == null:
		lab = get_parent().get_node_or_null("Lab")


func _process(dt: float) -> void:
	if lab == null:
		return
	# The movie window never has focus, so defeat the auto-pause.
	lab._set_paused(false)
	clock += dt
	if clock >= HOLD:
		clock = 0.0
		index = (index + 1) % lab.rooms.size()
		lab._jump(index)
