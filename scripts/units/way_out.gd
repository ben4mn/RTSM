class_name WayOut
extends RefCounted
## Whoever runs leads his way around the enemies his side can see, and from the
## start around the towers and Town Centers it has seen. If they hold
## him all the same he hits back until he is free, and then runs on. One look
## per think while he is on the way; no order from outside is needed.

## Nobody runs nearer than this to an enemy, in tiles. Wider circles saved nobody
## more, and riders who went around an army struck too late.
const CLEAR_TILES: float = 2.0
const CLEAR_TILES_RANGED: float = 2.5
## A way around longer than this many tiles more is none.
const LONGEST_DETOUR: int = 30
const LOOK_SECONDS: float = 0.5
const RETRY_SECONDS: float = 1.5
## So far ahead he looks, in tiles.
const AHEAD: int = 24
## Held for so long, he turns.
const HELD_SECONDS: float = 1.5
## An enemy with a blade this near beyond his reach, in world units, has hold of
## him. Whoever turned runs on when nobody is.
const GRIP: float = 20.0
## Nobody with a blade has hold of him from farther than this.
const LOOK: float = 72.0
## Room between the way and where arrows fall, in world units: about a tile.
const ARROW_ROOM: float = 28.0
## Under arrows already the shortest way out counts most, the way there a little.
const GOAL_SHARE: float = 0.25
## So many men look for their way in one frame. The others walk on and look in
## the next ones, so that an order to a whole army costs no frame its time.
const LOOKS_PER_FRAME: int = 6

# What everybody asks in the same frame is worked out once.
static var _frame: int = -1
static var _map: int = 0
static var _asked: Dictionary[int, bool] = {}      # who wanted to look
static var _known: Dictionary[int, Array] = {}     # owner -> what shoots at him
static var _threats: Dictionary[int, Array] = {}   # owner -> (x, y, room) of the enemies he sees, in tiles
static var _rings: Dictionary[Vector3, Array] = {} # (x, y, reach) -> the tiles in it
static var _edges: Dictionary[Array, Array] = {}   # shooters -> the tiles just outside their arrows


## True while he stands and hits back.
static func step(unit: UnitBase, delta: float) -> bool:
	if unit.damage <= 0.0 or unit.unit_type == UnitData.UnitType.VILLAGER or not unit._navigation_map_typed:
		return false
	if _is_cornered(unit, delta):
		if unit.attack_cooldown <= 0.0 and unit._attack_windup_remaining < 0.0:
			var enemy: UnitBase = UnitBattleSense.enemy_in_reach(unit)
			if enemy != null:
				unit._strike(enemy)
		return true
	if (unit._way_begins or unit._simulation_elapsed_seconds >= unit._way_look_at) and _has_turn(unit):
		if unit._way_begins:
			unit._way_begins = false
			_leave_arrows(unit)
		else:
			unit._way_look_at = unit._simulation_elapsed_seconds + LOOK_SECONDS
			_go_around(unit)
	return false


## The order has just been given: his first look is for what shoots.
static func begin(unit: UnitBase) -> void:
	unit._shooters.clear()
	unit._way_begins = true


static func _has_turn(unit: UnitBase) -> bool:
	var id: int = unit.get_instance_id()
	# He asks again: the match has gone on, be it within one frame.
	_ask(unit._get_navigation_map(), _asked.has(id))
	_asked[id] = true
	return _asked.size() <= LOOKS_PER_FRAME


## Forgets what an earlier frame, or another match, has asked.
static func _ask(map: Node2D, again: bool = false) -> void:
	var frame: int = Engine.get_process_frames()
	if frame == _frame and map.get_instance_id() == _map and not again:
		return
	_frame = frame
	_map = map.get_instance_id()
	_asked.clear()
	_known.clear()
	_threats.clear()
	_rings.clear()
	_edges.clear()


static func _leave_arrows(unit: UnitBase) -> void:
	var map: Node2D = unit._get_navigation_map()
	# Whoever is sent under their arrows goes there.
	unit._shooters = known_shooters(map, unit.player_owner).filter(func(shooter: Vector3) -> bool:
		return Vector2(shooter.x, shooter.y).distance_to(unit.move_target) > shooter.z)
	if unit._shooters.is_empty():
		return
	var from: Vector2i = map.world_to_tile(unit.global_position)
	var goal: Vector2i = map.world_to_tile(unit.move_target)
	var out: Array[Vector2i] = _way_from_under(unit, map, from, goal)
	var start: Vector2i = from if out.is_empty() else out[-1]
	var closed: Array[Vector2i] = _under_arrows(map, unit._shooters, map.tile_to_world(start))
	if out.is_empty() and not _tiles_ahead(unit, map, from).any(func(tile: Vector2i) -> bool: return tile in closed):
		return
	var nobody: Array[Vector3] = []
	var rest: Array[Vector2i] = map.pathfinding.get_tile_path_around(start, goal, nobody, closed)
	if rest.is_empty():
		rest = map.pathfinding.get_tile_path(start, goal)
	if not rest.is_empty():
		_take(unit, map, out + rest.slice(0 if out.is_empty() else 1))


