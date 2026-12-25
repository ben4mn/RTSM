class_name NextOrders
extends RefCounted
## What an army does next: the order of a pull up on the map. Each group sets out
## by itself as soon as it is done, and the others follow when they are: those who
## still fight, and those who are taking a shrine or the Sacred Site. Who stands
## idle goes at once. Nobody goes alone while others are just arriving: four are
## a group and wait only a moment, fewer wait longer.
## It waits in `UnitBase.queued_orders`:
##   {"kind": "march", "attack" or "hunt", "position", "target_id" or for a boar "wid", "wave"}
## `wave` is one number for everybody who was given this order.

const PLANNER := preload("res://scripts/main/group_order_planner.gd")
const MARCH := preload("res://scripts/main/attack_march_cohesion.gd")
## So long the first at a place wait for those who are on their way there.
const WAIT_SECONDS := 12.0
## So many are a group. It begins an attack at once, and before a march it waits
## only this long for the others.
const GROUP := 4
const GROUP_WAIT_SECONDS := 4.0
## Beside friends who fight people a man looks this long for an enemy of his own.
const HELP_SECONDS := 2.0
## Who stands this near to one who takes a shrine is taking it with him.
const BESIDE := 4.0 * MapData.WORLD_UNITS_PER_RANGE_TILE
## So often one who waits looks whether they can go.
const LOOK_SECONDS := 0.25
## Who stands farther off is another group.
const NEAR := 10.0 * MapData.WORLD_UNITS_PER_RANGE_TILE
## A shrine that gets no further for so long is held up by the enemy: they go.
const STUCK_SECONDS := 5.0
## A second pull at the same place is the same order.
const SAME_PLACE := 48.0
## A place this near to a living boar means the boar: whoever pulls on it sends its own
## place. And so far from there they look for another when it is gone.
const ON_BOAR := 24.0
const OTHER_BOAR_TILES := 10.0
const LOOK_TILES := 4.0

## wave -> {"units": Array[WeakRef], "since": game seconds when the first was
## ready (INF: nobody is), "looked": Dictionary of unit id to game seconds, "idle":
## unit id to since when he has nothing to do}. A
## loaded match finds its waves again in the orders.
static var _waves: Dictionary[int, Dictionary] = {}
static var _newest: int = 0
## Unit id of a Scout at a shrine -> {"sites": as in a wave, "at": last look}.
static var _scouts: Dictionary[int, Dictionary] = {}


## Returns how many took the order.
static func give(units: Array, place: Vector2, target: Node2D) -> int:
	_forget_done()
	_newest = maxi(_newest + 1, int(Time.get_unix_time_from_system() * 1000.0))
	var order: Dictionary = {"kind": "march" if target == null else "attack", "position": place, "wave": _newest}
	var boar: WildlifeNode = _boar_at(units, place) if target == null else null
	if target != null:
		order["target_id"] = target.get_instance_id()
	elif boar != null:
		order["kind"] = "hunt"
		order["wid"] = boar.wildlife_id
	var takers: Array[WeakRef] = []
	var accepted: int = 0
	for unit: UnitBase in units:
		if not unit.queued_orders.is_empty() and _is_same(unit.queued_orders.back(), order):
			accepted += 1
		elif unit.queued_orders.size() < UnitBase.MAX_QUEUED_ORDERS and unit.current_state != UnitBase.State.DEAD:
			unit.queued_orders.append(order.duplicate())
			takers.append(weakref(unit))
	if not takers.is_empty():
		_waves[_newest] = _new_wave(takers)
		var wild: WildlifeDirector = WildlifeDirector.of((takers[0].get_ref() as UnitBase)._get_navigation_map())
		for taker: WeakRef in takers:
			var unit: UnitBase = taker.get_ref()
			if _is_first(unit, _newest):
				UnitBattleSense.drop_own_errand(unit)
				if wild != null:
					wild.hunt.end_walk_back(unit)
			if _is_first(unit, _newest) and unit.current_state == UnitBase.State.IDLE:
				_try(unit, false)
	return accepted + takers.size()


