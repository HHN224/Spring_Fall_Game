extends RefCounted

# Prototype question: can moving one body against the other make deliberate
# takeoffs, landings and downward routes interesting across a short shaft?
#
# The jam build adds three hooks that the map components need, all optional:
#   - per-body surface modifiers (ice traction, conveyor carry, conveyor speed)
#   - per-body environment drag (damping medium)
#   - a sticky pin (the head or the foot glued to a sticky panel)
# and one the "solid" component needs: a spring blocker that refuses body moves
# which would drag the spring through a fully solid platform.
const FOOT_MASS := 1.35
const CELL := 64
const GRAVITY := 1050.0
const HEAD_RADIUS := 13.0
const FOOT_RADIUS := 16.0
const REST_STIFFNESS := 95.0
# These are physics lengths in pixels, NOT tile-grid dimensions. Matching the
# Web rig matters: equilibrium span = REST_LENGTH - GRAVITY / REST_STIFFNESS
# (about 55 px); standing height is about 84 px and compressed height about 59.
const STANDING_SPAN := 56.0 # Web spawn separation; settles under gravity
const REST_LENGTH := 66.0
const MIN_LENGTH := 30.0
const MAX_LENGTH := 230.0
const WALK_SPEED := 220.0
const STICK_HOLD := 210.0
## 曲面支撑的合入速度阈值：慢于它算「贴在曲面上」（支撑），更快算瞬时碰撞。
const SUPPORT_SPEED := 200.0
## 站姿「上方」跟随支撑法线的速度（rad/s）：上弧/落地时身体平滑转正。
const SUPPORT_ALIGN_RATE := 14.0
## 空中回正速度（rad/s）。0 = 空中保持离开支撑时的姿态，不拉直身体。
## 想保留「弹射后自动回正」的旧手感就把它调大（比如 2.5）。
const AIR_REALIGN_RATE := 0.0
## 曲面没输入时的轻度摩擦（px/s²）。重力沿切的加速度一般 > 它，
## 所以斜坡照样加速下滑；只有接近水平的那段才会慢慢停住。
const CURVED_FRICTION := 120.0
## 地面上的水平速度上限（原 v1 限制，保持手感不变）。
const GROUND_HORIZONTAL := 396.0
## 空中 / 刚弹射时的水平速度上限：弹射冲量最大 ~1160，必须放得下，
## 否则陡弧面上的横向冲量会被钳掉（坡越垂直、弹簧给力越小）。
const AIR_HORIZONTAL := 1400.0

class Body:
	var pos := Vector2.ZERO
	var vel := Vector2.ZERO
	var grounded := false
	var previous_bottom := 0.0
	var trampoline_rise := false
	var mass: float
	var radius: float
	## Multiplies ground traction while steering: 1.0 normal ground, ~0.5 on ice.
	var traction := 1.0
	## Multiplies the braking grip when no direction is held: ice keeps sliding.
	var brake := 1.0
	## Multiplies top walking speed: 1.0 normal ground, ~1.5 on ice.
	var speed_scale := 1.0
	## Velocity the surface adds while the body rests on it (conveyor belt).
	var carried := Vector2.ZERO
	## Drag coefficient in 1/s (damping medium).
	var drag := 0.0
	## Gravity multiplier (damping medium can float a body).
	var gravity_scale := 1.0
	## Human readable surface for the HUD.
	var surface := ""
	## 最近一次碰撞的表面法线（碰撞层写入；每步先清零）。玩家美术用它把
	## 身体姿态对齐到支撑面 —— 圆弧轨道上会倾斜/倒置，平面上恒为上。
	var contact_normal := Vector2.ZERO
	## 支撑语义：这次接触算「贴在表面上」（可以蓄力/弹射/对齐姿态），还是
	## 普通的瞬时碰撞。平面地面与 grounded 同义；曲面（圆弧轨道）按合入
	## 速度区分：慢于 SUPPORT_SPEED 算贴着，更快算擦碰。
	var support := false
	## 支撑面的法线（从表面指向身体）。
	var support_normal := Vector2.ZERO
	## 支撑面是否是会带姿态的曲面（圆弧轨道）。平面的法线永远竖直，姿态
	## 对齐只在这种支撑上生效，保证普通平台的手感与数值完全不变。
	var support_tilts := false
	## Sticky attachment.
	var stuck_to: Node2D = null
	var stuck_point := Vector2.ZERO
	var stuck_normal := Vector2.ZERO
	var stick_cool := 0.0
	var pull_time := 0.0
	## Maximum spring stretch before the sticky pin rips off.
	var stick_hold := 210.0

	func _init(body_mass: float, body_radius: float) -> void:
		mass = body_mass
		radius = body_radius

	func place(at: Vector2) -> void:
		pos = at
		previous_bottom = at.y + radius
		trampoline_rise = false
		vel = Vector2.ZERO
		grounded = false
		stuck_to = null
		stuck_point = Vector2.ZERO
		stuck_normal = Vector2.ZERO
		stick_cool = 0.0
		pull_time = 0.0
		drag = 0.0
		gravity_scale = 1.0
		traction = 1.0
		brake = 1.0
		speed_scale = 1.0
		carried = Vector2.ZERO
		surface = ""
		contact_normal = Vector2.ZERO
		support = false
		support_normal = Vector2.ZERO
		support_tilts = false

	func is_stuck() -> bool:
		return stuck_to != null and is_instance_valid(stuck_to)

	## 记录一次「支撑」接触，多个碰撞层都可以调用。
	##
	## 关键规则：**曲面支撑（会带姿态的，比如圆弧轨道）优先于平面支撑**。
	## 碰撞层按 components → blocks → terrain 顺序跑，最后跑的平面地形以前会
	## 无条件覆盖 support_tilts=false——于是「站在弧面上、同时碰到地板」时
	## 姿态语义被清掉，站姿弹簧退回世界竖直方向（表现为弹簧永远沿地面法线
	## 给力，弧面上也不跟着弧走）。所以平面支撑不能盖掉已经存在的曲面支撑。
	func offer_support(normal: Vector2, tilts: bool) -> void:
		if support and support_tilts and not tilts:
			return
		support = true
		support_normal = normal
		support_tilts = tilts


