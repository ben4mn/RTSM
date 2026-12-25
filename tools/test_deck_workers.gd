extends "res://tools/deck_fixture.gd"
## What villagers do, and what the deck says about it: numbers on the stocks, a
## load that is delivered once, Back to work, a tap on the Town Center, and the
## Farm somebody starts when the berries are gone.

const FARM := BuildingData.BuildingType.FARM

var _economy: TouchEconomy


func run_cases() -> void:
	case_name = "deck_workers"
	_economy = TouchEconomy.of(main)
	await look_at_place(tc.global_position)
	await _numbers_and_one_load()
	await _tap_on_the_town()
	await _wrong_order()
	await _back_to_work()
	await _idle_town()
	await _home_farm()


func _rest() -> void:
	map.selection_mgr.deselect_all()
	for worker: Villager in own_villagers():
		worker.command_stop()


## A villager with some wood on his back, at work.
func _loaded_cutter() -> Villager:
	var worker: Villager = own_villagers()[0]
	expect(worker.command_gather(map.get_nearest_reachable_resource_node("wood", worker.global_position, 0, {}, worker)), "no wood to cut")
	expect(await step_until(func() -> bool: return worker.carried_amount > 0 and worker.current_state == UnitBase.State.GATHERING, 80.0), "he never cut any wood")
	return worker


## A load is no job: who walks or stands with wood does not count as a cutter.
func _numbers_and_one_load() -> void:
	_rest()
	var worker: Villager = await _loaded_cutter()
	worker.set_process(false)
	var load: int = worker.carried_amount
	var all: int = own_villagers().size()
	var workers: Dictionary = snap()["workers"]
	expect(workers["wood"] == 1 and workers["idle"] == all - 1, "one cutter counts as %s" % workers)
	worker.command_move(map.tile_to_world(tc_tile() + Vector2i(7, 5)))
	workers = snap()["workers"]
	expect(workers["wood"] == 0 and workers["idle"] == all - 1, "sent away he counts as %s" % workers)
	worker.command_stop()
	workers = snap()["workers"]
	expect(workers["wood"] == 0 and workers["idle"] == all and worker.carried_amount == load, "stopped he counts as %s with %d wood" % [workers, worker.carried_amount])
	expect(worker.command_return_resources(), "a small load is refused")
	expect(snap()["workers"]["wood"] == 0, "one delivery counts as a job")
	var bank: int = ResourceManager.get_resource(0, "wood")
	worker.set_process(true)
	expect(await step_until(func() -> bool: return worker.carried_amount == 0, 60.0), "the wood never arrives")
	await step(3.0)
	expect(ResourceManager.get_resource(0, "wood") == bank + load, "%d wood became %d" % [load, ResourceManager.get_resource(0, "wood") - bank])


## With a load he brings it and goes back to his trees; under the bell he hides.
func _tap_on_the_town() -> void:
	_rest()
	var worker: Villager = await _loaded_cutter()
	map.selection_mgr.select_single(worker)
	await look_at_place(tc.global_position)
	tap_at(screen_of(tc.global_position))
	expect(bool(worker.get("_dropoff_route_active")), "a tap on the Town Center does not bring the wood in")
	expect(await step_until(func() -> bool: return worker.carried_amount == 0, 60.0), "the wood never arrives")
	expect(await step_until(func() -> bool: return worker.current_state == UnitBase.State.GATHERING, 60.0), "he does not go back to the trees")
	tc.bell_active = true
	map.selection_mgr.select_single(worker)
	tap_at(screen_of(tc.global_position))
	expect(worker._garrison_target == tc, "under the bell he does not hide")
	tc.bell_active = false
	worker.command_stop()


