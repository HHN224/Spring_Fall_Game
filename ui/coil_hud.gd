extends Node2D

const Palette := preload("res://ui/palette.gd")

const BG := Palette.BG
const PANEL := Palette.PANEL
const LINE := Palette.LINE
const WHITE := Palette.WHITE
const MUTED := Palette.MUTED
const MINT := Palette.MINT
const AMBER := Palette.AMBER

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
	# The world has its own clipped canvas. Fill the surrounding interface here.
	draw_rect(Rect2(0, 0, 1140, 103), BG)
	draw_rect(Rect2(0, 103, 27, 554), BG)
	draw_rect(Rect2(821, 103, 319, 554), BG)
	draw_rect(Rect2(0, 657, 1140, 63), BG)
	draw_rect(Rect2(27, 103, 794, 554), LINE, false, 1.0)
	_draw_header()
	_draw_objective()
	_draw_telemetry()
	_draw_controls()
	_draw_footer()
	if game.paused:
		draw_rect(Rect2(28, 104, 792, 552), Color(0.03, 0.06, 0.09, 0.78))
		_text(Vector2(337, 381), "已暂停  ·  按 P 继续", 22, WHITE)
	elif game.completed:
		_draw_finish()
	if game.dialog_open:
		_draw_dialog()
	elif game.talk_target != null:
		_draw_talk_prompt()


## 靠近对话点时的小提示。
func _draw_talk_prompt() -> void:
	var point = game.talk_target
	var speaker := String(point.get("speaker")) if point.get("speaker") != null else ""
	var text := "E  和「%s」对话" % speaker if speaker != "" else "E  对话"
	var width := 40 + text.length() * 14
	var rect := Rect2(28 + (792 - width) * 0.5, 596, width, 34)
	draw_rect(rect, Color(PANEL, 0.96))
	draw_rect(rect, MINT, false, 1.0)
	_text(Vector2(rect.position.x + 14, rect.position.y + 22), text, 15, MINT)


## 底部对话框：说话人 + 当前一句 + 按键提示。
func _draw_dialog() -> void:
	var rect := Rect2(28, 480, 792, 176)
	draw_rect(rect, Color(BG, 0.96))
	draw_rect(rect, MINT, false, 1.0)
	var speaker: String = game.dialog_speaker
	if speaker != "":
		draw_rect(Rect2(rect.position + Vector2(14, 12), Vector2(24 + speaker.length() * 17, 26)),
			Color(MINT, 0.14))
		_text(rect.position + Vector2(26, 31), speaker, 16, MINT)
	var line := ""
	if game.dialog_index < game.dialog_lines.size():
		line = String(game.dialog_lines[game.dialog_index])
	draw_multiline_string(game.font, rect.position + Vector2(20, 78), line,
		HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 40, 17, -1, WHITE)
	var last: bool = game.dialog_index + 1 >= game.dialog_lines.size()
	var hint := "E  收起" if last else "E  继续"
	_text(rect.position + Vector2(rect.size.x - 76, rect.size.y - 14), hint, 13, MUTED)
	_text(rect.position + Vector2(20, rect.size.y - 14),
		"%d / %d" % [game.dialog_index + 1, game.dialog_lines.size()], 12, MUTED)


func _draw_header() -> void:
	draw_rect(Rect2(28, 31, 42, 42), PANEL)
	draw_rect(Rect2(28, 31, 42, 42), LINE, false, 1.0)
	var mark := PackedVector2Array([Vector2(50, 39), Vector2(43, 47), Vector2(55, 50),
		Vector2(43, 56), Vector2(55, 59), Vector2(49, 65)])
	draw_polyline(mark, MINT, 2.3, true)
	_text(Vector2(86, 63), "COILFALL", 34, WHITE, true)
	_text(Vector2(278, 63), "下坠协议", 25, WHITE)
	_text(Vector2(445, 61), "GAME JAM 原型", 15, MUTED)
	_text(Vector2(864, 45), "当前深度", 15, MUTED)
	# 深度按**编辑网格**（16 px）显示，和作图/房间格子一致。
	var depth := maxf((game.rig.foot.pos.y - game.checkpoints[0].y) / 16.0, 0.0)
	_text(Vector2(966, 65), "%04.1f 格" % depth, 24, WHITE)
	draw_line(Vector2(28, 87), Vector2(1112, 87), LINE, 1.0)


