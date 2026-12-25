class_name RallyMode
extends RefCounted
## Where new soldiers go: "Meet" in the Train bar. One answer for all soldier
## buildings, worked out when each man is born. Villagers and Scouts never use it.
## Online the server sends them, so the buildings are told the place instead.

enum Mode { TOWN, ARMY, HERE }

const MARCH := preload("res://scripts/main/attack_march_cohesion.gd")
const SECTION := "meet"
const SAVED_NAMES: Array[String] = ["town", "army", "here"]
const SOLDIERS: Array[int] = [UnitData.UnitType.INFANTRY, UnitData.UnitType.ARCHER, UnitData.UnitType.CAVALRY, UnitData.UnitType.SIEGE]
## Soldiers in the same or a neighbouring square of this size are one group.
const GROUP_CELL := 200.0
## A group with fewer than one in so many of the largest is a party beside the
## army: it does not call the new ones to its fight.
const PARTY := 4
## So few who stand idle at a shrine guard it.
const GUARDS := 3
## The army has moved on when it stands this far from the last place given (6 tiles).
const MOVED_ON := 384.0
## A fixed place needs no new order for less than this.
const SAME_PLACE := 48.0
## A run that ends this near to a Town Center is a run home.
const HOME_REACH := 520.0
## The meeting place in town lies this many tiles from its middle, on the side of the field.
const TOWN_TILES := 6.0
const CLEAR_SEARCH := 4
const TICK_MSEC := 400
const ONLINE_MSEC := 2000

## Meet is back at the town: the army runs home (alive) or is dead.
signal army_lost(alive: bool)

var mode: Mode = Mode.TOWN
## The fixed place of HERE.
var spot: Vector2 = Vector2.ZERO

## (soldier) -> bool: a short step back is no run home.
var is_falling_back: Callable = Callable()

var _main: Node2D
## Unit instance id -> {"unit", "order": its command generation, "place", "group":
## whom he goes to, weak references, only in ARMY}: on the way to the meeting place.
var _joining: Dictionary[int, Dictionary] = {}
## Building instance id -> when its last online order went out.
var _told: Dictionary[int, int] = {}
var _next_tick: int = 0
var _had_army: bool = false
## ARMY was chosen while the army ran home: this run does not end it.
var _wanted_on_the_run: bool = false
var _flag: Flag


static func install(main: Node2D) -> void:
	var meet := RallyMode.new()
	meet._main = main
	main.rally_mode = meet
	main.ext.register_save(SECTION, meet._capture, meet._restore)


func set_mode(value: Mode, place: Vector2 = Vector2.ZERO) -> void:
	mode = value
	spot = place
	_told.clear()
	_had_army = false
	_wanted_on_the_run = value == Mode.ARMY and is_army_running_home()
	# The newest word counts: a flag of a single building gives way to it.
	if not NetworkSession.is_network_match():
		clear_flags()
	_next_tick = 0
	tick()


## Also for a save from before Meet: its flags would send new soldiers to
## places no button shows.
func clear_flags() -> void:
	for building: BuildingBase in producers():
		building.cancel_rally_orders()
		building.rally_point_is_custom = false


## A fixed place, moved to the nearest free ground the player can see.
func set_spot(world: Vector2) -> void:
	set_mode(Mode.HERE, _clear_near(world))


## Sends a newborn soldier. False when this is not its business: the
## building's own rally applies then.
func send(unit: UnitBase, producer: BuildingBase) -> bool:
	if NetworkSession.is_network_match() or unit.player_owner != 0 or unit.unit_type not in SOLDIERS \
			or producer.has_custom_rally_point() or not producer.rally_orders.is_empty():
		return false
	var place: Vector2 = place_now(unit)
	return place.is_finite() and join(unit, place)


## Where a soldier born now goes; Vector2.INF without a town or an army.
func place_now(newborn: UnitBase = null) -> Vector2:
	if mode == Mode.HERE:
		return spot
	if mode == Mode.ARMY:
		var army: Array[UnitBase] = army_group(newborn)
		if not army.is_empty():
			return middle_man(army).global_position
	return _town_place()


