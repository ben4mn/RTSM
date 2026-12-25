class_name BoarHunt
extends RefCounted
## Soldiers who were sent at a boar. It is no unit, so their own attack orders
## do not know it: here they walk to it, strike it until it falls, and go back to
## where they stood, so that a tap on the carcass is not a tap on them. Another
## order or an enemy to fight, on the way there and back too, ends it. Authority only.

## So many of any kind fell one without a loss.
const PARTY := 3
const LOOK_AGAIN_SECONDS := 0.4
## The boar has gone this far from where he walks to.
const MOVED := 20.0
## He has not gone anywhere since the last one fell.
const STILL_THERE := 100.0

## {"unit": WeakRef, "boar": WeakRef, "from": where he stood, "orders": the order that sent him, -1 after
## a load, "ready": seconds to his next blow, "look": seconds to his next step}.
var _hunters: Array[Dictionary] = []
## Unit instance id -> the order that sent him, for those who walk back.
var _going_back: Dictionary[int, int] = {}
## Unit instance id -> [that order, where he stood before the first boar, where he stands
## now], for those who go on to what comes next: from a second boar they go back there too.
var _came_from: Dictionary[int, Array] = {}


static func can_hunt(unit: Variant) -> bool:
	return is_instance_valid(unit) and unit is UnitBase and not unit is Villager and unit.damage > 0.0 \
		and unit.unit_type not in [UnitData.UnitType.SCOUT, UnitData.UnitType.SIEGE] and unit.current_state not in [UnitBase.State.DEAD, UnitBase.State.GARRISONED]


## An order of the player to all of them who can.
func send(units: Array, boar: WildlifeNode) -> int:
	var sent: int = 0
	for unit: Variant in units:
		if not can_hunt(unit) or not boar.is_fighting():
			continue
		var from: Vector2 = unit.move_target if is_walking_back(unit) else unit.global_position
		var before: Array = _came_from.get(unit.get_instance_id(), [])
		_came_from.erase(unit.get_instance_id())
		if not before.is_empty() and before[0] == unit.orders_given and unit.global_position.distance_to(before[2]) <= STILL_THERE:
			from = before[1]
		# The first who stopped takes the others along.
		for entry: Dictionary in _hunters:
			if entry["unit"].get_ref() == unit and entry["orders"] == unit.orders_given and unit._executing_queued_order:
				from = entry["from"]
		unit.command_attack_move(boar.global_position)
		_join(unit, boar, unit.orders_given, from)
		sent += 1
	return sent


func _join(unit: UnitBase, boar: WildlifeNode, order: int, from: Vector2) -> void:
	_hunters = _hunters.filter(func(entry: Dictionary) -> bool: return entry["unit"].get_ref() != unit)
	_hunters.append({"unit": weakref(unit), "boar": weakref(boar), "from": from, "orders": order, "ready": 0.0, "look": 0.0})
	boar.hunters.append(weakref(unit))


func after(boar: WildlifeNode, owner: int) -> int:
	return _hunters.filter(func(entry: Dictionary) -> bool:
		var unit := entry["unit"].get_ref() as UnitBase
		return entry["boar"].get_ref() == boar and unit != null and unit.player_owner == owner).size()


## On his way to a boar or back from it, by the order of the hunt.
func is_out(unit: UnitBase) -> bool:
	return is_walking_back(unit) \
		or _hunters.any(func(entry: Dictionary) -> bool: return entry["unit"].get_ref() == unit and entry["orders"] in [-1, unit.orders_given])


## His boar is down and he only walks back to where he stood.
func is_walking_back(unit: UnitBase) -> bool:
	return unit.current_state == UnitBase.State.MOVING and _going_back.get(unit.get_instance_id(), -1) == unit.orders_given


## He need not go all the way back when something else comes next.
func end_walk_back(unit: UnitBase) -> void:
	if is_walking_back(unit):
		_came_from[unit.get_instance_id()] = [unit.orders_given, unit.move_target, unit.global_position]
		_step(unit, unit.command_stop)


