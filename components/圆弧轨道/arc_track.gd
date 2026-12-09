@tool
extends "res://components/map_component.gd"

## 圆弧轨道 / Arc track
##
## 一个真正的四分之一圆弧碰撞面 —— 不是把矩形平台画成弧形，而是把
## `deepest_contact()` 覆写成「圆 vs 四分之一圆区域」的解析解，所以头部和
## 脚部都能沿弧面滑动、爬升、倒挂，全部走既有的碰撞管线（冲击、弹开、
## 落地、表面修饰）。
##
## 形状由两个参数决定：
##   orientation  弧心在外接框的哪一个角（左上 / 右上 / 左下 / 右下）。
##                弧心决定了弧从哪条边扫到哪条边。
##   mode         凹面 = 弯壁（滑道：实体在弧的远角，弧面向弧心凹，
##                底边是地面、另一条边是墙，经典四分之一滑道）。
##                凸面 = 圆角实体（实体填满弧心一侧的四分之一圆盘，
##                弧面向外凸，像一段圆角的坡/坎）。
##
## 碰撞是**解析**的（不是多边形近似）：身体圆心到「弧 + 两条直边」三个
## 特征取最近，凹凸两种模式各自给出正确的逃逸方向。纯数学在静态函数
## `contact()` 里，component_test 不实例化组件也能直接测它。
##
## 已知限制（v1）：
##   - 弹簧本体不做弧面阻挡（和单向平台一样：挡身体、不挡线圈）。
##   - 可推动箱子与弧面按外接矩形处理（箱子是轴对齐盒子，箱层读的是
##     collision_rects()）——不要把箱子推进弧面区域。
##   - 弧面接触的支撑判定沿用 normal.y < -0.65：接近竖直的那段弧上
##     角色算「悬空」，用空中操控，这是自然物理，不是 bug。

@export_enum("左上", "右上", "左下", "右下") var orientation := 0:
	set(value):
		orientation = value
		_redraw()
## 凹面（弯壁，默认）= 1；凸面（圆角实体）= 0。
@export_enum("凸面", "凹面") var mode := 1:
	set(value):
		mode = value
		_redraw()

## 半径模式：直接给半径（格），占格由半径自动推出来（拖网格手柄改的也是半径）。
## 四分之一：占格 = 2r × 2r？不，是 r × r；半圆：占格 = 2r × r。
@export_range(1, 32, 1) var radius_cells := 8:
	set(value):
		radius_cells = maxi(1, value)
		_apply_cells()
## 形状：四分之一 = 原来的 1/4 弧；半圆 = 一个整节点（U 形槽 / 圆拱，碰撞是整段半圆）。
@export_enum("四分之一", "半圆") var shape := 0:
	set(value):
		shape = value
		_apply_cells()
		_redraw()

const ARC_STEPS := 24
const HALF_STEPS := 48
var _ready_init := false


## 弧半径（像素）。半径模式：直接由 radius_cells 决定。
func radius_px() -> float:
	return float(maxi(radius_cells, 1)) * CELL


## 从 cells 反推半径（拖网格手柄时用）。
func _radius_from_cells() -> int:
	if shape == 1:
		return maxi(maxi(cells.y, roundi(float(cells.x) * 0.5)), 1)
	return maxi(maxi(cells.x, cells.y), 1)


## 把占格按「半径 + 形状」补齐：四分之一 r×r；半圆 2r×r。
func _apply_cells() -> void:
	var r := maxi(radius_cells, 1)
	var want := Vector2i(r, r) if shape == 0 else Vector2i(r * 2, r)
	if cells != want:
		cells = want


func _ready() -> void:
	super._ready()
	if not _ready_init:
		_ready_init = true
		# 场景里存的是 cells；先按它反推半径，再补齐（四分之一/半圆两种都兼容）。
		radius_cells = _radius_from_cells()
		_apply_cells()
	_update_dims()


## 编辑器里同步：拖手柄改了 cells → 反推半径 → 重新补齐占格。
func _process(delta: float) -> void:
	super._process(delta)
	if not Engine.is_editor_hint():
		return
	var r := _radius_from_cells()
	if r != radius_cells:
		radius_cells = r
		if shape == 1:
			var want := Vector2i(r * 2, r)
			if cells != want:
				cells = want
		else:
			var want := Vector2i(r, r)
			if cells != want:
				cells = want
	_update_dims()


## 编辑器的参考框（半径大小）；仅当 _shape 有值时用。
func _update_dims() -> void:
	pass


