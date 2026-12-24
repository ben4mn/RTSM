extends "res://tools/deck_fixture.gd"
## Every purchase in a real match is paid once and paid back in full: units
## within the housing, the Levy, upgrades and the ages. Whatever is picked on
## the map meanwhile stays picked, and nobody on the map gets an order.

const U := UnitData.UnitType
const B := BuildingData.BuildingType

var _barracks: BuildingBase


func _init() -> void:
	speed = 1.0


func run_cases() -> void:
	case_name = "deck_money"
	# Nobody works, so every change in the stores is an order.
	for worker: Node2D in main._player_units[0]:
		worker.process_mode = Node.PROCESS_MODE_DISABLED
	_barracks = _building(B.BARRACKS, Vector2i(6, 6))
	await _test_houses_limit_the_queue()
	await _test_a_picked_soldier_falls()
	await _test_a_later_age()
	await _test_age_prices()
	await _test_upgrades()
	await _test_levy()
	await _test_old_repeat()


## Housing for four of seven: four are paid and trained, and a House opens the rest.
func _test_houses_limit_the_queue() -> void:
	deck.open_bar(&"train")
	await wait(0.45)
	var price: Dictionary = UnitData.get_unit_cost(U.INFANTRY, 0)
	_room(4)
	await frames(2)
	_bank(5000, 5000, 5000)
	for index: int in 7:
		tap(&"train:infantry")
	expect(_queue(_barracks).size() == 4, "housing for four took %d Warriors" % _queue(_barracks).size())
	expect(_stores() == [5000 - 4 * price["food"], 5000 - 4 * price["wood"], 5000 - 4 * price["gold"]], "four Warriors left %s" % [_stores()])
	await wait(0.3)
	expect(card(&"train:infantry").note == "No room" and card(&"train:infantry").badge == "4", "a full town shows %s, %s" % [card(&"train:infantry").note, card(&"train:infantry").badge])
	expect(line() == "Build a House first", "no room says %s" % line())
	_room(1)
	await wait(0.3)
	expect(card(&"train:infantry").note == "", "with a new House the card still says %s" % card(&"train:infantry").note)
	var spot: Vector2 = center(&"train:infantry")
	touch(0, spot, true)
	await wait(1.3)
	touch(0, spot, false)
	expect(_queue(_barracks).size() == 5, "holding went past the housing: %d" % _queue(_barracks).size())
	var queue := _barracks.get_production_queue() as ProductionQueue
	main.deck_orders.refresh()
	expect(absf(card(&"train:infantry").progress - queue.get_current_progress()) < 0.05, "the card is at %s, the queue at %s" % [card(&"train:infantry").progress, queue.get_current_progress()])
	var before: int = _fighters().size()
	for index: int in 5:
		queue.current_progress = queue.current_train_time - 0.01
		await wait(0.12)
	expect(_fighters().size() == before + 5 and queue.queue.is_empty(), "five paid, %d came" % (_fighters().size() - before))
	expect(GameManager.get_reserved_population(0) == 0, "places stay taken: %d" % GameManager.get_reserved_population(0))


## Nothing moves under the thumb when a picked soldier dies between two taps.
func _test_a_picked_soldier_falls() -> void:
	_room(100)
	var men: Array[Node2D] = []
	for unit: UnitBase in _fighters().slice(0, 3):
		men.append(unit)
	map.selection_mgr.select_many(men)
	await wait(0.45)
	var places: Dictionary = _places()
	var view: Vector2 = map.camera.position
	var goals: Array = men.map(func(unit: UnitBase) -> int: return unit.current_state)
	_bank(5000, 5000, 5000)
	var spot: Vector2 = center(&"train:infantry")
	tap_at(spot)
	touch(0, spot, true)
	men[0].take_damage(100000.0)
	await wait(0.1)
	touch(0, spot, false)
	tap_at(spot)
	expect(_queue(_barracks).size() == 3, "three taps bought %d" % _queue(_barracks).size())
	expect(_stores()[0] == 5000 - 3 * int(UnitData.get_unit_cost(U.INFANTRY, 0)["food"]), "three cost %d food" % (5000 - _stores()[0]))
	await wait(0.3)
	expect(_places() == places, "the cards moved when a soldier died")
	expect(map.selection_mgr.selected.size() == 2, "the other two are no longer picked: %d" % map.selection_mgr.selected.size())
	expect(map.camera.position == view, "buying moved the map")
	expect(men.slice(1).map(func(unit: UnitBase) -> int: return unit.current_state) == goals.slice(1), "buying gave the soldiers an order")
	_empty(_barracks)
	map.selection_mgr.deselect_all()