## 体型参数：默认 = 原常量；player/player_view.gd 会在 setup() 时按场景导出的
## 尺寸（头/脚半径、站立高度、蹲下高度）调用 configure() 覆盖它们。
var head_radius := HEAD_RADIUS
var foot_radius := FOOT_RADIUS
## 站立时头脚中心距（由总高 − 两个半径得到）。
var stand_span := STANDING_SPAN
## 弹簧静止长度 = stand_span + 预压量（默认 11，保持原手感）。
var rest_length := REST_LENGTH
## 压缩到最短时的中心距。
var min_length := MIN_LENGTH
## 拉伸上限。
var max_length := MAX_LENGTH
## --- 策划可调数值（player_view 在 setup() 时按场景导出推送）---------------
## 重力（px/s²）。
var gravity := GRAVITY
## 步行速度（px/s）。
var walk_speed := WALK_SPEED
## 地面加速 / 地面制动（px/s²）。
var ground_accel := 650.0
var ground_brake := 2600.0
## 蓄力速率（每秒蓄力倍率）。
var charge_rate := 2.8
## 伸缩杆收缩速度（px/s）。
var rod_settle_speed := ROD_SETTLE_SPEED
var head := Body.new(1.0, HEAD_RADIUS)
var foot := Body.new(FOOT_MASS, FOOT_RADIUS)
## 身体「上方」的参考方向。支撑时 = 支撑法线，离地后默认保持（不拉直），
## 由 AIR_REALIGN_RATE 控制要不要慢慢回正。
var posture_up := Vector2.UP
var charging := false
var tucked := false
var charge := 0.0
var facing := 1.0
var release_glow := 0.0
var air_release := false
var _air_slamming := false
## Set by the level: Callable(body, from, to) -> Vector2, clamps a body move so
## the spring cannot be pulled through a fully solid platform.
var spring_block := Callable()
## 验证合体目标以及需要校正姿态时移动的路径。
var reel_path_clear := Callable()
## Filled in whenever a body lets go of a sticky surface; the level turns this
## into particles and sound, then clears it.
var last_release := {}
## foot.pos - head.pos captured before this step's integration, used to catch a
## fast reel that would tunnel straight through the other body.
var _prev_span := Vector2.ZERO
## 起跳后空中变「收缩杆」：从支撑面蓄力释放（起跳）后，一旦离地就停止弹簧伸缩，
## 长度只允许**收缩**、不允许再拉长（像一根只能往里推的伸缩杆）；落地或再次
## 蓄力时恢复成弹簧。这样空中不会一直晃，但还能按 C 收杆钻缝。
const ROD_AFTER_LAUNCH := true
## 起跳瞬间锁定的杆长范围（默认 = 原常量；小体型会按弹簧静止长度等比例缩放）。
const ROD_MIN := 44.0
const ROD_MAX := 120.0
var rod_min := ROD_MIN
var rod_max := ROD_MAX
## 空中收杆速度（px/s，按 C 时杆长缩短的速度）。
const ROD_CONTRACT_SPEED := 900.0
## 起跳锁杆后自动收缩到的长度（px）。这是跳跃高度的标定值：
## 76 → 满蓄力正常跳脚部升高 ≈128.8 px（16px 网格下的 8 格，刚好够跳 8 格）；
## 每 +1 px 杆长 → 脚部升高 −0.4 px（实测线性）。
var rod_settle_length := 76.0
## 空中按 C 收杆时收到底的长度（px）。由 player/player_view.gd 配置。
var rod_retract_length := 32.0
## 蓄力释放的冲量基准（px/s）。跳跃高度接口通过它做额外倍率。
var launch_impulse := 1160.0
## 空中释放（砸地）的冲量基准（px/s）。由玩家场景的「空中砸地力度」推送。
var slam_impulse := 1160.0
## 自动收杆速度（px/s）。
const ROD_SETTLE_SPEED := 640.0
var rod := false
var rod_length := REST_LENGTH
## 锁杆时机：0 = 等弹簧伸到最长、相对速度反向时锁（推荐：起跳冲量完整）。
## >0 = 弹簧伸到该长度就锁（更早、跳得更矮，留作调试用）。
var rod_lock_length := 0.0
var _rod_pending := false
## --- 上下半身分离（F）------------------------------------------------------
## 分离后弹簧变成绳子：没有弹性力、没有站姿力、也不再限长，
## 上下半身各自受重力/碰撞独立运动；再按 F 合体，弹簧重新接管。
## 分离时头部沿身体轴线的目标速率（px/s），沿用场景已有的 split_impulse 字段。
var split_impulse := 420.0
var split_air_speed_limit := 560.0
var _air_impact_velocity := Vector2.ZERO
var _measuring_air_impact := false

var split := false
## 分离时玩家控制哪一半：0 = 下半身（脚，默认），1 = 上半身（头）。
## 短按 F 切换；长按 F 收回（把不受控制的那一半拉向受控制的一半）。
const CONTROL_LOWER := 0
const CONTROL_UPPER := 1
var control := CONTROL_LOWER
## 小跳：不用弹簧蓄力，直接给两半一个向上速度。默认值对应「正常跳 128.8 px
## 的一半 ≈ 64.4 px」（实测 64.5）。玩家场景会按 jump_height 自动重算。
## 弹簧预压/两端结构会让实际升高略低于纯抛物线，这个系数是实测修正。
const SMALL_JUMP_LIFT := 0.919
var small_jump_speed := 384.0
## 合体过渡时长（秒）：收回完成后两半平滑滑到站立/同侧姿态，而不是瞬间传送。
const MERGE_BLEND_TIME := 0.22
var merge_blend := 0.0
var _merge_from_head := Vector2.ZERO
var _merge_from_foot := Vector2.ZERO
var _merge_to_head := Vector2.ZERO
var _merge_to_foot := Vector2.ZERO
## 收回过程：绳子一边缩短一边把两半拉近，拉到站立长度才合体。
const REEL_SPEED := 560.0
## 收回卡住判定：0.8 s 内距离没有变小（被地形挡住）才放弃；
## 远距离收回不再受固定时长限制（以前 2.6 s 一到就停，看起来只收了一半）。
const REEL_STUCK_TIME := 0.8
var reeling := false
var rope_length := 0.0
var reel_time := 0.0
var reel_best := 0.0
var reel_stuck := 0.0
## 收回时下半身固定在开始收回的位置（上半身可以继续移动）。
var reel_anchor := Vector2.ZERO
## 由 game 每帧注入：`(from, to, radius) -> bool`，两点之间的线段是否被固体挡住。
## 收回/合体都靠它避免「隔墙合体」。
var sight_blocked := Callable()
## 由 game 注入：`(pos, radius) -> bool`，该点是否和固体（地形/实体组件）重叠。
var space_blocked := Callable()
## 站姿弹簧的手动倍率（调试/小体型手感用）。
var stance_scale := 1.0


