extends Node2D

## 粒子与冲击环。
##
## 这些是「临时效果」，不是地图上的实体，所以仍然用代码画——但只有最基础的
## 方块和折线，没有贴图。要给它们真资源，就在 world_fx.gd 里换成
## CPUParticles2D / GPUParticles2D，或者把这里换成实例化粒子场景。
##
## 画在世界坐标；父节点 World 负责相机偏移。

const Palette := preload("res://ui/palette.gd")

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
	_draw_rig_feedback()


## 弹簧的状态反馈（移植自旧 shaft_art 的 _draw_rig 里的反馈部分）：
## 蓄力弧、被实体挡住的闪红、粘性面板的胶点与张力、下坠拖尾。
## 弹簧本体和头脚由 player 场景自己画；这里只画不属于任何节点的临时效果。
func _draw_rig_feedback() -> void:
	var rig = game.rig
	var mint: Color = Palette.MINT
	var amber: Color = Palette.AMBER
	if rig.charge > 0.02:
		draw_arc(rig.head.pos, 19.0, -PI / 2, -PI / 2 + TAU * rig.charge, 36, amber, 1.6, true)
	if game.spring_blocked > 0.0:
		draw_circle(game.spring_block_at, 5.0 + 4.0 * game.spring_blocked,
			Color(1.0, 0.42, 0.29, 0.45))
		draw_arc(game.spring_block_at, 8.0 + 6.0 * game.spring_blocked, 0.0, TAU, 12,
			Color(1.0, 0.55, 0.35, 0.8), 1.6, true)
	var stretch: float = rig.foot.pos.distance_to(rig.head.pos)
	for body in [rig.head, rig.foot]:
		if not body.is_stuck():
			continue
		var tension := clampf(stretch / maxf(body.stick_hold, 1.0), 0.0, 1.0)
		var glue: Color = amber.lerp(Color("ff6a4a"), tension)
		draw_circle(body.stuck_point, 7.0 + 3.0 * tension, Color(glue, 0.22))
		draw_arc(body.stuck_point, 9.0 + 4.0 * tension, 0.0, TAU, 20, Color(glue, 0.85), 2.0, true)
	if rig.foot.vel.y > 350.0:
		var trail := minf(rig.foot.vel.y / 12.0, 84.0)
		for side: float in [-1.0, 1.0]:
			var at: Vector2 = rig.foot.pos + Vector2(side * 26.0, -3)
			draw_line(at, at - Vector2(rig.foot.vel.x * 0.03, trail), Color(mint, 0.32), 2.0, true)
