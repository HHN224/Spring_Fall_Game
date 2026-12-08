@tool
extends "res://components/map_component.gd"

## 粘性平台 / Sticky panel
##
## Whatever part of the rig touches it first sticks: the head for hanging, the
## foot for springboard takeoffs. While pinned the body ignores gravity and the
## spring pulls on the free end only, so the two classic moves are:
##
##   hang     jump/launch the head into a ceiling panel, then let the foot dangle
##   borrow   charge S while pinned, release: the whole reaction goes into the
##            free body instead of being shared, so the launch is much stronger
##   reel     hold C to release and pull the free end in
##
## Three ways to let go: the verbs above, steering away from a *vertical* panel
## (peel), or stretching the spring past [member hold] (snap).

## Maximum spring stretch in pixels before the pin rips off (max rig length 230).
@export_range(40.0, 240.0, 1.0) var hold := 208.0
## Peel a wall by holding the stick away from it for this many seconds.
@export var peel_time := 0.10
## Draw a suction pulse when something attaches.
var flash := 0.0

var grabs := 0


func on_hit(g: Node, body, info: Dictionary) -> void:
	if not active:
		return
	if g == null or g.rig == null:
		return
	if g.rig.stick(body, body.pos, info.normal, self, hold):
		grabs += 1
		flash = 1.0
		g.burst(body.pos, AMBER, 5, 120.0)
		g.play("land", 0.5)


func reset_state() -> void:
	super.reset_state()
	flash = 0.0


func tick(_g: Node, dt: float) -> void:
	super.tick(_g, dt)
	flash = move_toward(flash, 0.0, dt * 3.0)


func paint_visual() -> void:
	visual.set_fill(AMBER.lerp(Color.WHITE, flash * 0.35))