func _test_a_later_age() -> void:
	_bank(5000, 5000, 5000)
	for id: StringName in [&"train:archer", &"train:cavalry", &"train:siege"]:
		var notes: int = main._player_buildings[0].size()
		expect(not card(id).visible and not deck.owns_point(center(id)), "%s is there too early" % id)
		expect(_stores() == [5000, 5000, 5000] and main._player_buildings[0].size() == notes, "%s was paid for too early" % id)


## Small kingdoms pay less. The exact price is enough, once, and comes back.
func _test_age_prices() -> void:
	deck.open_bar(&"upgrades")
	await wait(0.45)
	var prices: Array = []
	for limit: int in SkirmishData.POPULATION_OPTIONS:
		GameManager.players[0]["max_population"] = limit
		var price: Dictionary = SkirmishData.get_age_up_cost(2, limit)
		prices.append(price["food"])
		_bank(int(price["food"]) - 1, 0, 0)
		main.deck_orders.refresh()
		expect(card(&"upgrades:age").cost == price, "%d people: the card says %s, not %s" % [limit, card(&"upgrades:age").cost, price])
		tap(&"upgrades:age")
		expect(GameManager.get_age_up_state(0).is_empty() and line() == "Age II as soon as 1 food is in", "one food short says %s" % line())
		_bank(int(price["food"]), 0, 0)
		main.deck_orders.refresh()
		GameManager.set_paused(true)
		await frames(2)
		tap_at(center(&"upgrades:age"))
		expect(GameManager.get_age_up_state(0).is_empty(), "a tap in a paused match started the age")
		GameManager.set_paused(false)
		await wait(0.45)
		tap(&"upgrades:age")
		tap(&"upgrades:age")
		expect(not GameManager.get_age_up_state(0).is_empty() and _stores()[0] == 0, "the exact price did not start the age, %d food left" % _stores()[0])
		await wait(0.45)
		tap(&"undo:last")
		expect(GameManager.get_age_up_state(0).is_empty() and _stores()[0] == int(price["food"]), "Undo paid back %d of %d" % [_stores()[0], price["food"]])
		await wait(0.45)
	expect(prices.min() < prices.max(), "every size of kingdom pays the same: %s" % [prices])
	_room(100)


## Each upgrade is paid once, however often it is tapped, from both bars.
func _test_upgrades() -> void:
	GameManager.advance_age(0)
	var smithy: BuildingBase = _building(B.BLACKSMITH, Vector2i(-10, 5))
	await wait(0.45)
	_bank(5000, 5000, 5000)
	main.deck_orders.refresh()
	var price: Dictionary = GameManager.get_research_definition(0, "forging")["cost"]
	expect(card(&"upgrades:forging").cost == price, "Attack shows %s" % card(&"upgrades:forging").cost)
	for index: int in 3:
		tap(&"upgrades:forging")
	expect(smithy.research_id == "forging" and _stores() == _less(price), "three taps on Attack left %s" % [_stores()])
	await wait(0.45)
	tap(&"undo:last")
	expect(smithy.research_id.is_empty() and _stores() == [5000, 5000, 5000], "Undo left %s" % [_stores()])
	map.selection_mgr.select_single(smithy)
	await wait(0.45)
	var first: String = snap()["building"]["upgrades"][0]["research"]
	price = GameManager.get_research_definition(0, first)["cost"]
	for index: int in 3:
		tap(&"building:up_0")
	expect(smithy.research_id == first and _stores() == _less(price), "three taps in the Smithy left %s" % [_stores()])
	expect(card(&"building:cancel").is_visible_in_tree(), "a running upgrade has no Cancel")
	await wait(0.45)
	tap(&"building:cancel")
	expect(smithy.research_id.is_empty() and _stores() == [5000, 5000, 5000], "Cancel left %s" % [_stores()])
	# What was paid is on the way even when the bar closes.
	await wait(0.7)
	tap(&"building:up_0")
	deck.close_bar()
	expect(smithy.research_id == first, "closing the bar stopped the upgrade")
	GameManager.complete_research(0, first)
	expect(GameManager.has_research(0, first) and _stores() == _less(price), "the finished upgrade left %s" % [_stores()])
	deck.undo.clear()


