class_name WorkFinder
extends RefCounted
## Where a person's villagers go on by themselves when their work has ended.
## Only to sources the person sees or has seen, on his own half, near one of his
## drop-offs and away from enemies he knows of. Runs where the rules run, for
## people only: the computer sends its own.

const STRATEGY := preload("res://scripts/managers/strategy_controller.gd")
const JOBS: Array[String] = ["food", "wood", "gold"]
## A new source lies at most this many tiles from a building that takes it.
const HAUL_TILES := 16.0
## With nothing left there a long way beats standing about, on his own half still.
const LONG_HAUL_TILES := 32.0
## This near to where he worked it is still the same patch, wherever that lies.
const PATCH_TILES := 6.0
## Animals only this near to home, as for a tap on Food.
const ANIMAL_TILES := WorkerMoves.ANIMAL_TILES
## No place this near to an armed enemy or to where villagers were just chased off.
const ENEMY_TILES := WorkerMoves.DANGER_TILES
const CHASED_SECONDS := 20.0
## Nobody's way there leads this near to one.
const ROUTE_TILES := 5.0
const WALK_WEIGHT := WorkerMoves.WALK_WEIGHT
## So many villagers find a place around one source.
const MOST_AT_ONE := 6
const CROWD_TILES := 1.5
const ROUTE_CHECKS := 6
const LOOK_SECONDS := 0.75

var main: Node2D
## Tile of a source -> how many others of his side work there or are on their way.
var _crowds: Dictionary[Vector2i, int] = {}
## "seat kind" -> {"at": match time, "list": places}.
var _places: Dictionary[String, Dictionary] = {}
## Per seat: {"at": match time, "list": Array[Vector3]}, tile and radius.
var _dangers: Dictionary[int, Dictionary] = {}
## Per seat: {"at": match time, "is": bool}.
var _threatened: Dictionary[int, Dictionary] = {}
## Per seat: places villagers ran from, {"tile", "until"}.
var _chased: Array[Array] = [[], []]


func _init(for_main: Node2D) -> void:
	main = for_main


# --- Going there ---

## His source is empty: on to the next one like it within `reach` tiles of where
## he worked, near ones first. False when there is none.
func go_on(worker: Villager, kind: String, from: Vector2, reach: float) -> bool:
	var map: Node2D = main.game_map
	var here: Vector2 = Vector2(map.world_to_tile(from))
	var ranked: Array[Array] = []
	_count_crowds(worker)
	for place: Dictionary in places(worker.player_owner, kind):
		var away: float = here.distance_to(place["tile"])
		if away > reach or (not place["near"] and away > PATCH_TILES):
			continue
		var node: Variant = place["node"]
		# Sheep of his own and opened animals count as nearer, as everywhere.
		if is_instance_valid(node) and node is WildlifeNode:
			away *= map._resource_discovery_distance(node, from, worker.player_owner) / maxf(1.0, from.distance_to(node.global_position))
		ranked.append([away + _crowd(place) * CROWD_TILES, place])
	return _take_first(worker, kind, ranked)


## The best place for this kind of work near home, with `far` also a long way off.
func send(worker: Villager, kind: String, far: bool = false) -> bool:
	var here: Vector2 = Vector2(main.game_map.world_to_tile(worker.global_position))
	var ranked: Array[Array] = []
	_count_crowds(worker)
	for place: Dictionary in places(worker.player_owner, kind):
		if place["near"] or far and place["own"] and place["haul"] <= LONG_HAUL_TILES and place["what"] != "animal":
			ranked.append([place["rank"] + place["haul"] + here.distance_to(place["tile"]) * WALK_WEIGHT + _crowd(place) * CROWD_TILES, place])
	return _take_first(worker, kind, ranked)


func _take_first(worker: Villager, kind: String, ranked: Array[Array]) -> bool:
	var map: Node2D = main.game_map
	ranked.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0] if a[0] != b[0] else a[1]["tile"] < b[1]["tile"])
	var checks: int = 0
	for entry: Array in ranked:
		var place: Dictionary = entry[1]
		var node: Variant = place["node"]
		if not _is_open(place, kind, worker):
			continue
		if checks >= ROUTE_CHECKS:
			break
		checks += 1
		if not _has_safe_way(worker, place):
			continue
		if node != null:
			if worker.command_gather(node):
				return true
		elif worker.command_gather_last_observed(kind, map.tile_to_world(Vector2i(place["tile"])), place["seen"], false):
			return true
	return false


