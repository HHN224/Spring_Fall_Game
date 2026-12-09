extends RefCounted

## The activation bus: pressure plates broadcast on a string channel and every
## component with the same `channel` reacts.
##
## This is the one piece of wiring a level designer touches, and it is
## deliberately a plain string rather than a signal or a resource: two matching
## names are enough to connect a plate to a piston, and adding a new reactive
## component only means implementing on_channel() — nothing here changes.

var game: Node2D


func _init(owner_node: Node2D) -> void:
	game = owner_node


func activate(channel: String, on: bool) -> void:
	if channel == "":
		return
	for component in game.components:
		if component.channel == channel:
			component.on_channel(game, on)


func break_group(group: String) -> void:
	if group == "":
		return
	for component in game.components:
		if component.get("group") == group and not component.get("broken"):
			component.shatter_from_group(game)
