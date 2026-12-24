extends "res://tools/rival_fixture.gd"
## Hire: one soldier for gold alone, dearer with each, back down with time.
## Also what is left of Levy: old saves with one in a queue.

const U := UnitData.UnitType
const B := BuildingData.BuildingType
const LEVY_PAID := {"food": 200, "wood": 0, "gold": 0}

var hire: Hire


func run_cases() -> void:
	case_name = "hire"
	hire = main.hire
	_gold(0, 1000)
	_test_refusals()
	await _test_one_man()
	_test_undo()
	_test_price_falls()
	await _test_other_building()
	await _test_nowhere_to_arrive()
	_test_kinds()
	await _test_rival()
	await _test_save()
	await _test_old_levy()


func _test_refusals() -> void:
	expect(hire.order() == "Needs Age II" and _gold_of(0) == 1000, "in the first age: %s" % hire.state()["reason"])
	GameManager.players[0]["age"] = 2
	expect(hire.order() == "Build a Barracks first", "without a soldier building: %s" % hire.state()["reason"])
	var site: BuildingBase = _build(B.STABLE, 0, Vector2i(-9, 4), false)
	expect(hire.order() == "Build a Barracks first", "a Stable that is not finished was enough")
	site.complete_instantly()
	var cap: int = GameManager.players[0]["population_cap"]
	GameManager.players[0]["population_cap"] = GameManager.get_committed_population(0)
	expect(hire.order() == "Build a House first", "without room: %s" % hire.state()["reason"])
	GameManager.players[0]["population_cap"] = cap
	_gold(0, 80)
	expect(hire.order() == "Needs 20 more gold" and _gold_of(0) == 80, "without gold: %s" % hire.state()["reason"])
	GameManager.players[0]["is_defeated"] = true
	expect(hire.order() == "Not now", "a beaten side hires")
	GameManager.players[0]["is_defeated"] = false


## Beside the queue: he does not wait for it and does not stop it.
func _test_one_man() -> void:
	_gold(0, 1000)
	var stable: BuildingBase = _own_building(B.STABLE)
	var queue := stable.get_production_queue() as ProductionQueue
	expect(queue.enqueue_unit(U.CAVALRY) and queue.enqueue_unit(U.CAVALRY), "two Riders for the queue")
	var before: int = _count(U.CAVALRY, 0)
	var gold: int = _gold_of(0)
	var bank: Dictionary = ResourceManager.get_all_resources(0).duplicate()
	var people: int = GameManager.get_committed_population(0)
	var trained: int = main._stats[0]["army_trained"]
	expect(hire.order() == "" and _gold_of(0) == gold - 100, "the first costs %d" % (gold - _gold_of(0)))
	expect(ResourceManager.get_resource(0, "food") == bank["food"] and ResourceManager.get_resource(0, "wood") == bank["wood"], "he cost more than gold")
	var state: Dictionary = hire.state()
	expect(state["price"] == 140 and state["kind"] == U.CAVALRY and state["coming"].size() == 1 and is_equal_approx(state["coming"][0]["left"], 5.0), "after the first: %s" % state)
	expect(GameManager.get_committed_population(0) == people + 1 and queue.queue.size() == 2, "he takes one place in town and none in the queue")
	await step_until(func() -> bool: return _count(U.CAVALRY, 0) > before, 4.0)
	expect(_count(U.CAVALRY, 0) == before, "he came too early")
	await step_until(func() -> bool: return _count(U.CAVALRY, 0) > before, 3.0)
	expect(_count(U.CAVALRY, 0) == before + 1 and hire.state()["coming"].is_empty(), "he did not come after five seconds")
	expect(GameManager.get_committed_population(0) == people + 1 and hire.hired[0] == 1 and main._stats[0]["army_trained"] == trained + 1, "he is not counted once")
	expect(queue.queue.size() == 2 and queue.current_progress > 3.0, "the queue stood still: %.1f" % queue.current_progress)
	var man: UnitBase = main._player_units[0].back()
	var meet: Vector2 = main.rally_mode.place_now()
	expect(man.unit_type == U.CAVALRY and man.global_position.distance_to(stable.global_position) < 260.0, "he did not step out of the Stable")
	expect(man.move_target.distance_to(meet) < 160.0, "he goes to %s and new soldiers meet at %s" % [man.move_target, meet])
	queue.cancel_all()


func _test_undo() -> void:
	_calm()
	_gold(0, 1000)
	var people: int = GameManager.get_committed_population(0)
	hire.order()
	hire.order()
	expect(_gold_of(0) == 760 and hire.state()["price"] == 180, "two cost %d" % (1000 - _gold_of(0)))
	var first: int = hire.state()["coming"][0]["id"]
	expect(hire.take_back() == "" and _gold_of(0) == 900 and hire.state()["price"] == 140, "the newest pays back 140: %d" % _gold_of(0))
	expect(hire.state()["coming"].size() == 1 and hire.state()["coming"][0]["id"] == first, "Undo took the wrong one")
	expect(hire.take_back(first) == "" and _gold_of(0) == 1000 and hire.state()["price"] == 100 and hire.state()["falls_in"] == 0.0, "all taken back: %s" % hire.state())
	expect(hire.take_back(first) != "" and hire.take_back() != "" and _gold_of(0) == 1000, "nobody was there to take back")
	expect(GameManager.get_committed_population(0) == people, "Undo kept a place in town")