## What shoots at `owner`, as far as he has seen it: (x, y, reach) in the world.
static func known_shooters(map: Node2D, owner: int) -> Array[Vector3]:
	_ask(map)
	var found: Array[Vector3] = []
	if _known.has(owner):
		found.assign(_known[owner])
		return found
	for node: Node in map.get_tree().get_nodes_in_group("buildings"):
		var building := node as BuildingBase
		if building != null and building.player_owner != owner and UnitBattleSense.shoots(building) and map.is_entity_visible_to_player(building, owner):
			found.append(Vector3(building.global_position.x, building.global_position.y, building.tower_attack_range))
	if owner == 0 and not NetworkSession.server_mode and is_instance_valid(map.fog_memory):
		for record: Dictionary in map.fog_memory.buildings.values():
			var stats: Dictionary = BuildingData.get_building_stats(int(record.type))
			if int(record.owner) != 0 and int(record.state) == BuildingBase.State.ACTIVE and int(stats.get("attack_damage", 0)) > 0 \
					and not found.any(func(shooter: Vector3) -> bool: return Vector2(shooter.x, shooter.y).distance_to(Vector2(record.x, record.y)) < 1.0):
				found.append(Vector3(record.x, record.y, MapData.range_tiles_to_world(float(stats["attack_range"]))))
	_known[owner] = found.duplicate()
	return found


## The tiles nobody who starts at `from` walks on. Where he is nearer than that
## already, he comes no nearer.
static func _under_arrows(map: Node2D, shooters: Array[Vector3], from: Vector2) -> Array[Vector2i]:
	var tiles: Array[Vector2i] = []
	for shooter: Vector3 in shooters:
		var reach: float = minf(shooter.z + ARROW_ROOM, from.distance_to(Vector2(shooter.x, shooter.y)) - 1.0)
		tiles.append_array(_ring(map, Vector3(shooter.x, shooter.y, reach)))
	return tiles


static func _ring(map: Node2D, circle: Vector3) -> Array:
	_ask(map)
	if not _rings.has(circle):
		var place := Vector2(circle.x, circle.y)
		_rings[circle] = _tiles_around(map, place, circle.z).filter(func(tile: Vector2i) -> bool: return map.tile_to_world(tile).distance_to(place) < circle.z)
	return _rings[circle]


## The walkable tiles around `over` where nothing of `shooters` hits.
static func _edge(map: Node2D, shooters: Array[Vector3], over: Vector3) -> Array:
	_ask(map)
	var key: Array = [over, shooters.duplicate()]
	if not _edges.has(key):
		_edges[key] = _tiles_around(map, Vector2(over.x, over.y), over.z + 2.0 * ARROW_ROOM).filter(func(tile: Vector2i) -> bool:
			var place: Vector2 = map.tile_to_world(tile)
			return map.is_tile_walkable(tile) and shooters.all(func(shooter: Vector3) -> bool: return place.distance_to(Vector2(shooter.x, shooter.y)) >= shooter.z + ARROW_ROOM))
	return _edges[key]


static func _tiles_around(map: Node2D, place: Vector2, reach: float) -> Array[Vector2i]:
	var middle: Vector2i = map.world_to_tile(place)
	var wide: int = ceili(reach / FallBack.SHORT_TILE) + 1
	var tiles: Array[Vector2i] = []
	for y: int in range(-wide, wide + 1):
		for x: int in range(-wide, wide + 1):
			tiles.append(middle + Vector2i(x, y))
	return tiles


## From under the arrows the shortest way out, [] for whoever stands clear.
static func _way_from_under(unit: UnitBase, map: Node2D, from: Vector2i, goal: Vector2i) -> Array[Vector2i]:
	var at: Vector2 = unit.global_position
	var over: Array[Vector3] = unit._shooters.filter(func(shooter: Vector3) -> bool: return Vector2(shooter.x, shooter.y).distance_to(at) <= shooter.z)
	if over.is_empty():
		return []
	var best := Vector2i.MAX
	var least: float = INF
	for tile: Vector2i in _edge(map, unit._shooters, over[0]):
		var way: float = Vector2(tile).distance_to(from) + GOAL_SHARE * Vector2(tile).distance_to(goal)
		if way < least:
			least = way
			best = tile
	return [] if best == Vector2i.MAX else map.pathfinding.get_tile_path(from, best)


