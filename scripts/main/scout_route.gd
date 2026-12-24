class_name ScoutRoute
extends RefCounted
## Where a Scout looks next, as rules without a match. The map is cut into cells
## of 4 tiles; a cell is dark until its middle has been seen. All places here
## are in tiles.

const CELL := 4
@warning_ignore("integer_division")
const COLUMNS := MapData.MAP_WIDTH / CELL
@warning_ignore("integer_division")
const ROWS := MapData.MAP_HEIGHT / CELL
const NONE := -1

## The ground around home comes first: sheep, berries, gold and trees. Then his
## own half with the Sacred Site and the shrines, which stand between the two
## halves. The rival's half waits until it is this much nearer than the rest.
const HOME_TILES := 25.0
const BETWEEN_TILES := 10.0
const RIVAL_HALF := 25.0
const AFTER_HOME := 1000.0
## A tile nearer to the middle, later to the rival, is worth this much of the way.
const PULL := 0.5
## A turn right back costs as much as this share of the way more.
const TURN_BACK := 0.5
## Every dark neighbour of a cell is worth this many tiles of the way.
const DARK_NEIGHBOUR := 0.8
## A way that leads through danger is taken last.
const THROUGH_DANGER := 40.0
## Another Scout rides there, or is about to.
const TAKEN := 40.0
const TAKEN_TILES := 18.0


static func middle(cell: int) -> Vector2:
	@warning_ignore("integer_division")
	return Vector2(cell % COLUMNS, cell / COLUMNS) * CELL + Vector2.ONE * (CELL * 0.5)


static func cell_at(tile: Vector2) -> int:
	return clampi(int(tile.y / CELL), 0, ROWS - 1) * COLUMNS + clampi(int(tile.x / CELL), 0, COLUMNS - 1)


## The cell to ride to, or NONE when nothing dark is safe to reach.
##   dark      one byte for each cell, 1 is dark
##   from      where he is, `heading` the way he rides (ZERO: he stands)
##   dangers   circles: x, y, radius
##   others    where the other Scouts are and where they go
##   detours   cell -> tiles the way there is longer than it looks (INF: no way)
static func next_cell(dark: PackedByteArray, from: Vector2, heading: Vector2, home: Vector2, rival: Vector2,
		dangers: Array[Vector3], others: Array[Vector2] = [], detours: Dictionary = {}) -> int:
	var best: int = NONE
	var best_score: float = INF
	for cell: int in dark.size():
		if dark[cell] == 0:
			continue
		var detour: float = detours.get(cell, 0.0)
		var place: Vector2 = middle(cell)
		if is_inf(detour) or in_danger(place, dangers):
			continue
		var way: Vector2 = place - from
		var length: float = way.length()
		var score: float = length + detour - DARK_NEIGHBOUR * _dark_neighbours(dark, cell)
		var from_home: float = place.distance_to(home)
		if from_home > place.distance_to(rival) + BETWEEN_TILES:
			score += AFTER_HOME + RIVAL_HALF + PULL * place.distance_to(rival)
		else:
			score += PULL * place.distance_to((home + rival) * 0.5) + (AFTER_HOME if from_home > HOME_TILES else 0.0)
		if length > 0.1 and heading != Vector2.ZERO:
			score += length * TURN_BACK * 0.5 * (1.0 - way.dot(heading) / (length * heading.length()))
		if crosses_danger(from, place, dangers):
			score += THROUGH_DANGER
		for other: Vector2 in others:
			if other.distance_to(place) < TAKEN_TILES:
				score += TAKEN
				break
		if score < best_score:
			best_score = score
			best = cell
	return best


static func in_danger(place: Vector2, dangers: Array[Vector3]) -> bool:
	return dangers.any(func(circle: Vector3) -> bool: return place.distance_to(Vector2(circle.x, circle.y)) < circle.z)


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
		circles.append(Vector3(circle.x, circle.y, minf(circle.z, from.distance_to(Vector2(circle.x, circle.y)) - 1.0)))
	return circles


## The way out: of 16 directions the one that ends farthest from everybody who
## threatens him, on ground that `can_stand` (a tile -> bool). In a corner a
## shorter way is better than one through danger.
static func way_out(from: Vector2, threats: Array[Vector2], dangers: Array[Vector3], tiles: float, can_stand: Callable) -> Vector2:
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
		if crosses_danger(from, place, dangers):
			score -= THROUGH_DANGER
		if score > best_score:
			best_score = score
			best = place
	return best


static func _dark_neighbours(dark: PackedByteArray, cell: int) -> int:
	var count: int = 0
	var column: int = cell % COLUMNS
	for row_offset: int in [-COLUMNS, 0, COLUMNS]:
		for column_offset: int in [-1, 0, 1]:
			var neighbour: int = cell + row_offset + column_offset
			if column + column_offset >= 0 and column + column_offset < COLUMNS and neighbour >= 0 and neighbour < dark.size():
				count += dark[neighbour]
	return count
