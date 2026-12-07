@tool
extends Node2D

## Shared base for every placeable map component (sticky panel, trampoline, ...).
##
## Authoring workflow
## ------------------
## Drop the .tscn (or the node) into the map scene, set [member cells] in the
## inspector, and drag it around: the node snaps itself to the same 64 px grid
## that shaft_room.gd and the tile layers use, so components line up with the
## existing map geometry without any manual pixel maths.
##
## Runtime contract
## ----------------
## coil_demo gathers these nodes when the level starts and calls:
##   prepare(game)                  once, before the first tick
##   tick(game, dt)                 every physics step (240 Hz)
##   accept_hit(body, info)         may veto a body collision (one-way platforms)
##   on_impact(game, body, info)    before collision response; may remove geometry
##   on_hit(game, body, info)       after the body has been pushed out of the rect
##   on_block_hit(game, block, info)  same, when a pushable block lands on it
##   on_channel(game, on)           the pressure-plate channel switched
##   draw_on(canvas)                draws itself in world coordinates
##
## `info` is a Dictionary describing the contact:
##   normal      Vector2  surface normal pointing at the body
##   penetration float    overlap depth (already resolved when on_hit runs)
##   point       Vector2  contact point on the rect
##   speed       float    incoming speed against the normal (>= 0)
##   vel_before  Vector2  body velocity before the collision was resolved
##   drop_cells  int      whole grid cells fallen, 0 when not a clean drop
##   energy      float    ½mv² / 1000 from actual contact speed; 0 on constraints
##   allow_impact bool    true only for integration, false for positional passes

const CELL := 64

const INK := Color("0a111b")
const STEEL := Color("263f4d")
const DEEP := Color("172a37")
const EDGE := Color("446475")
const PALE := Color("d9f7ed")
const MINT := Color("7ef2ce")
const AMBER := Color("ffb476")
const ICE := Color("8fd7ff")
const FILM := Color("8ff5d6")

## Size in grid cells. (1, 1) is one 64 px map cell.
@export var cells := Vector2i(2, 1):
	set(value):
		cells = Vector2i(maxi(int(value.x), 1), maxi(int(value.y), 1))
		_redraw()
## Optional activation channel. Pressure plates broadcast to every component
## that shares this name; leave it empty for standalone decorations.
@export var channel := "":
	set(value):
		channel = value
		_redraw()
## Components ignore collisions and stop ticking while this is false.
@export var active := true:
	set(value):
		active = value
		_redraw()
## Caption drawn in the editor and on the lab map.
@export var label := "":
	set(value):
		label = value
		_redraw()
@export var show_label := true:
	set(value):
		show_label = value
		_redraw()

## Set by coil_demo.prepare().
var game: Node = null
## Free-running clock for idle animations (conveyor belts, piston rods...).
var clock := 0.0


# --- editor -----------------------------------------------------------------

func _enter_tree() -> void:
	if Engine.is_editor_hint():
		set_notify_transform(true)
		snap_to_grid()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED and Engine.is_editor_hint():
		snap_to_grid()


func snap_to_grid() -> void:
	var snapped := position.snapped(Vector2(CELL, CELL))
	if not position.is_equal_approx(snapped):
		position = snapped


func _redraw() -> void:
	if is_inside_tree():
		queue_redraw()


func _draw() -> void:
	if not Engine.is_editor_hint():
		return
	var rect := Rect2(Vector2.ZERO, Vector2(cells) * CELL)
	draw_rect(rect, Color(0.55, 0.95, 0.85, 0.10))
	draw_rect(rect, Color(0.45, 0.98, 0.86, 0.55), false, 1.0)
	for x in range(CELL, rect.size.x, CELL):
		draw_line(Vector2(x, 0), Vector2(x, rect.size.y), Color(0.45, 0.98, 0.86, 0.18), 1.0)
	for y in range(CELL, rect.size.y, CELL):
		draw_line(Vector2(0, y), Vector2(rect.size.x, y), Color(0.45, 0.98, 0.86, 0.18), 1.0)
	if label != "" and show_label:
		draw_string(ThemeDB.fallback_font, Vector2(4, rect.size.y - 6), label,
			HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 8, 13, Color(0.75, 1.0, 0.93, 0.9))


# --- geometry ---------------------------------------------------------------

## World-space rectangle. Every component authors from its top-left corner so
## the inspector position matches the cell you clicked in the tile map.
func grid_rect() -> Rect2:
	return Rect2(position, Vector2(cells) * CELL)


## The rectangle used for body / block collisions. Thin surface components
## (ice, belts) override this while keeping grid_rect() as the authoring
## footprint.
func collision_rect() -> Rect2:
	return grid_rect()