## 按玩家场景导出的尺寸重新配置体型。head/foot 半径、站立中心距、静止长度、
## 压缩长度都会跟着变；弹簧预压量 = rest_length - stand_span 保持不变。
func configure(head_r: float, foot_r: float, stand: float, rest: float,
		min_l: float, max_l: float) -> void:
	head_radius = maxf(1.0, head_r)
	foot_radius = maxf(1.0, foot_r)
	head.radius = head_radius
	foot.radius = foot_radius
	stand_span = maxf(1.0, stand)
	rest_length = maxf(stand_span, rest)
	min_length = clampf(min_l, head.radius + foot.radius, rest_length)
	max_length = maxf(rest_length, max_l)
	rod_length = rest_length


func place(at: Vector2, supported: bool) -> void:
	head.place(at - Vector2(0, stand_span))
	foot.place(at)
	foot.grounded = supported
	charging = false
	tucked = false
	charge = 0.0
	release_glow = 0.0
	air_release = false
	_air_slamming = false
	posture_up = Vector2.UP
	facing = 1.0
	last_release = {}
	rod = false
	rod_length = rest_length
	_rod_pending = false
	split = false
	control = CONTROL_LOWER
	reeling = false
	rope_length = 0.0
	reel_time = 0.0
	reel_best = 0.0
	reel_stuck = 0.0
	reel_anchor = Vector2.ZERO
	merge_blend = 0.0


## 由「期望的正常跳高度」换算小跳初速度：小跳高度固定为正常跳的一半。
## 这样玩家场景里改 jump_height（或 jump_power 联动后的高度）时小跳也会跟着变。
func small_jump_speed_for(normal_height: float) -> float:
	var target := maxf(8.0, normal_height * 0.5)
	return sqrt(2.0 * gravity * target / SMALL_JUMP_LIFT)


## 小跳：站在地面/支撑面上按空格，直接给上下两半一个向上速度，不经过弹簧蓄力。
## 返回 true 表示真的起跳了（空中、蓄力/收腿中、分离中都不行）。
func small_jump() -> bool:
	if merge_blend > 0.0:
		return false
	if charging or tucked or rod:
		return false
	if split:
		# 分离后：小跳只作用于**玩家正在控制**的那一半（上半身或下半身）。
		if reeling:
			return false
		var body: Body = head if control == CONTROL_UPPER else foot
		if not (body.grounded or body.support):
			return false
		body.vel.y = minf(body.vel.y, -small_jump_speed)
		release_glow = 0.10
		return true
	if not (foot.grounded or foot.support):
		return false
	# 合体：两半同时获得同样的向上速度，弹簧不参与发力。
	head.vel.y = minf(head.vel.y, -small_jump_speed)
	foot.vel.y = minf(foot.vel.y, -small_jump_speed)
	_rod_pending = false
	release_glow = 0.10
	return true


## 切换控制权（只在分离状态有意义）：下半身 ↔ 上半身。
func controlling_upper() -> bool:
	return control == CONTROL_UPPER


func toggle_control() -> int:
	if split:
		control = CONTROL_UPPER if control == CONTROL_LOWER else CONTROL_LOWER
	return control


## F 键：上下半身分离 / 合体。
##
## 分离：设置头脚各自沿身体轴线的目标速度，保留垂直于轴线的速度。
## 头往「上」、脚往「下」弹开；弹簧变成绳子（没有弹性/站姿力，也不再限长）。
## 合体：恢复弹簧，弹簧会把两半自然拉回站立长度。
func toggle_split() -> bool:
	if merge_blend > 0.0:
		return true
	if split:
		if reeling:
			return _try_finish_reel()
		else:
			_start_reel()
		return true
	var span := foot.pos - head.pos
	var axis := span.normalized() if span.length_squared() > 0.000001 else -posture_up
	split = true
	head.trampoline_rise = false
	foot.trampoline_rise = false
	_air_slamming = false
	charging = false
	charge = 0.0
	rod = false
	_rod_pending = false
	head.vel += axis * (-split_impulse / head.mass - head.vel.dot(axis))
	foot.vel += axis * (split_impulse / foot.mass - foot.vel.dot(axis))
	release_glow = 0.20
	return true


## 开始收回：绳子从当前长度开始缩短，把两半拉向彼此。
func _start_reel() -> void:
	reeling = true
	reel_time = 0.0
	rope_length = foot.pos.distance_to(head.pos)
	reel_best = rope_length
	reel_stuck = 0.0
	# 受控制的那一半固定在原地，只有另一半会被绳子拉回来。
	reel_anchor = (foot if control == CONTROL_LOWER else head).pos
	charging = false
	charge = 0.0
	tucked = false
	rod = false
	_rod_pending = false


## 收回过程每个物理步：绳子缩短；拉到站立长度（rest_length）就合体。
## 如果两半之间隔着墙（视线被挡），不会合体：一直收到超时后放弃收回。
func _reel_step(dt: float) -> void:
	if not reeling:
		return
	reel_time += dt
	rope_length = maxf(rope_length - REEL_SPEED * dt, 0.0)
	var distance := foot.pos.distance_to(head.pos)
	if distance < reel_best - 1.0:
		reel_best = distance
		reel_stuck = 0.0
	else:
		reel_stuck += dt
	# 0.8 s 都没有靠近：
	#  - 中间隔着墙/地形 → 允许「穿墙合体」（_finish_reel 会把整副身体收到同侧）；
	#  - 其它原因卡住 → 放弃收回，保持分离。
	if reel_stuck >= REEL_STUCK_TIME:
		if not _sight_clear():
			_finish_reel()
		else:
			reeling = false
			rope_length = 0.0
			reel_time = 0.0
			reel_stuck = 0.0
		return
	if distance <= rest_length:
		_try_finish_reel()


## 两半之间的视线是否通畅（没有固体挡在中间）。
func _sight_clear() -> bool:
	if not sight_blocked.is_valid():
		return true
	return not bool(sight_blocked.call(head.pos, foot.pos, 2.0))


