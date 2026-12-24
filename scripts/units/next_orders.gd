class_name NextOrders
extends RefCounted
## What an army does next: the order of a pull up on the map. All who were
## given it set out together, like after a fresh tap: nobody leaves friends who
## still fight or are still on their way to him, and a shrine or the Sacred Site
## they are taking is taken first. Who stands idle goes at once.
## It waits in `UnitBase.queued_orders`:
##   {"kind": "march" or "attack", "position", "target_id", "wave"}
## `wave` is one number for everybody who was given this order.

const PLANNER := preload("res://scripts/main/group_order_planner.gd")
const MARCH := preload("res://scripts/main/attack_march_cohesion.gd")
## So long the first at a place wait for those who are on their way there.
const WAIT_SECONDS := 12.0
## So often one who waits looks whether they can go.
const LOOK_SECONDS := 0.25
## Who stands farther off is another group.
const NEAR := 10.0 * MapData.WORLD_UNITS_PER_RANGE_TILE
## A shrine that gets no further for so long is held up by the enemy: they go.
const STUCK_SECONDS := 5.0
## A second pull at the same place is the same order.
const SAME_PLACE := 48.0

## wave -> {"units": Array[WeakRef], "since": game seconds when the first was
## ready (INF: nobody is), "looked": Dictionary of unit id to game seconds}. A
## loaded match finds its waves again in the orders.
static var _waves: Dictionary[int, Dictionary] = {}
static var _newest: int = 0


## Returns how many took the order.
static func give(units: Array, place: Vector2, target: Node2D) -> int:
	_forget_done()
	_newest = maxi(_newest + 1, int(Time.get_unix_time_from_system() * 1000.0))
	var order: Dictionary = {"kind": "march" if target == null else "attack", "position": place, "wave": _newest}
	if target != null:
		order["target_id"] = target.get_instance_id()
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
		for taker: WeakRef in takers:
			var unit: UnitBase = taker.get_ref()
			if _is_first(unit, _newest):
				UnitBattleSense.drop_own_errand(unit)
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
	var number: int = unit.queued_orders[0]["wave"]
	var wave: Dictionary = _wave(unit, number)
	var id: int = unit.get_instance_id()
	if for_comers and GameManager.game_time < float(wave["looked"].get(id, -INF)) + LOOK_SECONDS:
		return false
	wave["looked"][id] = GameManager.game_time
	wave["since"] = minf(wave["since"], GameManager.game_time)
	var patient: bool = for_comers and GameManager.game_time - float(wave["since"]) < WAIT_SECONDS
	var ready: Array[UnitBase] = []
	for entry: WeakRef in wave["units"]:
		var member: UnitBase = entry.get_ref() as UnitBase
		if not _still_has(member, number):
			continue
		var near: bool = member.global_position.distance_to(unit.global_position) <= NEAR
		if near and member.current_state == UnitBase.State.IDLE and _is_first(member, number):
			ready.append(member)
		elif near and member.current_state == UnitBase.State.ATTACKING:
			return false
		elif patient and _comes_to(member, unit.global_position):
			return false
	if unit not in ready:
		# The same match was loaded again: these are the men of the time before.
		_waves.erase(number)
		return false
	if _is_taking(ready, wave):
		return false
	wave["since"] = INF
	_set_out(ready)
	return unit.current_state != UnitBase.State.IDLE


## One of them stands at a place that becomes theirs just now.
static func _is_taking(units: Array[UnitBase], wave: Dictionary) -> bool:
	for unit: UnitBase in units:
		var site: Node2D = site_in_hand(unit)
		if site == null:
			continue
		if site.capture_progress != wave.get("progress", -1.0):
			wave["progress"] = site.capture_progress
			wave["moved"] = GameManager.game_time
		if GameManager.game_time - float(wave["moved"]) < STUCK_SECONDS:
			return true
	return false


## The shrine or the Sacred Site he stands at or marches to while it is not yet
## his side's, or null.
static func site_in_hand(unit: UnitBase) -> Node2D:
	var map: Node2D = unit._get_navigation_map()
	if map == null or unit.damage <= 0.0:
		return null
	var place: Vector2 = unit.move_target if unit.current_state == UnitBase.State.MOVING else unit.global_position
	for site: Variant in map.shrines + [map.sacred_site]:
		if is_instance_valid(site) and site.global_position.distance_to(place) <= site.get_capture_radius_world() \
				and (site.owning_player != unit.player_owner or site.capture_progress < 1.0):
			return site
	return null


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
	else:
		_march(units, order["position"])
	for unit: UnitBase in units:
		unit._executing_queued_order = false


static func _march(units: Array[UnitBase], place: Vector2) -> void:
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
	MARCH.attach_group(plans)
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
	return {"units": units, "since": INF, "looked": {}}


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
	return before.has("wave") and before["kind"] == order["kind"] and before.get("target_id") == order.get("target_id") \
		and (before["position"] as Vector2).distance_to(order["position"]) < SAME_PLACE