## One Warrior for food alone, only for a poor and nearly beaten kingdom.
func _test_levy() -> void:
	remove(_fighters())
	_bank(400, 0, 0)
	map.selection_mgr.select_single(_barracks)
	await wait(0.45)
	expect(card(&"building:special").caption == "Levy", "the Barracks offers %s" % card(&"building:special").caption)
	await drag_card(&"building:special", open_ground())
	expect(_queue(_barracks).is_empty() and _stores()[0] == 400, "a finger that slid off still called the Levy")
	tap(&"building:special")
	tap(&"building:special")
	expect(_queue(_barracks) == [U.INFANTRY] and _stores() == [200, 0, 0], "a double tap on Levy left %s" % [_stores()])
	await wait(0.45)
	expect(undo_label() == "Levy", "Undo says %s" % undo_label())
	tap(&"building:cancel")
	expect(_queue(_barracks).is_empty() and _stores() == [400, 0, 0], "a cancelled Levy pays back what it cost, not a Warrior's price: %s" % [_stores()])
	await wait(0.7)
	_bank(400, EmergencyLevy.wood_limit(0), 0)
	main.deck_orders.refresh()
	tap(&"building:special")
	expect(_queue(_barracks).is_empty() and line().contains("less than %d wood" % EmergencyLevy.wood_limit(0)), "with wood for a Warrior: %s" % line())
	_bank(400, 0, 0)
	var men: Array = []
	for index: int in EmergencyLevy.FIGHTER_LIMIT:
		men.append(place(U.INFANTRY, 0, tc.global_position + Vector2(200 + index * 20, 260)))
	main.deck_orders.refresh()
	tap(&"building:special")
	expect(_queue(_barracks).is_empty() and line().contains("fewer than %d soldiers" % EmergencyLevy.FIGHTER_LIMIT), "with an army: %s" % line())
	remove(men)


## Saves from before may have a building on Repeat. It must not spend by itself.
func _test_old_repeat() -> void:
	_bank(5000, 5000, 5000)
	_room(20)
	var queue := _barracks.get_production_queue() as ProductionQueue
	queue.auto_queue_unit_type = U.INFANTRY
	queue.auto_queue_enabled = true
	await wait(1.2)
	expect(queue.queue.is_empty() and _stores() == [5000, 5000, 5000], "a building on Repeat bought %d by itself" % queue.queue.size())


# --- Help ---

func _building(kind: int, offset: Vector2i) -> BuildingBase:
	var home: Vector2i = map.world_to_tile(tc.global_position)
	for y: int in 8:
		for x: int in 8:
			var building: BuildingBase = main._spawn_building(kind, 0, home + offset + Vector2i(x, y))
			if building != null:
				building.complete_instantly()
				return building
	failures.append("no room for a building")
	return null


func _queue(building: BuildingBase) -> Array:
	return (building.get_production_queue() as ProductionQueue).queue


func _empty(building: BuildingBase) -> void:
	(building.get_production_queue() as ProductionQueue).cancel_all()
	deck.undo.clear()


func _fighters() -> Array:
	return main._player_units[0].filter(func(unit: Variant) -> bool:
		return is_instance_valid(unit) and unit.unit_type in EmergencyLevy.FIGHTERS and unit.current_state != UnitBase.State.DEAD)


## Homes for so many more than there are now.
func _room(more: int) -> void:
	GameManager.players[0]["max_population"] = 300
	GameManager.players[0]["population_cap"] = GameManager.players[0]["population"] + GameManager.get_reserved_population(0) + more


func _bank(food: int, wood: int, gold: int) -> void:
	ResourceManager._player_resources[0] = {"food": food, "wood": wood, "gold": gold}


func _stores() -> Array:
	var all: Dictionary = ResourceManager.get_all_resources(0)
	return [int(all["food"]), int(all["wood"]), int(all["gold"])]


func _less(price: Dictionary) -> Array:
	return [5000 - int(price.get("food", 0)), 5000 - int(price.get("wood", 0)), 5000 - int(price.get("gold", 0))]


func _places() -> Dictionary:
	var places: Dictionary = {}
	for id: StringName in deck.panel(&"train").cards:
		places[id] = card(id).get_global_rect()
	return places
