@tool
extends "res://components/map_component.gd"

## 可破碎平台 / Breakable platform
##
## A finished version of the gate tiles in the original shaft. Differences:
##   - its own [member threshold] instead of one value per room,
##   - it decides which face receives impacts ([member face]),
##   - every instance breaks on its own (or shares a [member group] on purpose),
##   - it can respawn, and breaking can fire an activation channel.
##
## Impact energy uses the incoming physical velocity: ½mv² / 1000.
const ImpactMeter := preload("res://visual/impact_meter.gd")
const BreakableStyle := preload("res://visual/breakable_style.gd")

@export_range(0.0, 5000.0, 1.0, "or_greater") var threshold := 320.0:
	set(value):
		threshold = maxf(value, 0.0)
		_redraw_fragility()
@export_enum("Top", "Bottom", "Left", "Right", "Any") var face := 0:
	set(value):
		face = value
		_redraw_fragility()
## 侧面（水平）撞击也能撞碎。勾上后，`face` 是 Top 时侧面撞上来同样能碎。
## 水平速度天然比下落慢（有上限），所以侧面撞击会套用 [member side_threshold]
## 这个更低的门槛，避免「满速撞上去也撞不碎」。
@export var side_break := false:
	set(value):
		side_break = value
		_redraw_fragility()
## 侧面撞击的能量门槛（0 表示自动取 threshold 的一半）。
@export_range(0.0, 5000.0, 1.0, "or_greater") var side_threshold := 0.0:
	set(value):
		side_threshold = maxf(value, 0.0)
		_redraw_fragility()
## Seconds until it rebuilds; 0 keeps it broken for the rest of the run.
@export_range(0.0, 30.0, 0.1) var respawn := 0.0
## Platforms sharing a non-empty group shatter together.
@export var group := ""
## 碎裂动画时长（秒）：播完后移除实例，重开时复原。
@export_range(0.0, 2.0, 0.05) var shatter_time := 0.45

var broken := false
var respawn_left := 0.0
## 裂纹由固有门槛决定，而不是累计撞击次数。
var cracks: int:
	get:
		return int(fragility_style().cracks)
var hit_flash := 0.0
## Last failed player impact, expressed as momentum / required momentum.
var impact_meter := ImpactMeter.new()
## 正在播放碎裂动画（节点还在场景里，但已经不参与碰撞）。
var shattered := false
var shatter_left := 0.0


## 默认按主要破坏面的门槛着色；只接受侧撞的板使用实际侧面门槛。
func fragility_style() -> Dictionary:
	var normal := Vector2.RIGHT if face == 2 or face == 3 else Vector2.UP
	return BreakableStyle.appearance(_effective_threshold(normal))


func _redraw_fragility() -> void:
	_redraw()
	# draw_fn 不变时 art_slot 不会重绘，修改阈值必须显式刷新外观。
	if visual != null:
		visual.request_redraw()


func blocks_bodies() -> bool:
	return active and not broken


func surface() -> Dictionary:
	return {} if broken else {"name": "breakable"}


func accept_hit(_body, info: Dictionary) -> bool:
	return not broken and (side_break or _face_matches(info.normal))


## `normal` points from the plate towards the body that hit it, exactly like the
## solution normal in the solver: a landing from above gives (0, -1).
func _face_matches(normal: Vector2) -> bool:
	# 侧面撞击：normal 是水平方向。side_break 开启时，Top 面也接受侧面撞击。
	if side_break and absf(normal.x) > 0.5:
		return true
	match face:
		1: return normal.y > 0.5    # underside: hit from below
		2: return normal.x > 0.5    # left face: hit from the left side
		3: return normal.x < -0.5   # right face: hit from the right side
		4: return true
	return normal.y < -0.5          # top face: landed on it


## 侧面撞击是否用更低门槛：水平速度天然有上限，动能偏低。
func _is_side_hit(normal: Vector2) -> bool:
	return absf(normal.x) > 0.5


func _effective_threshold(normal: Vector2) -> float:
	if side_break and _is_side_hit(normal):
		if side_threshold > 0.0:
			return side_threshold
		return threshold * 0.5
	return threshold


