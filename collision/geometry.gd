extends RefCounted

## Segment / rectangle maths shared by the collision layers.
##
## Pure functions with no state and no game reference, so the spring blocker can
## be tested on its own and nothing here can accidentally mutate the world.


## Where along `a`->`b` the move comes closest to the centre of `rect`. Used to
## place the "the coil is snagging" spark on the exact point that was refused.
static func closest_point_on_segment(a: Vector2, b: Vector2, rect: Rect2) -> Vector2:
	var ab := b - a
	var t := clampf((rect.get_center() - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
	return a + ab * t


## Slab test: does the segment `a`->`b` intersect the rectangle?
static func segment_rect(a: Vector2, b: Vector2, rect: Rect2) -> bool:
	var delta := b - a
	var enter := 0.0
	var exit := 1.0
	for axis in 2:
		var origin: float = a[axis]
		var direction: float = delta[axis]
		var low: float = rect.position[axis]
		var high: float = rect.end[axis]
		if absf(direction) < 0.000001:
			if origin < low or origin > high:
				return false
		else:
			var t1 := (low - origin) / direction
			var t2 := (high - origin) / direction
			if t1 > t2:
				var swap := t1
				t1 = t2
				t2 = swap
			enter = maxf(enter, t1)
			exit = minf(exit, t2)
			if enter > exit:
				return false
	return true