static func waits(unit: UnitBase) -> bool:
	return not unit.queued_orders.is_empty() and unit.queued_orders[0].has("wave")


## `unit` has nothing left to do and its next order is a wave's. True if it set
## out. False: it stands and waits for the others, and fights who comes near.
static func start(unit: UnitBase) -> bool:
	return _try(unit, true)


static func _try(unit: UnitBase, for_comers: bool) -> bool:
	var wild: WildlifeDirector = WildlifeDirector.of(unit._get_navigation_map())
	if wild != null and wild.hunt.holds(unit):
		return false
	var number: int = unit.queued_orders[0]["wave"]
	var wave: Dictionary = _wave(unit, number)
	var id: int = unit.get_instance_id()
	if for_comers and GameManager.game_time < float(wave["looked"].get(id, -INF)) + LOOK_SECONDS:
		return false
	var now: float = GameManager.game_time
	if now > float(wave["looked"].get(id, -INF)) + LOOK_SECONDS * 4.0:
		wave["idle"][id] = now
	wave["looked"][id] = now
	wave["since"] = minf(wave["since"], now)
	var ready: Array[UnitBase] = []
	var fights: bool = false
	var comes: bool = false
	for entry: WeakRef in wave["units"]:
		var member: UnitBase = entry.get_ref() as UnitBase
		if not _still_has(member, number):
			continue
		var near: bool = member.global_position.distance_to(unit.global_position) <= NEAR
		if near and member.current_state == UnitBase.State.IDLE and _is_first(member, number):
			ready.append(member)
		elif near and member.current_state == UnitBase.State.ATTACKING and is_instance_valid(member.attack_target):
			fights = true
		elif for_comers and _comes_to(member, unit.global_position):
			comes = true
	if unit not in ready:
		# The same match was loaded again: these are the men of the time before.
		_waves.erase(number)
		return false
	if fights and now - float(wave["idle"][id]) < HELP_SECONDS:
		return false
	if not _is_at_a_man(unit.queued_orders[0]):
		ready = _without_takers(ready, wave)
	if unit not in ready:
		return false
	if comes and now - float(wave["since"]) < _patience(unit, ready.size()):
		return false
	wave["since"] = INF
	_set_out(ready)
	return unit.current_state != UnitBase.State.IDLE


## How long `count` men who are ready wait for those who come after them.
static func _patience(unit: UnitBase, count: int) -> float:
	if count < GROUP:
		return WAIT_SECONDS
	return GROUP_WAIT_SECONDS if unit.queued_orders[0]["kind"] == "march" else 0.0


## Those of `units` who are not taking a place that becomes theirs just now, nor
## stand beside one who is.
static func _without_takers(units: Array[UnitBase], wave: Dictionary) -> Array[UnitBase]:
	var takers: Array[UnitBase] = []
	for unit: UnitBase in units:
		var site: Node2D = site_in_hand(unit)
		if site != null and _gets_on(site, wave):
			takers.append(unit)
	return units.filter(func(unit: UnitBase) -> bool:
		return not takers.any(func(taker: UnitBase) -> bool: return taker.global_position.distance_to(unit.global_position) <= BESIDE))


static func _gets_on(site: Node2D, wave: Dictionary) -> bool:
	var seen: Array = wave["sites"].get_or_add(site.get_instance_id(), [-1.0, 0.0])
	if site.capture_progress != seen[0]:
		seen[0] = site.capture_progress
		seen[1] = GameManager.game_time
	return GameManager.game_time - float(seen[1]) < STUCK_SECONDS


## A man runs away and is not there any more when the shrine is taken: they go at
## once.
static func _is_at_a_man(order: Dictionary) -> bool:
	return order["kind"] == "attack" and instance_from_id(int(order.get("target_id", 0))) is UnitBase