func _draw_objective() -> void:
	_card(104, 167)
	_text(Vector2(860, 133), "井道进度", 15, MUTED)
	for i in game.gates.size():
		var status := MINT if i < game.broken else (AMBER if i == game.broken else LINE)
		draw_rect(Rect2(1015 + i * 20, 123, 13, 8), status)
	if game.broken < game.gates.size():
		var gate: Dictionary = game.gates[game.broken]
		_text(Vector2(860, 165), gate.name, 23, WHITE)
		_text(Vector2(860, 191), "%d" % int(gate.need), 18, AMBER, true)
		_text(Vector2(960, 190), "破板能量", 13, MUTED)
		for i in mini(gate.tip.size(), 2):
			_text(Vector2(860, 222 + 24 * i), gate.tip[i], 15, WHITE)
	else:
		_text(Vector2(860, 168), "回收站", 24, WHITE)
		_text(Vector2(860, 203), "%d 块闸板已击穿。" % game.gates.size(), 16, MINT)
		var hint := "按 Shift + R 重开井道。" if game.completed else "落到井底完成本次测试。"
		_text(Vector2(860, 236), hint, 14, WHITE)


func _draw_telemetry() -> void:
	_card(285, 175)
	var rig = game.rig
	_text(Vector2(860, 312), "弹簧蓄压", 15, MUTED)
	_text(Vector2(1035, 312), "%3d%%" % int(roundf(rig.charge * 100.0)), 15, MINT, true)
	_meter(Vector2(860, 322), rig.charge, MINT)
	_text(Vector2(860, 359), "脚部下击能量", 15, MUTED)
	var downward := maxf(rig.foot.vel.y, 0.0)
	var energy: float = 0.5 * rig.foot.mass * downward * downward / game.ENERGY_SCALE
	_text(Vector2(1035, 359), "%4.0f" % energy, 16, AMBER, true)
	_meter(Vector2(860, 369), energy / 1600.0, AMBER)
	if game.broken < game.gates.size():
		var mark: float = 860.0 + 236.0 * clampf(game.gates[game.broken].need / 1600.0, 0.0, 1.0)
		draw_line(Vector2(mark, 366), Vector2(mark, 383), WHITE, 1.4)
	var state := "脚已触地"
	var hue := MINT
	if rig.charging:
		state = "压缩 · 松开 S 释放"
		hue = AMBER
	elif rig.tucked:
		state = "回收 · 两端靠拢"
	elif rig.release_glow > 0.0:
		state = "弹簧释放"
	elif not rig.foot.grounded:
		state = "自由落体" if game.free_fall else "腾空"
	if rig.reeling:
		state = "收回中 · %s固定" % ("上半身" if rig.controlling_upper() else "下半身")
		hue = AMBER
	elif rig.split:
		state = "控制%s · 短按F切换 · 长按F收回" % ("上半身" if rig.controlling_upper() else "下半身")
		hue = AMBER
	if game.spring_blocked > 0.0:
		state = "弹簧被实体挡住"
		hue = Color("ff8a6a")
	elif rig.head.is_stuck() or rig.foot.is_stuck():
		state = "粘附 · S 蓄力 / C 回收 / 反向移动脱离"
	elif rig.foot.surface != "":
		state += " · " + game.surface_title(rig.foot.surface)
	_text(Vector2(860, 409), state, 14, hue)
	if game.impact_time > 0.0:
		var result := "击穿" if game.impact_broke else ("冲击不足" if game.impact_gate >= 0 else "落地")
		var distance := " · %d 格" % game.impact_cells if game.impact_cells > 0 else ""
		_text(Vector2(860, 437), "%s · %.0f%s" % [result, game.impact_score, distance], 15,
			MINT if game.impact_broke else AMBER)
	elif game.broken < game.gates.size():
		_text(Vector2(860, 437), "真实速度判定 · 同时观察两端运动", 13, MUTED)



