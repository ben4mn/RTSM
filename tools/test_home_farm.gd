extends "res://tools/garrison_fixture.gd"
## A clear, contested food drop-off must never draw smart Farms away from home.

const FARM := BuildingData.BuildingType.FARM


func run_cases() -> void:
	case_name = "home_farm"
	await step(0.5)
	var economy: TouchEconomy = TouchEconomy.of(main)
	var overview: StrategyOverview = main.hud.get("_strategy_overview") as StrategyOverview
	map.selection_mgr.deselect_all()
	map.fog_of_war.reveal_all()
	var camp: BuildingBase = main._spawn_building(BuildingData.BuildingType.RESOURCE_CAMP, 0, Vector2i(38, 40))
	camp.complete_instantly()
	var front: Variant = economy.find_site(FARM, 0, [camp])
	expect(front != null, "the remote food drop-off has room for a Farm")
	if front == null:
		return
	var camp_tile: Vector2i = map.world_to_tile(camp.global_position)
	spawn_at(UnitData.UnitType.INFANTRY, 1, free_tile(camp_tile + Vector2i(3, 3)))
	for worker: Villager in own_villagers():
		worker.command_stop()
	var remote: Villager = main.get_node("StrategyController").call("_first_worker_from", "idle")
	remote.global_position = map.tile_to_world(free_tile(camp_tile + Vector2i(-1, 0)))
	var wood: int = ResourceManager.get_resource(0, "wood")
	var cost: int = BuildingData.get_building_cost(FARM, 0).wood

	overview.farm_requested.emit()
	_check_home_farm(1)
	expect(not remote.has_active_build_order(), "Workers > Farm prefers an idle worker at home")
	expect(economy._undo_toast.contains("undo"), "the one-tap Farm still offers Undo")

	# Exhaust natural food with the whole map in sight so there is no unseen
	# patch to revisit. The least-cargo idle worker is still beside the camp.
	for node: ResourceNode in map.resource_nodes.values():
		if node.resource_type == "food":
			node.remaining = 0
	for animal: WildlifeNode in map.get_wildlife_nodes():
		animal.remaining = 0
	overview.allocation_requested.emit("idle", "food")
	_check_home_farm(2)
	expect(remote.has_active_build_order(), "+Food keeps the requested source worker")

	var former_gatherer := spawn_at(UnitData.UnitType.VILLAGER, 0, free_tile(camp_tile + Vector2i(0, -1))) as Villager
	ResourceManager._player_resources[0]["food"] = 0
	var job: Dictionary = {"resource": "food", "worked_at": GameManager.game_time}
	economy._jobs[former_gatherer.get_instance_id()] = job
	economy._maybe_found_farm(former_gatherer, job)
	_check_home_farm(3)
	expect(former_gatherer.has_active_build_order(), "the exhausted food worker builds its own Farm")
	overview.farm_requested.emit()
	_check_home_farm(4)
	expect(ResourceManager.get_resource(0, "wood") == wood - 4 * cost, "four smart Farms each cost one Farm's wood")

	wood = ResourceManager.get_resource(0, "wood")
	tc.bell_active = true
	overview.farm_requested.emit()
	expect(main._placement_active and main._placement_type == FARM, "under the bell a Farm tap opens manual placement")
	expect(ResourceManager.get_resource(0, "wood") == wood, "the ghost spends nothing")
	tc.bell_active = false
	# Explicitly choosing the same distant camp is still legal.
	expect(main._building_placement.show_found_space(front), "the player can choose the remote site")
	main._on_confirm_placement()
	var placed: BuildingBase = main._player_buildings[0].back()
	expect(placed.building_type == FARM and map.world_to_tile(placed.global_position) == front, "manual confirmation respects the exact chosen tile")
	expect(ResourceManager.get_resource(0, "wood") == wood - cost, "manual confirmation pays once")

	var raid_tile: Vector2i = free_tile(tc_tile() + Vector2i(5, 2))
	spawn_at(UnitData.UnitType.INFANTRY, 1, raid_tile)
	expect(economy._home_farm_site(0) == null, "a visible home raider blocks the smart order")
	map.fog_of_war.set_debug_tile_state(raid_tile, MapData.FogState.EXPLORED)
	expect(economy._home_farm_site(0) != null, "a hidden raider does not block visible sites")

	# Leave the camp and a later expansion visible but hide all home sites.
	var expansion: BuildingBase = main._spawn_building(BuildingData.BuildingType.TOWN_CENTER, 0, Vector2i(60, 50))
	expansion.complete_instantly()
	for dy: int in range(-10, 13):
		for dx: int in range(-10, 13):
			map.fog_of_war.set_debug_tile_state(tc_tile() + Vector2i(dx, dy), MapData.FogState.EXPLORED)
	expect(economy._home_farm_site(0) == null, "a hidden home ring never falls back to an expansion, field or camp")


func _check_home_farm(count: int) -> void:
	expect(main._count_player_buildings_of_type(0, FARM) == count, "Farm %d creates one foundation" % count)
	var farm: BuildingBase = main._player_buildings[0].back()
	expect(farm.building_type == FARM and map.world_to_tile(farm.global_position).distance_to(tc_tile()) <= 9.0, "Farm %d is by the home Town Center" % count)