static func _is_cornered(unit: UnitBase, delta: float) -> bool:
	if not unit._live_unit_index.other_owner_near(unit.global_position, LOOK, unit.player_owner):
		unit._held_seconds = 0.0
		unit._cornered = false
		return false
	var holders: int = 0
	var near: int = 0
	var ahead: Vector2 = _heading(unit)
	for node: Node in unit.get_nearby_units(LOOK):
		var enemy := node as UnitBase
		if enemy == null or enemy.is_ranged or not Marching.is_threat(enemy, unit.player_owner):
			continue
		var way: Vector2 = enemy.global_position - unit.global_position
		if way.length() > enemy.strike_reach(unit) + GRIP:
			continue
		near += 1
		# One as fast as he is, right behind him, does not hold him.
		if enemy.attack_target == unit and (enemy.speed > unit.speed * 1.05 or way.dot(ahead) > 0.0):
			holders += 1
	if unit._cornered:
		unit._cornered = near > 0
	else:
		unit._held_seconds = unit._held_seconds + delta if holders > 0 else maxf(0.0, unit._held_seconds - delta)
		unit._cornered = unit._held_seconds >= HELD_SECONDS
	if not unit._cornered and near == 0:
		unit._held_seconds = 0.0
	return unit._cornered


static func _heading(unit: UnitBase) -> Vector2:
	if unit.path_index < unit.path.size():
		return unit.path[unit.path_index] - unit.global_position
	return unit.move_target - unit.global_position


static func _go_around(unit: UnitBase) -> void:
	var map: Node2D = unit._get_navigation_map()
	var from: Vector2i = map.world_to_tile(unit.global_position)
	var circles: Array[Vector3] = _circles(unit, map, from)
	if circles.is_empty():
		return
	var left: Array[Vector2i] = _tiles_ahead(unit, map, from, AHEAD)
	if not left.any(func(tile: Vector2i) -> bool: return _is_inside(tile, circles)):
		return
	unit._way_look_at = unit._simulation_elapsed_seconds + RETRY_SECONDS
	var route: Array[Vector2i] = map.pathfinding.get_tile_path_around(from, map.world_to_tile(unit.move_target), circles,
		_under_arrows(map, unit._shooters, unit.global_position))
	if route.size() < 2 or route.size() > maxi(left.size(), unit.path.size() - unit.path_index) + LONGEST_DETOUR:
		return
	_take(unit, map, route)


static func _tiles_ahead(unit: UnitBase, map: Node2D, from: Vector2i, most: int = 1000) -> Array[Vector2i]:
	if unit.path_index >= unit.path.size():
		return map.pathfinding.get_tile_path(from, map.world_to_tile(unit.move_target))
	var left: Array[Vector2i] = []
	for index: int in range(unit.path_index, mini(unit.path.size(), unit.path_index + most)):
		left.append(map.world_to_tile(unit.path[index]))
	return left


static func _take(unit: UnitBase, map: Node2D, route: Array[Vector2i]) -> void:
	var points := PackedVector2Array()
	for tile: Vector2i in route:
		points.append(map.tile_to_world(tile))
	unit._reset_navigation()
	unit.path = points
	unit.move_target = points[-1]


## What he keeps away from. One he is close to already he may leave, not approach.
## Those who stand where he was sent are no reason for another way.
static func _circles(unit: UnitBase, map: Node2D, from: Vector2i) -> Array[Vector3]:
	var circles: Array[Vector3] = []
	var goal: Vector2i = map.world_to_tile(unit.move_target)
	for threat: Vector3 in _known_threats(map, unit.player_owner):
		var at := Vector2(threat.x, threat.y)
		if at.distance_to(goal) >= threat.z:
			circles.append(Vector3(at.x, at.y, minf(threat.z, at.distance_to(from))))
	return circles


static func _known_threats(map: Node2D, owner: int) -> Array:
	_ask(map)
	if not _threats.has(owner):
		var found: Array = []
		for enemy: UnitBase in map.get_visible_enemy_units_for_player(owner):
			if is_instance_valid(enemy) and Marching.is_threat(enemy, owner):
				var at: Vector2i = map.world_to_tile(enemy.global_position)
				found.append(Vector3(at.x, at.y, CLEAR_TILES_RANGED if enemy.is_ranged else CLEAR_TILES))
		_threats[owner] = found
	return _threats[owner]


static func _is_inside(tile: Vector2i, circles: Array[Vector3]) -> bool:
	return circles.any(func(circle: Vector3) -> bool: return Vector2(circle.x, circle.y).distance_squared_to(tile) < circle.z * circle.z)