## 弧心的槽内本地坐标，和从弧心指向外接框内部的两条轴向单位向量。
## 本地原点 = 组件左上角（美术槽的空间），外接框就是 (0,0)-(R,R)。
func frame() -> Array:
	var r := radius_px()
	match orientation:
		1: return [Vector2(r, 0), Vector2.LEFT, Vector2.DOWN]
		2: return [Vector2(0, r), Vector2.RIGHT, Vector2.UP]
		3: return [Vector2(r, r), Vector2.LEFT, Vector2.UP]
	return [Vector2.ZERO, Vector2.RIGHT, Vector2.DOWN]


## 凹凸标志：true = 凹面弯壁，false = 凸面圆角实体。
func is_pipe() -> bool:
	return mode == 1


func surface() -> Dictionary:
	return {"name": "arc"}


## 角色贴着弧面时美术允许跟随接触法线倾斜/倒置（见 player_view）。
func tilts_bodies() -> bool:
	return true


# --- 碰撞 -------------------------------------------------------------------

## 求解器读的入口：世界坐标圆心 → 槽本地坐标 → 静态解算 → 转回世界坐标。
## 法线不需要旋回（轴向对齐，局部方向 = 世界方向）。
func deepest_contact(centre: Vector2, radius: float, skin := 0.0) -> Dictionary:
	if shape == 1:
		return _half_contact(centre, radius, skin)
	var origin := stage_position()
	var local: Array = frame()
	var hit := contact(centre - origin, radius, local[0], local[1], local[2],
		radius_px(), is_pipe(), skin)
	if hit.is_empty():
		return {}
	hit["point"] = hit["point"] + origin
	return hit


## 半圆（整节点）的解析接触。
##
## 本地原点 = 组件左上角，占格 2r × r：
##   凹面 U 形槽（默认）：圆心在箱顶边中点 (r,0)，实体 = 下半圆外侧，
##     槽口朝上；圆心的法线从弧面指向槽心。
##   凸面圆拱：圆心在箱底边中点 (r,r)，实体 = 上半圆盘，圆心法线向外。
func _half_contact(centre: Vector2, body_radius: float, skin: float) -> Dictionary:
	var origin := stage_position()
	var r := radius_px()
	if r <= 0.001:
		return {}
	var local := centre - origin
	var c := Vector2(r, 0.0) if is_pipe() else Vector2(r, r)
	var q := local - c
	var dist := q.length()
	var dir := q / dist if dist > 0.0001 else Vector2.UP
	var hit := {}
	if is_pipe():
		# 槽口上方是空气：圆心在开口平面以上就不碰。
		if q.y < -skin:
			return {}
		# 只在自己的外接框里判定：凹面槽的「实体」是框内弧以外的区域，
		# 不加边界的话，框外很远的点也会满足 dist >= r，被当成在实体里，
		# 一次接触就能把人从房间另一头推出去（Arc_Room 出生点实测会被推飞）。
		if q.x < -r - skin or q.x > r + skin or q.y > r + skin:
			return {}
		if dist + body_radius <= r + skin:
			return {}
		hit = {"normal": -dir, "penetration": dist + body_radius - r,
			"point": c + dir * r, "inside": dist >= r}
	else:
		# 圆拱：圆心低于底边就没有接触。
		if q.y > skin:
			return {}
		if dist >= r + body_radius - skin:
			return {}
		hit = {"normal": dir, "penetration": r + body_radius - dist,
			"point": c + dir * r, "inside": dist < r}
	hit["point"] = hit["point"] + origin
	return hit


## 圆（centre, radius）与四分之一圆区域的最近接触。纯静态、无状态。
##
## 坐标约定：`c` 是弧心，`u1`/`u2` 是从弧心指向外接框内部的两条轴向单位
## 向量（区域覆盖 u1、u2 张成的象限），`r_arc` 是弧半径。
##
## 返回与 map_component.circle_rect 相同的契约：
##   normal       从表面指向身体（inside 时 = 逃逸方向）
##   penetration  圆心被推出该距离后，圆与区域表面相切
##   point        表面上的接触点（局部坐标）
##   inside       圆心是否已在实体内部
static func contact(centre: Vector2, radius: float, c: Vector2, u1: Vector2,
		u2: Vector2, r_arc: float, pipe: bool, skin := 0.0) -> Dictionary:
	var q := centre - c
	var a1 := q.dot(u1)
	var a2 := q.dot(u2)
	var dist := q.length()
	var qh := q / dist if dist > 0.000001 else u1
	if pipe:
		return _pipe_contact(centre, radius, c, u1, u2, r_arc, qh, a1, a2, dist, skin)
	return _hill_contact(centre, radius, c, u1, u2, r_arc, qh, a1, a2, dist, skin)


