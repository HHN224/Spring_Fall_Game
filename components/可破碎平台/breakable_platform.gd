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
## Authored thresholds keep the legacy energy unit ½mv² / 1000, using the
## actual pre-contact speed. Tile-grid fall distance never overrides velocity.

@export_range(0.0, 5000.0, 1.0, "or_greater") var threshold := 320.0
@export_enum("Top", "Bottom", "Left", "Right", "Any") var face := 0:
	set(value):
		face = value
		_redraw()
## Seconds until it rebuilds; 0 keeps it broken for the rest of the run.
@export_range(0.0, 30.0, 0.1) var respawn := 0.0
## Platforms sharing a non-empty group shatter together.
@export var group := ""

var broken := false
var respawn_left := 0.0
var cracks := 0
var hit_flash := 0.0


func blocks_bodies() -> bool:
	return active and not broken


func surface() -> Dictionary:
	return {} if broken else {"name": "breakable"}


func accept_hit(body, info: Dictionary) -> bool:
	if broken:
		return false
	return _face_matches(info.normal)


## `normal` points from the plate towards the body that hit it, exactly like the
## solution normal in the solver: a landing from above gives (0, -1).
func _face_matches(normal: Vector2) -> bool:
	match face:
		1: return normal.y > 0.5    # underside: hit from below
		2: return normal.x > 0.5    # left face: hit from the left side
		3: return normal.x < -0.5   # right face: hit from the right side
		4: return true
	return normal.y < -0.5          # top face: landed on it


func on_impact(g: Node, body, info: Dictionary) -> void:
	if broken:
		return
	if info.energy >= threshold and info.speed > 90.0:
		_break(g, info.point, info.normal)
		# Spend a little collision momentum, but do NOT stop and depenetrate
		# against a platform that has just ceased to exist.
		body.vel += info.normal * float(info.speed) * 0.17
	elif info.energy > threshold * 0.55:
		hit_flash = 1.0
		cracks = mini(cracks + 1, 4)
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
	if g != null:
		g.shatter(grid_rect(), AMBER, center())


func reset_state() -> void:
	super.reset_state()
	broken = false
	respawn_left = 0.0
	cracks = 0
	hit_flash = 0.0


func tick(_g: Node, dt: float) -> void:
	super.tick(_g, dt)
	hit_flash = move_toward(hit_flash, 0.0, dt * 4.0)
	if broken and respawn_left > 0.0:
		respawn_left -= dt
		if respawn_left <= 0.0:
			broken = false
			cracks = 0


func paint_visual() -> void:
	visual.set_fill(Color(AMBER, 0.18) if broken else AMBER.lerp(Color.WHITE, hit_flash * 0.4))
