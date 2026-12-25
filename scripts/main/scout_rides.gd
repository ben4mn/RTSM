class_name ScoutRides
extends Node
## The Scouts of a person stand until somebody sends them. Only blows move one
## by himself: he rides a little way out of them, towards home, and stands again,
## or goes on with what he was told to do next.
## Keeps what each side has ever seen as well. Runs on the authority only, never
## for a computer player.

const SECTION := "scout_rides"
const LOOK_SECONDS := 0.25
const STAMP_SECONDS := 0.5
## Someone armed this near keeps him running.
const CLOSE_TILES := 6.0
const ARMED_TILES := 9.0
const FLIGHT_TILES := 12.0
## So long another hit comes from the one he is running from.
const RUN_SECONDS := 3.0
## The way out keeps so far from a rival's town, and from a tower.
const TOWN_TILES := 12.0
const TOWER_TILES := 7.0
## Saves from before the Scouts waited for orders: this one rode by himself.
const RODE_BY_HIMSELF := 0

var main: Node


class Watch:
	var unit: UnitBase
	var hp: float = 0.0
	## Until when he counts as running, and from where.
	var runs_until: float = 0.0
	var from: Vector2 = Vector2.INF


## Unit id -> what is remembered of him.
var _scouts: Dictionary[int, Watch] = {}
## For each seat: one byte for each tile, 1 is seen. Only for a seat whose fog is not kept here.
var _seen: Dictionary[int, PackedByteArray] = {}
var _stamps: Dictionary[int, Vector3i] = {}
var _look: float = 0.0
var _stamp: float = 0.0


static func install(for_main: Node) -> void:
	var rides := ScoutRides.new()
	rides.name = "ScoutRides"
	rides.main = for_main
	rides.process_mode = Node.PROCESS_MODE_PAUSABLE
	for_main.add_child(rides)
	for_main.ext.register_save(SECTION, func(_codec: RefCounted) -> Dictionary: return {}, func(_saved: Dictionary, _codec: RefCounted) -> void: pass, rides._finalize)


static func of(for_main: Node) -> ScoutRides:
	return for_main.get_node_or_null("ScoutRides") as ScoutRides


## True when anybody of that side has ever seen the tile.
func has_seen(seat: int, tile: Vector2i) -> bool:
	if tile.x < 0 or tile.y < 0 or tile.x >= MapData.MAP_WIDTH or tile.y >= MapData.MAP_HEIGHT:
		return true
	if _has_fog(seat):
		return main.game_map.fog_of_war.is_explored(tile)
	return _seen.has(seat) and _seen[seat][tile.y * MapData.MAP_WIDTH + tile.x] == 1


func _process(delta: float) -> void:
	if NetworkSession.is_client() or GameManager.current_state != GameManager.GameState.PLAYING:
		return
	var started: int = Time.get_ticks_usec() if PerfProbe.on else 0
	_stamp -= delta
	if _stamp <= 0.0:
		_stamp = STAMP_SECONDS
		for seat: int in _seats():
			if not _has_fog(seat):
				_stamp_sight(seat)
	_look -= delta
	if _look <= 0.0:
		_look = LOOK_SECONDS
		look()
	if PerfProbe.on:
		PerfProbe.add(&"scout.rides", started)


## One look at every Scout of a person: was he hit?
func look() -> void:
	var alive: Dictionary[int, Watch] = {}
	for seat: int in _seats():
		for unit: Variant in main._player_units[seat]:
			if not is_instance_valid(unit) or unit.unit_type != UnitData.UnitType.SCOUT or unit.current_state == UnitBase.State.DEAD:
				continue
			var id: int = unit.get_instance_id()
			alive[id] = _scouts[id] if _scouts.has(id) else _new_watch(unit)
			_step(alive[id])
	_scouts = alive


func _new_watch(unit: UnitBase) -> Watch:
	var watch := Watch.new()
	watch.unit = unit
	watch.hp = unit.hp
	return watch


# --- Out of the blows ---

func _step(watch: Watch) -> void:
	var unit: UnitBase = watch.unit
	var hit: bool = unit.hp < watch.hp
	watch.hp = unit.hp
	if unit.current_state == UnitBase.State.GARRISONED or is_instance_valid(unit._garrison_target):
		return
	var runs: bool = GameManager.game_time < watch.runs_until
	# On the run he stops only where nobody is near him.
	if not hit and not (runs and unit.current_state == UnitBase.State.IDLE):
		return
	var here: Vector2 = _tile(unit.global_position)
	var armed: Array[Vector2] = _armed(unit.player_owner)
	var threats: Array[Vector2] = armed.filter(func(place: Vector2) -> bool: return place.distance_to(here) <= CLOSE_TILES)
	var circles: Array[Vector3] = _shooters(unit.player_owner)
	if threats.is_empty() and hit:
		threats = _who_hit(watch, runs, here, armed, circles)
	if threats.is_empty():
		return
	watch.runs_until = GameManager.game_time + RUN_SECONDS
	watch.from = threats[0]
	for place: Vector2 in armed:
		circles.append(Vector3(place.x, place.y, ARMED_TILES))
	_turn_away(unit, here, threats, circles)


