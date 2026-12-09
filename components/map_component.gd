@tool
extends Node2D

## Shared base for every placeable map component (sticky panel, trampoline, ...).
##
## Authoring workflow
## ------------------
## Drop the .tscn (or the node) into the map scene, set [member cells] in the
## inspector, and drag it around: the node snaps itself to the same 64 px grid
## that level/room.gd and the 64 px map grid use, so components line up with the
## existing map geometry without any manual pixel maths.
##
## Runtime contract
## ----------------
<<<<<<< HEAD
## coil_demo gathers these nodes when the level starts and calls:
##   prepare(game)                  once, before the first tick
##   tick(game, dt)                 every physics step (240 Hz)
##   accept_hit(body, info)         may veto a body collision (one-way platforms)
##   on_impact(game, body, info)    before collision response; may remove geometry
##   on_hit(game, body, info)       after the body has been pushed out of the rect
=======
## shaft_builder.collect() finds these nodes by asking is_map_component(), and
## the level drives them:
##   prepare(game)                    once, before the first tick
##   tick(game, dt)                   every physics step (240 Hz)
##   accept_hit(body, info)           may veto a body collision (one-way platforms)
##   on_hit(game, body, info)         after the body has been pushed out of the rect
>>>>>>> main
##   on_block_hit(game, block, info)  same, when a pushable block lands on it
##   on_channel(game, on)             the pressure-plate channel switched
##   paint_visual()                   recolours the art slot from current state
##
## `info` is a Dictionary describing the contact:
##   normal      Vector2  surface normal pointing at the body
##   penetration float    overlap depth (already resolved when on_hit runs)
##   point       Vector2  contact point on the rect
##   speed       float    incoming speed against the normal (>= 0)
##   vel_before  Vector2  body velocity before the collision was resolved
##   drop_cells  int      whole grid cells fallen, 0 when not a clean drop
<<<<<<< HEAD
##   energy      float    ½mv² / 1000 from actual contact speed; 0 on constraints
##   allow_impact bool    true only for integration, false for positional passes
=======
##   energy      float    ½msv² / 1000, the same unit the HUD calls 破板能量
##
## Drawing
## -------
## The component owns the logic; the "Visual" child owns the pixels, and it is a
## plain placeholder slot (see visual/art_slot.gd). Drop a texture on it, or
## replace it with a Sprite2D subtree, and no code here changes. Every helper in
## this file works in local space (origin = the component's top-left corner),
## which is why a component can simply draw itself
## instead of being painted by an external canvas.
>>>>>>> main

const CELL := 64
const Palette := preload("res://ui/palette.gd")
const ArtSlot := preload("res://visual/art_slot.gd")
const GridSpace := preload("res://visual/grid_space.gd")

const INK := Palette.INK
const STEEL := Palette.STEEL
const DEEP := Palette.DEEP
const EDGE := Palette.EDGE
const PALE := Palette.PALE
const MINT := Palette.MINT
const AMBER := Palette.AMBER
const ICE := Palette.ICE
const FILM := Palette.FILM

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

## Set by prepare().
var game: Node = null
## Free-running clock for idle animations (conveyor belts, piston rods...).
var clock := 0.0
## The art slot under this component (see visual/art_slot.gd). Null in the editor.
var visual: Node2D = null
## The CollisionShape2D under it, if the scene has one (it usually does).
var _shape: CollisionShape2D = null
## 形状资源是不是已经变成我们自己的了（见 _sync_shape）。
var _shape_owned := false


func _ready() -> void:
	# 编辑器里也接上美术槽，这样预览的尺寸/颜色就是运行时的样子。
	visual = get_node_or_null("Visual")
	if visual == null and not Engine.is_editor_hint():
		# 运行时兜底：手拖进来的裸节点自动补一个外观槽。
		var made := Node2D.new()
		made.name = "Visual"
		made.set_script(ArtSlot)
		add_child(made)
		visual = made
	_shape = find_child("Shape", true, false) as CollisionShape2D
	sync_visual()
	# 编辑器里每帧再对齐一次：_ready 是延迟执行的，打开场景那一瞬间的预览
	# 可能还是默认值。运行时由 tick() 负责，不需要 _process。
	set_process(Engine.is_editor_hint())


func _process(_delta: float) -> void:
	if Engine.is_editor_hint():
		sync_visual()


## Marks this node as a map component. shaft_builder decides what to collect by
## asking this, so a new component never means touching the scanner.
func is_map_component() -> bool:
	return true


