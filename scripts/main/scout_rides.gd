class_name ScoutRides
extends Node
## The Scouts of a person explore by themselves. Any order wins at once: sent
## into the dark a Scout goes there and explores on, sent to ground his side has
## seen he stays there. Runs on the authority only, never for a computer player.
## Where he rides is decided in ScoutRoute.

enum Mode { EXPLORE, ORDERED, STAY }

const SECTION := "scout_rides"
const START := 0
const LOOK_SECONDS := 0.25
const STAMP_SECONDS := 0.5
## At most one path search for each Scout in this time.
const SEARCH_SECONDS := 1.0
## An armed enemy this near turns him away, and no goal lies this near to one.
const CLOSE_TILES := 6.0
const ARMED_TILES := 9.0
const FLIGHT_TILES := 12.0
## He keeps away from a place where he met somebody for so long.
const SPOT_SECONDS := 30.0
## From so far he looks at a rival's town: just near enough to see its edge. A
## tower only has to miss him.
const TOWN_TILES := 12.0
const TOWER_TILES := 7.0
## A cell without a safe way there is tried again after this time.
const REFUSED_SECONDS := 30.0
const HOME_TILES := 6.0
## Home without a goal for so long, he stays there for good. Longer than the
## time a place is refused: an army that passes by does not end his rides.
const DONE_SECONDS := 40.0
const SHEEP_TILES := 24.0
## With sheep behind him he first takes along others this near.
const SAME_FLOCK_TILES := 10.0
## Sheep that do not arrive are left behind after this time.
const HERD_SECONDS := 75.0

## Off for tests that put Scouts somewhere and expect them to stand.
static var enabled: bool = true

var main: Node


class Ride:
	var unit: UnitBase
	var mode: int = Mode.EXPLORE
	## UnitBase.orders_given after the last order that is accounted for.
	var orders: int = 0
	## An order he carries out was into the dark: he explores on from there.
	var into_dark: bool = false
	var goal: int = ScoutRoute.NONE
	## Where his own leg leads. INF: none.
	var leg: Vector2 = Vector2.INF
	## The sheep or the town that leg is for. INF: he explores.
	var errand: Vector2 = Vector2.INF
	var hp: float = 0.0
	var next_search: float = 0.0
	## Cell -> how much longer the way is than it looks, and until when a cell is refused.
	var detours: Dictionary[int, float] = {}
	var detours_from: Vector2 = Vector2.INF
	var refused: Dictionary[int, float] = {}
	## Searches in a row without a safe way. In a corner behind a town he dares more.
	var stuck: int = 0
	var home_since: float = -1.0
	var herding_since: float = -1.0
	var no_herding_until: float = 0.0


## Unit id -> his ride.
var _rides: Dictionary[int, Ride] = {}
## For each seat: one byte for each tile, 1 is seen. Only for a seat whose fog is not kept here.
var _seen: Dictionary[int, PackedByteArray] = {}
var _stamps: Dictionary[int, Vector3i] = {}
## The Sacred Site and the shrines by the cell they stand in.
var _site_tiles: Dictionary[int, Vector2i] = {}
## For each seat: enemy Town Centers and towers it has seen, as circles by building id,
## and places where a Scout met somebody. The maps are mirrored, so everybody
## knows where the rival starts: START, until that ground is seen without a town.
var _towns: Array[Dictionary] = [{START: Vector3.ZERO}, {START: Vector3.ZERO}]
var _spots: Array[Array] = [[], []]
var _look: float = 0.0
var _stamp: float = 0.0
## A save from before this file: its Scouts stay as the player left them.
var _old_save: bool = false


static func install(for_main: Node) -> void:
	if not enabled:
		return
	var rides := ScoutRides.new()
	rides.name = "ScoutRides"
	rides.main = for_main
	rides.process_mode = Node.PROCESS_MODE_PAUSABLE
	rides._old_save = SoloSave.is_restoring()
	for_main.add_child(rides)
	for_main.ext.register_save(SECTION, rides._capture, func(_saved: Dictionary, _codec: RefCounted) -> void: pass, rides._finalize)


static func of(for_main: Node) -> ScoutRides:
	return for_main.get_node_or_null("ScoutRides") as ScoutRides


