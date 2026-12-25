class_name TurnBack
extends RefCounted
## Who follows does not walk alone into what the others have left. When you tell those
## who have reached the enemy to run or to fall back, those you sent there together with
## them and who are still on the way go to where these run to, and stay there.
## A march is known by one order of yours: the same people, the same goal. It is not
## saved. The same way it works online, where only this side knows who was sent together.

## This near to the goal, in tiles, he has arrived.
const THERE_TILES := 14.0
## Enemies or a building of theirs this near make it a goal one has to fight for.
const ENEMY_TILES := 10.0
## A next order for this place is the one for the goal.
const SAME_PLACE := 48.0

var _main: Node2D
var _army: ArmyOrders
## {"goal": Vector2, "men": {unit: his `orders_given` with this order}, "led": those who
## fell back, for a place where the others wait for them; else []}.
var _marches: Array[Dictionary] = []


func setup(main: Node2D, army: ArmyOrders) -> void:
	_main = main
	_army = army
	main.game_map.selection_mgr.order_given.connect(_on_order_given)


func _on_order_given(order: TapRules.Order, _target: Node2D) -> void:
	var selection: SelectionManager = _main.game_map.selection_mgr
	var men: Array = selection.selected.filter(_army.picker.is_fighter)
	match order:
		TapRules.Order.MARCH, TapRules.Order.ATTACK:
			_forget(men, true)
			_remember(selection.order_place, men)
		TapRules.Order.NEXT:
			if NetworkSession.is_client():
				_count_next(men)
			_remember(selection.order_place, men)
		TapRules.Order.RUN:
			if not selection.runners.is_empty():
				_turn(men, selection.order_place)
			_forget(men, false)
		TapRules.Order.BACK:
			# Who falls back is known when the order is through: with nobody picked too.
			_fell_back.call_deferred(selection.order_place)


func _fell_back(place: Vector2) -> void:
	if not is_instance_valid(_main):
		return
	var men: Array = _main._player_units[0].filter(func(unit: Variant) -> bool: return _army.picker.is_fighter(unit) and _army.is_falling_back(unit))
	_turn(men, place)
	_forget(men, false)


func _remember(goal: Vector2, men: Array, led: Array = []) -> void:
	if men.is_empty():
		return
	var orders: Dictionary = {}
	for unit: UnitBase in men:
		orders[unit] = unit.orders_given
	_marches.append({"goal": goal, "men": orders, "led": led})


## `men` have another order. `goes_on`: and nobody waits for them any more.
func _forget(men: Array, goes_on: bool) -> void:
	for march: Dictionary in _marches:
		for unit: Variant in march["men"].keys():
			if not is_instance_valid(unit) or unit in men:
				march["men"].erase(unit)
		if goes_on and march["led"].any(func(unit: Variant) -> bool: return unit in men):
			march["men"].clear()
	_marches = _marches.filter(func(march: Dictionary) -> bool: return not march["men"].is_empty())


## Online a next order counts like any other, though they go on with the one before.
func _count_next(men: Array) -> void:
	for march: Dictionary in _marches:
		for unit: UnitBase in men:
			if march["men"].get(unit, -1) == unit.orders_given - 1:
				march["men"][unit] = unit.orders_given


func _turn(told: Array, place: Vector2) -> void:
	if told.is_empty():
		return
	var turned: Array = []
	for march: Dictionary in _marches.duplicate():
		var goal: Vector2 = march["goal"]
		if not _is_left(march, told) or march["led"].is_empty() and not _is_enemy_at(goal):
			continue
		for unit: Variant in march["men"].keys():
			if is_instance_valid(unit) and unit not in told and unit not in turned and _is_coming(unit, march):
				turned.append(unit)
	var going: Array = []
	for unit: UnitBase in turned:
		var waits: bool = _marches.any(func(march: Dictionary) -> bool: return march["men"].has(unit) and _has_next(unit, march["goal"]))
		if waits and unit.current_state != UnitBase.State.IDLE:
			# He is busy elsewhere and only does not come after it.
			_drop_next(unit)
		else:
			going.append(unit)
	if turned.is_empty():
		return
	if not going.is_empty():
		_main._dispatch_unit_movement(going, _main.game_map.world_to_tile(place), false, true, false)
	_forget(turned, false)
	_remember(place, going, told)
	_say.call_deferred(turned.size())


## Those of the march who had reached the goal are told to leave it, all but a few. At a
## place where others wait for them: some who lead them go on.
func _is_left(march: Dictionary, told: Array) -> bool:
	if not march["led"].is_empty():
		return march["led"].any(func(unit: Variant) -> bool: return is_instance_valid(unit) and unit in told)
	var leave: int = 0
	var stay: int = 0
	for unit: Variant in march["men"]:
		if is_instance_valid(unit) and _army.picker.is_fighter(unit) and _tiles(unit, march["goal"]) <= THERE_TILES:
			if unit in told:
				leave += 1
			elif not unit.is_resting:
				stay += 1
	return leave > 0 and stay * 2 <= leave


## He still has this order and is on his way, or waits for others before he sets out.
func _is_coming(unit: UnitBase, march: Dictionary) -> bool:
	if not _army.picker.is_fighter(unit) or unit.is_resting or unit.orders_given != march["men"][unit]:
		return false
	if not march["led"].is_empty():
		return true
	return _tiles(unit, march["goal"]) > THERE_TILES and (unit.current_state != UnitBase.State.IDLE or _has_next(unit, march["goal"]))


func _is_enemy_at(goal: Vector2) -> bool:
	return _army._their_buildings().any(func(place: Vector2) -> bool: return FieldOrders.tiles_between(place, goal) <= ENEMY_TILES) \
		or _army._enemy_soldiers().any(func(enemy: UnitBase) -> bool: return _tiles(enemy, goal) <= ENEMY_TILES)


static func _has_next(unit: UnitBase, goal: Vector2) -> bool:
	return unit.queued_orders.any(func(order: Dictionary) -> bool: return order.has("position") and (order["position"] as Vector2).distance_to(goal) <= SAME_PLACE)


func _drop_next(unit: UnitBase) -> void:
	if NetworkSession.is_client():
		_main._dispatch_network_units("cancel_orders", {}, [unit])
	else:
		unit.cancel_queued_orders()


static func _tiles(unit: UnitBase, place: Vector2) -> float:
	return FieldOrders.tiles_between(unit.global_position, place)


## After what the line says about those who run, its first sentence.
func _say(men: int) -> void:
	if not is_instance_valid(_main):
		return
	var first: String = _army.deck.line_shown().get_slice(". ", 0).trim_suffix(".")
	_army.deck.say("%s%d on the way turn%s back too." % [first + ". " if first != "" else "", men, "s" if men == 1 else ""])