## 完成前先验证两个圆形碰撞体和连接线。
func _try_finish_reel() -> bool:
	if not _sight_clear() or foot.pos.distance_to(head.pos) > rest_length:
		return false
	var upright := Vector2.UP
	if foot.support and foot.support_normal.y < -0.6:
		upright = foot.support_normal.normalized()
	var span := head.pos - foot.pos
	var clearance := maxf(min_length, head.radius + foot.radius)
	var head_target := head.pos
	var foot_target := foot.pos
	if span.length() < clearance or span.normalized().dot(upright) < 0.55:
		if control == CONTROL_LOWER:
			head_target = foot.pos + upright * rest_length
		else:
			foot_target = head.pos - upright * rest_length
	if sight_blocked.is_valid() and bool(sight_blocked.call(head_target, foot_target, 2.0)):
		return false
	if reel_path_clear.is_valid() and (
			not bool(reel_path_clear.call(head, head_target))
			or not bool(reel_path_clear.call(foot, foot_target))):
		return false
	for body: Body in [head, foot]:
		var target := head_target if body == head else foot_target
		if not body.pos.is_equal_approx(target):
			if body.is_stuck():
				return false
			head.vel = Vector2.ZERO
			foot.vel = Vector2.ZERO
			body.pos = target
			body.grounded = false
			body.support = false
			body.support_normal = Vector2.ZERO
			body.support_tilts = false
			body.contact_normal = Vector2.ZERO
	posture_up = upright
	_finish_reel()
	return true


## 收回完成：进入 0.22 s 的平滑合体过渡（两半滑到合体姿态），而不是瞬间传送。
func _finish_reel() -> void:
	reeling = false
	rope_length = 0.0
	reel_time = 0.0
	reel_stuck = 0.0
	reel_best = 0.0
	charging = false
	charge = 0.0
	rod = false
	_rod_pending = false
	release_glow = 0.0
	tucked = false
	air_release = false
	split = false
	var pose := _merge_pose()
	_merge_from_head = head.pos
	_merge_from_foot = foot.pos
	_merge_to_head = pose["head"]
	_merge_to_foot = pose["foot"]
	head.vel = Vector2.ZERO
	foot.vel = Vector2.ZERO
	posture_up = Vector2.UP
	if _merge_from_head.distance_to(_merge_to_head) < 0.5 \
			and _merge_from_foot.distance_to(_merge_to_foot) < 0.5:
		merge_blend = 0.0
	else:
		merge_blend = MERGE_BLEND_TIME


## 收绳约束：绳子比两半距离短时把绳子收紧。
## 收回过程中下半身固定，所以只把上半身拉向下半身。
func _rope_constraint() -> void:
	if reeling:
		var anchored: Body = foot if control == CONTROL_LOWER else head
		var reeled: Body = head if control == CONTROL_LOWER else foot
		var vec := anchored.pos - reeled.pos
		var dist := vec.length()
		if dist <= rope_length or dist <= 0.0001:
			return
		var dir := vec / dist
		reeled.pos += dir * (dist - rope_length)
		# 抵消「正在远离锚点」的那部分速度，靠近的速度保留。
		var away: float = reeled.vel.dot(-dir)
		if away > 0.0:
			reeled.vel += dir * away
		return
	var span := foot.pos - head.pos
	var dist := span.length()
	if dist <= rope_length or dist <= 0.0001:
		return
	var axis := span / dist
	var head_inv := 0.0 if head.is_stuck() else 1.0 / head.mass
	var foot_inv := 0.0 if foot.is_stuck() else 1.0 / foot.mass
	var total := head_inv + foot_inv
	if total <= 0.0:
		return
	var correction := axis * (dist - rope_length)
	head.pos += correction * (head_inv / total)
	foot.pos -= correction * (foot_inv / total)
	var outward := (foot.vel - head.vel).dot(axis)
	if outward > 0.0:
		head.vel += axis * outward * (head_inv / total)
		foot.vel -= axis * outward * (foot_inv / total)


## 收回时把受控制的那一半钉在锚点上（位置和速度都清零）。
func _hold_anchored_body() -> void:
	var anchored: Body = foot if control == CONTROL_LOWER else head
	anchored.pos = reel_anchor
	anchored.vel = Vector2.ZERO


## 合体时如果两半已经躺平（分离后各自落地），直接把身体收回站立姿态。
##
## 双体弹簧没有力矩：两端都着地、轴线水平时，轴向弹簧只会沿水平方向顶，
## 站姿的横向弹簧也只能横向压缩，身体永远站不起来。所以「收回」= 把上半身
## 合体目标姿态（不直接改位置，由 _finish_reel 启动平滑过渡慢慢滑过去）：
##  1. 已经基本竖直且不跨墙 → 原地合体（长度交给弹簧自己收）；
##  2. 锚点（受控制那一半）不动，把另一半收到正上方/正下方；
##  3. 原地被墙挡住（穿墙合体）→ 在锚点附近按距离由近到远找同侧空位，
##     保证两块身体和头脚连线都不压固体；
##  4. 实在找不到就原地合体（交给碰撞处理）。
func _merge_pose() -> Dictionary:
	var upright := Vector2.UP
	if foot.support and foot.support_normal.length_squared() > 0.25 and foot.support_normal.y < -0.6:
		upright = foot.support_normal.normalized()
	var anchor: Body = foot if control == CONTROL_LOWER else head
	var other: Body = head if control == CONTROL_LOWER else foot
	var dir_to_other: Vector2 = upright if control == CONTROL_LOWER else -upright
	# 1) 原地可用
	var axis := head.pos - foot.pos
	var standing := axis.length_squared() > 0.000001 and axis.normalized().dot(upright) >= 0.55
	if standing and not _pose_blocked(foot.pos, foot.radius, head.pos, head.radius):
		return {"head": head.pos, "foot": foot.pos}
	# 2) 锚点不动，另一半收到锚点上前/下
	var target := anchor.pos + dir_to_other * rest_length
	var anchor_radius: float = anchor.radius
	if not _pose_blocked(anchor.pos, anchor_radius, target, other.radius):
		if control == CONTROL_LOWER:
			return {"head": target, "foot": foot.pos}
		return {"head": head.pos, "foot": target}
	# 3) 锚点附近找同侧空位
	var offsets: Array[Vector2] = [Vector2.ZERO]
	for ring in range(1, 17):
		var radius := float(ring) * 8.0
		for i in 16:
			var angle := TAU * float(i) / 16.0
			offsets.append(Vector2(cos(angle), sin(angle)) * radius)
	for offset in offsets:
		var a := anchor.pos + offset
		var b := a + dir_to_other * rest_length
		if _pose_blocked(a, anchor_radius, b, other.radius):
			continue
		if control == CONTROL_LOWER:
			return {"head": b, "foot": a}
		return {"head": a, "foot": b}
	# 4) 兜底
	return {"head": head.pos, "foot": foot.pos}

