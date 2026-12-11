extends RefCounted

## Collision layer: the pushable crates.
##
## Blocks are solid to the rig: a body walking
## into one hands over momentum (`push`), a body standing on one is carried, and
## a body butting it from below stops dead. The layer also answers the two
## questions a falling crate asks the level — what can I land on (`solids`) and
## what am I standing on (`surface_below`) — and reports hard landings so plates
## and breakables can react.

const MapComponent := preload("res://components/map_component.gd")
const Rig := preload("res://rig/coil_rig.gd")
const CELL := 64
const ENERGY_SCALE := 1000.0

var game: Node2D


func _init(owner_node: Node2D) -> void:
	game = owner_node


func resolve(body: Rig.Body, allow_impact: bool) -> void:
	for block in game.blocks:
		if not block.active:
			continue
		var rect: Rect2 = block.grid_rect()
		var info: Dictionary = MapComponent.circle_rect(body.pos, body.radius, rect,
			block.contact_skin())
		if info.is_empty():
			continue
		var normal: Vector2 = info.normal
		var incoming: float = body.vel.dot(normal)
		body.pos += normal * float(info.penetration)
		if incoming < 0.0:
			block.push(normal, -incoming, body.mass)
			if absf(normal.x) < 0.5:
				# Vertical contact (landing on it / butting it): stop the body.
				body.vel -= normal * incoming
			# Horizontal contact: keep the walker's speed. The body is pushed
			# out positionally each frame, so it keeps feeding the block while
			# the key is held instead of dying on the first contact.
		if normal.y < -0.65:
			body.grounded = true
			body.offer_support(normal, false)
			body.contact_normal = normal
			body.carried += block.vel
			body.surface = "block"
			if body == game.rig.foot:
				game.support_row = roundi(rect.position.y / CELL)
			if allow_impact and incoming < -240.0:
				var speed: float = game.rig.impact_speed(normal, -incoming)
				if speed > 240.0:
					game._land(info.point, speed, 0.5 * body.mass * speed * speed / ENERGY_SCALE, -1, 0)


## A falling block that lands hard enough lights up whatever it lands on.
func impact(block: Node) -> void:
	var energy: float = 0.5 * block.mass * block.landed_speed * block.landed_speed / ENERGY_SCALE
	if energy < 20.0:
		return
	var point: Vector2 = block.landed_at
	var at: Vector2 = block.stage_position()
	for component in game.components:
		if component == block or component.is_dynamic() or not component.active:
			continue
		var rect: Rect2 = Rect2()
		for piece: Rect2 in component.collision_rects():
			if absf(piece.position.y - (at.y + block.size().y)) > 6.0:
				continue
			if at.x + block.size().x < piece.position.x or at.x > piece.end.x:
				continue
			rect = piece
			break
		if not rect.has_area():
			continue
		component.on_block_hit(game, block, {"normal": Vector2.UP, "energy": energy,
			"speed": block.landed_speed, "point": point, "penetration": 0.0,
			"drop_cells": 0, "vel_before": block.vel})
	var hue := Color("85a9bc")
	game._burst(point, hue, 6, block.landed_speed * 0.2)
	if block.landed_speed > 420.0:
		game.shake_by(4.0)


## Solid rectangles a falling block has to resolve against.
func solids(exclude: Node, include_blocks := true) -> Array:
	var rects: Array = []
	for solid in game.terrain:
		var gate: int = solid.gate
		if gate >= 0 and gate < game.broken:
			continue
		rects.append(solid.rect)
	for component in game.components:
		if component == exclude or component.is_dynamic():
			continue
		if not component.active or not component.blocks_bodies():
			continue
		for piece: Rect2 in component.collision_rects():
			rects.append(piece)
	if include_blocks:
		for block in game.blocks:
			if block != exclude and block.active:
				rects.append(block.grid_rect())
	return rects


## Distance to a leading obstacle along a cardinal axis. A flush floor has
## zero perpendicular overlap, so it never blocks a horizontal sweep.
func _forward_gap(mine: Rect2, obstacle: Rect2, direction: Vector2) -> float:
	var side := direction.orthogonal().abs()
	if minf(mine.end.dot(side), obstacle.end.dot(side)) \
			<= maxf(mine.position.dot(side), obstacle.position.dot(side)) + 0.0001:
		return INF
	var far := maxf(mine.position.dot(direction), mine.end.dot(direction))
	var obstacle_far := maxf(obstacle.position.dot(direction), obstacle.end.dot(direction))
	if obstacle_far <= far + 0.0001:
		return INF
	return maxf(0.0, minf(obstacle.position.dot(direction), obstacle.end.dot(direction)) - far)


## Each reached box consumes the gap in front of it. Find the nearest hard
## stop across the whole chain before moving any boxes, including branched ones.
## With no driver the origin is a piston rod, whose own scenery behaviour is unchanged.
func move_chain(origin: Rect2, direction: Vector2, distance: float, driver: Node,
		piston: Node, dt: float) -> float:
	var solids_without_blocks := solids(piston, false)
	if piston != null:
		solids_without_blocks.append(piston.grid_rect())
	var queue: Array[Dictionary] = [{"block": driver, "rect": origin, "gap": 0.0}]
	var gaps := {driver: 0.0}
	var limit := distance
	while not queue.is_empty():
		queue.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.gap > b.gap)
		var next: Dictionary = queue.pop_back()
		var gap: float = next.gap
		if gap >= limit:
			break
		if gap > gaps[next.block]:
			continue
		if next.block != null:
			for rect: Rect2 in solids_without_blocks:
				limit = minf(limit, gap + _forward_gap(next.rect, rect, direction))
		for block in game.blocks:
			if not block.active or block == next.block:
				continue
			var rect: Rect2 = block.grid_rect()
			var entry := gap + _forward_gap(next.rect, rect, direction)
			if entry >= limit:
				continue
			if block.frozen:
				limit = entry
			elif entry < float(gaps.get(block, INF)):
				gaps[block] = entry
				queue.append({"block": block, "rect": rect, "gap": entry})
	# 玩家推动时，各箱体的质量和地面摩擦会消耗可用位移。
	if driver != null and gaps.size() > 1:
		var driver_mass := maxf(driver.mass, 0.25)
		var mass := driver_mass
		var resistance := 0.0
		var first_contact := limit
		for block in gaps:
			if block == driver or gaps[block] >= limit:
				continue
			first_contact = minf(first_contact, gaps[block])
			var load := maxf(block.mass, 0.25)
			mass += load
			if block.grounded:
				resistance += load * maxf(block.friction, 0.0) * float(surface_below(block).get("friction", 1.0))
		var available := (distance * driver_mass - resistance * dt * dt) / mass
		limit = minf(limit, maxf(first_contact, available))
	for block in gaps:
		if block != null:
			block.position += direction * maxf(limit - float(gaps[block]), 0.0)
	return limit


## The surface a block is standing on, used for belt carry and ice friction.
func surface_below(block: Node) -> Dictionary:
	var at: Vector2 = block.stage_position()
	var bottom: float = at.y + block.size().y
	for component in game.components:
		if component == block or component.is_dynamic() or not component.active:
			continue
		for piece: Rect2 in component.collision_rects():
			if absf(piece.position.y - bottom) > 4.0:
				continue
			if at.x + block.size().x < piece.position.x or at.x > piece.end.x:
				continue
			return component.surface()
	return {}
