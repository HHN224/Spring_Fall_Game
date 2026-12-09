extends "res://game/game.gd"

## 组件试验场 / Component test map
##
## Same game, same rig, different level: every station is one map component (plus
## a combination room), selectable with the number keys or TAB. Nothing in
## game/game.gd knows this scene exists; it only overrides the HUD and the input.

const LabHud := preload("res://lab/lab_hud.gd")

var station := 0


func _make_hud() -> Node2D:
	return LabHud.new(self)


func _ready() -> void:
	super()
	if not level_loaded:
		return
	show_component_labels = true
	_jump(0)


func _jump(index: int) -> void:
	if rooms.is_empty():
		return
	station = clampi(index, 0, rooms.size() - 1)
	_clear_run()
	_spawn(station)
	_set_paused(false)


func _input(event: InputEvent) -> void:
	if not level_loaded:
		return
	if not (event is InputEventKey) or event.echo:
		return
	var key: Key = event.physical_keycode
	# 对话打开时只接受 E（打开/推进/关闭），其它键不响应。
	if dialog_open:
		if event.pressed and key == KEY_E:
			_talk()
		return
	if event.pressed and key == KEY_E:
		_talk()
		return
	# F：短按切换控制 / 长按收回（按下、松开都要处理）。
	if _f_key(event):
		return
	if not event.pressed:
		return
	if _jump_key(key):
		return
	var count := rooms.size()
	match key:
		KEY_P:
			_set_paused(not paused)
		KEY_R:
			_jump(station)
		KEY_L:
			get_tree().change_scene_to_file("res://main.tscn")
		KEY_TAB:
			_jump((station + (count - 1 if event.shift_pressed else 1)) % count)
		KEY_0:
			_jump(9)
		KEY_MINUS:
			_jump(10)
		KEY_EQUAL:
			_jump(11)
		_:
			if key >= KEY_1 and key <= KEY_9:
				_jump(key - KEY_1)
