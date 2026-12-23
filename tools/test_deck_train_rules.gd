extends Node
## The rules behind the Train bar, without a match.

const U := UnitData.UnitType

var _failures: Array[String] = []


func _ready() -> void:
	_test_answer()
	_test_groups()
	_test_wait()
	_test_nearest()
	_test_saved_mode()
	if _failures.is_empty():
		print("[PASS] deck_train_rules")
	for failure: String in _failures:
		push_error("[FAIL] deck_train_rules: " + failure)
	get_tree().quit(0 if _failures.is_empty() else 1)


func _test_answer() -> void:
	var all: Array[int] = [U.VILLAGER, U.INFANTRY, U.ARCHER, U.CAVALRY, U.SIEGE]
	_expect(EnemySightings.best_answer({U.INFANTRY: 2}, all).is_empty(), "two soldiers are not worth a star")
	_expect(EnemySightings.best_answer({U.INFANTRY: 8}, all) == {"type": U.ARCHER, "against": U.INFANTRY, "count": 8}, "Archers beat Warriors")
	_expect(EnemySightings.best_answer({U.INFANTRY: 8}, [U.VILLAGER, U.INFANTRY]).is_empty(), "no star for a type out of reach")
	_expect(EnemySightings.best_answer({U.INFANTRY: 5, U.ARCHER: 2}, all).get("type") == U.ARCHER, "the larger part of a mixed army decides")
	_expect(EnemySightings.best_answer({U.INFANTRY: 2, U.CAVALRY: 6}, all).get("type") == U.INFANTRY, "Warriors against riders")
	_expect(EnemySightings.best_answer({U.INFANTRY: 3, U.ARCHER: 3, U.CAVALRY: 3}, all).is_empty(), "an even mix has no best answer")


func _test_groups() -> void:
	var units: Array[UnitBase] = []
	for place: Vector2 in [Vector2(0, 0), Vector2(100, 0), Vector2(2000, 0), Vector2(2150, 40), Vector2(2320, 60)]:
		var unit := UnitBase.new()
		unit.position = place
		units.append(unit)
	var group: Array[UnitBase] = RallyMode.largest_group(units)
	_expect(group.size() == 3 and units[2] in group and units[3] in group and units[4] in group, "the three far ones are the largest group, got %d" % group.size())
	_expect(RallyMode.middle_man(group) == units[3], "recruits go to the man in the middle, not to the ground between two armies")
	_expect(RallyMode.largest_group([] as Array[UnitBase]).is_empty(), "no soldiers, no group")
	for unit: UnitBase in units:
		unit.free()


func _test_wait() -> void:
	var building := BuildingBase.new()
	var queue := ProductionQueue.new()
	_expect(TrainOffers.wait_time(queue, building, {}) == 0.0, "an empty queue is free now")
	queue.queue = [U.INFANTRY, U.ARCHER]
	queue.is_training = true
	queue.current_train_time = 12.0
	queue.current_progress = 11.0
	var archer: float = float(UnitData.UNITS[U.ARCHER]["build_time"])
	_expect(is_equal_approx(TrainOffers.wait_time(queue, building, {}), 1.0 + archer), "the rest of the first and all of the second, got %s" % TrainOffers.wait_time(queue, building, {}))
	building.research_id = "man_at_arms"
	building.research_duration = 30.0
	building.research_progress = 10.0
	_expect(is_equal_approx(TrainOffers.wait_time(queue, building, {}), 21.0 + archer), "an upgrade holds the queue")
	building.research_id = "age_2"
	_expect(is_equal_approx(TrainOffers.wait_time(queue, building, {}), 1.0 + archer), "the next age does not")
	queue.free()
	building.free()


func _test_nearest() -> void:
	var ready: Dictionary = {"state": TrainOffers.State.READY, "missing": {}, "type": U.ARCHER}
	var villager: Dictionary = {"state": TrainOffers.State.PRICE, "missing": {"food": 20}, "type": U.VILLAGER}
	var barracks: Dictionary = {"state": TrainOffers.State.BUILD, "missing": {"wood": 90}, "type": U.INFANTRY}
	var later: Dictionary = {"state": TrainOffers.State.AGE, "missing": {}, "type": U.SIEGE}
	_expect(TrainOffers.nearest({0: barracks, 1: villager, 2: later}) == villager, "the smallest gap is the next step")
	_expect(not TrainOffers.can_buy(barracks) and not TrainOffers.can_buy(later) and TrainOffers.can_buy(ready), "what can be bought")
	_expect(TrainOffers.amounts({"wood": 10, "food": 20}) == "20 food and 10 wood", "amounts: %s" % TrainOffers.amounts({"wood": 10, "food": 20}))


func _test_saved_mode() -> void:
	var meet := RallyMode.new()
	meet.mode = RallyMode.Mode.HERE
	meet.spot = Vector2(300, -40)
	# Through JSON, as a save goes.
	var saved: Dictionary = JSON.parse_string(JSON.stringify(meet._capture(null)))
	var loaded := RallyMode.new()
	loaded._restore(saved, null)
	_expect(loaded.mode == RallyMode.Mode.HERE and loaded.spot == Vector2(300, -40), "the flag was not saved")
	for broken: Dictionary in [{}, {"mode": "moon"}, {"mode": "here", "spot": "x"}, {"mode": 3}]:
		loaded = RallyMode.new()
		loaded._restore(broken, null)
		_expect(loaded.mode == RallyMode.Mode.TOWN, "a broken save must mean At town: %s" % broken)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