func _is_open(place: Dictionary, kind: String, worker: Villager) -> bool:
	if _crowd(place) >= MOST_AT_ONE:
		return false
	var node: Variant = place["node"]
	if node == null:
		return int(place["seen"]) > 0
	return is_instance_valid(node) and not worker._unreachable_resource_ids_until.has(node.get_instance_id()) \
		and main.game_map.is_resource_target_available_to_worker(node, kind, worker.player_owner, worker)


func _has_safe_way(worker: Villager, place: Dictionary) -> bool:
	var map: Node2D = main.game_map
	var node: Variant = place["node"]
	var goal: Vector2 = map.tile_to_world(Vector2i(place["tile"]))
	var route: PackedVector2Array
	if node is BuildingBase:
		route = map.get_building_work_world_path(worker.global_position, node.global_position, node.footprint, Villager.BUILD_APPROACH_DISTANCE)
	else:
		goal = node.global_position if node != null else goal
		route = map.get_navigation_world_path(worker.global_position, goal, Villager.GATHER_APPROACH_DISTANCE)
		if not route.is_empty() and route[-1].distance_to(goal) > Villager.GATHER_APPROACH_DISTANCE:
			return false
	if route.is_empty():
		return false
	for danger: Vector3 in dangers(worker.player_owner):
		var middle := Vector2(danger.x, danger.y)
		for point: Vector2 in route:
			if Vector2(map.world_to_tile(point)).distance_to(middle) < ROUTE_TILES:
				return false
	return true


func _crowd(place: Dictionary) -> int:
	return _crowds.get(Vector2i(place["tile"]), 0)


func _count_crowds(worker: Villager) -> void:
	var map: Node2D = main.game_map
	_crowds.clear()
	for unit: Variant in main._player_units[worker.player_owner]:
		if is_instance_valid(unit) and unit is Villager and unit != worker and unit.has_active_gather_order():
			var tile: Vector2i = map.world_to_tile(unit.gather_target.global_position if is_instance_valid(unit.gather_target) else unit._gather_last_known_position)
			_crowds[tile] = _crowds.get(tile, 0) + 1


# --- What the person knows ---

## Sources of a kind away from enemies:
## {"tile": Vector2, "node": live and in sight, or null; it may be gone since,
## "what": plant, animal or farm, "seen": id of one out of
## sight, "haul": tiles to the nearest drop-off, "own": on his half of the map,
## "near": he may go there by himself, "rank": what is better first, "left": what it still gives}.
func places(seat: int, kind: String) -> Array[Dictionary]:
	return known(seat, kind).filter(func(place: Dictionary) -> bool: return not is_dangerous(seat, place["tile"]))


## The same with those beside enemies.
func known(seat: int, kind: String) -> Array[Dictionary]:
	var key: String = "%d %s" % [seat, kind]
	var last: Dictionary = _places.get(key, {})
	if last.is_empty() or GameManager.game_time < last["at"] or GameManager.game_time - last["at"] >= LOOK_SECONDS:
		last = {"at": GameManager.game_time, "list": _find_places(seat, kind)}
		_places[key] = last
	return last["list"]


## True when villagers would go on to a source of this kind by themselves once
## those near the tiles `besides` are empty, now or when enemies there have left.
func has_next(seat: int, kind: String, besides: Array[Vector2] = []) -> bool:
	return known(seat, kind).any(func(place: Dictionary) -> bool:
		return place["near"] and not besides.any(func(patch: Vector2) -> bool: return patch.distance_to(place["tile"]) <= PATCH_TILES))


func forget() -> void:
	_places.clear()
	_dangers.clear()
	_threatened.clear()