func on_impact(g: Node, body, info: Dictionary) -> void:
	if broken or not active or not info.get("allow_impact", true):
		return
	if not _face_matches(info.normal):
		return
	var need := _effective_threshold(info.normal)
	if info.energy >= need and info.speed > 90.0:
		_break(g, info.point, info.normal)
		body.vel += info.normal * float(info.speed) * 0.17
		return
	# Only surviving player hits get a meter; use the actual normal speed, not
	# energy/need (which would incorrectly show 25% for a 50%-momentum hit).
	if impact_meter.show_hit(body.mass, info.speed, need):
		if visual != null:
			visual.request_redraw()
	if info.energy > need * 0.55:
		hit_flash = 1.0
		# 撞击反馈保持瞬时：不改变用来表示固有易碎程度的裂纹数量。
		if g != null:
			g.burst(info.point, AMBER, 3, 130.0)
			g.play("land", 0.6)


func on_block_hit(g: Node, block, info: Dictionary) -> void:
	if broken:
		return
	if info.energy >= threshold:
		_break(g, info.point, info.normal)


## A pressure plate can shatter this from a distance: the board is treated as if
## it had been hit exactly at its own threshold.
func on_channel(g: Node, on: bool) -> void:
	if not on or broken:
		return
	_break(g, center(), Vector2.UP)


func _break(g: Node, at: Vector2, normal: Vector2) -> void:
	if broken:
		return
	broken = true
	respawn_left = respawn
	_begin_shatter()
	if g != null:
		if group != "":
			g.break_group(group)
		g.shatter(grid_rect(), AMBER, at)
		g.activate(channel, true)
		g.ring(at, AMBER, 52.0)
		g.shake_by(6.0)
		g.play("break", 1.0)


## Called by the level when another member of the same group shattered.
func shatter_from_group(g: Node) -> void:
	if broken:
		return
	broken = true
	respawn_left = respawn
	_begin_shatter()
	if g != null:
		g.shatter(grid_rect(), AMBER, center())


## 进入碎裂状态：先播动画，播完再把实例清掉。
## `respawn > 0` 的平台以「重生」为准，不清理节点。
func _begin_shatter() -> void:
	# Also covers channels, shared groups and respawning platforms. Never leave
	# an old failed-hit meter on a board that was subsequently destroyed.
	impact_meter.clear()
	if visual != null:
		visual.request_redraw()
	if respawn > 0.0:
		return
	shattered = true
	shatter_left = maxf(shatter_time, 0.0)
	if visual != null:
		visual.request_redraw()


## 动画播完：把实例从运行中的场景里清掉。
##
## 交给 game 做「退役」：从 components 里摘掉、从场景移除、隐藏，
## 但对象保留着。按 R / Shift+R 重开时 game 会把它放回原位并复位，
## 所以碎掉的木板能复原。
func _finish_shatter() -> void:
	if not shattered and not broken:
		return
	shattered = false
	shatter_left = 0.0
	active = false
	visible = false
	if game != null and game.has_method("retire_component"):
		game.retire_component(self)
		return
	# 没有 game（比如孤立测试）时退回直接释放。
	queue_free()


func reset_state() -> void:
	super.reset_state()
	broken = false
	respawn_left = 0.0
	hit_flash = 0.0
	impact_meter.clear()
	if visual != null:
		visual.request_redraw()
	shattered = false
	shatter_left = 0.0


func tick(_g: Node, dt: float) -> void:
	super.tick(_g, dt)
	var was_flashing := hit_flash > 0.0
	hit_flash = move_toward(hit_flash, 0.0, dt * 4.0)
	var meter_changed := impact_meter.tick(dt)
	if visual != null and (meter_changed or was_flashing):
		visual.request_redraw()
	# 碎裂动画：播完才清节点。
	if shattered:
		shatter_left -= dt
		if visual != null:
			visual.request_redraw()
		if shatter_left <= 0.0:
			_finish_shatter()
		return
	if broken and respawn_left > 0.0:
		respawn_left -= dt
		if respawn_left <= 0.0:
			broken = false
			_redraw_fragility()


