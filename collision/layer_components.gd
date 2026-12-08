extends RefCounted

## Collision layer: the static map components.
##
## Same circle/vs/rect maths as the tiles, but the component is asked first
## (`accept_hit`) and told afterwards (`on_hit`) — that is what lets a one-way
## platform let a body through from below and a pressure plate fire on impact.
##
## This layer also owns the *spring blocker*: the rule that a body may not drag
## the coil through a `solid_block`. The move is trimmed rather than cancelled,
## so a body that cannot cross slides along the platform instead of freezing.

const Rig := preload("res://rig/coil_rig.gd")
const Geometry := preload("res://collision/geometry.gd")
const CELL := 64
const ENERGY_SCALE := 1000.0

var game: Node2D


func _init(owner_node: Node2D) -> void:
	game = owner_node


func resolve(body: Rig.Body, allow_impact: bool) -> void:
	for component in game.components:
		if component.is_dynamic() or not component.active or not component.blocks_bodies():
			continue
		var rect: Rect2 = component.collision_rect()
		var info: Dictionary = component.deepest_contact(body.pos, body.radius,
			component.contact_skin())
		if info.is_empty() or not component.accept_hit(body, info):
			continue
		var normal: Vector2 = info.normal
		var incoming: float = body.vel.dot(normal)
		var contact := energy(body, rect, normal, incoming, allow_impact)
		info["speed"] = contact.speed
		info["energy"] = contact.energy
		info["drop_cells"] = contact.drop
		info["vel_before"] = body.vel
		body.pos += normal * float(info.penetration)
		if incoming < 0.0:
			body.vel -= normal * incoming
		if normal.y < -0.65:
			body.grounded = true
			if body == game.rig.foot:
				game.support_row = roundi(rect.position.y / CELL)
		apply_surface(body, component)
		component.on_hit(game, body, info)


## The impact model for a component hit: ½mv², or m·g·cell·cells for a clean
## whole-cell drop (which also snaps the fall speed to that height, so the
## result is reproducible from the drop distance alone).
func energy(body: Rig.Body, rect: Rect2, normal: Vector2, incoming: float,
		allow_impact: bool) -> Dictionary:
	var speed := maxf(-incoming, 0.0)
	var energy_value := 0.5 * body.mass * speed * speed / ENERGY_SCALE
	var drop := 0
	if allow_impact and game.free_fall and body == game.rig.foot \
			and normal.y < -0.55 and body.vel.y > 0.0:
		var row := roundi(rect.position.y / CELL)
		drop = row - game.support_row
		if drop > 0:
			energy_value = game.free_fall_energy(body.mass, drop)
			body.vel.y = sqrt(2.0 * Rig.GRAVITY * CELL * drop)
	return {"energy": energy_value, "drop": drop, "speed": speed}


## Surfaces re-derive their modifiers every step; this applies whatever the
## component underfoot wants (ice traction, belt carry, ...).
func apply_surface(body: Rig.Body, component: Node) -> void:
	var data: Dictionary = component.surface()
	if data.is_empty():
		return
	body.traction = float(data.get("traction", 1.0))
	body.brake = float(data.get("brake", 1.0))
	body.speed_scale = float(data.get("speed", 1.0))
	body.carried = data.get("carried", Vector2.ZERO)
	body.surface = String(data.get("name", ""))


## Refuses a body move that would drag the spring through a solid platform.
## The move is only trimmed, never cancelled outright: whatever part of it does
## not drag the coil through the block is kept, so the body slides along the
## platform instead of freezing (freezing read as "the controls died").
func spring_block(body: Rig.Body, from: Vector2, to: Vector2) -> Vector2:
	var other: Vector2 = game.rig.head.pos if body == game.rig.foot else game.rig.foot.pos
	for component in game.components:
		if not component.active or component.is_dynamic() or not component.blocks_spring():
			continue
		var hit := false
		var probe: Rect2 = Rect2()
		for piece: Rect2 in component.collision_rects():
			var rect := piece.grow(-3.0)
			if rect.size.x <= 0.0 or rect.size.y <= 0.0:
				continue
			if Geometry.segment_rect(to, other, rect) and not Geometry.segment_rect(from, other, rect):
				hit = true
				probe = rect
				break
		if not hit:
			continue
		var rect := probe
		game.spring_blocked = 0.12
		game.spring_block_at = Geometry.closest_point_on_segment(other, to, rect)
		var slide_x := Vector2(to.x, from.y)
		if not Geometry.segment_rect(slide_x, other, rect):
			to = slide_x
			continue
		var slide_y := Vector2(from.x, to.y)
		if not Geometry.segment_rect(slide_y, other, rect):
			to = slide_y
			continue
		to = from
	return to