## A group sent to the wrong place: Undo gives each his own job back, with what
## he carries by then.
func _wrong_order() -> void:
	_rest()
	var crew: Array[Node2D] = []
	var jobs: Array[Node2D] = []
	for worker: Villager in own_villagers():
		var node: Node2D = map.get_nearest_reachable_resource_node("wood" if crew.size() % 2 == 0 else "food", worker.global_position, 0, {}, worker)
		expect(node != null and worker.command_gather(node), "no job for villager %d" % crew.size())
		worker.set_process(false)
		crew.append(worker)
		jobs.append(node)
	await look_at_place(tc.global_position)
	map.selection_mgr.select_many(crew)
	tap_at(open_ground())
	expect(crew.all(func(worker: Villager) -> bool: return worker.current_state == UnitBase.State.MOVING), "a tap on the ground does not move them")
	var first := crew[0] as Villager
	first.set("_cargo", {"wood": 5})
	first.carried_amount = 5
	var bank: Dictionary = ResourceManager.get_all_resources(0).duplicate()
	await wait(0.6)
	expect(undo_label() == "%d moved" % crew.size(), "Undo offers: %s" % undo_label())
	tap(&"undo:last")
	for index: int in crew.size():
		expect(crew[index].has_active_gather_order() and crew[index].gather_target == jobs[index], "villager %d does not get his job back" % index)
	expect(first.get_carried_resources() == {"wood": 5} and ResourceManager.get_all_resources(0) == bank, "Undo changed a load or the stocks")
	await wait(0.6)
	expect(undo_label() == "", "the same order can be undone twice")
	for worker: Villager in crew:
		worker.set_process(true)


## One tap calls out all who were hidden by hand, but never into a raid.
func _back_to_work() -> void:
	_rest()
	(main.deck_orders.handlers[&"field"] as FieldOrders).get("_hits").clear()
	var crew: Array[Villager] = own_villagers()
	for worker: Villager in crew:
		worker.command_gather(map.get_nearest_reachable_resource_node("wood", worker.global_position, 0, {}, worker))
	await step(4.0)
	for worker: Villager in crew:
		worker.command_garrison(tc)
	expect(await step_until(func() -> bool: return crew.all(func(worker: Villager) -> bool: return worker.current_state == UnitBase.State.GARRISONED), 40.0), "they do not hide")
	expect(await step_until(func() -> bool: return "Back to work" in notices(), 12.0), "nobody offers to call %d hidden villagers: %s" % [crew.size(), notices()])
	await wait(0.8)
	# Raiders come while the thumb rests on the card.
	touch(0, center(&"field:bell"), true)
	var raider: UnitBase = spawn(UnitData.UnitType.INFANTRY, 1, Vector2i(3, 3))
	raider.set_process(false)
	await frames(2)
	touch(0, center(&"field:bell"), false)
	expect(crew.all(func(worker: Villager) -> bool: return worker.current_state == UnitBase.State.GARRISONED), "they were sent into the raid")
	expect(await step_until(func() -> bool: return "Back to work" not in notices(), 12.0), "the offer stays though raiders are at home")
	kill(raider)
	expect(await step_until(func() -> bool: return "Back to work" in notices(), 40.0), "after the raid the offer does not come back")
	await wait(0.8)
	tap(&"field:bell")
	expect(crew.all(func(worker: Villager) -> bool: return worker.has_active_gather_order() and worker.carried_resource_type == "wood"), "they do not go back to their trees")
	_rest()


func _idle_town() -> void:
	var queue: ProductionQueue = tc.get_production_queue()
	queue.cancel_all()
	expect(await step_until(func() -> bool: return _economy.count_wasted_town_centers() > 0, 8.0), "a Town Center that trains nobody is not idle")
	queue.enqueue_unit(UnitData.UnitType.VILLAGER)
	expect(await step_until(func() -> bool: return _economy.count_wasted_town_centers() == 0, 4.0), "it trains and counts as idle")
	queue.cancel_all()


