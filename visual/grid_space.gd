extends RefCounted

## 物理坐标空间的换算。
##
## 求解器活在一个坐标系里：**相对 `World` 节点**（World 由舞台创建，跟着相机移动）。
##
## 地图实体可以挂在 Room、分组节点等任意层级下面——这很方便，但算碰撞矩形时
## 必须把这些祖先的位移累加进来，否则就会出现「画在哪、撞在哪」不一致：
## 你把 Room 拖到别处，视觉跟着走，碰撞却留在原地。
##
## `World` 节点由舞台打上标记，累加到这里就停。

const META := "physics_space"


## 把一个节点标记为物理坐标原点（舞台对 World 调用一次）。
static func mark_space(node: Node) -> void:
	if node != null:
		node.set_meta(META, true)


## 节点在物理坐标空间里的位置。
static func position_of(node: Node2D) -> Vector2:
	var offset := node.position
	var cursor: Node = node.get_parent()
	while cursor != null and not cursor.has_meta(META):
		if cursor is Node2D:
			offset += (cursor as Node2D).position
		cursor = cursor.get_parent()
	return offset
