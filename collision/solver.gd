extends RefCounted

## Ordered dispatch over the collision layers.
##
## The rig is a pair of bare RefCounted bodies (see rig/coil_rig.gd), so there is
## no Godot physics body to do any of this. Every contact the game has is
## resolved here, by exactly three layers — and the order is part of the design:
##
##   1. components  a plate flush in the floor row must see the landing speed
##                  before the floor tile eats it
##   2. blocks      crates are solid, and they hand momentum back to the body
##   3. terrain     the baked tile rectangles and the cracked gates
##
## Each layer is stateless and talks to the world through `game`, so the HUD, the
## art layer and the components all keep looking at one copy of the truth.
## Adding a new kind of solid means writing one more layer and inserting it here;
## no other file has to know.

const Rig := preload("res://rig/coil_rig.gd")
const LayerComponents := preload("res://collision/layer_components.gd")
const LayerBlocks := preload("res://collision/layer_blocks.gd")
const LayerTerrain := preload("res://collision/layer_terrain.gd")

var game: Node2D
var _components: LayerComponents
var _blocks: LayerBlocks
var _terrain: LayerTerrain


func _init(owner_node: Node2D) -> void:
	game = owner_node
	_components = LayerComponents.new(owner_node)
	_blocks = LayerBlocks.new(owner_node)
	_terrain = LayerTerrain.new(owner_node)


func collide(body: Rig.Body, allow_impact: bool) -> void:
	if allow_impact:
		# Surface modifiers are re-derived from scratch every step; the layers
		# re-apply theirs when a contact actually happens.
		body.traction = 1.0
		body.brake = 1.0
		body.speed_scale = 1.0
		body.carried = Vector2.ZERO
		body.surface = ""
		body.drag = 0.0
		body.gravity_scale = 1.0
	_components.resolve(body, allow_impact)
	_blocks.resolve(body, allow_impact)
	_terrain.resolve(body, allow_impact)


## The component layer owns the "you cannot drag the coil through this" rule.
func spring_block(body: Rig.Body, from: Vector2, to: Vector2) -> Vector2:
	return _components.spring_block(body, from, to)


func block_impact(block: Node) -> void:
	_blocks.impact(block)


func block_solids(exclude: Node) -> Array:
	return _blocks.solids(exclude)


func move_block_chain(origin: Rect2, direction: Vector2, distance: float,
		driver: Node, piston: Node, dt: float) -> float:
	return _blocks.move_chain(origin, direction, distance, driver, piston, dt)


func surface_below(block: Node) -> Dictionary:
	return _blocks.surface_below(block)