func mode_of(unit: UnitBase) -> int:
	var ride: Ride = _rides.get(unit.get_instance_id())
	return ride.mode if ride != null else -1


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
	for ride: Ride in _rides.values():
		if is_instance_valid(ride.unit) and ride.unit.orders_given != ride.orders:
			_take_order(ride)
	_look -= delta
	if _look <= 0.0:
		_look = LOOK_SECONDS
		look()
	if PerfProbe.on:
		PerfProbe.add(&"scout.rides", started)


## One look around for every Scout of a person.
func look() -> void:
	var seats: Array[int] = _seats()
	var alive: Dictionary[int, Ride] = {}
	for seat: int in seats:
		var scouts: Array = main._player_units[seat].filter(func(unit: Variant) -> bool:
			return is_instance_valid(unit) and unit.unit_type == UnitData.UnitType.SCOUT and unit.current_state != UnitBase.State.DEAD)
		if scouts.is_empty():
			continue
		for unit: UnitBase in scouts:
			var id: int = unit.get_instance_id()
			alive[id] = _rides[id] if _rides.has(id) else _new_ride(unit, Mode.STAY if _old_save else Mode.EXPLORE)
		_rides.merge(alive)
		_watch_towns(seat)
		var armed: Array[Vector2] = []
		for enemy: UnitBase in main.game_map.get_visible_enemy_units_for_player(seat):
			if is_instance_valid(enemy) and enemy.current_state != UnitBase.State.DEAD and enemy.damage > 0.0 and not enemy is Villager:
				armed.append(_tile(enemy.global_position))
		for unit: UnitBase in scouts:
			_step(alive[unit.get_instance_id()], armed)
	_rides = alive
	_old_save = false


# --- Orders ---

func _new_ride(unit: UnitBase, mode: int) -> Ride:
	var ride := Ride.new()
	ride.unit = unit
	ride.mode = mode
	ride.orders = unit.orders_given
	ride.hp = unit.hp
	return ride


## The last point of the order decides. Going inside a building is not an order:
## he takes up again what he did.
func _take_order(ride: Ride) -> void:
	var unit: UnitBase = ride.unit
	ride.orders = unit.orders_given
	if _is_sheltered(unit):
		return
	var point: Vector2 = unit.move_target if unit.current_state == UnitBase.State.MOVING else unit.global_position
	if not unit.queued_orders.is_empty():
		point = unit.queued_orders.back().get("position", point)
		if ride.mode == Mode.EXPLORE and unit.current_state == UnitBase.State.MOVING and unit.move_target == ride.leg:
			# A point added to a way that was his own idea replaces it.
			unit.set_state(UnitBase.State.IDLE)
			unit._advance_queued_order()
			ride.orders = unit.orders_given
	ride.mode = Mode.ORDERED
	ride.into_dark = not has_seen(unit.player_owner, main.game_map.world_to_tile(point))
	ride.goal = ScoutRoute.NONE
	ride.leg = Vector2.INF


func _is_sheltered(unit: UnitBase) -> bool:
	return unit.current_state == UnitBase.State.GARRISONED or is_instance_valid(unit._garrison_target)


# --- Riding ---

func _step(ride: Ride, armed: Array[Vector2]) -> void:
	var unit: UnitBase = ride.unit
	if _is_sheltered(unit):
		return
	if ride.mode == Mode.ORDERED and unit.current_state == UnitBase.State.IDLE and unit.queued_orders.is_empty():
		ride.mode = Mode.EXPLORE if ride.into_dark else Mode.STAY
		ride.detours.clear()
	if ride.mode != Mode.EXPLORE:
		ride.hp = unit.hp
		return
	var here: Vector2 = _tile(unit.global_position)
	var threats: Array[Vector2] = armed.filter(func(place: Vector2) -> bool: return place.distance_to(here) <= CLOSE_TILES)
	if unit.hp < ride.hp and threats.is_empty():
		threats = _who_hit(ride, here, armed)
	for threat: Vector2 in threats:
		_remember_spot(unit.player_owner, threat)
	if GameManager.game_time < ride.next_search:
		return
	ride.hp = unit.hp
	var dangers: Array[Vector3] = _dangers(unit.player_owner, armed, ride.stuck)
	if not threats.is_empty():
		_turn_away(ride, here, threats, dangers)
	elif not _herd(ride, dangers):
		_explore(ride, here, dangers)


