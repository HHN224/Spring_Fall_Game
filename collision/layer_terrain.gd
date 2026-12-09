extends RefCounted

## Collision layer: the tiles the level was baked from.
##
## Every rectangle the shaft builder produced (platforms, shelves, walls, the
## recovery dock) plus the cracked gates. This layer owns the *impact model* for
## landings: always ½mv², from the actual pre-contact velocity. Whole-cell fall
## distance is telemetry only and never overwrites that velocity — the spring,
## drag and recoil have already shaped it.
##
## Runs last of the three layers: a pressure plate sitting flush in the floor row
## must see the landing speed before the floor tile eats it.

const Rig := preload("res://rig/coil_rig.gd")
const CELL := 64
const ENERGY_SCALE := 1000.0

var game: Node2D


func _init(owner_node: Node2D) -> void:
	game = owner_node


func resolve(body: Rig.Body, allow_impact: bool) -> void:
	for solid in game.terrain:
		var gate: int = solid.gate
		if gate >= 0 and gate < game.broken:
			continue
		var rect: Rect2 = solid.rect
		var closest := body.pos.clamp(rect.position, rect.end)
		var delta := body.pos - closest
		if delta.length_squared() >= body.radius * body.radius:
			continue
		var distance := delta.length()
		var penetration := body.radius - distance
		var normal := delta.normalized()
		if distance < 0.00001:
			var depths := [body.pos.x - rect.position.x, rect.end.x - body.pos.x,
				body.pos.y - rect.position.y, rect.end.y - body.pos.y]
			var nearest: float = depths.min()
			normal = [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN][depths.find(nearest)]
			penetration = body.radius + nearest
		if allow_impact and normal.y < -0.55 and body.vel.y > 90.0:
			var row := roundi(rect.position.y / CELL)
			# Grid distance is telemetry only. Never replace the real pre-contact
			# velocity: the spring, drag, and recoil have already changed it.
			var drop := maxi(row - game.support_row, 0) if body == game.rig.foot else 0
			var energy := 0.5 * body.mass * body.vel.y * body.vel.y / ENERGY_SCALE
			if gate == game.broken and gate >= 0 and energy >= game.gates[gate].need:
				game._break_gate(gate, closest, energy, drop)
				body.vel.y *= 0.83
				game.free_fall = false
				continue
			if body.vel.y > 150.0:
				game._land(closest, body.vel.y, energy, gate, drop)
			if body == game.rig.foot and normal.y < -0.65:
				game.support_row = row
		# Break success continued above; only a surviving gate receives feedback.
		if allow_impact and normal.y < -0.55 and gate >= 0 and gate < game.gates.size():
			var gate_node: Node = game.gates[gate].get("node")
			if is_instance_valid(gate_node) and gate_node.has_method("show_impact"):
				gate_node.show_impact(body.mass, maxf(-body.vel.dot(normal), 0.0))
		if allow_impact and body == game.rig.foot and normal.y < -0.65 and solid.dock \
				and (body.vel.y > 90.0 or game.finish_on_dock_contact) \
				and game.broken == game.gates.size() and not game.completed:
			game.completed = true
			game._play("complete", 1.0)
			game._burst(closest, Color("7ef2ce"), 26, 290.0)
		body.pos += normal * penetration
		var incoming := body.vel.dot(normal)
		if incoming < 0.0:
			var bounce := 0.12 if allow_impact and incoming < -220.0 else 0.0
			body.vel -= normal * incoming * (1.0 + bounce)
		if normal.y < -0.65:
			body.grounded = true