func _test_price_falls() -> void:
	_calm()
	_gold(0, 1000)
	for man: int in 3:
		hire.order()
	for man: int in 3:
		hire._coming[0][man]["left"] = 1000.0
	expect(hire.state()["price"] == 220, "after three: %d" % hire.state()["price"])
	hire.advance(44.0)
	expect(hire.state()["price"] == 220 and is_equal_approx(hire.state()["falls_in"], 1.0), "after 44 s: %s" % hire.state())
	hire.advance(1.5)
	expect(hire.state()["price"] == 180 and is_equal_approx(hire.state()["falls_in"], 44.5), "after 45 s: %s" % hire.state())
	hire.advance(200.0)
	expect(hire.state()["price"] == 100 and hire.state()["falls_in"] == 0.0, "never below 100: %s" % hire.state())
	while hire.take_back() == "":
		pass


## Any soldier building will do when his own is missing.
func _test_other_building() -> void:
	_calm()
	_gold(0, 1000)
	_raze(B.STABLE)
	var range: BuildingBase = _build(B.ARCHERY_RANGE, 0, Vector2i(-9, 4))
	var before: int = _count(U.CAVALRY, 0)
	expect(hire.order() == "", "a Range is not enough: %s" % hire.state()["reason"])
	await step(5.5)
	expect(_count(U.CAVALRY, 0) == before + 1 and main._player_units[0].back().global_position.distance_to(range.global_position) < 260.0, "no Rider came out of the Range")


## His building fell while he was on his way: the gold comes back.
func _test_nowhere_to_arrive() -> void:
	_calm()
	_gold(0, 1000)
	var people: int = GameManager.get_committed_population(0)
	hire.order()
	_raze(B.ARCHERY_RANGE)
	await step(5.5)
	expect(_gold_of(0) == 1000 and hire.state()["price"] == 100 and hire.state()["coming"].is_empty() and GameManager.get_committed_population(0) == people, "lost with the building: %s, %d gold" % [hire.state(), _gold_of(0)])


func _test_kinds() -> void:
	var before: int = GameManager.players[0]["civilization"]
	for entry: Array in [[0, U.CAVALRY], [1, U.ARCHER], [2, U.CAVALRY]]:
		GameManager.players[0]["civilization"] = entry[0]
		expect(hire.state()["kind"] == entry[1], "kingdom %d hires %d" % [entry[0], hire.state()["kind"]])
	GameManager.players[0]["civilization"] = before


## In need at once, in peace only with gold to spare, on Easy never.
func _test_rival() -> void:
	take_over(AIController.Difficulty.MEDIUM, 400.0)
	for unit: Variant in main._player_units[1].duplicate():
		if is_instance_valid(unit) and not unit is Villager:
			kill(unit)
	GameManager.players[1]["age"] = 2
	GameManager.players[1]["population_cap"] = 60
	var barracks: BuildingBase = _build(B.BARRACKS, 1, Vector2i(6, 6))
	ai._is_under_pressure = false
	_gold(1, 120)
	ai.HIRE_HABITS.consider(ai)
	expect(hire._coming[1].is_empty(), "it hired in peace with 120 gold")
	ai._is_under_pressure = true
	ai.HIRE_HABITS.consider(ai)
	expect(hire._coming[1].size() == 1 and _gold_of(1) == 20, "attacked at home it did not hire: %s" % hire.blocked_reason(1))
	# Two riders at home against twenty Warriors are no reason to spend the next age.
	var army: Array[UnitBase] = rival_units(range(20).map(func(_index: int) -> int: return U.INFANTRY))
	var riders: Array[UnitBase] = []
	for index: int in 2:
		riders.append(spawn_at(U.CAVALRY, 0, free_tile(map.world_to_tile(home.global_position) + Vector2i(4, 4), index)))
		riders[index].process_mode = Node.PROCESS_MODE_DISABLED
	await step(0.3)
	_gold(1, 420)
	for turn: int in 4:
		ai.HIRE_HABITS.consider(ai)
	expect(ai._find_defense_threats().size() == 2 and hire._coming[1].size() <= 1 and _gold_of(1) == 420, "with twenty Warriors it hired against two riders: %d gold left" % _gold_of(1))
	# Against more than it has it hires.
	for unit: UnitBase in army.slice(5):
		kill(unit)
	for index: int in 8:
		riders.append(spawn_at(U.CAVALRY, 0, free_tile(map.world_to_tile(home.global_position) + Vector2i(5, 5), index)))
		riders[-1].process_mode = Node.PROCESS_MODE_DISABLED
	await step(0.3)
	ai.HIRE_HABITS.consider(ai)
	expect(_gold_of(1) < 420, "ten riders against five Warriors and it does not hire")
	for unit: UnitBase in riders + army.slice(0, 5):
		kill(unit)
	for man: Dictionary in hire._coming[1].duplicate():
		hire.undo(1, man["id"])
	hire.advance(1000.0)
	ai._is_under_pressure = false
	_gold(1, ai._get_gold_bank_target() + 250)
	ai.HIRE_HABITS.consider(ai)
	expect(hire._coming[1].size() == 1, "it did not hire with gold to spare")
	ai._is_under_pressure = true
	ai.difficulty = AIController.Difficulty.EASY
	_gold(1, 900)
	ai.HIRE_HABITS.consider(ai)
	expect(hire._coming[1].size() == 1 and hire._coming[0].is_empty(), "Easy hired")
	for man: Dictionary in hire._coming[1].duplicate():
		hire.undo(1, man["id"])
	ai.difficulty = AIController.Difficulty.MEDIUM
	ai.process_mode = Node.PROCESS_MODE_DISABLED
	barracks.take_damage(100000)


