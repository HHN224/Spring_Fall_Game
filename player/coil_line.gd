extends Line2D

## 弹簧外观。逻辑不在这里：只要给它两个点，它就把折线摆好。
##
## 换外观：改 width / default_color，或者给它挂 Gradient、加材质，
## 都不用碰任何逻辑代码。

## 折线的段数（越多越像弹簧，代价是顶点数）。
@export var coils := 12
## 折线左右摆动的幅度（像素）。
@export var amplitude := 10.5
## 两端留出的空隙，免得压在头/脚的形状上。
@export var inset := 11.0


func set_between(a: Vector2, b: Vector2) -> void:
	var span := b - a
	var axis := span.normalized() if span.length_squared() > 0.0001 else Vector2.DOWN
	var ortho := axis.orthogonal()
	var start := a + axis * inset
	var end := b - axis * inset
	var packed := PackedVector2Array([start])
	for i in range(1, coils):
		var across := amplitude if i % 2 == 0 else -amplitude
		packed.append(start.lerp(end, float(i) / float(coils)) + ortho * across)
	packed.append(end)
	points = packed
