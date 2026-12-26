class_name TurnBack
extends RefCounted
## Who follows does not walk alone into what the others have left. When you tell those
## who have reached the enemy to run or to fall back, those you sent there together with
## them and who are still on the way go to where these run to, and stay there.
## So do a few whom you have sent after them, when nobody of these is there yet.
## A march is known by one order of yours: the same people, the same goal. It is not
## saved. The same way it works online, where only this side knows who was sent together.

## This near to the goal, in tiles, he has arrived.
const THERE_TILES := 14.0
## Others who fight this near to the goal fight for it.
const SAME_FIGHT_TILES := 8.0
## Enemies or a building of theirs this near make it a goal one has to fight for.
const ENEMY_TILES := 10.0
## A next order for this place is the one for the goal.
const SAME_PLACE := 48.0

var _main: Node2D
var _army: ArmyOrders:
	get:
		return _owner.get_ref()
## Not held: it holds this one, and neither would ever go.
var _owner: WeakRef
## {"goal": Vector2, "men": {unit: his `orders_given` with this order}, "led": those who
## fell back, for a place where the others wait for them; else []}. The oldest first.
var _marches: Array[Dictionary] = []
## Who has fallen back -> his `orders_given` then. He still runs when others are told to.
var _fell: Dictionary[UnitBase, int] = {}


func setup(main: Node2D, army: ArmyOrders) -> void:
	_main = main
	_owner = weakref(army)
	main.game_map.selection_mgr.order_given.connect(_on_order_given)


func _on_order_given(order: TapRules.Order, _target: Node2D) -> void:
	var selection: SelectionManager = _main.game_map.selection_mgr
	var men: Array = selection.selected.filter(_army.picker.is_fighter)
	match order:
		TapRules.Order.MARCH, TapRules.Order.STORM, TapRules.Order.ATTACK:
			_forget(men, true)
			_remember(selection.order_place, men)
		TapRules.Order.NEXT:
			if NetworkSession.is_client():
				_count_next(men)
			_remember(selection.order_place, men)
		TapRules.Order.RUN:
			_turn(men, func(_unit: UnitBase) -> Vector2: return selection.order_place, selection.runners.is_empty())
			_forget(men, false)
		TapRules.Order.BACK:
			# Who falls back is known when the order is through: with nobody picked too.
			_fell_back.call_deferred()


func _fell_back() -> void:
	if not is_instance_valid(_main):
		return
	var falling: Array = _main._player_units[0].filter(func(unit: Variant) -> bool: return _army.picker.is_fighter(unit) and _army.is_falling_back(unit))
	var men: Array = falling.filter(func(unit: UnitBase) -> bool: return _fell.get(unit, -1) != unit.orders_given)
	_fell.clear()
	for unit: UnitBase in falling:
		_fell[unit] = unit.orders_given
	# Each group has a place of its own.
	_turn(men, func(unit: UnitBase) -> Vector2: return _army.falls_back_to(unit))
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
		if goes_on and march["led"].any(func(unit: Variant) -> bool: return is_instance_valid(unit) and unit in men):
			march["men"].clear()
	_marches = _marches.filter(func(march: Dictionary) -> bool: return not march["men"].is_empty())


## Online a next order counts like any other, though they go on with the one before.
func _count_next(men: Array) -> void:
	for march: Dictionary in _marches:
		for unit: UnitBase in men:
			if march["men"].get(unit, -1) == unit.orders_given - 1:
				march["men"][unit] = unit.orders_given


## `place_of`: where one of those who were `told` runs to. `by_stroke`: they may run to any
## side, and only toward home is it away from the goal.
func _turn(told: Array, place_of: Callable, by_stroke: bool = false) -> void:
	var groups: Dictionary[Vector2, Array] = {}
	# Who turns back -> the goal those before him have left.
	var turned: Dictionary[UnitBase, Vector2] = {}
	for march: Dictionary in _marches:
		var first: UnitBase = _first_who_leaves(march, told)
		if first == null:
			continue
		var place: Vector2 = place_of.call(first)
		if march["led"].is_empty() and (not _is_enemy_at(march["goal"]) or by_stroke and not _is_away(place, first, march["goal"])):
			continue
		for unit: Variant in march["men"].keys():
			if is_instance_valid(unit) and unit not in told and unit not in turned and _is_coming(unit, march):
				turned[unit] = march["goal"]
				groups.get_or_add(place, []).append(unit)
	if turned.is_empty():
		return
	for place: Vector2 in groups:
		var going: Array = []
		for unit: UnitBase in groups[place]:
			if _has_next(unit, turned[unit]) and unit.current_state != UnitBase.State.IDLE:
				# He is busy elsewhere and only does not come after it.
				_drop_next(unit)
			else:
				going.append(unit)
		if not going.is_empty():
			_main._dispatch_unit_movement(going, _main.game_map.world_to_tile(place), false, true, false)
		_forget(groups[place], false)
		_remember(place, going, told.filter(func(unit: UnitBase) -> bool: return place_of.call(unit) == place))
	_say.call_deferred(turned.size())


## `place` is farther from the goal than he stands, on the side of home.
func _is_away(place: Vector2, unit: UnitBase, goal: Vector2) -> bool:
	var home: BuildingBase = _army.home_for(goal)
	return home != null and FieldOrders.tiles_between(place, goal) > _tiles(unit, goal) \
		and FieldOrders.tiles_between(place, home.global_position) < FieldOrders.tiles_between(goal, home.global_position)


## One of those of the march who had reached the goal, when all but a few of them are
## told to leave it. Is nobody of the march there yet, one of the others who are, when they
## are no fewer than those who come. At a place where others wait for them: one who leads
## them on. Or null.
func _first_who_leaves(march: Dictionary, told: Array) -> UnitBase:
	for unit: Variant in march["led"]:
		if is_instance_valid(unit) and unit in told:
			return unit
	if not march["led"].is_empty():
		return null
	var leave: Array[UnitBase] = []
	var stay: int = 0
	for unit: Variant in march["men"]:
		if is_instance_valid(unit) and _army.picker.is_fighter(unit) and _tiles(unit, march["goal"]) <= THERE_TILES:
			if unit in told:
				leave.append(unit)
			elif not unit.is_resting:
				stay += 1
	if leave.is_empty() and stay == 0:
		leave.assign(told.filter(func(unit: UnitBase) -> bool: return _tiles(unit, march["goal"]) <= SAME_FIGHT_TILES))
		if leave.size() < march["men"].size():
			return null
		stay = _main._player_units[0].filter(func(unit: Variant) -> bool:
			return _army.picker.is_fighter(unit) and unit not in told and not unit.is_resting and _tiles(unit, march["goal"]) <= THERE_TILES).size()
	return leave[0] if not leave.is_empty() and stay * 2 <= leave.size() else null


## He still has this order and is on his way, or waits for others before he sets out.
func _is_coming(unit: UnitBase, march: Dictionary) -> bool:
	if not _army.picker.is_fighter(unit) or unit.is_resting or unit.orders_given != march["men"][unit] or _has_gone_on(unit, march):
		return false
	if not march["led"].is_empty():
		return true
	return _tiles(unit, march["goal"]) > THERE_TILES and (unit.current_state != UnitBase.State.IDLE or _has_next(unit, march["goal"]))


## He is done here and on his way to what you told him to do next.
func _has_gone_on(unit: UnitBase, march: Dictionary) -> bool:
	var is_later: bool = false
	for other: Dictionary in _marches:
		if is_later and other["men"].has(unit) and not _has_next(unit, other["goal"]):
			return true
		is_later = is_later or is_same(other, march)
	return false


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