## A paid price and a man on his way go through a save.
func _test_save() -> void:
	_calm()
	_build(B.STABLE, 0, Vector2i(-9, 4))
	_gold(0, 1000)
	hire.order()
	hire.advance(2.0)
	hire.order()
	var kept: Dictionary = hire.state()
	var data: Dictionary = SAVE.new().capture(main)
	data["ext"]["hire"]["coming"][0][0]["reservation"] = 9999
	expect(SAVE.validate(data) != "", "a save with a man without a place is accepted")
	data["ext"]["hire"] = {"steps": "many"}
	expect(SAVE.validate(data) != "", "a damaged save is accepted")
	await save_and_reload()
	hire = main.hire
	var now: Dictionary = hire.state()
	expect(now["price"] == 180 and now["coming"].size() == 2 and kept["falls_in"] - now["falls_in"] < 4.0, "after the save %s, before it %s" % [now, kept])
	var before: int = _count(U.CAVALRY, 0)
	expect(hire.take_back() == "" and _gold_of(0) == 900, "the second pays back what he cost: %d" % _gold_of(0))
	await step(5.5)
	expect(_count(U.CAVALRY, 0) == before + 1 and GameManager.get_reserved_population(0) == 0, "the first did not come after the save")
	# A save from before Hire has no entry.
	data = SAVE.new().capture(main)
	data["ext"].erase("hire")
	expect(SAVE.validate(data) == "", "a save without Hire is refused")


## A Levy was a Warrior in the queue that had cost 200 food.
func _test_old_levy() -> void:
	var barracks: BuildingBase = _build(B.BARRACKS, 0, Vector2i(6, 6))
	GameManager.players[0]["population_cap"] = 60
	give(1000)
	var queue := barracks.get_production_queue() as ProductionQueue
	queue.enqueue_unit(U.INFANTRY)
	queue.enqueue_unit(U.INFANTRY)
	queue.paid_costs[0] = LEVY_PAID.duplicate()
	queue.paid_costs[1] = LEVY_PAID.duplicate()
	await save_and_reload()
	hire = main.hire
	queue = _own_building(B.BARRACKS).get_production_queue()
	var food: int = ResourceManager.get_resource(0, "food")
	var before: int = _count(U.INFANTRY, 0)
	expect(queue.queue.size() == 2 and queue.cancel_last() and ResourceManager.get_resource(0, "food") == food + 200, "a cancelled Levy pays back %d food" % (ResourceManager.get_resource(0, "food") - food))
	await step(13.0)
	expect(_count(U.INFANTRY, 0) == before + 1, "the Levy never finished")


# --- Help ---

func _calm() -> void:
	while hire.take_back() == "":
		pass
	hire.advance(1000.0)


func _gold(owner: int, amount: int) -> void:
	ResourceManager._player_resources[owner]["gold"] = amount


func _gold_of(owner: int) -> int:
	return ResourceManager.get_resource(owner, "gold")


func _count(type: int, owner: int) -> int:
	return main._player_units[owner].filter(func(unit: Variant) -> bool: return is_instance_valid(unit) and unit.unit_type == type).size()


func _own_building(kind: int) -> BuildingBase:
	for building: BuildingBase in main._player_buildings[0]:
		if building.building_type == kind:
			return building
	return null


func _raze(kind: int) -> void:
	var building: BuildingBase = _own_building(kind)
	while building != null:
		building.take_damage(100000)
		building = _own_building(kind)


func _build(kind: int, owner: int, offset: Vector2i, finished: bool = true) -> BuildingBase:
	var town: BuildingBase = main._player_buildings[owner].filter(func(entry: BuildingBase) -> bool: return entry.building_type == B.TOWN_CENTER)[0]
	var building: BuildingBase = main._spawn_building(kind, owner, map.world_to_tile(town.global_position) + offset)
	if finished:
		building.complete_instantly()
	else:
		building.start_construction()
	return building