## Keeps the art slot the same size as the footprint and lets the component
## recolour it. Cheap enough to run every tick; the slot early-outs on no change.
func sync_visual() -> void:
	if visual == null:
		visual = get_node_or_null("Visual")
	if visual == null:
		return
	if _shape == null:
		_shape = find_child("Shape", true, false) as CollisionShape2D
	visual.configure(local_rect())
	paint_visual()
	_sync_shape()


## 碰撞形状挂在 Visual 下面（Visual/Collision/Shape），拖表现它就跟着走。
## 这里把它同步成真正的碰撞矩形——求解器读的仍然是 collision_rect()。
func _sync_shape() -> void:
	if _shape == null:
		return
	# 打包时 Godot 会把内容相同的子资源合并成一份，所以同一关里所有组件的
	# RectangleShape2D 可能指向**同一个对象**。不复制就改尺寸，最后一个组件会
	# 把所有组件的碰撞形状改成它的大小。
	if not _shape_owned and _shape.shape != null:
		_shape.shape = _shape.shape.duplicate()
		_shape_owned = true
	var rect := collision_rect()
	rect.position -= stage_position()
	if _shape.shape is RectangleShape2D:
		var box := _shape.shape as RectangleShape2D
		if box.size != rect.size:
			box.size = rect.size
	if _shape.position != rect.get_center():
		_shape.position = rect.get_center()


## Override to keep the placeholder in sync with state (colour, extra parts).
##
## Default: register [method draw_on] as the art slot's custom vector painter, so
## the editor and the running game both show the component's real shape (springs,
## rollers, suckers, arrows) instead of a flat colour block. Components that only
## need a colour can keep the old `visual.set_fill(...)` behaviour instead.
func paint_visual() -> void:
	if visual != null and visual.has_method("set_draw_fn"):
		visual.set_draw_fn(draw_on)
	else:
		draw_on(visual)


## Draws this component's readable shape in **local space** (origin = the
## component's top-left corner, matching the art slot). Override this per
## component; use [method local_grid_rect] for the full authored footprint and
## [method local_rect] for the solid/collision strip.
func draw_on(_c: CanvasItem) -> void:
	pass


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


## Marks the component dirty: the editor placeholder and the runtime art slot.
func _redraw() -> void:
	if not is_inside_tree():
		return
	queue_redraw()
	sync_visual()


func _draw() -> void:
	if not Engine.is_editor_hint():
		return
	_draw_authoring()


## The editor-only overlay: a thin outline and the label. Deliberately *not* a
## filled box — the art slot already draws the same placeholder the game shows,
## and tinting it here made the editor look nothing like the running game.
##
## It also re-runs the sync first: `_ready()` is deferred, so on the frame the
## editor opens a scene the slot and the shape can still be at their authored
## defaults. Syncing here makes "what you see" self-correcting.
func _draw_authoring() -> void:
	sync_visual()
	var rect := local_rect()
	draw_rect(rect, Color(1.0, 1.0, 1.0, 0.18), false, 1.0)
	if label != "" and show_label:
		draw_string(ThemeDB.fallback_font, Vector2(4, rect.size.y - 6), label,
			HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 8, 13, Color(0.75, 1.0, 0.93, 0.9))


# --- geometry ---------------------------------------------------------------

## World-space rectangle. Every component authors from its top-left corner so
## the inspector position matches the cell you clicked in the tile map.
## 祖先节点（Room、分组）的位移会被累加，所以组件挂在哪一层都对。
func grid_rect() -> Rect2:
	return Rect2(stage_position(), Vector2(cells) * CELL)


## 组件在物理坐标空间里的位置（相对 World）。
func stage_position() -> Vector2:
	return GridSpace.position_of(self)


## The same footprint in the component's own space — where the art slot sits.
##
## **Derived from collision_rect()**, so the placeholder always matches what the
## solver uses. A component that overrides collision_rect() (thin strips, the
## one-way slab, the goal pad) gets a matching preview for free.
func local_rect() -> Rect2:
	var rect := collision_rect()
	rect.position -= stage_position()
	return rect


## The full authored footprint in local space (what grid_rect() is in world
## space). Used by draw_on() for shapes that should span the whole cell even when
## collision_rect() is only a thin strip (ice, belts, trampoline pads...).
func local_grid_rect() -> Rect2:
	var rect := grid_rect()
	rect.position -= stage_position()
	return rect


func local_center() -> Vector2:
	return local_rect().get_center()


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
	return stage_position() + Vector2(cells) * CELL * 0.5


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
	sync_visual()


# --- drawing helpers (local space) ------------------------------------------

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
