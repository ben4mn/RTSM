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

## The ways are measured on blocks of 2 tiles, with a closed rim around the map.
const BLOCK := 2
@warning_ignore("integer_division")
const WIDTH := MapData.MAP_WIDTH / BLOCK + 2
@warning_ignore("integer_division")
const HEIGHT := MapData.MAP_HEIGHT / BLOCK + 2
const NO_WAY := -1
const DANGER := -2

## The ground around home comes first: sheep, berries, gold and trees. Then his
## own half with the Sacred Site and the shrines, which stand between the two
## halves. The rival's half waits until it is this much nearer than the rest.
## Once he is out there, what he left behind draws him back no more.
const HOME_TILES := 25.0
const LEFT_HOME_TILES := 35.0
const BETWEEN_TILES := 10.0
const RIVAL_HALF := 25.0
const AFTER_HOME := 40.0
## A tile nearer to the middle, later to the rival, is worth this much of the way.
const PULL := 0.5
## A turn right back costs as much as this share of the way more.
const TURN_BACK := 0.5
## Every dark neighbour of a cell is worth this many tiles of the way.
const DARK_NEIGHBOUR := 0.8
## A way out that leads through danger is taken last.
const THROUGH_DANGER := 40.0
## Another Scout rides there, or is about to. More than the ground around home is worth.
const TAKEN := 80.0
const TAKEN_TILES := 18.0


static func middle(cell: int) -> Vector2:
	@warning_ignore("integer_division")
	return Vector2(cell % COLUMNS, cell / COLUMNS) * CELL + Vector2.ONE * (CELL * 0.5)


static func cell_at(tile: Vector2) -> int:
	return clampi(int(tile.y / CELL), 0, ROWS - 1) * COLUMNS + clampi(int(tile.x / CELL), 0, COLUMNS - 1)


## Steps from block to block to every place he can reach without danger, NO_WAY
## or DANGER for the rest. `solid` has one byte for each tile, 1 is an obstacle.
static func ways(solid: PackedByteArray, from: Vector2, dangers: Array[Vector3]) -> PackedInt32Array:
	var steps := PackedInt32Array()
	steps.resize(WIDTH * HEIGHT)
	steps.fill(NO_WAY)
	# Open ground is 0 until a step gets there.
	for y: int in HEIGHT - 2:
		var tile: int = y * BLOCK * MapData.MAP_WIDTH
		var block: int = (y + 1) * WIDTH + 1
		for x: int in WIDTH - 2:
			if solid[tile] + solid[tile + 1] + solid[tile + MapData.MAP_WIDTH] + solid[tile + MapData.MAP_WIDTH + 1] < 4:
				steps[block] = 0
			tile += BLOCK
			block += 1
	for circle: Vector3 in ahead(from, dangers):
		var center := Vector2(circle.x, circle.y)
		var first: Vector2i = _block_place(center - Vector2.ONE * circle.z)
		var last: Vector2i = _block_place(center + Vector2.ONE * circle.z)
		for y: int in range(first.y, last.y + 1):
			for x: int in range(first.x, last.x + 1):
				if center.distance_squared_to(Vector2(x, y) * BLOCK - Vector2.ONE) < circle.z * circle.z:
					steps[y * WIDTH + x] = DANGER
	var start: Vector2i = _block_place(from)
	var frontier := PackedInt32Array([start.y * WIDTH + start.x])
	steps[frontier[0]] = 1
	var next: int = 0
	while next < frontier.size():
		var block: int = frontier[next]
		next += 1
		for offset: int in [-1, 1, -WIDTH, WIDTH, -WIDTH - 1, -WIDTH + 1, WIDTH - 1, WIDTH + 1]:
			if steps[block + offset] == 0:
				steps[block + offset] = steps[block] + 1
				frontier.append(block + offset)
	return steps


static func _block_place(tile: Vector2) -> Vector2i:
	@warning_ignore("integer_division")
	return Vector2i(clampi(int(tile.x) / BLOCK, 0, WIDTH - 3) + 1, clampi(int(tile.y) / BLOCK, 0, HEIGHT - 3) + 1)


## The block from which he looks at a cell: in it, or beside it when water or a
## wood fills it. NONE without a way there.
static func block_for(cell: int, steps: PackedInt32Array) -> int:
	@warning_ignore("integer_division")
	var block: int = (cell / COLUMNS * 2 + 2) * WIDTH + cell % COLUMNS * 2 + 2
	if steps[block] == DANGER:
		return NONE
	for offset: int in [0, -1, -WIDTH, -WIDTH - 1, 1, WIDTH, 1 - WIDTH, WIDTH - 1, WIDTH + 1, -2, -2 * WIDTH]:
		if steps[block + offset] > 0:
			return block + offset
	return NONE


static func block_middle(block: int) -> Vector2:
	@warning_ignore("integer_division")
	return Vector2(block % WIDTH, block / WIDTH) * BLOCK - Vector2.ONE


## The cell to ride to, or NONE when nothing dark is safe to reach.
##   dark      one byte for each cell, 1 is dark
##   steps     from ways()
##   from      where he is, `heading` the way he rides (ZERO: he stands)
##   others    where the other Scouts are and where they go
##   refused   cells that are no goal now
static func next_cell(dark: PackedByteArray, steps: PackedInt32Array, from: Vector2, heading: Vector2, home: Vector2, rival: Vector2,
		others: Array[Vector2] = [], refused: Dictionary = {}) -> int:
	var best: int = NONE
	var best_score: float = INF
	var at_home: bool = from.distance_to(home) < LEFT_HOME_TILES
	var on_own_half: bool = from.distance_to(home) < from.distance_to(rival) + BETWEEN_TILES
	for cell: int in dark.size():
		if dark[cell] == 0 or refused.has(cell):
			continue
		var block: int = block_for(cell, steps)
		if block == NONE:
			continue
		var place: Vector2 = middle(cell)
		var way: Vector2 = place - from
		var length: float = way.length()
		var score: float = maxf(length, float(steps[block] * BLOCK)) - DARK_NEIGHBOUR * _dark_neighbours(dark, cell)
		var from_home: float = place.distance_to(home)
		if from_home > HOME_TILES and at_home:
			score += AFTER_HOME
		if from_home > place.distance_to(rival) + BETWEEN_TILES:
			score += PULL * place.distance_to(rival) + (RIVAL_HALF if on_own_half else 0.0)
		else:
			score += PULL * place.distance_to((home + rival) * 0.5)
		if length > 0.1 and heading != Vector2.ZERO:
			score += length * TURN_BACK * 0.5 * (1.0 - way.dot(heading) / (length * heading.length()))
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
		circles.append(Vector3(circle.x, circle.y, minf(circle.z, from.distance_to(Vector2(circle.x, circle.y)))))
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