## 凸面（实体 = 象限内的四分之一圆盘）。外表面 = 弧 + 两条直边。
static func _hill_contact(centre: Vector2, radius: float, c: Vector2, u1: Vector2,
		u2: Vector2, r_arc: float, qh: Vector2, a1: float, a2: float,
		dist: float, skin: float) -> Dictionary:
	var in_quadrant := a1 >= 0.0 and a2 >= 0.0
	if in_quadrant and dist <= r_arc:
		return _hill_inside(centre, radius, c, u1, u2, r_arc, qh, dist)
	# 外部：弧（象限角内）+ 两条直边，取最近特征。
	var best := {}
	if in_quadrant:
		best = _feature(centre, radius, skin, c + qh * r_arc, qh)
	var seg1 := _feature(centre, radius, skin, c + u1 * clampf(a1, 0.0, r_arc),
		-u2 if a2 >= 0.0 else u2)
	best = _keep_nearer(best, seg1)
	var seg2 := _feature(centre, radius, skin, c + u2 * clampf(a2, 0.0, r_arc),
		-u1 if a1 >= 0.0 else u1)
	best = _keep_nearer(best, seg2)
	if not best.get("hit", false):
		return {}
	return {"normal": best.normal, "penetration": best.penetration,
		"point": best.point, "inside": false}


## 凸面内部：从「弧 / 两条直边」里挑最近的边界逃逸（方向指出实体）。
static func _hill_inside(centre: Vector2, radius: float, c: Vector2, u1: Vector2,
		u2: Vector2, r_arc: float, qh: Vector2, dist: float) -> Dictionary:
	var a1 := (centre - c).dot(u1)
	var a2 := (centre - c).dot(u2)
	var best_d := r_arc - dist
	var best_at := c + qh * r_arc
	var best_dir := qh
	if a1 >= 0.0 and a1 <= r_arc and a2 < best_d:
		best_d = a2
		best_at = c + u1 * a1
		best_dir = -u2
	if a2 >= 0.0 and a2 <= r_arc and a1 < best_d:
		best_d = a1
		best_at = c + u2 * a2
		best_dir = -u1
	return {"normal": best_dir, "penetration": radius + best_d,
		"point": best_at, "inside": true}


## 凹面（实体 = 外接框内弧以外的远角区域，弧面向弧心凹）。
## 外表面 = 弧（从开口侧看）+ 远角的两条直边。
static func _pipe_contact(centre: Vector2, radius: float, c: Vector2, u1: Vector2,
		u2: Vector2, r_arc: float, qh: Vector2, a1: float, a2: float,
		dist: float, skin: float) -> Dictionary:
	var in_box := a1 >= 0.0 and a2 >= 0.0 and a1 <= r_arc and a2 <= r_arc
	var in_quadrant := a1 >= 0.0 and a2 >= 0.0
	if in_box and dist >= r_arc:
		# 实体内部：逃逸 = 穿回弧面（朝弧心），或穿出远角的边。
		var best_d := dist - r_arc
		var best_at := c + qh * r_arc
		var best_dir := -qh
		if r_arc - a1 < best_d:
			best_d = r_arc - a1
			best_at = c + u1 * r_arc + u2 * clampf(a2, 0.0, r_arc)
			best_dir = u1
		if r_arc - a2 < best_d:
			best_d = r_arc - a2
			best_at = c + u2 * r_arc + u1 * clampf(a1, 0.0, r_arc)
			best_dir = u2
		return {"normal": best_dir, "penetration": radius + best_d,
			"point": best_at, "inside": true}
	# 外部：开口区（弧的内侧）或框外。
	var best := {}
	if in_quadrant and dist < r_arc:
		# 弧面从内侧接触：法线从弧面指向身体 = 指向弧心一侧。
		best = _feature(centre, radius, skin, c + qh * r_arc, -qh)
	if a1 > r_arc:
		var edge := _feature(centre, radius, skin,
			c + u1 * r_arc + u2 * clampf(a2, 0.0, r_arc), u1)
		best = _keep_nearer(best, edge)
	if a2 > r_arc:
		var edge := _feature(centre, radius, skin,
			c + u2 * r_arc + u1 * clampf(a1, 0.0, r_arc), u2)
		best = _keep_nearer(best, edge)
	if not best.get("hit", false):
		return {}
	return {"normal": best.normal, "penetration": best.penetration,
		"point": best.point, "inside": false}


## 一个候选特征的命中记录：距离 < radius + skin 就算接触。
static func _feature(centre: Vector2, radius: float, skin: float,
		point: Vector2, fallback: Vector2) -> Dictionary:
	var delta := centre - point
	var d := delta.length()
	var normal := delta / d if d > 0.000001 else fallback
	if d >= radius + skin:
		return {}
	return {"hit": true, "d": d, "point": point, "normal": normal,
		"penetration": maxf(radius - d, 0.0)}


## 两个候选取更深的那个；未命中的候选直接忽略。
static func _keep_nearer(best: Dictionary, candidate: Dictionary) -> Dictionary:
	if not candidate.get("hit", false):
		return best
	if not best.get("hit", false) or float(candidate.d) < float(best.d):
		return candidate
	return best