## What he was told to do next waits until the boar is down.
func holds(unit: UnitBase) -> bool:
	return _hunters.any(func(entry: Dictionary) -> bool: return entry["unit"].get_ref() == unit and entry["orders"] in [-1, unit.orders_given])


func advance(delta: float) -> void:
	# The first who stops may take the others along to what comes next.
	var have_next: Array = _hunters.map(func(entry: Dictionary) -> UnitBase: return entry["unit"].get_ref() as UnitBase).filter(func(unit: UnitBase) -> bool: return unit != null and NextOrders.waits(unit))
	for entry: Dictionary in _hunters.duplicate():
		var unit := entry["unit"].get_ref() as UnitBase
		var boar := entry["boar"].get_ref() as WildlifeNode
		if unit != null and entry["orders"] < 0:
			entry["orders"] = unit.orders_given
		if boar == null or not boar.is_fighting() or not can_hunt(unit) or unit.orders_given != entry["orders"] or unit.current_state == UnitBase.State.ATTACKING:
			_hunters.erase(entry)
			if boar != null and not boar.is_fighting() and can_hunt(unit) and unit.orders_given == entry["orders"] and unit.current_state != UnitBase.State.ATTACKING:
				if NextOrders.waits(unit):
					_came_from[unit.get_instance_id()] = [unit.orders_given, entry["from"], unit.global_position]
					_step(unit, unit.command_stop)
				elif unit not in have_next:
					_going_back[unit.get_instance_id()] = unit.orders_given
					_step(unit, unit.command_attack_move.bind(entry["from"]))
			if boar != null:
				boar.hunters = boar.hunters.filter(func(one: WeakRef) -> bool: return one.get_ref() != null and one.get_ref() != unit)
			continue
		_hunt(unit, boar, entry, delta)


func _hunt(unit: UnitBase, boar: WildlifeNode, entry: Dictionary, delta: float) -> void:
	entry["ready"] = maxf(0.0, entry["ready"] - delta)
	entry["look"] = maxf(0.0, entry["look"] - delta)
	var away: float = unit.global_position.distance_to(boar.global_position)
	if away > maxf(unit.attack_range, WildlifeData.BOAR_BITE_RANGE):
		if entry["look"] <= 0.0 and (unit.current_state != UnitBase.State.MOVING or unit.move_target.distance_to(boar.global_position) > MOVED):
			entry["look"] = LOOK_AGAIN_SECONDS
			_step(unit, unit.command_attack_move.bind(boar.global_position))
		return
	if unit.current_state == UnitBase.State.MOVING:
		_step(unit, unit.command_stop)
	if entry["ready"] > 0.0:
		return
	entry["ready"] = 1.0 / maxf(0.1, unit.attack_speed)
	unit._begin_attack_windup(boar, false)
	if unit.is_ranged:
		BattleFX.stray_arrow(unit.global_position + Vector2(0, -20), boar.global_position + Vector2(0, -28), 0.0, 0.3)
	boar.last_striker_owner = unit.player_owner
	if boar.mood != WildlifeNode.Mood.ENRAGED:
		boar.enrage(unit)
	boar._take_hit(unit.damage)


## A part of the same order, not a new one of the player.
func _step(unit: UnitBase, command: Callable) -> void:
	unit._executing_queued_order = true
	command.call()
	unit._executing_queued_order = false


func capture(codec: RefCounted) -> Array:
	var rows: Array = []
	for entry: Dictionary in _hunters:
		var unit := entry["unit"].get_ref() as UnitBase
		var boar := entry["boar"].get_ref() as WildlifeNode
		if unit != null and boar != null and unit.orders_given == entry["orders"]:
			rows.append({"unit": codec.call("encode", unit), "wid": boar.wildlife_id, "from": entry["from"]})
	return rows


func restore(rows: Variant, codec: RefCounted, by_id: Dictionary) -> void:
	_hunters.clear()
	for row: Variant in rows if rows is Array else []:
		var unit: Variant = codec.call("decode", row.get("unit")) if row is Dictionary else null
		var boar: Variant = by_id.get(int(row.get("wid", -1))) if row is Dictionary else null
		if unit is UnitBase and boar is WildlifeNode:
			_join(unit, boar, -1, row.get("from", unit.global_position))