## Who finds no more food starts a Farm, always at home, never into danger.
func _home_farm() -> void:
	_rest()
	var fog: Node = map.fog_of_war
	fog.reveal_all()
	fog.set_process(false)
	main.set_process(false)
	var camp: BuildingBase = main._spawn_building(BuildingData.BuildingType.RESOURCE_CAMP, 0, Vector2i(38, 40))
	camp.complete_instantly()
	expect(_economy.find_site(FARM, 0, [camp]) != null, "this case needs room beside the Camp")
	var worker := spawn_at(UnitData.UnitType.VILLAGER, 0, free_tile(Vector2i(37, 40))) as Villager
	for node: ResourceNode in map.resource_nodes.values():
		if node.resource_type == "food":
			node.remaining = 0
	for animal: WildlifeNode in map.get_wildlife_nodes():
		animal.remaining = 0
	ResourceManager._player_resources[0]["food"] = 0
	ResourceManager._player_resources[0]["wood"] = 1000
	var wood: int = ResourceManager.get_resource(0, "wood")
	_economy._maybe_found_farm(worker)
	var farm: BuildingBase = main._player_buildings[0].back()
	expect(farm.building_type == FARM and worker.build_target == farm and worker.has_active_build_order(), "he starts no Farm")
	expect(map.world_to_tile(farm.global_position).distance_to(tc_tile()) <= 9.0, "the Farm lies at %s, home at %s" % [map.world_to_tile(farm.global_position), tc_tile()])
	expect(ResourceManager.get_resource(0, "wood") == wood - int(BuildingData.get_building_cost(FARM, 0)["wood"]), "the Farm cost %d wood" % (wood - ResourceManager.get_resource(0, "wood")))
	var price: int = int(BuildingData.get_building_cost(FARM, 0)["wood"])
	expect(line() == "No food in reach: a Farm, %d wood." % price, "nothing names its price: %s" % line())
	# A second one, and one Undo for each.
	var other := spawn_at(UnitData.UnitType.VILLAGER, 0, free_tile(Vector2i(37, 41))) as Villager
	expect(_economy._maybe_found_farm(other), "no second Farm")
	expect(ResourceManager.get_resource(0, "wood") == wood - 2 * price and undo_label() == "Farm", "the second Farm: Undo '%s', %d of %d wood" % [undo_label(), ResourceManager.get_resource(0, "wood"), wood])
	deck.undo.pop()
	expect(ResourceManager.get_resource(0, "wood") == wood - price and is_instance_valid(farm) and worker.build_target == farm, "Undo takes back more than the last one")
	expect(not _economy._maybe_found_farm(other) and ResourceManager.get_resource(0, "wood") == wood - price, "after Undo he starts the next one")
	expect(undo_label() == "Farm", "the first has no Undo left")
	deck.undo.pop()
	expect(ResourceManager.get_resource(0, "wood") == wood, "the first is not taken back")
	remove([other])
	tc.bell_active = true
	expect(_economy._home_farm_site(0) == null, "a Farm while the bell rings")
	tc.bell_active = false
	var spot: Vector2i = free_tile(tc_tile() + Vector2i(5, 2))
	var raider: UnitBase = spawn_at(UnitData.UnitType.INFANTRY, 1, spot)
	raider.set_process(false)
	expect(_economy._home_farm_site(0) == null, "a Farm beside a raider")
	fog.set_debug_tile_state(spot, MapData.FogState.EXPLORED)
	expect(_economy._home_farm_site(0) != null, "a raider nobody sees gives himself away")
	remove([raider])
	var second: BuildingBase = main._spawn_building(BuildingData.BuildingType.TOWN_CENTER, 0, Vector2i(60, 50))
	second.complete_instantly()
	for dy: int in range(-10, 13):
		for dx: int in range(-10, 13):
			fog.set_debug_tile_state(tc_tile() + Vector2i(dx, dy), MapData.FogState.EXPLORED)
	expect(_economy._home_farm_site(0) == null, "without room at home the Farm goes somewhere else")
	fog.set_process(true)
	main.set_process(true)