func _who_hit(ride: Ride, here: Vector2, armed: Array[Vector2]) -> Array[Vector2]:
	var suspects: Array[Vector2] = armed.duplicate()
	for circle: Vector3 in _towns[ride.unit.player_owner].values():
		suspects.append(Vector2(circle.x, circle.y))
	suspects = suspects.filter(func(place: Vector2) -> bool: return place.distance_to(here) <= FLIGHT_TILES)
	if suspects.is_empty():
		# Somebody he cannot see. Most likely he was about to meet him.
		suspects.append(here + _heading(ride.unit) * CLOSE_TILES)
	return suspects


func _turn_away(ride: Ride, here: Vector2, threats: Array[Vector2], dangers: Array[Vector3]) -> void:
	var out: Vector2 = ScoutRoute.way_out(here, threats, dangers, FLIGHT_TILES, main.game_map.is_tile_walkable)
	if not out.is_finite():
		return
	ride.goal = ScoutRoute.NONE
	ride.herding_since = -1.0
	var route: PackedVector2Array = _search(ride, main.game_map.tile_to_world(Vector2i(out)))
	if route.size() > 1:
		_ride(ride, route)


## Brings the sheep that follow him home, or fetches stray ones near home.
func _herd(ride: Ride, dangers: Array[Vector3]) -> bool:
	var unit: UnitBase = ride.unit
	var director: WildlifeDirector = WildlifeDirector.of(main.game_map)
	var town: BuildingBase = _town_of(unit)
	if director == null or town == null or not director.walk_home[unit.player_owner] or GameManager.game_time < ride.no_herding_until:
		return false
	var home: Vector2 = town.global_position
	var place: Vector2 = home
	var stray: WildlifeNode = director.nearest_stray(unit, home, main.game_map.tile_to_world(_spawn(1 - unit.player_owner)), SHEEP_TILES)
	var has_flock: bool = director.count_followers(unit) > 0
	if stray != null and (not has_flock or WildlifeData.tile_distance(stray.global_position, unit.global_position) <= SAME_FLOCK_TILES):
		place = stray.global_position
	elif not has_flock:
		ride.herding_since = -1.0
		return false
	if ScoutRoute.in_danger(_tile(place), dangers) and place != home:
		return false
	if ride.herding_since < 0.0:
		ride.herding_since = GameManager.game_time
	elif GameManager.game_time - ride.herding_since > HERD_SECONDS:
		ride.herding_since = -1.0
		ride.no_herding_until = GameManager.game_time + HERD_SECONDS
		return false
	ride.goal = ScoutRoute.NONE
	if unit.current_state != UnitBase.State.MOVING or ride.errand.distance_to(place) > MapData.TILE_HEIGHT:
		var route: PackedVector2Array = _search(ride, place)
		if route.size() < 2:
			ride.no_herding_until = GameManager.game_time + HERD_SECONDS
			return false
		_ride(ride, route)
		ride.errand = place
	return true


func _explore(ride: Ride, here: Vector2, dangers: Array[Vector3]) -> void:
	var unit: UnitBase = ride.unit
	var seat: int = unit.player_owner
	var rides_on: bool = unit.current_state == UnitBase.State.MOVING and ride.goal != ScoutRoute.NONE
	if rides_on and _is_dark(seat, ride.goal) and _is_safe(unit.get_remaining_navigation_path(), dangers):
		return
	for cell: int in ride.refused.keys():
		if ride.refused[cell] <= GameManager.game_time:
			ride.refused.erase(cell)
	if here.distance_to(ride.detours_from) > FLIGHT_TILES:
		ride.detours.clear()
	var ways: Dictionary = ride.detours.duplicate()
	for cell: int in ride.refused:
		ways[cell] = INF
	var home: Vector2 = Vector2(_spawn(seat))
	var goal: int = ScoutRoute.next_cell(_dark(seat), here, _heading(unit), home, Vector2(_spawn(1 - seat)), dangers, _others(ride), ways)
	if goal == ScoutRoute.NONE:
		_go_home(ride, here)
		return
	var middle: Vector2 = ScoutRoute.middle(goal)
	var route: PackedVector2Array = _search(ride, _clear_of_sites(main.game_map.tile_to_world(Vector2i(middle)), unit.global_position))
	if route.size() < 2 or _tile(route[-1]).distance_to(middle) > 2.0 * ScoutRoute.CELL or not _is_safe(route, dangers):
		for cell: int in _around(goal):
			ride.refused[cell] = GameManager.game_time + REFUSED_SECONDS
		if not rides_on:
			ride.stuck += 1
		return
	var detour: float = route.size() - here.distance_to(middle)
	if rides_on and detour > 12.0 and not ride.detours.has(goal):
		# Water lies between: another place may be nearer than this one.
		ride.detours_from = here
		for cell: int in _around(goal):
			ride.detours[cell] = detour
		return
	ride.goal = goal
	ride.stuck = 0
	ride.home_since = -1.0
	_ride(ride, route)