func paint_visual() -> void:
	visual.set_draw_fn(draw_on)


## 造型：木板颜色和裂纹数量线性表示易碎程度；阈值与分组标注保留。
func draw_on(c: CanvasItem) -> void:
	var rect := local_grid_rect()
	if shattered:
		_draw_shatter(c, rect)
		return
	if broken:
		# 幽灵轮廓，让策划仍能看到平台原本的位置。
		c.draw_rect(rect, Color(1.0, 0.68, 0.46, 0.06))
		c.draw_dashed_line(rect.position, Vector2(rect.end.x, rect.position.y),
			Color(1.0, 0.68, 0.46, 0.22), 1.0, 6.0)
		if respawn_left > 0.0:
			c.draw_string(ThemeDB.fallback_font, rect.position + Vector2(6, 16),
				"%.1f" % respawn_left, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1.0, 0.68, 0.46, 0.5))
		return
	var style := fragility_style()
	var light := Color("ffe7bc") if hit_flash > 0.5 else AMBER
	c.draw_rect(Rect2(rect.position + Vector2(0, 4), rect.size), Color("120c10"))
	c.draw_rect(rect, style.fill)
	c.draw_rect(rect, Color(AMBER, 0.65 + 0.35 * hit_flash), false, 1.5)
	top_edge(c, rect, light, 2.0)
	BreakableStyle.draw_cracks(c, rect, style)
	c.draw_string(ThemeDB.fallback_font, rect.position + Vector2(6, rect.size.y - 6),
		"%d" % int(threshold), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(style.text_color, 0.9))
	if group != "":
		c.draw_string(ThemeDB.fallback_font, rect.end - Vector2(-6, 6), group,
			HORIZONTAL_ALIGNMENT_RIGHT, -1, 10, Color(style.text_color, 0.7))
	draw_caption(c, rect.position + Vector2(6, 15), Color(style.text_color, 0.9))
	impact_meter.draw_on(c, rect)

## 碎裂动画：木板切成 5×3 的碎块，向外飞散 + 旋转 + 淡出。
## 进度 0→1 对应 shatter_time；播完由 _finish_shatter() 清掉实例。
func _draw_shatter(c: CanvasItem, rect: Rect2) -> void:
	var total := maxf(shatter_time, 0.001)
	var t := clampf(1.0 - shatter_left / total, 0.0, 1.0)
	var ease_out := 1.0 - pow(1.0 - t, 2.0)
	var style := fragility_style()
	c.draw_rect(rect, Color(style.fill, 0.45 * (1.0 - t)))
	c.draw_rect(rect, Color(AMBER, 0.5 * (1.0 - t)), false, 1.5)
	var cols := 5
	var rows := 3
	var piece_size := Vector2(rect.size.x / float(cols), rect.size.y / float(rows))
	var centre := rect.get_center()
	for i in cols:
		for j in rows:
			var piece_centre := rect.position + Vector2(
				piece_size.x * (float(i) + 0.5), piece_size.y * (float(j) + 0.5))
			var dir := (piece_centre - centre).normalized()
			var offset := dir * 46.0 * ease_out + Vector2(0.0, 150.0 * ease_out * ease_out)
			var spin := (float(i) - float(cols) * 0.5) * 1.1 * ease_out \
				+ (float(j) - float(rows) * 0.5) * 0.6 * ease_out
			var alpha := clampf(1.0 - t * 1.15, 0.0, 1.0)
			c.draw_set_transform(piece_centre + offset, spin, Vector2.ONE)
			var half := piece_size * 0.5
			c.draw_rect(Rect2(-half, piece_size), Color(style.fill, alpha))
			c.draw_rect(Rect2(-half, piece_size), Color(AMBER, alpha * 0.85), false, 1.0)
			c.draw_line(Vector2(-half.x, -half.y), Vector2(half.x, half.y),
				Color(style.crack_color, alpha), 1.0)
	# 收尾闪一下，避免突然消失。
	if t > 0.75:
		var bloom := (t - 0.75) / 0.25
		c.draw_rect(rect, Color(AMBER, 0.35 * (1.0 - bloom)))
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)