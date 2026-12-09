extends RefCounted

## Particles, impact rings and screen shake.
##
## Everything is a plain Dictionary in an Array drawn immediately by
## level/fx_art.gd — no GPUParticles2D, no tween, no scene instancing. The
## arrays live on the game node because the art layer iterates them directly;
## this module owns the bookkeeping and the presets.

var game: Node2D


func _init(owner_node: Node2D) -> void:
	game = owner_node


func burst(at: Vector2, hue: Color, count: int, speed: float) -> void:
	for i in count:
		var direction := Vector2(game.rng.randf_range(-1.0, 1.0), game.rng.randf_range(-1.1, 0.35))
		var life: float = game.rng.randf_range(0.24, 0.68)
		game.particles.append({"pos": at,
			"vel": direction * game.rng.randf_range(speed * 0.4, speed),
			"life": life, "full": life, "size": game.rng.randf_range(1.8, 5.5), "hue": hue})


func ring(at: Vector2, hue: Color, radius: float) -> void:
	game.rings.append({"pos": at, "age": 0.0, "hue": hue, "radius": radius})


## Wipe every transient effect (restart / station change).
func clear() -> void:
	game.particles.clear()
	game.rings.clear()


func tick(dt: float) -> void:
	game.impact_time = maxf(game.impact_time - dt, 0.0)
	game.spring_blocked = maxf(game.spring_blocked - dt, 0.0)
	game.shake = move_toward(game.shake, 0.0, 50.0 * dt)
	for i in range(game.particles.size() - 1, -1, -1):
		var particle: Dictionary = game.particles[i]
		particle.life -= dt
		if particle.life <= 0.0:
			game.particles.remove_at(i)
		else:
			particle.vel.y += 660.0 * dt
			particle.pos += particle.vel * dt
	for i in range(game.rings.size() - 1, -1, -1):
		game.rings[i].age += dt * 3.7
		if game.rings[i].age >= 1.0:
			game.rings.remove_at(i)


## A shattered platform: debris along its top edge, a hot burst at the contact
## point, one wide ring and a jolt.
func shatter(rect: Rect2, hue: Color, at: Vector2) -> void:
	var columns := maxi(3, int(rect.size.x / 18.0))
	for i in columns:
		var x := lerpf(rect.position.x + 6.0, rect.end.x - 6.0, float(i) / float(maxi(columns - 1, 1)))
		burst(Vector2(x, rect.position.y + 6.0), hue, 3, 340.0)
	burst(at, Color(1.0, 0.85, 0.65), 8, 240.0)
	ring(at, hue, 46.0)
	game.shake_by(5.0)