## 姿态检测：两半的位置/连线是否压到固体（会形成「头在墙上面、脚在墙下面」）。
func _pose_blocked(a: Vector2, ra: float, b: Vector2, rb: float) -> bool:
	if space_blocked.is_valid():
		if bool(space_blocked.call(a, ra)) or bool(space_blocked.call(b, rb)):
			return true
	if sight_blocked.is_valid():
		if bool(sight_blocked.call(a, b, 1.0)):
			return true
	return false

## 曲面上的切向控制。规则：
##  - **蓄力（按住 S）时钉住**：沿切向刹停，所以能在斜坡/弧面上蹲住蓄力；
##  - 有方向输入时沿切线加/减速，但**同向且已经比走速快时不往回拉**
##    （保留下滑/弹射的动量，不会把 400 px/s 硬压回 220）；
##  - 什么都不按时**不按地面刹车处理**，只加一点摩擦，让重力沿切向自然加速
##    —— 这就是「斜坡下滑不减速」。
## 切线方向 = 支撑法线朝 facing 一侧旋转 90°（竖直弧上 D 向上爬、A 向下走）。
func _curved_traction(foot: Body, normal: Vector2, steer: float, brace: bool, dt: float) -> void:
	var tangent := normal.rotated(PI / 2.0 * facing)
	var vt := foot.vel.dot(tangent)
	var vn := foot.vel.dot(normal)
	if brace:
		vt = move_toward(vt, 0.0, ground_brake * foot.brake * dt)
	elif steer != 0.0:
		var target := steer * walk_speed * foot.speed_scale
		var same_way := vt * steer > 0.0
		if not (same_way and absf(vt) > absf(target)):
			vt = move_toward(vt, target, ground_accel * foot.traction * dt)
	else:
		vt = move_toward(vt, 0.0, CURVED_FRICTION * foot.brake * dt)
	foot.vel = tangent * vt + normal * vn


## 更新身体「上方」：有支撑就贴合支撑法线（快速），没支撑就保持；
## AIR_REALIGN_RATE > 0 时在空里缓慢回正。
func update_posture(dt: float) -> void:
	var target := Vector2.UP
	var supported := false
	if foot.support and foot.support_normal != Vector2.ZERO:
		target = foot.support_normal
		supported = true
	elif head.support and head.support_normal != Vector2.ZERO:
		target = head.support_normal
		supported = true
	if supported:
		# 支撑法线本身是连续的，直接贴。
		posture_up = target
		return
	if AIR_REALIGN_RATE > 0.0:
		posture_up = rotate_vector_toward(posture_up, target, AIR_REALIGN_RATE * dt)


## 把 from 朝 to 旋转，最多转 max_angle（rad）。
static func rotate_vector_toward(from: Vector2, to: Vector2, max_angle: float) -> Vector2:
	if from.length_squared() < 0.000001 or to.length_squared() < 0.000001:
		return to.normalized() if to.length_squared() > 0.000001 else Vector2.UP
	var step := clampf(from.angle_to(to), -max_angle, max_angle)
	return from.rotated(step).normalized()


func center_velocity() -> Vector2:
	return (head.vel * head.mass + foot.vel * foot.mass) / (head.mass + foot.mass)


func impact_speed(normal: Vector2, contact_speed: float) -> float:
	if _measuring_air_impact:
		return maxf(0.0, -_air_impact_velocity.dot(normal))
	return contact_speed


func _release_air_slam() -> void:
	var load := sqrt(charge)
	var add_down := maxf(0.0, launch_impulse * 0.48 * load - center_velocity().y)
	var total_mass := head.mass + foot.mass
	var recoil := 220.0 * load * (1.0 + foot.mass / head.mass)
	var extra := maxf(0.0, recoil - (foot.vel.y - head.vel.y))
	head.vel = Vector2(0.0, head.vel.y + add_down - extra * foot.mass / total_mass)
	foot.vel = Vector2(0.0, foot.vel.y + add_down + extra * head.mass / total_mass)
	_air_slamming = true


func _split_air_steer(vx: float, steer: float, dt: float) -> float:
	var cap := maxf(absf(vx), split_air_speed_limit)
	return clampf(vx + steer * 440.0 * dt, -cap, cap) * (1.0 - 0.25 * dt)


