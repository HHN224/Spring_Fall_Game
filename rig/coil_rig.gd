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

class Body:
	var pos := Vector2.ZERO
	var vel := Vector2.ZERO
	var grounded := false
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

	func is_head() -> bool:
		return radius == HEAD_RADIUS

var head := Body.new(1.0, HEAD_RADIUS)
var foot := Body.new(FOOT_MASS, FOOT_RADIUS)
var charging := false
var tucked := false
var charge := 0.0
var facing := 1.0
var release_glow := 0.0
var air_release := false
## Set by the level: Callable(body, from, to) -> Vector2, clamps a body move so
## the spring cannot be pulled through a fully solid platform.
var spring_block := Callable()
## Filled in whenever a body lets go of a sticky surface; the level turns this
## into particles and sound, then clears it.
var last_release := {}
## foot.pos - head.pos captured before this step's integration, used to catch a
## fast reel that would tunnel straight through the other body.
var _prev_span := Vector2.ZERO


func place(at: Vector2, supported: bool) -> void:
	head.place(at - Vector2(0, STANDING_SPAN))
	foot.place(at)
	foot.grounded = supported
	charging = false
	tucked = false
	charge = 0.0
	release_glow = 0.0
	air_release = false
	facing = 1.0
	last_release = {}


func step(dt: float, steer: float, hold: bool, retract: bool, effect: Callable, collide: Callable) -> void:
	release_glow = maxf(release_glow - dt, 0.0)
	foot.stick_cool = maxf(foot.stick_cool - dt, 0.0)
	head.stick_cool = maxf(head.stick_cool - dt, 0.0)
	var span := foot.pos - head.pos
	var axis := span.normalized() if span.length_squared() > 0.000001 else Vector2.DOWN
	var compression := clampf((REST_LENGTH - span.length()) / (REST_LENGTH - MIN_LENGTH), 0.0, 1.0)
	_tick_sticky(dt, steer)
	_prev_span = foot.pos - head.pos
	var head_stuck := head.is_stuck()
	var foot_stuck := foot.is_stuck()

	if hold:
		# While one end is glued it cannot compress the coil by itself, so the
		# charge ramp borrows a floor value: gluing is a deliberate "load the
		# spring" action, not a dead end.
		var load := maxf(compression, 0.55) if (head_stuck or foot_stuck) else compression
		charge = minf(charge + dt * 2.8 * minf(load * 1.5, 1.0), 1.0)
	elif charging:
		var amount := charge * (0.4 + 0.6 * compression)
		if amount > 0.035:
			var impulse := axis * (1160.0 * amount)
			# A pinned end cannot recoil, so its half of the reaction is added to
			# the free body: gluing the head to a ceiling turns a charge into a
			# much harder downward slam, and gluing the foot to the floor turns
			# it into a springboard launch.
			if head_stuck and not foot_stuck:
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
			# 释放方向 = 当前身体轴线（曲面支撑时姿态伺服已把轴线对齐到
			# 接触法线，所以水平地面 released 向上、斜弧斜向、近垂直弧面
			# 近似水平、倒置时向下）；原速度不清空，切向动量保留。
			air_release = not (foot.support or head.support)
			release_glow = 0.20
			effect.call("slam" if air_release else "launch", foot.pos, amount)
		charge = 0.0
	charging = hold
	tucked = retract and not hold
	if retract and (head_stuck or foot_stuck) and not hold:
		# Retracting always wins over the glue: it is the "reel in" verb.
		if head_stuck:
			_release(head, 0.18, "retract")
		if foot_stuck:
			_release(foot, 0.18, "retract")
		head_stuck = false
		foot_stuck = false

	var target := REST_LENGTH
	var stiffness := REST_STIFFNESS
	var damping := 2.6
	if charging:
		target = MIN_LENGTH
		stiffness = 150.0
		damping = 12.0
	elif tucked:
		target = MIN_LENGTH + 2.0
		stiffness = 185.0
		damping = 10.0
	var relative := foot.vel - head.vel
	var axial := clampf(stiffness * (span.length() - target) + damping * relative.dot(axis), -40000.0, 40000.0)
	# 站姿稳定弹簧：把头部沿「身体上方」拉回脚的正上方。普通情况下
	# 「上方」= 世界竖直（lateral = RIGHT，原有手感与数值完全一致）；
	# 曲面支撑（圆弧轨道）时「上方」= 支撑法线 —— 身体作为整体自然立向
	# 弧面法线方向，随弧面从竖直过渡到倾斜、横置、倒置。这是一个真实的
	# 力（等大反向作用在两头），不是坐标锁定；离开曲面后由世界竖直
	# 弹簧接管（空中缓慢回正 = 原有行为）。
	var lateral := Vector2.RIGHT
	if foot.support and foot.support_tilts:
		lateral = foot.support_normal.rotated(PI / 2.0)
	elif head.support and head.support_tilts:
		lateral = head.support_normal.rotated(PI / 2.0)
	var force := axis * axial + lateral * (span.dot(lateral) * 180.0 + relative.dot(lateral) * 9.0)
	head.vel += (Vector2.DOWN * GRAVITY * head.gravity_scale + force / head.mass) * dt
	foot.vel += (Vector2.DOWN * GRAVITY * foot.gravity_scale - force / foot.mass) * dt

	if steer != 0.0:
		facing = signf(steer)
	if foot.grounded and not foot.is_stuck():
		var traction := (650.0 * foot.traction) if steer != 0.0 else (2600.0 * foot.brake)
		var normal := foot.support_normal if (foot.support and
			foot.support_normal != Vector2.ZERO) else Vector2.UP
		if absf(normal.x) > 0.001:
			# 曲面支撑（倾斜/近垂直/倒置弧段）：A/D 沿表面切线走——
			# 前向 = 支撑法线朝 facing 一侧旋转 90°，D 顺身体朝向前进
			#（竖直弧段上 D 向上爬、A 向下走），平面法线竖直时走不到这里。
			var forward := normal.rotated(PI / 2.0 * facing)
			var along := forward * (steer * WALK_SPEED * foot.speed_scale) + foot.carried
			foot.vel.x = move_toward(foot.vel.x, along.x, traction * dt)
			foot.vel.y = move_toward(foot.vel.y, along.y, traction * dt)
		else:
			# 普通地面：维持原世界水平操控（数值与手感完全不变）。
			var top_speed := steer * WALK_SPEED * foot.speed_scale + foot.carried.x
			foot.vel.x = move_toward(foot.vel.x, top_speed, traction * dt)
			if absf(foot.carried.y) > 0.5:
				foot.vel.y = move_toward(foot.vel.y, foot.carried.y, traction * dt)
	else:
		foot.vel.x = (foot.vel.x + steer * 440.0 * dt) * (1.0 - 0.25 * dt)
	if not head.grounded and not head.is_stuck():
		head.vel.x += steer * 200.0 * dt

	for body: Body in [head, foot]:
		if body.drag > 0.0:
			body.vel /= 1.0 + body.drag * dt
		body.vel = body.vel.clamp(Vector2(-396, -2200), Vector2(396, 2400))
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
		var next := body.pos + body.vel * dt
		if spring_block.is_valid():
			next = spring_block.call(body, body.pos, next)
		body.pos = next
		collide.call(body, true)
	for pass_index in 3:
		_separate_bodies()
		_limit_length()
		for body: Body in [head, foot]:
			if not body.is_stuck():
				collide.call(body, false)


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
func _limit_length() -> void:
	var span := foot.pos - head.pos
	var length := span.length()
	var error := length - clampf(length, MIN_LENGTH, MAX_LENGTH)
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
