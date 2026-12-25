class_name FallBack
extends RefCounted
## Where soldiers stop who fall back: a short run towards the town, around the
## enemies one knows, and away from them where the town lies behind them. Near a town
## they run right into it. And the first leg of the way home for the hurt, who stop
## nowhere.

const STEP_TILES := 10.0
## Nearer than this to a town they do not stop on the way.
const TOWN_TILES := 14.0
## The way keeps this far from every enemy, unless they stand nearer already.
const ENEMY_TILES := 4.0
## A tile is this long where the field looks shortest, in world units.
const SHORT_TILE := 22.0
## The end of a leg is looked for in steps of so many tiles at least.
const LEG_STEP := 2
## How much dearer than plain ground a tile is that lies so near to an enemy, in tiles.
## Two of them side by side cost twice as much: nobody runs through a crowd while there
## is a gap or a way around.
const SHUN: Array[Vector2] = [Vector2(1.5, 12.0), Vector2(2.5, 6.0), Vector2(ENEMY_TILES, 3.0)]
const SHUN_ARROWS := 3.0
## The way one walks by himself may cost so much more than the best one.
const DEARER := 1.15
## Enemies this near decide which way is back. Where the run ends the nearest of them
## is so much farther than he was, or it leads past them.
const THREAT_TILES := 10.0
const CLEAR_GAIN := 6.0

## The circles that were asked for last, and what each tile in them costs.
static var _shun_circles: Array[Vector3] = []
static var _shun: Dictionary[Vector2i, float] = {}


## Who stands together falls back together: men far apart each have a way.
static func groups(units: Array) -> Array[Array]:
	var left: Array[UnitBase] = []
	left.assign(units)
	var found: Array[Array] = []
	while not left.is_empty():
		var group: Array = [left.pop_back()]
		ArmyPicker.add_group(group, left)
		found.append(group)
	return found


## The circles (x, y, radius in tiles) nobody runs through: `enemies` who fight
## and those of the `buildings` you see that shoot.
static func dangers(map: Node2D, enemies: Array[UnitBase], buildings: Array) -> Array[Vector3]:
	var circles: Array[Vector3] = []
	for enemy: UnitBase in enemies:
		circles.append(_circle(map, enemy, ENEMY_TILES))
	for entry: Variant in buildings:
		if is_instance_valid(entry) and entry.state == BuildingBase.State.ACTIVE and entry.tower_attack_damage > 0 and map.is_entity_visible_to_player(entry, 0):
			circles.append(_circle(map, entry, entry.tower_attack_range / SHORT_TILE))
	return circles


static func _circle(map: Node2D, node: Node2D, tiles: float) -> Vector3:
	var at: Vector2 = map.world_to_tile_float(node.global_position)
	return Vector3(at.x, at.y, tiles)


## The tile on the way `from` a tile to `town` where they stop.
static func stop(map: Node2D, from: Vector2i, town: Vector2i, circles: Array[Vector3]) -> Vector2i:
	var way: Array[Vector2i] = map.pathfinding.get_tile_path_shunning(from, town, _shunned(circles))
	if way.is_empty():
		way = map.get_movement_path(from, town)
	var place: Vector2i = town
	var last: int = way.size() - 1
	var gone: float = 0.0
	for index: int in range(1, way.size()):
		gone += Vector2(way[index] - way[index - 1]).length()
		if gone >= STEP_TILES:
			place = way[index]
			last = index
			break
	var threats: Array[Vector2] = []
	for circle: Vector3 in circles:
		if is_equal_approx(circle.z, ENEMY_TILES) and Vector2(circle.x, circle.y).distance_to(from) <= THREAT_TILES:
			threats.append(Vector2(circle.x, circle.y))
	if threats.is_empty() or _leads_away(way.slice(0, last + 1), threats):
		return place
	var out: Vector2 = ScoutRoute.way_out(Vector2(from), threats, ScoutRoute.ahead(Vector2(from), circles), STEP_TILES, Vector2(town), map.is_tile_walkable)
	# Woods or water between make it a long way: then rather the one home.
	if not out.is_finite() or map.get_movement_path(from, Vector2i(out)).size() > STEP_TILES * 1.6 or map.get_movement_path(from, Vector2i(out)).is_empty():
		return place
	return Vector2i(out)


## On this way the nearest of `threats` never comes a tile nearer than he is, and at its
## end he is far behind.
static func _leads_away(way: Array[Vector2i], threats: Array[Vector2]) -> bool:
	if way.is_empty():
		return false
	var nearest: Callable = func(tile: Vector2i) -> float:
		return threats.reduce(func(least: float, threat: Vector2) -> float: return minf(least, threat.distance_to(tile)), INF)
	var now: float = nearest.call(way[0])
	return nearest.call(way[-1]) >= now + CLEAR_GAIN and way.all(func(tile: Vector2i) -> bool: return nearest.call(tile) >= now - 1.0)


## Where the hurt run first on their way `from` a tile to `town`: `town` itself when the
## way they walk there by themselves is about the best one, else the farthest place on
## that one which they reach by it.
static func leg(map: Node2D, from: Vector2i, town: Vector2i, circles: Array[Vector3]) -> Vector2i:
	var shun: Dictionary[Vector2i, float] = _shunned(circles)
	var way: Array[Vector2i] = map.pathfinding.get_tile_path_shunning(from, town, shun)
	if way.size() < 2:
		return town
	var costs := PackedFloat32Array([0.0])
	for index: int in range(1, way.size()):
		costs.append(costs[-1] + _step_cost(way, index, shun))
	var index: int = way.size() - 1
	while index > LEG_STEP:
		var own: Array[Vector2i] = map.get_movement_path(from, way[index])
		var cost: float = 0.0
		for step: int in range(1, own.size()):
			cost += _step_cost(own, step, shun)
		if not own.is_empty() and cost <= costs[index] * DEARER + 0.5:
			return way[index]
		@warning_ignore("integer_division")
		index -= maxi(LEG_STEP, index / 6)
	return way[mini(LEG_STEP, way.size() - 1)]


static func _step_cost(way: Array[Vector2i], index: int, shun: Dictionary[Vector2i, float]) -> float:
	return Vector2(way[index] - way[index - 1]).length() * (1.0 + shun.get(way[index], 0.0))


## What each tile near these enemies and under these arrows costs more. Several ask for
## the same circles one after the other.
static func _shunned(circles: Array[Vector3]) -> Dictionary[Vector2i, float]:
	if circles == _shun_circles:
		return _shun
	_shun_circles = circles.duplicate()
	_shun = {}
	for circle: Vector3 in circles:
		var is_enemy: bool = is_equal_approx(circle.z, ENEMY_TILES)
		for y: int in range(ceili(circle.y - circle.z), floori(circle.y + circle.z) + 1):
			for x: int in range(ceili(circle.x - circle.z), floori(circle.x + circle.z) + 1):
				var away: float = Vector2(circle.x, circle.y).distance_to(Vector2(x, y))
				if away >= circle.z:
					continue
				var more: float = SHUN_ARROWS
				if is_enemy:
					for ring: Vector2 in SHUN:
						if away < ring.x:
							more = ring.y
							break
				var tile := Vector2i(x, y)
				_shun[tile] = _shun.get(tile, 0.0) + more
	return _shun