func step(dt: float, steer: float, hold: bool, retract: bool, effect: Callable, collide: Callable) -> void:
	for body: Body in [head, foot]:
		if body.vel.y >= 0.0 or hold or retract:
			body.trampoline_rise = false
	release_glow = maxf(release_glow - dt, 0.0)
	# 合体过渡：0.22 s 内把两半平滑滑到合体姿态（不直接传送、不重建角色）。
	if merge_blend > 0.0:
		merge_blend = maxf(merge_blend - dt, 0.0)
		var progress := 1.0 - merge_blend / MERGE_BLEND_TIME
		var eased := progress * progress * (3.0 - 2.0 * progress)
		head.pos = _merge_from_head.lerp(_merge_to_head, eased)
		foot.pos = _merge_from_foot.lerp(_merge_to_foot, eased)
		head.vel = Vector2.ZERO
		foot.vel = Vector2.ZERO
		if merge_blend <= 0.0:
			posture_up = Vector2.UP
		return
	foot.stick_cool = maxf(foot.stick_cool - dt, 0.0)
	head.stick_cool = maxf(head.stick_cool - dt, 0.0)
	if split:
		_reel_step(dt)
	var span := foot.pos - head.pos
	var axis := span.normalized() if span.length_squared() > 0.000001 else Vector2.DOWN
	var compression := clampf((rest_length - span.length()) / maxf(rest_length - min_length, 1.0), 0.0, 1.0)
	update_posture(dt)
	_tick_sticky(dt, steer)
	_prev_span = foot.pos - head.pos
	var head_stuck := head.is_stuck()
	var foot_stuck := foot.is_stuck()

	if split:
		# 分离状态：弹簧不工作，S/C 也不蓄力。
		if reeling:
			# 收回：受控制的一半固定在原地，被拉回来的另一半仍可左右移动。
			var anchored: Body = foot if control == CONTROL_LOWER else head
			var reeled: Body = head if control == CONTROL_LOWER else foot
			anchored.vel = Vector2.ZERO
			if absf(steer) > 0.01:
				reeled.vel.x = move_toward(reeled.vel.x, steer * 260.0, 1500.0 * dt)
			steer = 0.0
		elif control == CONTROL_UPPER:
			# 分离且控制上半身：A/D 直接驱动上半身，下半身不接受输入。
			if not head.is_stuck():
				if head.grounded:
					var traction := 650.0 * head.traction if steer != 0.0 else 2600.0 * head.brake
					var speed := steer * WALK_SPEED * head.speed_scale + head.carried.x
					head.vel.x = move_toward(head.vel.x, speed, traction * dt)
				else:
					head.vel.x = _split_air_steer(head.vel.x, steer, dt)
			steer = 0.0
		charging = false
		charge = 0.0
		tucked = false
		rod = false
		_rod_pending = false
	elif hold:
		# While one end is glued it cannot compress the coil by itself, so the
		# charge ramp borrows a floor value: gluing is a deliberate "load the
		# spring" action, not a dead end.
		var load := maxf(compression, 0.55) if (head_stuck or foot_stuck) else compression
		charge = minf(charge + dt * charge_rate * minf(load * 1.5, 1.0), 1.0)
	elif charging:
		var amount := charge * (0.4 + 0.6 * compression)
		if amount > 0.035:
			# 地面蓄力释放 = 起跳冲量；空中释放 = 砸地冲量（面板里是两套数值）。
			var will_be_air := not (foot.support or head.support)
			var base_impulse := slam_impulse if will_be_air else launch_impulse
			var impulse := axis * (base_impulse * amount)
			# A pinned end cannot recoil, so its half of the reaction is added to
			# the free body: gluing the head to a ceiling turns a charge into a
			# much harder downward slam, and gluing the foot to the floor turns
			# it into a springboard launch.
			air_release = not (head_stuck or foot_stuck or foot.support or head.support
				or foot.grounded or head.grounded)
			if air_release:
				_release_air_slam()
			elif head_stuck and not foot_stuck:
				foot.vel += impulse / foot.mass + impulse / head.mass
			elif foot_stuck and not head_stuck:
				head.vel -= impulse / head.mass + impulse / foot.mass
			else:
				head.vel -= impulse / head.mass
				foot.vel += impulse / foot.mass
			# The glued end stays glued while the coil fires: the anchor takes
			# the reaction instead of being knocked away, so the whole impulse
			# goes into the free end. The panel's tension limit is what lets go
			# afterwards, which is what makes this a springboard rather than a
			# normal launch.
			# 有支撑时的释放方向 = 当前身体轴线（曲面支撑时姿态伺服已把轴线对齐到
			# 接触法线，所以水平地面 released 向上、斜弧斜向、近垂直弧面
			# 近似水平、倒置时向下）；原速度不清空，切向动量保留。
			release_glow = 0.20
			# 起跳（从支撑面释放）后才考虑变刚体；空中释放保持弹簧手感。
			_rod_pending = ROD_AFTER_LAUNCH and (foot.support or head.support)
			effect.call("slam" if air_release else "launch", foot.pos, amount)
		charge = 0.0
	if not split:
		charging = hold
		tucked = retract and not hold
	# 收缩杆状态：离地后锁定长度（只许收缩）；落地 / 再次蓄力时恢复弹簧。
	if rod and (hold or foot.grounded or head.grounded
			or foot.support or head.support):
		rod = false
	# 等弹簧**伸展开来**再锁杆：起跳后两端先被弹簧弹开，等相对速度反向
	#（伸到最长、弹簧开始往回拉）的那一刻才变成收缩杆。太早锁会把起跳冲量
	# 吃掉（约束直接取消两端相对速度），太晚则又出现弹簧回弹。
	var lock_now := false
	if _rod_pending and not (foot.grounded or head.grounded
			or foot.support or head.support) and not hold:
		if rod_lock_length > 0.0:
			# 固定长度锁杆：弹簧伸到 rod_lock_length 就锁（脚位更高、跳得更高）。
			lock_now = span.length() >= rod_lock_length
		else:
			# 等伸展到最长、相对速度反向再锁（起跳最高，但脚位最低）。
			lock_now = span.length() >= rest_length \
				and (foot.vel - head.vel).dot(axis) <= 0.0
	if lock_now:
		rod = true
		rod_length = clampf(span.length(), ROD_MIN, ROD_MAX)
		_rod_pending = false
	# 起跳没升空就落回地面：作废挂起的锁杆，避免下一次落下时误触发。
	if _rod_pending and (foot.grounded or head.grounded
			or foot.support or head.support) and release_glow <= 0.0:
		_rod_pending = false
	# 起跳锁杆后自动收到 ROD_SETTLE_LENGTH（这就是「收缩杆」）；
	# 按 C 收得更短更快，松手也不会弹回去。
	if rod:
		var settle: float = rod_retract_length if tucked else rod_settle_length
		var speed := ROD_CONTRACT_SPEED if tucked else rod_settle_speed
		if rod_length > settle:
			rod_length = maxf(settle, rod_length - speed * dt)
	if retract and (head_stuck or foot_stuck) and not hold:
		# Retracting always wins over the glue: it is the "reel in" verb.
		if head_stuck:
			_release(head, 0.18, "retract")
		if foot_stuck:
			_release(foot, 0.18, "retract")
		head_stuck = false
		foot_stuck = false

	var target := rest_length
	var stiffness := REST_STIFFNESS
	var damping := 2.6
	if charging:
		target = min_length
		stiffness = 150.0
		damping = 12.0
	elif tucked:
		target = min_length + 2.0
		stiffness = 185.0
		damping = 10.0
	var relative := foot.vel - head.vel
	var force := Vector2.ZERO
	# 分离（绳子）状态：完全没有内部力——没有轴向弹簧、没有站姿力，
	# 上下半身只受重力和碰撞独立运动。
	if not split:
		# 收缩杆状态：轴向弹簧关闭（长度由下面的约束管），但姿态弹簧保留。
		var axial := clampf(stiffness * (span.length() - target) + damping * relative.dot(axis), -40000.0, 40000.0)
		if rod:
			axial = 0.0
		# 站姿稳定弹簧：把头部沿「身体上方」拉回脚的正上方。
		#  - 有曲面支撑时：直接用支撑法线（圆弧轨道上身体随弧面倾斜/横置/倒置）——
		#    和原来的行为完全一致，平地数值不变；
		#  - 完全离地时：用 posture_up 保持离开支撑时的姿态（默认不回正），
		#    所以弹射后身体不会被世界竖直的站姿弹簧拉直。
		var lateral := Vector2.RIGHT
		if foot.support and foot.support_tilts:
			lateral = foot.support_normal.rotated(PI / 2.0)
		elif head.support and head.support_tilts:
			lateral = head.support_normal.rotated(PI / 2.0)
		elif not foot.support and not head.support:
			lateral = posture_up.rotated(PI / 2.0)
		# 站姿弹簧增益按身体尺寸归一：把 k 放大到 55/stand_span 倍，使
		# k × 站立距离 恒定——小体型下蹲蓄力走路才不会像倒立摆一样倒下去。
		var size_ratio := clampf(55.0 / maxf(stand_span, 1.0), 0.35, 4.0) * stance_scale
		var stance_gain := 180.0 * size_ratio
		var stance_damp := 9.0 * sqrt(size_ratio)
		force = axis * axial + lateral * (span.dot(lateral) * stance_gain
			+ relative.dot(lateral) * stance_damp)
		# 自由上升期间保持垂直间距，避免落垫时的弹簧形变改变脚底最高点。
		if foot.trampoline_rise and head.trampoline_rise:
			force.y = 0.0
	head.vel += (Vector2.DOWN * gravity * head.gravity_scale + force / head.mass) * dt
	foot.vel += (Vector2.DOWN * gravity * foot.gravity_scale - force / foot.mass) * dt



	if steer != 0.0:
		facing = signf(steer)
	var curved := (foot.support and foot.support_tilts
		and foot.support_normal != Vector2.ZERO and absf(foot.support_normal.x) > 0.001)
	if _air_slamming:
		# 倾斜姿态的弹簧力也会带来横向速度，每步移动前都要清零。
		head.vel.x = 0.0
		foot.vel.x = 0.0
	elif foot.grounded and not foot.is_stuck():
		var normal := foot.support_normal if (foot.support and
			foot.support_normal != Vector2.ZERO) else Vector2.UP
		if curved:
			_curved_traction(foot, foot.support_normal, steer, charging, dt)
		elif absf(normal.x) > 0.001:
			# 倾斜但非曲面（暂不存在，保底走切线）
			_curved_traction(foot, normal, steer, charging, dt)
		else:
			# 普通地面：维持原世界水平操控（数值与手感完全不变）。
			var traction := (ground_accel * foot.traction) if steer != 0.0 else (ground_brake * foot.brake)
			var top_speed := steer * walk_speed * foot.speed_scale + foot.carried.x
			foot.vel.x = move_toward(foot.vel.x, top_speed, traction * dt)
			if absf(foot.carried.y) > 0.5:
				foot.vel.y = move_toward(foot.vel.y, foot.carried.y, traction * dt)
	elif curved and not foot.is_stuck():
		# 近垂直 / 倒置弧段（normal.y 不够「上」，不算 grounded）：同样按切线控制。
		# 以前这里落到空中操控，只对 x 做 25%/s 阻尼——下滑会被减速。
		_curved_traction(foot, foot.support_normal, steer, charging, dt)
	elif split:
		foot.vel.x = _split_air_steer(foot.vel.x, steer, dt)
	else:
		foot.vel.x = (foot.vel.x + steer * 440.0 * dt) * (1.0 - 0.25 * dt)
	if not _air_slamming and not split and not head.grounded and not head.is_stuck():
		head.vel.x += steer * 200.0 * dt

	_measuring_air_impact = not (split or head.grounded or foot.grounded or head.support
		or foot.support or head.is_stuck() or foot.is_stuck())
	for body: Body in [head, foot]:
		if body.drag > 0.0:
			body.vel /= 1.0 + body.drag * dt
		# 水平速度钳制：地面保持原来的 ±396；空中 / 刚弹射（release_glow）放宽。
		# 弹射冲量的水平分量可以到 ~1160，用 396 会把它削掉一半以上——这就是
		# 「斜坡越垂直，弹簧给力越小」的原因（越陡 → 冲量越偏水平 → 削得越多）。
		var grounded := foot.grounded or (body == head and head.grounded)
		var max_h := AIR_HORIZONTAL if (split or not grounded
			or release_glow > 0.0) else GROUND_HORIZONTAL
		# 大高度蹦床只放行已赋予的上升速度，其他动作沿用原限速。
		var min_y := minf(-2200.0, body.vel.y) if body.trampoline_rise else -2200.0
		body.vel = body.vel.clamp(Vector2(-max_h, min_y), Vector2(max_h, 2400))
	# 在头脚分别解算碰撞之前采样，弹簧内部反冲不计为整个身体的冲击。
	_air_impact_velocity = center_velocity()
	for body: Body in [head, foot]:
		body.grounded = false
		body.contact_normal = Vector2.ZERO
		body.support = false
		body.support_normal = Vector2.ZERO
		body.support_tilts = false
		if body.is_stuck():
			body.pos = body.stuck_point
			body.vel = Vector2.ZERO
			body.grounded = true
			continue
		body.previous_bottom = body.pos.y + body.radius
		var next := body.pos + body.vel * dt
		if spring_block.is_valid():
			next = spring_block.call(body, body.pos, next)
		body.pos = next
		collide.call(body, true)
	_measuring_air_impact = false
	for pass_index in 3:
		if split:
			# 绳子状态：不限长（可随意拉开）；收回过程中绳子收紧、
			# 下半身钉住、只把上半身拉回来。
			if reeling:
				_hold_anchored_body()
				_rope_constraint()
			_separate_bodies()
			if reeling:
				_hold_anchored_body()
		else:
			if rod:
				_hold_rod()
			_separate_bodies()
			_limit_length()
		for body: Body in [head, foot]:
			if not body.is_stuck():
				collide.call(body, false)
	if foot.grounded or head.grounded or foot.support or head.support:
		_air_slamming = false