func _draw_controls() -> void:
	_card(464, 192)
	_text(Vector2(860, 486), "操作", 15, MUTED)
	_control_row(508, "A / D", "左右移动")
	_control_row(534, "S / ↓", "压缩蓄力 · 松开释放")
	_control_row(560, "C", "按住回收 · 弹起后提脚")
	_control_row(586, "空格", "小跳 · 不用弹簧（正常跳一半）")
	_control_row(612, "F", "短按切换控制 · 长按收回")
	_text(Vector2(860, 632), "上v %.0f / 下v %.0f / 距 %.1f px" % [game.rig.head.vel.y,
		game.rig.foot.vel.y, game.rig.head.pos.distance_to(game.rig.foot.pos)], 12, MINT)
	# 角色尺寸直接读玩家场景的导出值，改尺寸后 HUD 也跟着变。
	var stand := 84.0
	var crouch := 59.0
	var player = game._stage.player if game.get("_stage") != null else null
	if player != null and player.get("stand_height") != null:
		stand = float(player.stand_height)
		crouch = float(player.crouch_height)
	_text(Vector2(860, 647), "1 格 = 16 px · 直立约 %.0f / 蹲下 %.0f px" % [stand, crouch], 12, MUTED)


func _draw_footer() -> void:
	_text(Vector2(28, 692), "R  回到本层", 15, MUTED)
	_text(Vector2(157, 692), "SHIFT + R  从头重开", 15, MUTED)
	_text(Vector2(384, 692), "1–4  选层练习", 15, MUTED)
	_text(Vector2(537, 692), "P  暂停", 15, MUTED)
	_text(Vector2(660, 692), "L  组件试验场", 15, MUTED)
	_text(Vector2(780, 692), "F  切换/收回", 15, MUTED)
	_text(Vector2(900, 692), "E  对话", 15, MUTED)
	var t: float = game.elapsed
	_text(Vector2(1000, 692), "%02d:%04.1f" % [int(t / 60.0), fmod(t, 60.0)], 17, MUTED, true)


func _draw_finish() -> void:
	var rect := Rect2(267, 147, 314, 111)
	draw_rect(rect, BG)
	draw_rect(rect, MINT, false, 1.0)
	_text(Vector2(288, 186), "抵达井底", 25, WHITE)
	_text(Vector2(288, 223), "全部闸板已击穿 · Shift + R 再来一轮", 15, MINT)


func _card(y: int, height: int) -> void:
	var rect := Rect2(842, y, 270, height)
	draw_rect(rect, PANEL)
	draw_rect(rect, LINE, false, 1.0)


func _meter(at: Vector2, value: float, color: Color) -> void:
	for i in 24:
		var fill := clampf(value * 24.0 - float(i), 0.0, 1.0)
		var cell := Rect2(at + Vector2(i * 10, 0), Vector2(6, 8))
		draw_rect(cell, LINE)
		if fill > 0.0:
			draw_rect(Rect2(cell.position, Vector2(6.0 * fill, 8)), color)


func _control_row(y: int, key: String, action: String) -> void:
	var rect := Rect2(860, y - 13, 56, 22)
	draw_rect(rect, BG)
	draw_rect(rect, LINE, false, 1.0)
	draw_string(game.mono, Vector2(860, y + 3), key, HORIZONTAL_ALIGNMENT_CENTER, 56, 13, MINT)
	_text(Vector2(928, y + 4), action, 15, WHITE)


func _text(at: Vector2, value: String, size: int, color: Color, numeric := false) -> void:
	draw_string(game.mono if numeric else game.font, at, value, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)