## The shrine or the Sacred Site he stands at or marches to while it is not yet
## his side's, or null. Whoever only comes through on his way to an enemy he was
## sent at takes none, nor does a soldier who runs or has run there: he was called away
## from it. And nobody does whose next order is a man.
static func site_in_hand(unit: UnitBase) -> Node2D:
	if unit.damage > 0.0 and (unit._told_to_run or unit._ran_here):
		return null
	var map: Node2D = unit._get_navigation_map()
	if map == null or unit.damage <= 0.0 and unit.unit_type != UnitData.UnitType.SCOUT \
			or unit.current_state == UnitBase.State.ATTACKING and unit._forced_attack or waits(unit) and _is_at_a_man(unit.queued_orders[0]):
		return null
	var place: Vector2 = unit.move_target if unit.current_state == UnitBase.State.MOVING else unit.global_position
	for site: Variant in map.shrines + [map.sacred_site]:
		if is_instance_valid(site) and site.global_position.distance_to(place) <= site.get_capture_radius_world() \
				and (site.owning_player != unit.player_owner or site.capture_progress < 1.0):
			return site
	return null


## A Scout alone takes a shrine as well as a soldier does, and what he was told to
## do next waits for it.
static func keeps_scout(unit: UnitBase) -> bool:
	if unit.unit_type != UnitData.UnitType.SCOUT:
		return false
	var site: Node2D = site_in_hand(unit)
	if site == null:
		return false
	var now: float = GameManager.game_time
	var watch: Dictionary = _scouts.get_or_add(unit.get_instance_id(), {"sites": {}, "at": now})
	if absf(now - float(watch["at"])) > STUCK_SECONDS:
		watch["sites"] = {}
	watch["at"] = now
	return _gets_on(site, watch)


static func _comes_to(unit: UnitBase, place: Vector2) -> bool:
	return (unit.current_state == UnitBase.State.MOVING or (unit.current_state == UnitBase.State.ATTACKING and unit.attack_move)) \
		and unit.move_target.distance_to(place) <= NEAR


static func _set_out(units: Array[UnitBase]) -> void:
	var order: Dictionary = units[0].queued_orders[0]
	var foe: Node2D = _foe_of(order, units)
	for unit: UnitBase in units:
		unit.queued_orders.pop_front()
		unit._told_to_run = false
		unit._ordered_place = Vector2.INF
		# What comes after this order stays.
		unit._executing_queued_order = true
	if foe != null:
		UnitBattleSense.send_at(units, foe)
	elif order["kind"] == "hunt":
		_hunt(units, order)
	else:
		march(units, order["position"])
	for unit: UnitBase in units:
		unit._executing_queued_order = false


## The boar of the order, else the nearest one close by that they see, here or where that
## one was. Without any they stand. Siege, which hunts nothing, goes along.
static func _hunt(units: Array[UnitBase], order: Dictionary) -> void:
	var map: Node2D = units[0]._get_navigation_map()
	var wild: WildlifeDirector = WildlifeDirector.of(map)
	if wild == null:
		return
	var boar: WildlifeNode = null
	for node: WildlifeNode in wild.get_nodes(WildlifeData.BOAR):
		if not node.is_fighting():
			continue
		if node.wildlife_id == int(order["wid"]):
			boar = node
			break
		if WildlifeData.tile_distance(node.global_position, order["position"]) <= OTHER_BOAR_TILES and map.is_resource_target_visible_to_player(node, units[0].player_owner) \
				and (boar == null or node.global_position.distance_to(order["position"]) < boar.global_position.distance_to(order["position"])):
			boar = node
	if boar == null:
		if not order.has("looked") and units.any(func(unit: UnitBase) -> bool: return WildlifeData.tile_distance(unit.global_position, order["position"]) > LOOK_TILES):
			order["looked"] = true
			for unit: UnitBase in units:
				unit.queued_orders.push_front(order.duplicate())
			march(units, order["position"])
		return
	wild.hunt.send(units, boar)
	var others: Array[UnitBase] = units.filter(func(unit: UnitBase) -> bool: return not BoarHunt.can_hunt(unit))
	if not others.is_empty():
		march(others, boar.global_position)


