@tool
extends Node2D

## 关卡父类：把多个 Room 和**跨房间的东西**（用实体方块拼的轨道、走廊）拼成一张图。
##
## 关卡树长这样：
##
##   Level (level.gd)
##   ├── Room1        （实例 level/rooms/xxx.tscn）
##   ├── Room2
##   ├── RailH1       （平台/实体方块，直接挂在 Level 下）
##   ├── RailV        （轨道 = 实体方块拼的走廊，不属于任何房间）
##   └── RailH2
##
## 两个职责：
##   1. **对齐网格**：拼接时 Room / 轨道方块必须落在 64 网格上，差几个像素整张图
##      的碰撞和格子就会错位（编辑器里拖拽很容易拖歪）。
##   2. **一键整间房镜头**：勾上 `rooms_show_full`，所有房间切「整间房」取景，
##      玩家进哪个房间就看到哪个房间的全景。

const CELL := 64

## 拼接时自动把子节点对齐到 64 网格（编辑器和运行时都会对齐）。
@export var auto_align := true:
	set(value):
		auto_align = value
		if value:
			align_all()
## 勾一下执行一次对齐（执行完自动弹回）。
@export var align_now := false:
	set(value):
		align_now = false
		if value:
			align_all()
## 一键：所有房间使用「整间房」镜头（进哪个房间看哪个房间的全景）。
@export var rooms_show_full := false:
	set(value):
		rooms_show_full = value
		apply_rooms_show_full(value)


## 场景加载时，根节点的属性会在**子节点创建之前**赋值，所以 rooms_show_full 的
## setter 那时还看不到房间。真正应用要等 _ready（子节点都齐了）。
## 编辑器里拖动房间/轨道时也保持 64 对齐——否则两个房间的格子线会一直错开。
## 只在编辑器跑；运行时靠 _ready() 对齐一次就够了。
func _process(_delta: float) -> void:
	if not Engine.is_editor_hint() or not auto_align:
		return
	for child in get_children():
		var node := child as Node2D
		if node == null:
			continue
		if not (node.has_method("is_room") or node.has_method("body_rect")):
			continue
		var snapped := snapped_position(node.position)
		if node.position != snapped:
			node.position = snapped


func _ready() -> void:
	if auto_align:
		align_all()
	apply_rooms_show_full(rooms_show_full)


## 关卡里的所有房间（按树顺序）。
func rooms() -> Array[Node2D]:
	var found: Array[Node2D] = []
	for child in get_children():
		if child.has_method("is_room"):
			found.append(child)
	return found


## 把所有「房间 / 可碰撞实体」对齐到 64 网格。返回被移动的节点数。
func align_all() -> int:
	var moved := 0
	for child in get_children():
		var node := child as Node2D
		if node == null:
			continue
		if not (node.has_method("is_room") or node.has_method("body_rect")):
			continue
		var snapped := snapped_position(node.position)
		if node.position != snapped:
			node.position = snapped
			moved += 1
	return moved


## 网格对齐的纯数学部分（测试直接跑它）。
static func snapped_position(at: Vector2) -> Vector2:
	return at.snapped(Vector2(CELL, CELL))


## 把所有房间切成「整间房」或「继承全局」镜头。
func apply_rooms_show_full(on: bool) -> void:
	for room in rooms():
		room.inherit_camera = not on
		if on:
			room.camera_mode = 2  # 整间房
