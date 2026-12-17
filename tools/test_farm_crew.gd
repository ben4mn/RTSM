extends "res://tools/garrison_fixture.gd"
## Recreate the four quick Workers > Farm taps with all three miners closer
## than the four food workers. No simulation tick between taps.

const FARM := BuildingData.BuildingType.FARM
var controller: Node
var overview: StrategyOverview


func boot() -> bool:
	GameManager.selected_map_seed = 1610
	GameManager.selected_map_archetype = MapData.MapArchetype.OPEN_PLAINS
	GameManager.selected_civilization = CivilizationData.Civilization.CROWNLANDS
	get_window().size = Vector2i(844, 390)
	get_window().content_scale_size = get_window().size
	return await super.boot()


func run_cases() -> void:
	case_name = "farm_crew"
	await step(0.5)
	map.selection_mgr.deselect_all()
	map.fog_of_war.reveal_all()
	controller = main.get_node("StrategyController")
	overview = main.hud.get("_strategy_overview")
	var workers := own_villagers()
	while workers.size() < 9:
		workers.append(spawn(UnitData.UnitType.VILLAGER, 0, Vector2i(5, 2)) as Villager)
	var food: Node2D = map.get_nearest_resource_node("food", tc.global_position, 0)
	var gold: Node2D = map.get_nearest_resource_node("gold", tc.global_position, 0)
	var wood: Node2D = map.get_nearest_resource_node("wood", tc.global_position, 0)
	var near: Vector2 = map.tile_to_world(free_tile(tc_tile() + Vector2i(4, 2)))
	var far: Vector2 = map.tile_to_world(free_tile(tc_tile() + Vector2i(10, 2)))
	for index: int in workers.size():
		var worker := workers[index]
		worker.command_stop()
		worker.global_position = near if index < 3 else far
		expect(worker.command_gather(gold if index < 3 else (food if index < 7 else wood)), "assign worker %d" % index)

	var miner := workers[0]
	var cutter := workers[7]
	expect(_pick([miner, cutter, workers[8]]) in [cutter, workers[8]], "spare cutter keeps the last miner working")
	expect(_pick([cutter, miner, workers[1]]) in [miner, workers[1]], "spare miner keeps the last cutter working")
	cutter.command_stop()
	expect(_pick([workers[3], cutter]) == cutter, "local idle worker comes first")
	# +Food has its own source selection, even with an idle worker handy.
	var chosen: Villager = controller.call("_first_worker_from", "gold")
	overview.allocation_requested.emit("gold", "food")
	expect(chosen.get_economy_task() == "food" and cutter.current_state == UnitBase.State.IDLE, "+Food honors the explicit gold source")
	expect(chosen.command_gather(gold), "restore miner")
	cutter.global_position = map.tile_to_world(Vector2i(44, 44))
	expect(_pick([workers[3], cutter]) == workers[3], "no cross-map idle recall")
	cutter.global_position = far
	expect(cutter.command_gather(wood), "restore wood")
	workers[3].carried_amount = 3
	expect(_pick([workers[3], workers[4]]) == workers[4], "equal walk favors less cargo")
	workers[3].global_position = near
	expect(_pick([workers[4], workers[3]]) == workers[3], "shorter walk outranks cargo")
	workers[3].global_position = far

	var bank := ResourceManager.get_resource(0, "wood")
	var cost: int = BuildingData.get_building_cost(FARM, 0).wood
	for count: int in range(1, 5):
		overview.farm_requested.emit()
		expect(main._count_player_buildings_of_type(0, FARM) == count, "one new foundation per tap %d" % count)
		expect(ResourceManager.get_resource(0, "wood") == bank - count * cost, "one payment per tap %d" % count)
		expect(overview._feedback.text.contains("Food worker → Farm by Town Center"), "receipt identifies the switch")
	for index: int in workers.size():
		var worker := workers[index]
		if index >= 3 and index < 7:
			expect(worker.has_active_build_order(), "food worker %d builds" % index)
		else:
			expect(worker.gather_target == (gold if index < 3 else wood) and worker.has_active_gather_order(), "worker %d keeps income" % index)
	if not workers[3].has_active_build_order():
		return
	_guard_orders(workers)
	_client_choice(workers)


# Isolate each choice without advancing workers or changing ownership.
func _pick(roster: Array) -> Villager:
	var original: Array = main._player_units[0]
	main._player_units[0] = roster
	var result: Villager = controller.call("_free_farmer", tc)
	main._player_units[0] = original
	return result


func _guard_orders(workers: Array[Villager]) -> void:
	var farmer := workers[3]
	var plot := farmer.build_target as BuildingBase
	plot.complete_instantly()
	expect(farmer.command_gather(plot), "paid Farm reserved")
	expect(_pick([farmer, workers[0]]) == workers[0], "active farmer stays put")
	farmer.gather_target = null
	expect(_pick([farmer]) == null and plot.get_assigned_worker() == farmer, "plot reservation outlives the target pointer")
	var queued := workers[0]
	expect(queued.enqueue_order({"kind": "move", "position": tc.global_position}), "queue move after mining")
	var recovering := workers[1]
	recovering.take_damage(1.0)
	var fighter := workers[2]
	fighter.current_state = UnitBase.State.ATTACKING
	var mover := workers[7]
	mover.command_move(tc.global_position)
	var enemy := spawn(UnitData.UnitType.VILLAGER, 1, Vector2i(5, 2)) as Villager
	enemy.command_stop()
	expect(_pick([queued, recovering, fighter, mover, workers[4], enemy]) == null, "protect queue, recovery, combat, move, builder and foreign worker")
	expect(not queued.queued_orders.is_empty() and recovering.is_auto_recovering(), "choice leaves orders intact")
	var bank := ResourceManager.get_all_resources(0)
	tc.bell_active = true
	overview.farm_requested.emit()
	expect(main._placement_active and main._placement_type == FARM, "blocked ring keeps manual placement")
	expect(ResourceManager.get_all_resources(0) == bank, "manual preview is free")
	main._cancel_placement()
	tc.bell_active = false


func _client_choice(workers: Array[Villager]) -> void:
	# Recipient metadata and presentation only, without a socket or target IDs.
	NetworkSession.online = true
	var miner := workers[0]
	var food := workers[1]
	miner.command_stop()
	food.command_stop()
	for worker: Villager in [miner, food]:
		worker.current_state = UnitBase.State.GATHERING
		worker.set_meta("network_id", worker.get_instance_id())
		worker.set_meta("network_work", "gold" if worker == miner else "food")
		worker.gather_target = null
	food.apply_work_presentation([UnitActionPresentation.Action.FARM, 0.1, 1.0])
	expect(_pick([food, miner]) == miner, "client keeps a working farmer")
	food.set_meta("network_work", "wood")
	expect(_pick([food]) == null, "fresh Farm pose overrides a stale job")
	food.set_meta("network_work", "food")
	food.apply_work_presentation([])
	expect(_pick([food, miner]) == miner, "unknown food job may be delivering from a Farm")
	food.apply_work_presentation([UnitActionPresentation.Action.FORAGE, 0.1, 1.0])
	expect(_pick([food, miner]) == food, "client prefers a confirmed forager")
	food.set_meta("network_building", true)
	expect(_pick([food]) == null, "replica builder protected")
	food.set_meta("network_building", false)
	food.set_meta("network_recovering", true)
	expect(_pick([food]) == null, "replica recovery protected")
	food.set_meta("network_recovering", false)
	food.remove_meta("network_id")
	expect(_pick([food]) == null, "cannot submit an unregistered worker")
	NetworkSession.online = false