## The front: see `front_group`. Those still walking to it do not count, and the
## hurt who were sent home only when there is nobody else.
func army_group(leave_out: UnitBase = null) -> Array[UnitBase]:
	var soldiers: Array[UnitBase] = []
	var hurt: Array[UnitBase] = []
	for entry: Variant in _main._player_units[0]:
		if _main._is_live_owned_fighter(entry) and entry != leave_out and not _is_joining(entry):
			(hurt if entry.is_resting else soldiers).append(entry)
	var groups: Array[Array] = groups_of(soldiers if not soldiers.is_empty() else hurt)
	var others: Array[Array] = groups.filter(func(group: Array) -> bool: return not _guards_shrine(group))
	return front_group(others if not others.is_empty() else groups, _their_place())


## The group that fights. While none does, the one nearest to `enemy` of those at
## least half as large as the largest; without a place, the largest.
static func front_group(groups: Array[Array], enemy: Vector2) -> Array[UnitBase]:
	var most: int = groups.reduce(func(size: int, group: Array) -> int: return maxi(size, group.size()), 0)
	var best: Array[UnitBase] = []
	var best_score: Array = []
	for group: Array[UnitBase] in groups:
		var fights: bool = group.size() * PARTY >= most and group.any(func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.ATTACKING)
		var near: float = 0.0
		if not fights and enemy.is_finite():
			near = -middle_man(group).global_position.distance_to(enemy)
		var score: Array = [int(fights), int(group.size() * 2 >= most), near, group.size()]
		if best.is_empty() or score > best_score:
			best = group
			best_score = score
	return best


func _guards_shrine(group: Array) -> bool:
	return group.size() <= GUARDS and _main.game_map.shrines.any(func(shrine: Node2D) -> bool:
		return group.all(func(unit: UnitBase) -> bool:
			return unit.current_state == UnitBase.State.IDLE and unit.global_position.distance_to(shrine.global_position) <= shrine.get_capture_radius_world()))


## Their town: the one that was seen, else the far side of the field.
func _their_place() -> Vector2:
	for record: Dictionary in _main.game_map._ensure_fog_memory().buildings.values():
		if int(record.owner) != 0 and int(record.type) == BuildingData.BuildingType.TOWN_CENTER:
			return Vector2(record.x, record.y)
	var home: BuildingBase = _main._fall_back_home()
	return Vector2.INF if home == null else _main.game_map.tile_to_world(Vector2i(MapData.MAP_WIDTH, MapData.MAP_HEIGHT) / 2) * 2.0 - home.global_position


static func groups_of(units: Array[UnitBase]) -> Array[Array]:
	var cells: Dictionary[Vector2i, Array] = {}
	for unit: UnitBase in units:
		var cell := Vector2i((unit.global_position / GROUP_CELL).floor())
		if not cells.has(cell):
			cells[cell] = []
		cells[cell].append(unit)
	var groups: Array[Array] = []
	while not cells.is_empty():
		var group: Array[UnitBase] = []
		var open: Array[Vector2i] = [cells.keys()[0]]
		while not open.is_empty():
			var cell: Vector2i = open.pop_back()
			if not cells.has(cell):
				continue
			group.append_array(cells[cell])
			cells.erase(cell)
			for y: int in range(-1, 2):
				for x: int in range(-1, 2):
					open.append(cell + Vector2i(x, y))
		groups.append(group)
	return groups


## The soldier nearest to the middle: he stands on ground one can walk to.
static func middle_man(group: Array[UnitBase]) -> UnitBase:
	var middle := Vector2.ZERO
	for unit: UnitBase in group:
		middle += unit.global_position / float(group.size())
	var best: UnitBase = group[0]
	for unit: UnitBase in group:
		if unit.global_position.distance_squared_to(middle) < best.global_position.distance_squared_to(middle):
			best = unit
	return best


## Active soldier buildings.
func producers() -> Array[BuildingBase]:
	var found: Array[BuildingBase] = []
	for entry: Variant in _main._player_buildings[0]:
		if is_instance_valid(entry) and entry is BuildingBase and entry.state == BuildingBase.State.ACTIVE and not entry.is_queued_for_deletion() \
				and entry.trainable_units.any(func(type: int) -> bool: return type in SOLDIERS):
			found.append(entry)
	return found


## True while most of the army runs home without fighting, because you
## said so. Save hurt is not that, nor a boar hunt.
func is_army_running_home() -> bool:
	var hunt: BoarHunt = WildlifeDirector.of(_main.game_map).hunt
	var army: Array[UnitBase] = army_group()
	var running: int = 0
	for unit: UnitBase in army:
		if not unit.is_resting and unit.current_state == UnitBase.State.MOVING and not unit.attack_move and is_home(unit.move_target) \
				and not (is_falling_back.is_valid() and is_falling_back.call(unit)) and not hunt.is_out(unit):
			running += 1
	return running * 2 > army.size()