func _find_places(seat: int, kind: String) -> Array[Dictionary]:
	var map: Node2D = main.game_map
	var takers: Array[Vector2] = []
	var nodes: Array[Node2D] = []
	for entry: Variant in main._player_buildings[seat]:
		if not is_instance_valid(entry) or entry.state != BuildingBase.State.ACTIVE:
			continue
		if entry.is_drop_off_point(kind):
			takers.append(Vector2(map.world_to_tile(entry.global_position)))
		if kind == "food" and entry.provides_food:
			nodes.append(entry)
	for entry: Variant in map.resource_nodes.values():
		if is_instance_valid(entry) and entry.resource_type == kind:
			nodes.append(entry)
	if kind == "food":
		nodes.append_array(map.get_wildlife_nodes())
	var found: Array[Dictionary] = []
	for node: Node2D in nodes:
		if not map.is_resource_target_available_to_worker(node, kind, seat) or not map.is_resource_target_visible_to_player(node, seat):
			continue
		var tile := Vector2(map.world_to_tile(node.global_position))
		var haul: float = _haul(tile, takers)
		var rank: float = 0.0
		if kind == "food":
			rank = 0.0 if node is WildlifeNode else (2000.0 if node is BuildingBase else 1000.0)
		found.append({"tile": tile, "node": node, "what": "animal" if node is WildlifeNode else ("farm" if node is BuildingBase else "plant"), "seen": 0, "haul": haul, "rank": rank, "left": 0 if node is BuildingBase else int(node.remaining)})
	for place: Dictionary in _remembered(seat, kind):
		place["haul"] = _haul(place["tile"], takers)
		place["rank"] = 1000.0 if kind == "food" else 0.0
		found.append(place)
	# Without the wood for a Camp any trees will do, however long the way home.
	var any_way: bool = kind == "wood" and not ResourceManager.can_afford(seat, BuildingData.get_building_cost(BuildingData.BuildingType.RESOURCE_CAMP, seat))
	for place: Dictionary in found:
		place["own"] = is_own_half(seat, place["tile"])
		place["near"] = place["own"] and (any_way or place["haul"] <= (ANIMAL_TILES if place["what"] == "animal" else HAUL_TILES))
	return found


static func _haul(tile: Vector2, takers: Array[Vector2]) -> float:
	var least: float = INF
	for taker: Vector2 in takers:
		least = minf(least, tile.distance_to(taker))
	return least


## Seen before and out of sight now. Solo and on a guest's screen that is what
## the fog keeps; the server knows for each seat which ground it has seen.
func _remembered(seat: int, kind: String) -> Array[Dictionary]:
	var map: Node2D = main.game_map
	var found: Array[Dictionary] = []
	if not NetworkSession.server_mode:
		if seat != 0 or not is_instance_valid(map.fog_memory):
			return found
		for record: Dictionary in map.fog_memory.resources.values():
			if str(record.resource_type) == kind and int(record.remaining) > 0 and not map.is_tile_visible_to_player(record.tile, seat) and map.fog_of_war.is_explored(record.tile):
				found.append({"tile": Vector2(record.tile), "node": null, "what": "plant", "seen": _id_of(record), "left": int(record.remaining)})
		return found
	var rides: ScoutRides = ScoutRides.of(main)
	if rides == null:
		return found
	for tile: Vector2i in map.resource_nodes:
		var node: Variant = map.resource_nodes[tile]
		if is_instance_valid(node) and node.resource_type == kind and rides.has_seen(seat, tile) and not map.is_tile_visible_to_player(tile, seat):
			found.append({"tile": Vector2(tile), "node": null, "what": "plant", "seen": node.get_instance_id(), "left": int(node.total_amount)})
	return found


## After a load the fog no longer knows which source it was.
func _id_of(record: Dictionary) -> int:
	var id: int = int(record.get("source_id", 0))
	var source: Variant = main.game_map.resource_nodes.get(record.tile)
	return source.get_instance_id() if id == 0 and is_instance_valid(source) else id


## The two starts lie opposite each other, so everybody knows where the middle is.
func is_own_half(seat: int, tile: Vector2) -> bool:
	var starts: Array[Vector2i] = main.game_map.map_generator.spawn_positions
	return starts.size() < 2 or tile.distance_to(Vector2(starts[seat])) < tile.distance_to(Vector2(starts[1 - seat]))


# --- Enemies ---

func is_dangerous(seat: int, tile: Vector2) -> bool:
	return dangers(seat).any(func(danger: Vector3) -> bool: return tile.distance_to(Vector2(danger.x, danger.y)) <= danger.z) \
		or _chased[seat].any(func(spot: Dictionary) -> bool: return spot["until"] > GameManager.game_time and tile.distance_to(spot["tile"]) <= ENEMY_TILES)


## The bell rings, or raiders are near one of his Town Centers.
func is_town_threatened(seat: int) -> bool:
	var known: Dictionary = _threatened.get(seat, {})
	if known.is_empty() or GameManager.game_time < known["at"] or GameManager.game_time - known["at"] >= LOOK_SECONDS:
		known = {"at": GameManager.game_time, "is": Garrison.is_base_threatened(main, seat)}
		_threatened[seat] = known
	return known["is"]


## Somebody ran from work here: nobody else is sent there for a while.
func note_chased(seat: int, place: Vector2) -> void:
	_chased[seat] = _chased[seat].filter(func(spot: Dictionary) -> bool: return spot["until"] > GameManager.game_time)
	_chased[seat].append({"tile": Vector2(main.game_map.world_to_tile(place)), "until": GameManager.game_time + CHASED_SECONDS})
	_places.clear()