## Sticky panels pin one body in place. Three ways out: peel off a wall by
## steering away from it, let the spring stretch past the panel's limit, or use
## an explicit verb (charge-release or retract) which is handled in step().
func _tick_sticky(dt: float, steer: float) -> void:
	for body: Body in [head, foot]:
		if not body.is_stuck():
			if body.stuck_to != null:
				body.stuck_to = null
			continue
		var other: Body = foot if body == head else head
		var stretch := (other.pos - body.pos).length()
		if stretch > body.stick_hold:
			_release(body, 0.25, "snap")
			continue
		if absf(body.stuck_normal.x) > 0.5 and steer * body.stuck_normal.x > 0.3:
			body.pull_time += dt
			var peel: float = body.stuck_to.get("peel_time") if body.stuck_to != null else 0.10
			if body.pull_time > peel:
				_release(body, 0.15, "peel")
		else:
			body.pull_time = 0.0


func stick(body: Body, at: Vector2, normal: Vector2, panel: Node2D, hold: float) -> bool:
	if body.is_stuck() or body.stick_cool > 0.0:
		return false
	body.stuck_to = panel
	body.stuck_point = at
	body.stuck_normal = normal
	body.stick_hold = hold
	body.vel = Vector2.ZERO
	body.grounded = true
	return true


