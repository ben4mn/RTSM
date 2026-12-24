extends "res://tools/deck_fixture.gd"
## Scouts explore. They are paid like everybody else, walk where the finger
## says, never fight, and no soldier button ever takes one along.

const T := UnitData.UnitType

var _selection: SelectionManager
var _spot: Vector2


func _init() -> void:
	speed = 1.0


func run_cases() -> void:
	case_name = "deck_scouts"
	_selection = map.selection_mgr
	for unit: UnitBase in main._player_units[0].duplicate():
		if unit.unit_type == T.SCOUT:
			remove([unit])
	await _test_paid()
	await look_at_place(tc.global_position)
	_spot = open_ground()
	await _test_walk()
	await _test_no_fight()
	await _test_army_leaves_them()
	await _test_next_one()


## He fell: the news about it brings the next one.
func _test_next_one() -> void:
	give(1000)
	GameManager.players[0]["population_cap"] = 60
	var queue := tc.get_production_queue() as ProductionQueue
	queue.queue.clear()
	var scout: UnitBase = place(T.SCOUT, 0, tc.global_position + Vector2(60, 110))
	var food: int = ResourceManager.get_resource(0, "food")
	scout.take_damage(9999.0)
	expect(await step_until(func() -> bool: return notices().any(func(text: String) -> bool: return text.begins_with("Your Scout fell")), 10.0), "nobody says that he fell: %s" % [notices()])
	await wait(0.4)
	tap(&"news:first")
	expect(queue.queue == [T.SCOUT] and ResourceManager.get_resource(0, "food") == food - UnitData.get_unit_cost(T.SCOUT)["food"], "a tap on the news trains %s" % [queue.queue])


## One tap, one Scout, one price. Without room nobody is paid for.
func _test_paid() -> void:
	give(1000)
	GameManager.players[0]["population_cap"] = 50
	_selection.select_single(tc)
	main.deck_orders.refresh()
	await wait(0.25)
	var makes: Array = deck.snapshot["building"]["makes"]
	var index: int = makes.find_custom(func(offer: Dictionary) -> bool: return offer["type"] == T.SCOUT)
	expect(index >= 0, "the Town Center offers no Scout")
	if index < 0:
		return
	var id: StringName = BuildingOrders.MAKES[index]
	var price: int = UnitData.get_unit_cost(T.SCOUT)["food"]
	var food: int = ResourceManager.get_resource(0, "food")
	for taps: int in [1, 2]:
		tap(id)
		expect(ResourceManager.get_resource(0, "food") == food - taps * price, "%d taps cost %d food, a Scout is %d" % [taps, food - ResourceManager.get_resource(0, "food"), price])
	var queue := tc.get_production_queue() as ProductionQueue
	expect(queue.queue.size() == 2, "two taps queued %d" % queue.queue.size())
	GameManager.players[0]["population_cap"] = GameManager.get_committed_population(0)
	main.deck_orders.refresh()
	tap(id)
	expect(ResourceManager.get_resource(0, "food") == food - 2 * price and queue.queue.size() == 2, "a Scout without room was paid for")
	expect(line() != "", "a Scout without room is refused without a word")
	_selection.deselect_all()


func _test_walk() -> void:
	var scout: UnitBase = place(T.SCOUT, 0, tc.global_position + Vector2(60, 110))
	var enemy: UnitBase = place(T.INFANTRY, 1, world_of(_spot))
	enemy.set_process(false)
	_selection.select_single(scout)
	for turn: int in 2:
		_selection.select_single(scout)
		tap_at(screen_of(enemy.get_visual_position()))
		expect(scout.current_state == UnitBase.State.MOVING and not scout.attack_move and scout.attack_target == null, "tap %d on an enemy does not simply send the Scout there" % turn)
	expect(_selection.selected.is_empty(), "the Scout is still picked after his order")
	expect(not card(&"army:infantry").is_visible_in_tree() and not card(&"army:hurt").is_visible_in_tree(), "a Scout alone brings up the soldiers' pad")
	remove([scout, enemy])


## An attack ordered by key or drag is refused in words, and he goes on.
func _test_no_fight() -> void:
	var scout: UnitBase = place(T.SCOUT, 0, tc.global_position + Vector2(60, 110))
	var soldier: UnitBase = place(T.INFANTRY, 0, tc.global_position + Vector2(90, 110))
	var enemy: UnitBase = place(T.INFANTRY, 1, world_of(_spot))
	enemy.set_process(false)
	_selection.select_single(scout)
	tap_at(_spot)
	var goal: Vector2 = scout.move_target
	_selection.select_single(scout)
	main._on_attack_command(enemy)
	expect(scout.attack_target == null and scout.move_target == goal and scout.current_state == UnitBase.State.MOVING, "a refused attack stopped the Scout")
	await wait(0.4)
	expect(line().contains("unarmed") or notices().any(func(text: String) -> bool: return text.contains("unarmed")), "nobody says that Scouts are unarmed: '%s' %s" % [line(), notices()])
	# In a mixed group the soldier fights and the Scout does not.
	_selection.select_many([scout, soldier] as Array[Node2D])
	tap_at(screen_of(enemy.get_visual_position()))
	expect(soldier.attack_target == enemy and scout.attack_target == null, "a mixed group: soldier %s, Scout %s" % [soldier.attack_target, scout.attack_target])
	remove([scout, soldier, enemy])


## Army, a box round everybody and the numbers count soldiers only, and the
## Scouts walk on.
func _test_army_leaves_them() -> void:
	var scouts: Array[Node2D] = []
	for index: int in 3:
		scouts.append(place(T.SCOUT, 0, tc.global_position + Vector2(60 + index * 26, 140)))
	main.deck_orders.refresh()
	expect(deck.snapshot["fighters"] == 0 and not card(&"army:all").is_visible_in_tree(), "Scouts count as soldiers: %s" % deck.snapshot["fighters"])
	_selection.select_many(scouts)
	tap_at(_spot)
	var goals: Array = scouts.map(func(unit: UnitBase) -> Vector2: return unit.move_target)
	var men: Array[Node2D] = [place(T.INFANTRY, 0, tc.global_position + Vector2(60, 110)), place(T.ARCHER, 0, tc.global_position + Vector2(90, 110))]
	await wait(0.2)
	tap(&"army:all")
	expect(_selection.selected.size() == 2 and men.all(func(unit: Node2D) -> bool: return unit in _selection.selected), "Army picked %s" % [_selection.selected])
	tap_at(_spot + Vector2(40, 0))
	for index: int in scouts.size():
		expect(scouts[index].move_target == goals[index] and scouts[index].current_state == UnitBase.State.MOVING, "an order to the army changed a Scout's way")
	remove(scouts + men)