## Armed enemies in sight and enemy buildings the person knows, as circles.
func dangers(seat: int, fresh: bool = false) -> Array[Vector3]:
	var known: Dictionary = _dangers.get(seat, {})
	if not fresh and not known.is_empty() and GameManager.game_time >= known["at"] and GameManager.game_time - known["at"] < LOOK_SECONDS:
		return known["list"]
	var map: Node2D = main.game_map
	var circles: Array[Vector3] = []
	for enemy: UnitBase in map.get_visible_enemy_units_for_player(seat):
		if is_instance_valid(enemy) and is_danger(enemy):
			var tile: Vector2i = map.world_to_tile(enemy.global_position)
			circles.append(Vector3(tile.x, tile.y, ENEMY_TILES))
	if not NetworkSession.server_mode:
		if seat == 0 and is_instance_valid(map.fog_memory):
			for seen: Dictionary in map.fog_memory.buildings.values():
				circles.append(_sight_of(int(seen.type), seen.tile))
	else:
		var rides: ScoutRides = ScoutRides.of(main)
		for building: Variant in main._player_buildings[1 - seat]:
			if is_instance_valid(building) and building.state != BuildingBase.State.DESTROYED and rides != null and rides.has_seen(seat, map.world_to_tile(building.global_position)):
				circles.append(_sight_of(building.building_type, map.world_to_tile(building.global_position)))
	_dangers[seat] = {"at": GameManager.game_time, "list": circles}
	return circles


## Who fights, and is not on his way out of a fight. One nearly dead who walks
## away keeps nobody from work.
static func is_danger(enemy: UnitBase) -> bool:
	if enemy.current_state == UnitBase.State.DEAD or enemy.damage <= 0.0 or enemy is Villager and enemy.current_state != UnitBase.State.ATTACKING:
		return false
	return enemy.current_state != UnitBase.State.MOVING or enemy.attack_move or not enemy._told_to_run and enemy.hp > enemy.max_hp * UnitBase.RED_HEALTH_SHARE


static func _sight_of(type: int, tile: Vector2i) -> Vector3:
	var size: Vector2i = BuildingData.get_building_stats(type).get("footprint", Vector2i(2, 2))
	return Vector3(tile.x + size.x * 0.5, tile.y + size.y * 0.5, BuildingData.get_vision_radius(type) + 1.0)


func does_bell_ring(seat: int) -> bool:
	return main._player_buildings[seat].any(func(one: Variant) -> bool: return is_instance_valid(one) and one.building_type == BuildingData.BuildingType.TOWN_CENTER and one.bell_active)


# --- Which job needs hands ---

## Where somebody goes whose own source is gone: to what the town has least of,
## but to the trees only when there is nothing else. Little gold goes a long way,
## so it counts double.
func by_stock(seat: int) -> Array[String]:
	var jobs: Array[String] = ["food", "gold", "wood"]
	if ResourceManager.get_resource(seat, "gold") * 2 < ResourceManager.get_resource(seat, "food"):
		jobs = ["gold", "food", "wood"]
	return jobs


## The jobs, the one that lacks most villagers first. The standard split and
## what the player changed about it decide, as for a new villager.
func by_need(seat: int, worker: Villager = null) -> Array[String]:
	var counts: Dictionary = {"food": 0, "wood": 0, "gold": 0}
	var all: int = 0
	for unit: Variant in main._player_units[seat]:
		if not is_instance_valid(unit) or not unit is Villager or unit.current_state == UnitBase.State.DEAD:
			continue
		all += 1
		var job: String = STRATEGY._worker_source(unit)
		if unit != worker and counts.has(job):
			counts[job] += 1
	var weights: Dictionary = SkirmishData.get_new_worker_weights(GameManager.get_player_age(seat))
	var wanted: Dictionary = main.worker_split.wanted(seat) if main.worker_split != null else {}
	var lack: Dictionary = {}
	for job: String in JOBS:
		lack[job] = float(weights[job]) * all + int(wanted.get(job, 0)) - int(counts[job])
	var jobs: Array[String] = JOBS.duplicate()
	jobs.sort_custom(func(a: String, b: String) -> bool:
		if not is_equal_approx(lack[a], lack[b]):
			return lack[a] > lack[b]
		return ResourceManager.get_resource(seat, a) < ResourceManager.get_resource(seat, b))
	return jobs