## Called about 5 times a second while the match runs.
func tick() -> void:
	var now: int = Time.get_ticks_msec()
	if now < _next_tick:
		return
	_next_tick = now + TICK_MSEC
	if mode == Mode.ARMY:
		var alive: bool = not army_group().is_empty()
		var fell: bool = _had_army and not alive
		_had_army = alive
		var running: bool = is_army_running_home()
		_wanted_on_the_run = _wanted_on_the_run and running
		if fell or running and not _wanted_on_the_run:
			mode = Mode.TOWN
			army_lost.emit(not fell)
	if NetworkSession.is_client():
		_tell_buildings(now)
	else:
		_follow_up()


## Shows the flag at a place while it is dragged, or at the fixed place.
func show_flag(place: Vector2) -> void:
	if not is_instance_valid(_flag):
		_flag = Flag.new()
		_main.game_map.add_child(_flag)
	_flag.global_position = place
	_flag.show()


func hide_flag() -> void:
	if is_instance_valid(_flag):
		_flag.hide()


## On his way to the meeting place, on which he follows it when it moves.
func join(unit: UnitBase, place: Vector2, group: Array = []) -> bool:
	if group.is_empty() and mode == Mode.ARMY:
		group = army_group(unit).map(func(man: UnitBase) -> WeakRef: return weakref(man))
	if not _main._issue_production_rally(unit, place):
		return false
	_joining[unit.get_instance_id()] = {"unit": weakref(unit), "order": unit.get_command_generation(), "place": place, "group": group}
	return true


## Where the men he was sent to are now, when they stand no farther from the
## enemy's town than `army`: he does not turn back because another group has
## become the army. Vector2.INF: he goes where the army is.
func _place_of_his_group(trip: Dictionary, army: Array[UnitBase]) -> Vector2:
	var men: Array[UnitBase] = []
	for entry: WeakRef in trip["group"]:
		var man: UnitBase = entry.get_ref() as UnitBase
		if _main._is_live_owned_fighter(man) and not man.is_resting and not _is_joining(man):
			men.append(man)
	if men.is_empty() or army.is_empty():
		return Vector2.INF
	# When they have split up, those nearest to where he was going.
	var nearest: UnitBase = null
	for group: Array[UnitBase] in groups_of(men):
		var middle: UnitBase = middle_man(group)
		if group.size() * PARTY >= army.size() and (nearest == null or middle.global_position.distance_squared_to(trip["place"]) < nearest.global_position.distance_squared_to(trip["place"])):
			nearest = middle
	var enemy: Vector2 = _their_place()
	if nearest == null or not enemy.is_finite() or nearest.global_position.distance_to(enemy) > middle_man(army).global_position.distance_to(enemy):
		return Vector2.INF
	return nearest.global_position


## Still under the order that sent him, and not there yet, or waiting at home to
## leave with others.
func _is_joining(unit: UnitBase) -> bool:
	if _main.new_soldiers != null and _main.new_soldiers.is_waiting(unit):
		return true
	var trip: Dictionary = _joining.get(unit.get_instance_id(), {})
	return not trip.is_empty() and trip["order"] == unit.get_command_generation() and unit.current_state != UnitBase.State.IDLE


## Whoever is on his way turns with the meeting place: the army moved on, fell or
## ran home. A man who arrives where the army was goes on to where it is now. But
## as long as the men he was sent to stand nearer to the enemy he goes to them.
func _follow_up() -> void:
	if _joining.is_empty():
		return
	var meeting: Vector2 = place_now()
	var army: Array[UnitBase] = []
	if mode == Mode.ARMY:
		army = army_group()
	var turned: Array[Dictionary] = []
	for id: int in _joining.keys():
		var trip: Dictionary = _joining[id]
		var unit: UnitBase = trip["unit"].get_ref() as UnitBase
		if unit == null or unit.current_state == UnitBase.State.DEAD or trip["order"] != unit.get_command_generation():
			_joining.erase(id)
			continue
		var walks: bool = unit.current_state == UnitBase.State.MOVING
		var target: Vector2 = trip["place"] if walks else unit.global_position
		if unit.current_state == UnitBase.State.IDLE:
			_joining.erase(id)
			walks = mode == Mode.ARMY
		if not walks:
			continue
		var his: Vector2 = _place_of_his_group(trip, army)
		var place: Vector2 = his if his.is_finite() else meeting
		if place.is_finite() and target.distance_to(place) > MOVED_ON:
			if join(unit, place, trip["group"] if his.is_finite() else []):
				turned.append({"unit": unit})
			else:
				_joining.erase(id)
	# They left together and turn together.
	MARCH.attach_group(turned)