## Nothing dark is safe to reach: he rides home and, when that does not change, stays.
func _go_home(ride: Ride, here: Vector2) -> void:
	var town: BuildingBase = _town_of(ride.unit)
	var home: Vector2 = town.global_position if town != null else main.game_map.tile_to_world(_spawn(ride.unit.player_owner))
	ride.goal = ScoutRoute.NONE
	if here.distance_to(_tile(home)) <= HOME_TILES:
		if ride.home_since < 0.0:
			ride.home_since = GameManager.game_time
		elif GameManager.game_time - ride.home_since > DONE_SECONDS:
			ride.mode = Mode.STAY
		ride.next_search = GameManager.game_time + SEARCH_SECONDS
	elif ride.unit.current_state != UnitBase.State.MOVING or ride.leg.distance_to(home) > HOME_TILES * MapData.TILE_HEIGHT:
		var route: PackedVector2Array = _search(ride, home)
		if route.size() < 2:
			ride.mode = Mode.STAY
		else:
			_ride(ride, route)
	else:
		ride.next_search = GameManager.game_time + SEARCH_SECONDS


func _search(ride: Ride, place: Vector2) -> PackedVector2Array:
	ride.next_search = GameManager.game_time + SEARCH_SECONDS
	return main.game_map.get_navigation_world_path(ride.unit.global_position, place)


## His own way. It is no order of the player.
func _ride(ride: Ride, route: PackedVector2Array) -> void:
	ride.unit.command_move_path(route)
	ride.leg = ride.unit.move_target
	ride.errand = Vector2.INF
	ride.orders = ride.unit.orders_given


func _heading(unit: UnitBase) -> Vector2:
	var way: PackedVector2Array = unit.get_remaining_navigation_path()
	if way.size() < 2:
		return Vector2.ZERO
	return (_tile(way[mini(3, way.size() - 1)]) - _tile(way[0])).normalized()


func _others(ride: Ride) -> Array[Vector2]:
	var places: Array[Vector2] = []
	for other: Ride in _rides.values():
		if other != ride and is_instance_valid(other.unit) and other.unit.player_owner == ride.unit.player_owner and other.mode == Mode.EXPLORE:
			places.append(_tile(other.unit.global_position))
			if other.goal != ScoutRoute.NONE:
				places.append(ScoutRoute.middle(other.goal))
	return places


# --- What the side knows ---

func _dark(seat: int) -> PackedByteArray:
	var dark := PackedByteArray()
	dark.resize(ScoutRoute.COLUMNS * ScoutRoute.ROWS)
	for cell: int in dark.size():
		dark[cell] = 1 if _is_dark(seat, cell) else 0
	return dark


## A cell is dark until its middle is seen, one with a shrine until that is seen.
func _is_dark(seat: int, cell: int) -> bool:
	if _site_tiles.is_empty():
		for site: Node2D in [main.game_map.sacred_site] + main.game_map.shrines:
			_site_tiles[ScoutRoute.cell_at(Vector2(site.tile_position))] = site.tile_position
	return not has_seen(seat, _site_tiles.get(cell, Vector2i(ScoutRoute.middle(cell))))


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


func _watch_towns(seat: int) -> void:
	var known: Dictionary = _towns[seat]
	if known.has(START):
		var start: Vector2i = _spawn(1 - seat)
		known[START] = Vector3(start.x + 2, start.y + 2, TOWN_TILES)
		if main.game_map.is_tile_visible_to_player(start, seat):
			known.erase(START)
	for building: Variant in main._player_buildings[1 - seat]:
		if not is_instance_valid(building) or building.tower_attack_damage <= 0:
			continue
		var id: int = building.get_instance_id()
		if building.state == BuildingBase.State.DESTROYED:
			known.erase(id)
		elif not known.has(id) and main.game_map.is_entity_visible_to_player(building, seat):
			var middle: Vector2 = _tile(building.global_position) + Vector2(building.footprint) * 0.5
			known[id] = Vector3(middle.x, middle.y, TOWN_TILES if building.building_type == BuildingData.BuildingType.TOWN_CENTER else TOWER_TILES)


