extends Node2D

## 粒子与冲击环。
##
## 这些是「临时效果」，不是地图上的实体，所以仍然用代码画——但只有最基础的
## 方块和折线，没有贴图。要给它们真资源，就在 world_fx.gd 里换成
## CPUParticles2D / GPUParticles2D，或者把这里换成实例化粒子场景。
##
## 画在世界坐标；父节点 World 负责相机偏移。

var game: Node2D


## 允许两种用法：代码里 `X.new(game)`，或者在场景里作为节点摆好（这时靠往上找）。
func _init(source: Node2D = null) -> void:
	game = source


func _ready() -> void:
	if game == null:
		game = _find_game()


func _find_game() -> Node2D:
	var node := get_parent()
	while node != null:
		if node.has_method("_scan_level"):
			return node
		node = node.get_parent()
	return null


func _draw() -> void:
	if game == null:
		return
	for ring in game.rings:
		var points := PackedVector2Array()
		var hue: Color = ring.hue
		hue.a = (1.0 - ring.age) * 0.5
		for i in 25:
			var angle := TAU * float(i) / 24.0
			points.append(ring.pos + Vector2(cos(angle), sin(angle) * 0.28) * ring.radius * ring.age)
		draw_polyline(points, hue, 1.4, true)
	for particle in game.particles:
		var hue: Color = particle.hue
		hue.a = minf(particle.life / particle.full * 1.5, 1.0)
		draw_rect(Rect2(particle.pos, Vector2.ONE * particle.size), hue)