func _tell_buildings(now: int) -> void:
	var place: Vector2 = place_now()
	if not place.is_finite():
		return
	var slack: float = MOVED_ON if mode == Mode.ARMY else SAME_PLACE
	for building: BuildingBase in producers():
		if building.has_custom_rally_point() and building.rally_point.distance_to(place) <= slack:
			continue
		if now - int(_told.get(building.get_instance_id(), -ONLINE_MSEC)) < ONLINE_MSEC:
			continue
		_told[building.get_instance_id()] = now
		_main._set_production_rally(building, _main.game_map.world_to_tile(_clear_near(place)), false)


func is_home(place: Vector2) -> bool:
	for entry: Variant in _main._player_buildings[0]:
		if is_instance_valid(entry) and entry is BuildingBase and entry.building_type == BuildingData.BuildingType.TOWN_CENTER \
				and entry.state == BuildingBase.State.ACTIVE and Garrison.footprint_center(entry).distance_to(place) <= HOME_REACH:
			return true
	return false


## Before the first Town Center, on the side of the open field.
func _town_place() -> Vector2:
	var home: BuildingBase = _main._fall_back_home()
	if home == null:
		return Vector2.INF
	var middle := Vector2(_main.game_map.world_to_tile(home.global_position)) + Vector2(home.footprint) * 0.5
	var field: Vector2 = Vector2(MapData.MAP_WIDTH, MapData.MAP_HEIGHT) * 0.5
	var tile := Vector2i(middle + middle.direction_to(field) * TOWN_TILES)
	return _clear_near(_main.game_map.tile_to_world(tile))


## The nearest free ground. Hidden ground is taken as it is: what blocks it
## must not show.
func _clear_near(world: Vector2) -> Vector2:
	var map: Node2D = _main.game_map
	var middle: Vector2i = map.clamp_tile_to_map(map.world_to_tile(world))
	var best: Vector2i = middle
	var nearest: float = INF
	for y: int in range(-CLEAR_SEARCH, CLEAR_SEARCH + 1):
		for x: int in range(-CLEAR_SEARCH, CLEAR_SEARCH + 1):
			var tile: Vector2i = middle + Vector2i(x, y)
			var away: float = Vector2(x, y).length_squared()
			if away >= nearest or tile != map.clamp_tile_to_map(tile):
				continue
			if not map.is_tile_visible_to_player(tile, 0):
				if tile == middle:
					return map.tile_to_world(middle)
				continue
			if map.is_tile_walkable(tile) and map.get_resource_node_at(tile) == null:
				nearest = away
				best = tile
	return map.tile_to_world(best)


func _capture(_codec: RefCounted) -> Dictionary:
	return {"mode": SAVED_NAMES[mode], "spot": [spot.x, spot.y]}


func _restore(saved: Dictionary, _codec: RefCounted) -> void:
	var place: Variant = saved.get("spot")
	mode = maxi(0, SAVED_NAMES.find(str(saved.get("mode", "")))) as Mode
	if place is Array and place.size() == 2 and place.all(func(value: Variant) -> bool: return typeof(value) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(value))):
		spot = Vector2(float(place[0]), float(place[1]))
	elif mode == Mode.HERE:
		mode = Mode.TOWN


## The meeting place in the world.
class Flag extends Node2D:
	func _init() -> void:
		name = "MeetFlag"
		z_index = 60

	func _draw() -> void:
		draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.5))
		draw_circle(Vector2.ZERO, 22.0, Color(KingdomTheme.INK, 0.35))
		draw_arc(Vector2.ZERO, 22.0, 0.0, TAU, 32, KingdomTheme.PARCHMENT, 3.0, true)
		draw_set_transform(Vector2.ZERO)
		draw_line(Vector2.ZERO, Vector2(0, -52), KingdomTheme.INK, 6.0)
		draw_line(Vector2.ZERO, Vector2(0, -52), KingdomTheme.PARCHMENT, 3.0)
		var cloth := PackedVector2Array([Vector2(1, -52), Vector2(32, -43), Vector2(1, -33)])
		draw_colored_polygon(cloth, DeckCard.MINT)
		cloth.append(cloth[0])
		draw_polyline(cloth, KingdomTheme.INK, 2.0, true)