func _remember_spot(seat: int, place: Vector2) -> void:
	for spot: Dictionary in _spots[seat]:
		if spot["place"].distance_to(place) < 3.0:
			spot["until"] = GameManager.game_time + SPOT_SECONDS
			return
	_spots[seat].append({"place": place, "until": GameManager.game_time + SPOT_SECONDS})


func _dangers(seat: int, armed: Array[Vector2], stuck: int) -> Array[Vector3]:
	var circles: Array[Vector3] = []
	for town: Vector3 in _towns[seat].values():
		circles.append(Vector3(town.x, town.y, maxf(TOWER_TILES, town.z - stuck)))
	for place: Vector2 in armed:
		circles.append(Vector3(place.x, place.y, ARMED_TILES))
	_spots[seat] = _spots[seat].filter(func(spot: Dictionary) -> bool: return spot["until"] > GameManager.game_time)
	for spot: Dictionary in _spots[seat]:
		circles.append(Vector3(spot["place"].x, spot["place"].y, maxf(CLOSE_TILES, ARMED_TILES - stuck)))
	return circles


func _is_safe(route: PackedVector2Array, dangers: Array[Vector3]) -> bool:
	if route.is_empty() or dangers.is_empty():
		return true
	var ahead: Array[Vector3] = ScoutRoute.ahead(_tile(route[0]), dangers)
	for point: Vector2 in route:
		if ScoutRoute.in_danger(_tile(point), ahead):
			return false
	return true


## He takes no shrine: a goal inside one moves out of it, towards him.
func _clear_of_sites(place: Vector2, from: Vector2) -> Vector2:
	for site: Node2D in [main.game_map.sacred_site] + main.game_map.shrines:
		if is_instance_valid(site):
			var reach: float = site.get_capture_radius_world() + 2.0 * MapData.TILE_WIDTH
			if place.distance_to(site.global_position) < reach:
				place = site.global_position + site.global_position.direction_to(from) * reach
	return place


# --- Small things ---

func _seats() -> Array[int]:
	return TouchEconomy.of(main)._human_seats()


func _spawn(seat: int) -> Vector2i:
	return main.game_map.map_generator.spawn_positions[seat]


func _tile(world: Vector2) -> Vector2:
	return Vector2(main.game_map.world_to_tile(world))


## The nearest Town Center of his side, null without one.
func _town_of(unit: UnitBase) -> BuildingBase:
	var nearest: BuildingBase = null
	for building: Variant in main._player_buildings[unit.player_owner]:
		if is_instance_valid(building) and building.building_type == BuildingData.BuildingType.TOWN_CENTER and building.state == BuildingBase.State.ACTIVE \
				and (nearest == null or building.global_position.distance_to(unit.global_position) < nearest.global_position.distance_to(unit.global_position)):
			nearest = building
	return nearest


static func _around(cell: int) -> Array[int]:
	var cells: Array[int] = [cell]
	for way: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		var neighbour: int = ScoutRoute.cell_at(ScoutRoute.middle(cell) + way * ScoutRoute.CELL)
		if neighbour not in cells:
			cells.append(neighbour)
	return cells


# --- Save ---

func _capture(codec: RefCounted) -> Dictionary:
	var rows: Array = []
	for ride: Ride in _rides.values():
		if is_instance_valid(ride.unit) and ride.unit.current_state != UnitBase.State.DEAD:
			rows.append({"unit": codec.encode(ride.unit), "mode": ride.mode, "into_dark": ride.into_dark})
	var towns: Array = []
	for id: int in _towns[0]:
		if id != START and is_instance_id_valid(id):
			towns.append({"building": codec.encode(instance_from_id(id)), "circle": _towns[0][id]})
	return {"rides": rows, "towns": towns}


func _finalize(saved: Dictionary, codec: RefCounted) -> void:
	for row: Variant in saved.get("rides", []):
		var unit: UnitBase = codec.decode(row.get("unit")) as UnitBase if row is Dictionary else null
		if unit == null or not row.get("mode") is int or row["mode"] not in Mode.values():
			continue
		var ride: Ride = _new_ride(unit, row["mode"])
		ride.into_dark = row.get("into_dark") == true
		_rides[unit.get_instance_id()] = ride
	for row: Variant in saved.get("towns", []):
		var building: BuildingBase = codec.decode(row.get("building")) as BuildingBase if row is Dictionary else null
		if building != null and row.get("circle") is Vector3:
			_towns[0][building.get_instance_id()] = row["circle"]