# --- 外观 -------------------------------------------------------------------

## 手绘：实体区填色 + 弧面描边 + 径向短刻线 + 直边描线，与地形同一套颜色。
func draw_on(c: CanvasItem) -> void:
	if shape == 1:
		_draw_half(c)
		return
	var r := radius_px()
	var local: Array = frame()
	var corner: Vector2 = local[0]
	var u1: Vector2 = local[1]
	var u2: Vector2 = local[2]
	# u1 扫到 u2 的方向：叉积决定正负 90°。
	var sweep := signf(u1.cross(u2))
	var arc := PackedVector2Array()
	for i in ARC_STEPS + 1:
		var dir := u1.rotated(PI * 0.5 * sweep * float(i) / float(ARC_STEPS))
		arc.append(corner + dir * r)
	var poly := PackedVector2Array(arc)
	if is_pipe():
		# 弧 + 远角，闭成「框内挖掉四分之一圆」的凹角区域。
		poly.append(corner + u1 * r + u2 * r)
		poly.reverse()
		c.draw_colored_polygon(poly, Color("172a37"))
	else:
		# 扇形填满四分之一圆盘。
		poly.insert(0, corner)
		c.draw_colored_polygon(poly, Color("263f4d"))
	# 弧面描边。
	c.draw_polyline(arc, Palette.EDGE, 2.0, true)
	# 径向刻线：指向实体一侧，像井壁铆钉的排布感。
	for i in range(2, ARC_STEPS - 1, 2):
		var at: Vector2 = arc[i]
		var inward: Vector2 = ((corner - at) if is_pipe() else (at - corner)).normalized()
		c.draw_line(at, at + inward * 6.0, Palette.EDGE.darkened(0.4), 1.0)
	# 直边描线。
	if is_pipe():
		c.draw_line(corner + u1 * r, corner + u1 * r + u2 * r, Palette.EDGE, 1.5)
		c.draw_line(corner + u2 * r, corner + u1 * r + u2 * r, Palette.EDGE, 1.5)
	else:
		c.draw_line(corner, corner + u1 * r, Palette.EDGE, 1.5)
		c.draw_line(corner, corner + u2 * r, Palette.EDGE, 1.5)
	draw_caption(c, corner + u1 * 8.0 + u2 * 16.0, Color(0.75, 1.0, 0.93, 0.9))

## 半圆造型：U 形槽（凹面）或圆拱（凸面）。
func _draw_half(c: CanvasItem) -> void:
	var r := radius_px()
	var hue: Color = Palette.EDGE
	var fill := Color("172a37") if is_pipe() else Color("263f4d")
	var arc := PackedVector2Array()
	if is_pipe():
		var cpt := Vector2(r, 0.0)
		for i in HALF_STEPS + 1:
			var a := PI * float(i) / float(HALF_STEPS)   # 0 → π：下半圆
			arc.append(cpt + Vector2(cos(a), sin(a)) * r)
		var poly := PackedVector2Array([Vector2(0, 0), Vector2(0, r), Vector2(2.0 * r, r),
			Vector2(2.0 * r, 0)])
		# arc 的最后一点回到 (0,0)，和 poly 的第一点重合会让三角化失败；
		# 闭合由 draw_colored_polygon 完成，所以只追加除末点外的弧。
		poly.append_array(arc.slice(0, arc.size() - 1))
		c.draw_colored_polygon(poly, fill)
		c.draw_polyline(arc, hue, 2.0, true)
		c.draw_line(Vector2(0, 0), Vector2(0, r), hue, 1.5)
		c.draw_line(Vector2(2.0 * r, 0), Vector2(2.0 * r, r), hue, 1.5)
	else:
		var cpt := Vector2(r, r)
		for i in HALF_STEPS + 1:
			var a := PI + PI * float(i) / float(HALF_STEPS)   # π → 2π：上半圆
			arc.append(cpt + Vector2(cos(a), sin(a)) * r)
		var poly := PackedVector2Array(arc)
		poly.append(cpt)
		c.draw_colored_polygon(poly, fill)
		c.draw_polyline(arc, hue, 2.0, true)
		c.draw_line(Vector2(0, r), Vector2(2.0 * r, r), hue, 1.5)
	# 半径刻线，方便看出半径大小。
	for i in range(2, HALF_STEPS - 1, 6):
		if i < arc.size():
			var at: Vector2 = arc[i]
			var cpt2 := Vector2(r, 0.0) if is_pipe() else Vector2(r, r)
			c.draw_line(cpt2, at, Color(hue, 0.14), 1.0)
	c.draw_string(ThemeDB.fallback_font, Vector2(8, 14), "R %d 格" % radius_cells,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(hue, 0.8))
	draw_caption(c, Vector2(8, r + 16), Color(hue, 0.9))