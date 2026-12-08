@tool
extends "res://level/solid_thing.gd"

## 裂纹闸板：只有落到它上面的冲击能量够大才会碎。
##
## 能量数值和提示文字都写在**这个节点**上，所以调整关卡就是调检查器，
## 不用再翻关卡脚本。

## 击穿所需的冲击能量（HUD 里的「破板能量」，½mv²/1000）。
@export_range(0.0, 5000.0, 1.0, "or_greater") var break_energy := 250.0
## HUD 右侧显示的闸门名。
@export var title := "校准层"
## HUD 右侧的两行操作提示。
@export_multiline var hint := ""


func _ready() -> void:
	thin = true
	color = Color("ffb476")
	super()


func is_gate() -> bool:
	return true


func terrain_kind() -> String:
	return "solid"
