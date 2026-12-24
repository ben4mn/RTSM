extends "res://tools/deck_fixture.gd"
## Who pays, when and how often: Farms in a row, a price that is gone when the
## map is tapped, Buy wood, the rival's new age, and a Workshop with its first
## Siege.

const B := BuildingData.BuildingType
const TOWER := &"build:watch_tower"
const WOOD := &"build:buy_wood"

var _orders: BuildOrders


func run_cases() -> void:
	case_name = "deck_build_money"
	_orders = main.deck_orders.handlers[&"build"]
	await look_at_place(tc.global_position)
	await _open()
	await _rivals_age()
	GameManager.players[0].age = 3
	await _four_farms()
	await _price_gone()
	await _buy_wood()
	await _first_siege()


func _open() -> void:
	if deck.bar_name != &"build":
		deck.open_bar(&"build")
	await wait(0.3)


func _count(type: int) -> int:
	return main._player_buildings[0].filter(func(building: BuildingBase) -> bool: return building.building_type == type).size()


func _set_bank(food: int, wood: int, gold: int) -> void:
	ResourceManager._player_resources[0] = {"food": food, "wood": wood, "gold": gold}
	main.deck_orders.refresh()


func _bank() -> Dictionary:
	return ResourceManager.get_all_resources(0).duplicate()


func _undo() -> void:
	await wait(0.45)
	tap(&"undo:last")
	await frames(3)


## The rival's age opens nothing here, and mine opens each card in its place.
func _rivals_age() -> void:
	GameManager.players[0].age = 1
	var places: Dictionary = {}
	for id: StringName in [&"build:house", &"build:range", &"build:workshop", WOOD]:
		places[id] = card(id).get_global_rect()
	GameManager.advance_age(1)
	main.deck_orders.refresh()
	var bank: Dictionary = _bank()
	expect(card(&"build:range").look == DeckCard.Look.EMPTY and card(WOOD).look == DeckCard.Look.EMPTY, "the rival's age opened my cards")
	for id: StringName in [&"build:range", WOOD]:
		tap(id)
		expect("Age II" in line(), "%s says %s" % [id, line()])
	expect(_count(B.ARCHERY_RANGE) == 0 and _bank() == bank, "a card of a later age was sold")
	for age: int in [2, 3]:
		GameManager.players[0].age = age
		main.deck_orders.refresh()
		await frames(2)
		expect(card(&"build:range").look != DeckCard.Look.EMPTY and (card(&"build:workshop").look != DeckCard.Look.EMPTY) == (age == 3), "Age %d opens the wrong cards" % age)
		for id: StringName in places:
			expect(card(id).get_global_rect() == places[id], "%s moved in Age %d" % [id, age])


## Four taps without a pause: four Farms, four prices, four food workers.
func _four_farms() -> void:
	var crew: Array[Villager] = own_villagers()
	while crew.size() < 9:
		crew.append(spawn(UnitData.UnitType.VILLAGER, 0, Vector2i(5, 2)) as Villager)
	var kinds: Array[String] = ["gold", "gold", "gold", "food", "food", "food", "food", "wood", "wood"]
	map.fog_of_war.reveal_all()
	for index: int in 9:
		crew[index].command_stop()
		expect(crew[index].command_gather(map.get_nearest_resource_node(kinds[index], tc.global_position, 0)), "no %s to work on" % kinds[index])
	var price: int = int(BuildingData.get_building_cost(B.FARM, 0)["wood"])
	_set_bank(1000, price * 4, 1000)
	var before: int = _count(B.FARM)
	for turn: int in 5:
		# A quicker tap means the same Farm. The match hardly moves meanwhile.
		Engine.time_scale = 0.01
		await wait(0.9)
		Engine.time_scale = speed
		tap(&"build:farm")
		expect(_count(B.FARM) == before + mini(turn + 1, 4), "tap %d made %d Farms: %s" % [turn + 1, _count(B.FARM) - before, line()])
	expect(ResourceManager.get_resource(0, "wood") == 0, "four Farms left %d wood" % ResourceManager.get_resource(0, "wood"))
	expect(line().begins_with("Farm: %d more wood" % price), "the fifth tap says: %s" % line())
	var builders: Array = crew.filter(func(worker: Villager) -> bool: return worker.has_active_build_order())
	expect(builders.size() == 4, "%d villagers build four Farms" % builders.size())
	for kind: String in ["food", "gold", "wood"]:
		expect(range(9).any(func(index: int) -> bool: return kinds[index] == kind and crew[index].has_active_gather_order()), "nobody is left on %s" % kind)
	var farms: Array = main._player_buildings[0].filter(func(building: BuildingBase) -> bool: return building.building_type == B.FARM)
	for farm: BuildingBase in farms:
		expect(map.world_to_tile(farm.global_position).distance_to(tc_tile()) <= 13.0, "a Farm lies far from home")
	Engine.time_scale = 1.0  # Undo of the first must not run out meanwhile.
	await _undo()
	expect(_count(B.FARM) == before + 4, "the first Undo forgets the Farm that waits")
	await _undo()
	expect(_count(B.FARM) == before + 3 and ResourceManager.get_resource(0, "wood") == price, "Undo took back more than the last Farm")
	for turn: int in 3:
		await _undo()
	expect(_count(B.FARM) == before, "%d Farms are left" % (_count(B.FARM) - before))
	Engine.time_scale = speed


