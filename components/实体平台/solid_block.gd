@tool
extends "res://components/map_component.gd"

## 完全实体平台 / Solid block
##
## Blocks the head and the foot *and* the spring that joins them: the rig cannot
## drag its coil through it. This is the only component that sets blocks_spring(),
## so it is the reference for "you cannot cheat here".
##
## Reading the difference on the test map: a membrane of the same size lets the
## head hop over the wall and drags the foot after it, a solid one refuses.

func blocks_spring() -> bool:
	return true


func paint_visual() -> void:
	visual.set_fill(Color("2b4655"))
