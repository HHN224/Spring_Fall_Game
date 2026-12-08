extends SceneTree

## Renders a scene for a few frames and writes a PNG.
##
##   godot --path . --script tools/screenshot.gd -- res://main.tscn res://build/shot.png 90
##   godot --path . --script tools/screenshot.gd -- res://lab/lab.tscn res://build/lab3.png 90 3
##
## `--headless` cannot draw (the dummy display server never runs _draw), so this
## has to run with a real window. Arguments after `--`:
##   scene path, output path, frames to simulate, optional lab station index.
##
## Not part of the game: tools/ carries a .gdignore so none of this is packed.

var _scene: Node
var _frames := 0
var _limit := 90
var _output := "res://build/shot.png"
var _station := -1


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_scene = load(args[0]).instantiate()
	else:
		_scene = load("res://main.tscn").instantiate()
	if args.size() > 1:
		_output = args[1]
	if args.size() > 2:
		_limit = int(args[2])
	if args.size() > 3:
		_station = int(args[3])
	root.add_child(_scene)
	# A lab station jump has to happen once the level is built.
	if _station >= 0 and _scene.has_method("_jump"):
		_scene.call_deferred("_jump", _station)


func _process(_delta: float) -> bool:
	_frames += 1
	# The window never takes focus under automation, so the game auto-pauses.
	if _scene.has_method("_set_paused"):
		_scene._set_paused(false)
	if _frames < _limit:
		return false
	var image := root.get_texture().get_image()
	if image != null:
		var err := image.save_png(_output)
		print("saved %s (%dx%d) err=%d" % [_output, image.get_width(), image.get_height(), err])
	else:
		print("no viewport image")
	quit()
	return true
