extends RefCounted

# Character clearances use the same map cell as the level editor.
const FOOT_MASS := 1.35
const CELL := 64
const GRAVITY := 1050.0
const HEAD_RADIUS := 13.0
const FOOT_RADIUS := 16.0
const REST_STIFFNESS := 95.0
const STANDING_SPAN := CELL * 1.5 - HEAD_RADIUS - FOOT_RADIUS
const REST_LENGTH := STANDING_SPAN + GRAVITY / REST_STIFFNESS
const MIN_LENGTH := CELL - HEAD_RADIUS - FOOT_RADIUS
const MAX_LENGTH := 230.0
const WALK_SPEED := 220.0

class Body:
	var pos := Vector2.ZERO
	var vel := Vector2.ZERO
	var grounded := false
	var mass: float
	var radius: float

	func _init(body_mass: float, body_radius: float) -> void:
		mass = body_mass
		radius = body_radius

	func place(at: Vector2) -> void:
		pos = at
		vel = Vector2.ZERO
		grounded = false

var head := Body.new(1.0, HEAD_RADIUS)
var foot := Body.new(FOOT_MASS, FOOT_RADIUS)
var charging := false
var tucked := false
var charge := 0.0
var facing := 1.0
var release_glow := 0.0
var air_release := false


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


func step(dt: float, steer: float, hold: bool, retract: bool, effect: Callable, collide: Callable) -> void:
	release_glow = maxf(release_glow - dt, 0.0)
	var span := foot.pos - head.pos
	var axis := span.normalized() if span.length_squared() > 0.000001 else Vector2.DOWN
	var compression := clampf((REST_LENGTH - span.length()) / (REST_LENGTH - MIN_LENGTH), 0.0, 1.0)
	if hold:
		charge = minf(charge + dt * 2.8 * minf(compression * 1.5, 1.0), 1.0)
	elif charging:
		var amount := charge * (0.4 + 0.6 * compression)
		if amount > 0.035:
			var impulse := axis * (1160.0 * amount)
			head.vel -= impulse / head.mass
			foot.vel += impulse / foot.mass
			air_release = not foot.grounded
			release_glow = 0.20
			effect.call("slam" if air_release else "launch", foot.pos, amount)
		charge = 0.0
	charging = hold
	tucked = retract and not hold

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
	var force := axis * axial + Vector2(span.x * 180.0 + relative.x * 9.0, 0)
	head.vel += (Vector2.DOWN * GRAVITY + force / head.mass) * dt
	foot.vel += (Vector2.DOWN * GRAVITY - force / foot.mass) * dt

	if steer != 0.0:
		facing = signf(steer)
	if foot.grounded:
		var traction := 650.0 if steer != 0.0 else 2600.0
		foot.vel.x = move_toward(foot.vel.x, steer * WALK_SPEED, traction * dt)
	else:
		foot.vel.x = (foot.vel.x + steer * 440.0 * dt) * (1.0 - 0.25 * dt)
	if not head.grounded:
		head.vel.x += steer * 200.0 * dt

	for body: Body in [head, foot]:
		body.vel = body.vel.clamp(Vector2(-396, -2200), Vector2(396, 2400))
		body.grounded = false
		body.pos += body.vel * dt
		collide.call(body, true)
	for pass_index in 3:
		_limit_length()
		collide.call(head, false)
		collide.call(foot, false)


func _limit_length() -> void:
	var span := foot.pos - head.pos
	var length := span.length()
	var error := length - clampf(length, MIN_LENGTH, MAX_LENGTH)
	if absf(error) <= 0.01:
		return
	var axis := span / length if length > 0.001 else Vector2.DOWN
	var correction := axis * clampf(error, -12.0, 12.0)
	var mass_sum := head.mass + foot.mass
	head.pos += correction * foot.mass / mass_sum
	foot.pos -= correction * head.mass / mass_sum
	var relative := (foot.vel - head.vel).dot(axis)
	if error * relative > 0.0:
		var impulse := axis * relative / (1.0 / head.mass + 1.0 / foot.mass)
		head.vel += impulse / head.mass
		foot.vel -= impulse / foot.mass