## The living boar they see right at `place`, if one of `units` can hunt it.
static func _boar_at(units: Array, place: Vector2) -> WildlifeNode:
	if not units.any(BoarHunt.can_hunt):
		return null
	var map: Node2D = units[0]._get_navigation_map()
	var wild: WildlifeDirector = WildlifeDirector.of(map)
	if wild == null:
		return null
	for node: WildlifeNode in wild.get_nodes(WildlifeData.BOAR):
		if node.is_fighting() and node.global_position.distance_to(place) <= ON_BOAR and map.is_resource_target_visible_to_player(node, units[0].player_owner):
			return node
	return null


## One order of a person to a place: they arrive together.
static func march(units: Array[UnitBase], place: Vector2) -> void:
	var map: Node2D = units[0]._get_navigation_map()
	if map == null:
		for unit: UnitBase in units:
			unit.command_attack_move(place)
		return
	var owner: int = units[0].player_owner
	var friends: Array = units[0].get_tree().get_nodes_in_group("units").filter(func(node: Node) -> bool: return node is UnitBase and node.player_owner == owner)
	var plans: Array[Dictionary] = PLANNER.plan(map, units, map.world_to_tile(place), friends, owner)
	for plan: Dictionary in plans:
		if plan["path"].size() > 1:
			plan["unit"].command_attack_move_path(plan["path"])
		else:
			plan["unit"].command_attack_move(plan["destination"])
	MARCH.attach_group(plans, true)
	UnitBattleSense.aim(units, map.world_to_tile(place))


## The enemy of an attack order while he can be attacked. Else they march to
## where he stood and fight what is there.
static func _foe_of(order: Dictionary, units: Array[UnitBase]) -> Node2D:
	var foe: Object = instance_from_id(int(order.get("target_id", 0))) if order["kind"] == "attack" else null
	if not is_instance_valid(foe) or not (foe is UnitBase or foe is BuildingBase) or foe.player_owner == units[0].player_owner:
		return null
	var open: bool = units.any(func(unit: UnitBase) -> bool: return unit._is_valid_target(foe) if foe is UnitBase else unit._is_valid_building_target(foe))
	return foe as Node2D if open else null


static func _wave(unit: UnitBase, number: int) -> Dictionary:
	if not _waves.has(number):
		var members: Array[WeakRef] = []
		for node: Node in unit.get_tree().get_nodes_in_group("units"):
			if node is UnitBase and node.player_owner == unit.player_owner and _still_has(node, number):
				members.append(weakref(node))
		_waves[number] = _new_wave(members)
	return _waves[number]


static func _new_wave(units: Array[WeakRef]) -> Dictionary:
	return {"units": units, "since": INF, "looked": {}, "idle": {}, "sites": {}}


static func _forget_done() -> void:
	for number: int in _waves.keys():
		if not _waves[number]["units"].any(func(entry: WeakRef) -> bool: return _still_has(entry.get_ref() as UnitBase, number)):
			_waves.erase(number)


static func _still_has(unit: UnitBase, number: int) -> bool:
	return is_instance_valid(unit) and unit.is_inside_tree() and unit.current_state != UnitBase.State.DEAD \
		and unit.queued_orders.any(func(order: Dictionary) -> bool: return order.get("wave") == number)


static func _is_first(unit: UnitBase, number: int) -> bool:
	return waits(unit) and unit.queued_orders[0]["wave"] == number


static func _is_same(before: Dictionary, order: Dictionary) -> bool:
	if order["kind"] == "hunt":
		return before.get("wid", -1) == order["wid"]
	return before.has("wave") and before["kind"] == order["kind"] and before.get("target_id") == order.get("target_id") \
		and (before["position"] as Vector2).distance_to(order["position"]) < SAME_PLACE