func _release(body: Body, cooldown: float, reason: String) -> void:
	if not body.is_stuck():
		body.stuck_to = null
		return
	last_release = {"body": body, "point": body.stuck_point, "normal": body.stuck_normal,
		"reason": reason}
	body.stuck_to = null
	body.stuck_point = Vector2.ZERO
	body.stuck_normal = Vector2.ZERO
	body.stick_cool = cooldown
	body.pull_time = 0.0


func release_all(reason: String) -> void:
	_release(head, 0.2, reason)
	_release(foot, 0.2, reason)


## Shortens/lengthens the coil back into [MIN_LENGTH, MAX_LENGTH].
##
## Distribution is by *inverse* mass: 1/m is how far a body moves for a given
## impulse, so the light end travels further. A glued end is an anchor of
## infinite mass (1/m = 0) and must not move at all — using plain masses here
## (as the prototype did) handed the whole correction to the pinned body and
## shoved it through the panel, which is what flipped the rig upside down.
## 收缩杆约束：长度上限 = rod_length。
##  - 超过上限（被拉开）：按质量把两端收回，并消掉往外的相对速度；
##  - 短于上限（收缩了）：把 rod_length 更新成当前长度 —— **收缩后不会自动弹回**。
## 切向相对速度保留，杆可以自然转动。
func _hold_rod() -> void:
	var span := foot.pos - head.pos
	var distance := span.length()
	var axis := span / distance if distance > 0.001 else Vector2.DOWN
	var head_inv := 0.0 if head.is_stuck() else 1.0 / head.mass
	var foot_inv := 0.0 if foot.is_stuck() else 1.0 / foot.mass
	var total := head_inv + foot_inv
	if total <= 0.0:
		return
	if distance > rod_length:
		var correction := axis * (distance - rod_length)
		head.pos += correction * (head_inv / total)
		foot.pos -= correction * (foot_inv / total)
		var outward := (foot.vel - head.vel).dot(axis)
		if outward > 0.0:
			head.vel += axis * outward * (head_inv / total)
			foot.vel -= axis * outward * (foot_inv / total)
	else:
		# 收缩（被挤压或按 C 收杆）：记住新长度，不再弹回。
		rod_length = distance


func _limit_length() -> void:
	var span := foot.pos - head.pos
	var length := span.length()
	var error := length - clampf(length, min_length, max_length)
	if absf(error) <= 0.01:
		return
	var axis := span / length if length > 0.001 else Vector2.DOWN
	var correction := axis * clampf(error, -12.0, 12.0)
	var head_inv := 0.0 if head.is_stuck() else 1.0 / head.mass
	var foot_inv := 0.0 if foot.is_stuck() else 1.0 / foot.mass
	var total := head_inv + foot_inv
	if total <= 0.0:
		return
	head.pos += correction * (head_inv / total)
	foot.pos -= correction * (foot_inv / total)
	var relative := (foot.vel - head.vel).dot(axis)
	if error * relative > 0.0:
		var impulse := relative / total
		head.vel += axis * impulse * head_inv
		foot.vel -= axis * impulse * foot_inv


## The head and the foot are solid bodies: they may not occupy the same space.
## This is what keeps the coil from folding through itself when the free end is
## reeled in — without it the foot can pass the head, which leaves the rig
## hanging upside down and is impossible to fix without locking its rotation.
func _separate_bodies() -> void:
	var delta := foot.pos - head.pos
	var distance := delta.length()
	var minimum := head.radius + foot.radius
	var head_inv := 0.0 if head.is_stuck() else 1.0 / head.mass
	var foot_inv := 0.0 if foot.is_stuck() else 1.0 / foot.mass
	var total := head_inv + foot_inv
	if total <= 0.0:
		return
	var axis := delta / distance if distance > 0.0001 else Vector2.DOWN
	var corrected := Vector2.ZERO
	if distance < minimum:
		# Overlapping: push the pair apart by inverse mass.
		head.pos -= axis * (minimum - distance) * (head_inv / total)
		foot.pos += axis * (minimum - distance) * (foot_inv / total)
		corrected = axis
	else:
		# The reel can close 15 px in a single 240 Hz step, so an overlap test
		# alone would let the foot teleport past the head. Sweep the relative
		# path instead and put the pair back on the side it came from.
		var path := delta - _prev_span
		var length_sq := path.length_squared()
		if length_sq < 0.000001:
			return
		var t := clampf(-_prev_span.dot(path) / length_sq, 0.0, 1.0)
		var closest := _prev_span + path * t
		if closest.length() >= minimum or _prev_span.length() < minimum:
			return
		var back := _prev_span.normalized()
		var adjust := back * minimum - delta
		head.pos -= adjust * (head_inv / total)
		foot.pos += adjust * (foot_inv / total)
		corrected = back
	if corrected == Vector2.ZERO:
		return
	var closing := (foot.vel - head.vel).dot(corrected)
	if closing < 0.0:
		var impulse := -closing / total
		head.vel -= corrected * impulse * head_inv
		foot.vel += corrected * impulse * foot_inv
