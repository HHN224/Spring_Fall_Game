extends Node2D

## Station readout for the component lab. Keeps the same chrome as coil_hud.gd so
## the lab still feels like the same game, but the right panel becomes a station
## index plus a live telemetry block for whatever component you are standing on.

const Palette := preload("res://ui/palette.gd")

const BG := Palette.BG
const PANEL := Palette.PANEL
const LINE := Palette.LINE
const WHITE := Palette.WHITE
const MUTED := Palette.MUTED
const MINT := Palette.MINT
const AMBER := Palette.AMBER

var game: Node2D


func _init(source: Node2D) -> void:
	game = source


func _draw() -> void:
	draw_rect(Rect2(0, 0, 1140, 103), BG)
	draw_rect(Rect2(0, 103, 27, 554), BG)
	draw_rect(Rect2(821, 103, 319, 554), BG)
	draw_rect(Rect2(0, 657, 1140, 63), BG)
	draw_rect(Rect2(27, 103, 794, 554), LINE, false, 1.0)
	_draw_header()
	_draw_stations()
	_draw_detail()
	_draw_telemetry()
	_draw_footer()
	if game.paused:
		draw_rect(Rect2(28, 104, 792, 552), Color(0.03, 0.06, 0.09, 0.78))
		_text(Vector2(337, 381), "已暂停  ·  按 P 继续", 22, WHITE)


func _draw_header() -> void:
	draw_rect(Rect2(28, 31, 42, 42), PANEL)
	draw_rect(Rect2(28, 31, 42, 42), LINE, false, 1.0)
	var mark := PackedVector2Array([Vector2(50, 39), Vector2(43, 47), Vector2(55, 50),
		Vector2(43, 56), Vector2(55, 59), Vector2(49, 65)])
	draw_polyline(mark, MINT, 2.3, true)
	_text(Vector2(86, 63), "COILFALL", 34, WHITE, true)
	_text(Vector2(278, 63), "组件试验场", 25, WHITE)
	_text(Vector2(445, 61), "COMPONENT LAB", 15, MUTED)
	_text(Vector2(864, 45), "站点", 15, MUTED)
	_text(Vector2(966, 65), "%02d / %02d" % [game.station + 1, game.rooms.size()], 24, WHITE, true)
	draw_line(Vector2(28, 87), Vector2(1112, 87), LINE, 1.0)


func _draw_stations() -> void:
	var top := 126.0
	var row := 21.0
	for i in game.rooms.size():
		var room = game.rooms[i]
		var y := top + row * float(i)
		var current: bool = i == game.station
		if current:
			draw_rect(Rect2(842, y - 14, 270, row - 2), PANEL)
			draw_rect(Rect2(842, y - 14, 2, row - 2), MINT)
		var key := "TAB"
		if i < 9:
			key = str(i + 1)
		elif i == 9:
			key = "0"
		elif i == 10:
			key = "-"
		elif i == 11:
			key = "="
		_text(Vector2(852, y), key, 11, MINT if current else LINE.darkened(0.1), true)
		_text(Vector2(880, y), room.title, 14, WHITE if current else MUTED)


func _draw_detail() -> void:
	var room = game.rooms[game.station]
	var y := 126.0 + 21.0 * float(game.rooms.size()) + 18.0
	draw_line(Vector2(842, y - 14), Vector2(1112, y - 14), LINE, 1.0)
	var lines: PackedStringArray = room.hint.split("\n", false)
	for i in mini(lines.size(), 4):
		_text(Vector2(842, y + 4 + 19 * i), lines[i], 13, WHITE)


func _draw_telemetry() -> void:
	var rig = game.rig
	var base := 470.0
	draw_rect(Rect2(842, base - 22, 270, 140), PANEL)
	draw_rect(Rect2(842, base - 22, 270, 140), LINE, false, 1.0)
	_text(Vector2(852, base), "蓄压", 12, MUTED)
	_text(Vector2(1092, base), "%3d%%" % int(roundf(rig.charge * 100.0)), 12, MINT, true)
	_meter(Vector2(852, base + 6), rig.charge, MINT)
	var fall: float = maxf(rig.foot.vel.y, 0.0)
	var energy: float = 0.5 * rig.foot.mass * fall * fall / game.ENERGY_SCALE
	_text(Vector2(852, base + 34), "下击能量", 12, MUTED)
	_text(Vector2(1092, base + 34), "%4.0f" % energy, 12, AMBER, true)
	_meter(Vector2(852, base + 40), energy / 1200.0, AMBER)
	var state := "脚已触地"
	var hue := MINT
	if game.spring_blocked > 0.0:
		state = "弹簧被实体挡住 · 线圈不能穿过"
		hue = Color("ff8a6a")
	elif rig.head.is_stuck() or rig.foot.is_stuck():
		state = "粘附中 · S 蓄力 / C 回收"
		hue = AMBER
	elif rig.charging:
		state = "压缩中 · 松开 S 释放"
		hue = AMBER
	elif rig.tucked:
		state = "回收中"
	elif not rig.foot.grounded:
		state = "腾空"
	if rig.foot.surface != "":
		state += " · " + game.surface_title(rig.foot.surface)
	_text(Vector2(852, base + 68), state, 12, hue)
	var goal_line := "组件 %d 个 · 物块 %d 个" % [game.components.size(), game.blocks.size()]
	var room_goals: Array = game.goals_in_room(game.station)
	if room_goals.size() > 0:
		goal_line = "目标 %d / %d · 本关组件 %d" % [game.goals_lit(game.station), room_goals.size(),
			game.goals_in_room(game.station).size()]
	_text(Vector2(852, base + 88), goal_line, 11, MUTED)
	_text(Vector2(852, base + 108), "上v %.0f / 下v %.0f / 距 %.1f px" % [rig.head.vel.y,
		rig.foot.vel.y, rig.head.pos.distance_to(rig.foot.pos)], 12, MINT)


func _draw_footer() -> void:
	_text(Vector2(28, 692), "R  重置本站", 15, MUTED)
	_text(Vector2(160, 692), "TAB  下一站", 15, MUTED)
	_text(Vector2(324, 692), "1–9 / 0 / - / =  跳站", 15, MUTED)
	_text(Vector2(556, 692), "P  暂停", 15, MUTED)
	_text(Vector2(660, 692), "L  回主井", 15, MUTED)
	var t: float = game.elapsed
	_text(Vector2(1000, 692), "%02d:%04.1f" % [int(t / 60.0), fmod(t, 60.0)], 17, MUTED, true)


func _meter(at: Vector2, value: float, color: Color) -> void:
	for i in 24:
		var fill := clampf(value * 24.0 - float(i), 0.0, 1.0)
		var cell := Rect2(at + Vector2(i * 10, 0), Vector2(6, 6))
		draw_rect(cell, LINE)
		if fill > 0.0:
			draw_rect(Rect2(cell.position, Vector2(6.0 * fill, 6)), color)


func _text(at: Vector2, value: String, size: int, color: Color, numeric := false) -> void:
	draw_string(game.mono if numeric else game.font, at, value, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)