## Where the armed enemies are that this side sees now.
func _armed(seat: int) -> Array[Vector2]:
	var places: Array[Vector2] = []
	for enemy: UnitBase in main.game_map.get_visible_enemy_units_for_player(seat):
		if is_instance_valid(enemy) and enemy.current_state != UnitBase.State.DEAD and enemy.damage > 0.0 and not enemy is Villager:
			places.append(_tile(enemy.global_position))
	return places


## Circles round the rival's buildings that shoot, as far as their ground is known.
func _shooters(seat: int) -> Array[Vector3]:
	var circles: Array[Vector3] = []
	for building: Variant in main._player_buildings[1 - seat]:
		if is_instance_valid(building) and building.tower_attack_damage > 0 and building.state != BuildingBase.State.DESTROYED and has_seen(seat, main.game_map.world_to_tile(building.global_position)):
			var middle: Vector2 = _tile(building.global_position) + Vector2(building.footprint) * 0.5
			circles.append(Vector3(middle.x, middle.y, TOWN_TILES if building.building_type == BuildingData.BuildingType.TOWN_CENTER else TOWER_TILES))
	return circles


func _who_hit(watch: Watch, runs: bool, here: Vector2, armed: Array[Vector2], circles: Array[Vector3]) -> Array[Vector2]:
	var suspects: Array[Vector2] = armed.duplicate()
	for circle: Vector3 in circles:
		suspects.append(Vector2(circle.x, circle.y))
	if runs:
		suspects.append(watch.from)
	suspects = suspects.filter(func(place: Vector2) -> bool: return place.distance_to(here) <= FLIGHT_TILES)
	if suspects.is_empty():
		# Somebody he cannot see. Most likely he was about to meet him.
		suspects.append(here + _heading(watch.unit) * CLOSE_TILES)
	return suspects


func _turn_away(unit: UnitBase, here: Vector2, threats: Array[Vector2], circles: Array[Vector3]) -> void:
	var map: Node2D = main.game_map
	var home := Vector2(map.map_generator.spawn_positions[unit.player_owner])
	var out: Vector2 = ScoutRoute.way_out(here, threats, circles, FLIGHT_TILES, home, map.is_tile_walkable)
	if not out.is_finite():
		return
	for dangers: Array[Vector3] in [ScoutRoute.ahead(here, circles), [] as Array[Vector3]]:
		var route := PackedVector2Array()
		for step: Vector2i in map.pathfinding.get_tile_path_around(Vector2i(here), Vector2i(out), dangers):
			route.append(map.tile_to_world(step))
		if route.size() > 1:
			var next: Array[Dictionary] = unit.queued_orders.duplicate(true)
			unit.command_move_path(route)
			unit.queued_orders = next
			return


func _heading(unit: UnitBase) -> Vector2:
	var way: PackedVector2Array = unit.get_remaining_navigation_path()
	if way.size() < 2:
		return Vector2.ZERO
	return (_tile(way[mini(3, way.size() - 1)]) - _tile(way[0])).normalized()


# --- What the side knows ---

func _has_fog(seat: int) -> bool:
	return not NetworkSession.server_mode and is_instance_valid(main.game_map.fog_of_war) and main.game_map.fog_of_war.owning_player == seat


## The same circles as FogManager, drawn once for each place somebody stood.
func _stamp_sight(seat: int) -> void:
	if not _seen.has(seat):
		var fresh := PackedByteArray()
		fresh.resize(MapData.MAP_WIDTH * MapData.MAP_HEIGHT)
		_seen[seat] = fresh
	for unit: Variant in main._player_units[seat]:
		if is_instance_valid(unit) and unit.is_inside_tree() and unit.current_state != UnitBase.State.DEAD:
			_stamp_circle(seat, unit, int(round(MapData.world_to_range_tiles(unit.vision_radius))))
	for building: Variant in main._player_buildings[seat]:
		if is_instance_valid(building) and building.state != BuildingBase.State.DESTROYED:
			_stamp_circle(seat, building, BuildingData.get_vision_radius(building.building_type))


func _stamp_circle(seat: int, node: Node2D, radius: int) -> void:
	var tile: Vector2i = main.game_map.world_to_tile(node.global_position)
	var stamp := Vector3i(tile.x, tile.y, radius)
	if _stamps.get(node.get_instance_id()) == stamp:
		return
	_stamps[node.get_instance_id()] = stamp
	var seen: PackedByteArray = _seen[seat]
	for y: int in range(maxi(0, tile.y - radius), mini(MapData.MAP_HEIGHT - 1, tile.y + radius) + 1):
		var half: int = int(sqrt(float(radius * radius - (y - tile.y) * (y - tile.y))))
		for x: int in range(maxi(0, tile.x - half), mini(MapData.MAP_WIDTH - 1, tile.x + half) + 1):
			seen[y * MapData.MAP_WIDTH + x] = 1
	_seen[seat] = seen


func _seats() -> Array[int]:
	return TouchEconomy.of(main)._human_seats()


func _tile(world: Vector2) -> Vector2:
	return Vector2(main.game_map.world_to_tile(world))


# --- Save ---

## Only an older save says anything here: who rode by himself stands.
func _finalize(saved: Dictionary, codec: RefCounted) -> void:
	for row: Variant in saved.get("rides", []):
		var unit: UnitBase = codec.decode(row.get("unit")) as UnitBase if row is Dictionary else null
		if unit != null and row.get("mode") == RODE_BY_HIMSELF and unit.current_state == UnitBase.State.MOVING:
			unit.command_stop()