## The other thumb spends the wood while the Tower waits for its place.
func _price_gone() -> void:
	var cost: Dictionary = BuildingData.get_building_cost(B.WATCH_TOWER, 0)
	_set_bank(1000, 1000, 1000)
	tap(TOWER)
	_set_bank(1000, int(cost["wood"]) - 1, 1000)
	var bank: Dictionary = _bank()
	var at: Vector2 = _ground()
	tap_at(at)
	await frames(3)
	expect(_count(B.WATCH_TOWER) == 0 and _bank() == bank, "a Tower was built on credit")
	expect("needs 1 more wood" in line(), "without the price it says: %s" % line())
	expect(map.selection_mgr.selected.is_empty(), "the tap picked something instead")
	give(1000)
	await frames(10)
	expect(_count(B.WATCH_TOWER) == 0, "the old tap was kept until the wood came")
	tap_at(at)
	await frames(3)
	expect(_count(B.WATCH_TOWER) == 1, "with the wood back a new tap must build: %s" % line())
	await _undo()


func _ground() -> Vector2:
	for y: int in range(126, 330, 14):
		for x: int in range(120, 640, 14):
			if not deck.owns_point(Vector2(x, y)) and _orders.sites.is_legal(B.WATCH_TOWER, _orders.sites.tile_around(B.WATCH_TOWER, world_of(Vector2(x, y)))):
				return Vector2(x, y)
	expect(false, "no room for a Tower")
	return Vector2.ZERO


func _buy_wood() -> void:
	var gold: int = ResourceManager.TIMBER_GOLD_COST
	var wood: int = ResourceManager.TIMBER_WOOD
	for worker: Villager in own_villagers():
		worker.command_stop()
	var soldier: UnitBase = spawn(UnitData.UnitType.INFANTRY, 0, Vector2i(4, 5))
	map.selection_mgr.select_single(soldier)
	main._on_move_command(tc_tile() + Vector2i(14, 5))
	await _open()
	_set_bank(500, 100, gold * 3 + 10)
	var start: Dictionary = _bank()
	var at: Vector2 = center(WOOD)

	touch(0, at, true)
	var event := InputEventScreenTouch.new()
	event.position = at
	event.canceled = true
	get_viewport().push_input(event, true)
	expect(_bank() == start, "a touch that was taken away bought wood")
	await drag(at, at + Vector2(0, -150))
	touch(0, at + Vector2(0, -150), false)
	expect(_bank() == start, "a finger that slid off bought wood")
	touch(0, at, true)
	expect(_bank() == start, "wood is bought before the finger lifts")
	_set_bank(500, 100, gold - 1)
	touch(0, at, false)
	expect(_bank() == {"food": 500, "wood": 100, "gold": gold - 1} and line() == "Buy wood needs 1 more gold", "the gold was gone, and it says: %s" % line())
	_set_bank(500, 100, gold * 3 + 10)
	touch(0, at, true)
	GameManager.set_paused(true)
	touch(0, at, false)
	GameManager.set_paused(false)
	expect(_bank() == start, "wood was bought in the pause")
	await wait(0.3)

	var rival: Dictionary = ResourceManager.get_all_resources(1).duplicate()
	for turn: int in 3:
		tap(WOOD)
		expect(_bank() == {"food": 500, "wood": 100 + wood * (turn + 1), "gold": gold * (2 - turn) + 10}, "after %d taps: %s" % [turn + 1, _bank()])
	tap(WOOD)
	expect(int(_bank()["gold"]) == 10, "a fourth load on credit")
	expect(ResourceManager.get_all_resources(1) == rival, "the rival's stocks changed")
	expect(map.selection_mgr.selected == [soldier] and soldier.current_state == UnitBase.State.MOVING, "the trade stopped the army")
	remove([soldier])


## The card of a missing Workshop builds it once; a real villager finishes it;
## then the same card trains one Siege, and its places are kept free for it.
func _first_siege() -> void:
	give(5000)
	GameManager.players[0]["max_population"] = 100
	GameManager.players[0]["population_cap"] = 100
	deck.open_bar(&"train")
	await wait(0.3)
	var siege: StringName = &"train:siege"
	var before: int = _count(B.SIEGE_WORKSHOP)
	tap(siege)
	tap(siege)
	await frames(3)
	expect(_count(B.SIEGE_WORKSHOP) == before + 1, "two taps built %d Workshops: %s" % [_count(B.SIEGE_WORKSHOP) - before, line()])
	var shop: BuildingBase = main._player_buildings[0].back()
	expect(shop.building_type == B.SIEGE_WORKSHOP and own_villagers().any(func(worker: Villager) -> bool: return worker.build_target == shop), "nobody builds the Workshop")
	expect(await step_until(func() -> bool: return shop.build_progress > 0.0, 60.0), "the builder never got there")
	shop.build_progress = 0.97
	expect(await step_until(func() -> bool: return shop.state == BuildingBase.State.ACTIVE, 60.0), "the Workshop is never finished")
	var queue := shop.get_production_queue() as ProductionQueue
	for worker: Villager in own_villagers():
		worker.command_stop()
	await wait(0.5)
	expect(queue.get_queue_size() == 0, "the taps for the Workshop also bought a Siege")
	var people: int = GameManager.get_committed_population(0)
	var bank: Dictionary = _bank()
	tap(siege)
	await frames(2)
	var type: int = queue.queue[0] if queue.get_queue_size() > 0 else -1
	expect(queue.get_queue_size() == 1, "one tap queued %d: %s" % [queue.get_queue_size(), line()])
	if type < 0:
		return
	var price: Dictionary = UnitData.get_unit_cost(type, 0)
	for kind: String in price:
		expect(int(_bank()[kind]) == int(bank[kind]) - int(price[kind]), "the Siege cost %s of %s" % [_bank(), bank])
	expect(GameManager.get_committed_population(0) == people + int(UnitData.UNITS[type]["pop_cost"]), "its places are not kept free")