## Components whose solid area is not a single box (the piston is cylinder +
## rod) return every piece here. The bounding box of those pieces is *wrong*:
## it would be as wide as the base for the whole stroke.
func collision_rects() -> Array:
	return [collision_rect()]


## Deepest contact between a circle and any of this component's solid pieces.
## Returns {} when nothing is touched.
func deepest_contact(centre: Vector2, radius: float, skin := 0.0) -> Dictionary:
	var best := {}
	for rect: Rect2 in collision_rects():
		var info: Dictionary = circle_rect(centre, radius, rect, skin)
		if info.is_empty():
			continue
		if best.is_empty() or float(info.penetration) > float(best.penetration):
			best = info
	return best


## Circle vs rectangle overlap. Shared by every component and by the level so
## the whole game resolves contacts with exactly one piece of maths.
## Returns {} when there is no contact.
static func circle_rect(centre: Vector2, radius: float, rect: Rect2, skin := 0.0) -> Dictionary:
	var closest := centre.clamp(rect.position, rect.end)
	var delta := centre - closest
	var distance := delta.length()
	if distance >= radius + skin:
		return {}
	var normal := delta / distance if distance > 0.00001 else Vector2.UP
	if distance <= 0.00001:
		# Centre inside the rect: escape through the nearest face.
		var depths := [centre.x - rect.position.x, rect.end.x - centre.x,
			centre.y - rect.position.y, rect.end.y - centre.y]
		var nearest: float = depths.min()
		normal = [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN][depths.find(nearest)]
		return {"normal": normal, "penetration": radius + nearest, "point": centre, "inside": true}
	# Detect with the skin but always resolve against the real radius, so the
	# body rests exactly tangent and keeps reporting the surface next frame.
	return {"normal": normal, "penetration": maxf(radius - distance, 0.0), "point": closest,
		"inside": distance <= 0.00001}


func center() -> Vector2:
	return position + Vector2(cells) * CELL * 0.5


# --- collision hooks --------------------------------------------------------

## Dynamic components (crates) move themselves and are handled separately.
func is_dynamic() -> bool:
	return false


## Extra contact radius in px. Components that sit flush on the tile floor (a
## pressure plate in the floor row) need a sliver of slop, otherwise the tile
## collision always resolves the body to a tangent first and they never fire.
func contact_skin() -> float:
	return 0.0


## Static components block the head/foot bodies unless overridden.
func blocks_bodies() -> bool:
	return active


## A "solid" component also blocks the spring that joins the two bodies.
func blocks_spring() -> bool:
	return false


## Surface modifiers applied while a body rests on top of this component.
## Supported keys: traction (float), speed (float), carried (Vector2), name (String).
func surface() -> Dictionary:
	return {}


## Return false to let the body pass straight through (one-way platforms).
func accept_hit(_body, _info: Dictionary) -> bool:
	return true


## Pre-resolution impact hook. Only called on the integration pass. Breakable
## geometry must decide whether it survives BEFORE we stop/push out the body.
## Surface attachment and bounce remain in on_hit(), after normal resolution.
func on_impact(_game: Node, _body, _info: Dictionary) -> void:
	pass


func on_hit(_game: Node, _body, _info: Dictionary) -> void:
	pass


## Pushable blocks landing on / sliding into this component.
func accept_block(_block, _info: Dictionary) -> bool:
	return true


func on_block_hit(_game: Node, _block, _info: Dictionary) -> void:
	pass


## A pressure plate (or another plate) fired this channel.
func on_channel(_game: Node, _on: bool) -> void:
	pass


## Captured so a station reset can put dynamic pieces back where they started.
var spawn_position := Vector2.ZERO


func prepare(g: Node) -> void:
	game = g
	spawn_position = position


## Rewind to the authored state. Called by R / station changes.
func reset_state() -> void:
	position = spawn_position


func tick(_game: Node, dt: float) -> void:
	clock += dt


# --- drawing helpers --------------------------------------------------------

func plate(c: CanvasItem, rect: Rect2, fill: Color, edge: Color, width := 1.0) -> void:
	c.draw_rect(rect, fill)
	c.draw_rect(rect, edge, false, width)


func top_edge(c: CanvasItem, rect: Rect2, hue: Color, width := 2.0) -> void:
	c.draw_line(rect.position, Vector2(rect.end.x, rect.position.y), hue, width)


## Caption drawn on the component. Editors always see it; in game only when the
## level enables `show_component_labels` (the lab map does, the shaft does not).
func draw_caption(c: CanvasItem, at: Vector2, hue: Color) -> void:
	if label == "" or not show_label:
		return
	var in_game: bool = game != null and game.get("show_component_labels") == true
	if not Engine.is_editor_hint() and not in_game:
		return
	c.draw_string(ThemeDB.fallback_font, at, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, hue)

