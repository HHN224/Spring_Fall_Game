extends RefCounted

## Collision layer: the pushable crates.
##
## Blocks are solid to the rig but not to each other's impulses: a body walking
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
			body.support = true
			body.support_normal = normal
			body.support_tilts = false
			body.contact_normal = normal
			body.carried += block.vel
			body.surface = "block"
			if body == game.rig.foot:
				game.support_row = roundi(rect.position.y / CELL)
			if allow_impact and incoming < -240.0:
				game._land(info.point, -incoming,
					0.5 * body.mass * incoming * incoming / ENERGY_SCALE, -1, 0)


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
func solids(exclude: Node) -> Array:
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
	for block in game.blocks:
		if block != exclude and block.active:
			rects.append(block.grid_rect())
	return rects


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
