class_name ScoutRoute
extends RefCounted
## Ways out of danger, as rules without a match. All places here are in tiles,
## a danger is a circle (x, y, radius).

## A way out that leads through danger is taken last.
const THROUGH_DANGER := 40.0
## Each tile nearer to home is worth this much.
const HOME_PULL := 0.4


## True when the straight way enters a circle, or leads on towards the middle of
## one he stands in already.
static func crosses_danger(from: Vector2, to: Vector2, dangers: Array[Vector3]) -> bool:
	for circle: Vector3 in ahead(from, dangers):
		var center := Vector2(circle.x, circle.y)
		if Geometry2D.get_closest_point_to_segment(center, from, to).distance_to(center) < circle.z:
			return true
	return false


## The circles as they count for a way that starts at `from`: he may leave one
## he stands in, but not go deeper.
static func ahead(from: Vector2, dangers: Array[Vector3]) -> Array[Vector3]:
	var circles: Array[Vector3] = []
	for circle: Vector3 in dangers:
		circles.append(Vector3(circle.x, circle.y, minf(circle.z, from.distance_to(Vector2(circle.x, circle.y)))))
	return circles


## The way out: of 16 directions the one that ends farthest from everybody who
## threatens him, rather towards `home`, on ground that `can_stand` (a tile ->
## bool). In a corner a shorter way is better than one through danger.
static func way_out(from: Vector2, threats: Array[Vector2], dangers: Array[Vector3], tiles: float, home: Vector2, can_stand: Callable) -> Vector2:
	var best: Vector2 = Vector2.INF
	var best_score: float = -INF
	for step: int in 48:
		@warning_ignore("integer_division")
		var place: Vector2 = from + Vector2.from_angle(TAU * step / 16.0) * tiles * [1.0, 0.65, 0.35][step / 16]
		if not can_stand.call(Vector2i(place)):
			continue
		var score: float = INF
		for threat: Vector2 in threats:
			# On the way too: no turn that leads past him.
			var nearest: float = Geometry2D.get_closest_point_to_segment(threat, from.lerp(place, 0.3), place).distance_to(threat)
			score = minf(score, place.distance_to(threat) + 2.0 * nearest)
		score -= HOME_PULL * place.distance_to(home)
		if crosses_danger(from, place, dangers):
			score -= THROUGH_DANGER
		if score > best_score:
			best_score = score
			best = place
	return best
