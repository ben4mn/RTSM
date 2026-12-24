extends "res://tools/garrison_fixture.gd"
## Server job poll and guest snapshot in a seeded match, without sockets.

const NETWORK := preload("res://scripts/network/network_match.gd")
const FARM := BuildingData.BuildingType.FARM


func run_cases() -> void:
	case_name = "network_home_farm"
	NetworkSession.online = true
	NetworkSession.server_mode = true
	_check_guest_farm()
	NetworkSession.server_mode = false
	NetworkSession.online = false


func _check_guest_farm() -> void:
	var town := GameManager.get_age_up_town_center(1) as BuildingBase
	expect(town != null, "guest has a Town Center")
	if town == null:
		return
	var pocket: Vector2i = map.map_generator._mirror_tile(map.map_generator.get_expansion_pocket_centers()[0])
	var camp: BuildingBase = main._spawn_building(BuildingData.BuildingType.RESOURCE_CAMP, 1, pocket)
	camp.complete_instantly()
	# A camp earlier in the roster and nearer to the worker must still lose.
	var roster: Array = main._player_buildings[1]
	roster.erase(camp)
	roster.push_front(camp)
	var worker := spawn_at(UnitData.UnitType.VILLAGER, 1, free_tile(pocket + Vector2i(-1, 1))) as Villager
	ResourceManager._player_resources[1].food = 0
	var host_bank: Dictionary = ResourceManager.get_all_resources(0)
	var guest_wood: int = ResourceManager.get_resource(1, "wood")
	var cost: int = int(BuildingData.get_building_cost(FARM, 1).wood)
	var economy: TouchEconomy = TouchEconomy.of(main)
	# No food anywhere near home.
	for node: ResourceNode in map.resource_nodes.values():
		if node.resource_type == "food":
			node.remaining = 0
	for animal: WildlifeNode in map.get_wildlife_nodes():
		animal.remaining = 0
	# All others are at the trees, so food is what lacks hands.
	for unit: Variant in main._player_units[1]:
		if unit is Villager and unit != worker:
			unit.command_gather(map.get_nearest_reachable_resource_node("wood", unit.global_position, 1, {}, unit))
	economy._jobs[worker.get_instance_id()] = {"resource": "food", "position": worker.global_position}
	economy._remember_jobs()
	expect(worker.build_target == null, "he has only just stopped working")
	GameManager.game_time += TouchEconomy.STANDS_SECONDS
	economy._remember_jobs()
	var farm := worker.build_target as BuildingBase
	expect(farm != null and farm.player_owner == 1 and farm.building_type == FARM and farm.state == BuildingBase.State.CONSTRUCTING, "guest worker starts its own Farm")
	if farm == null:
		return
	var home := Rect2i(map.world_to_tile(town.global_position), town.footprint)
	var plot := Rect2i(map.world_to_tile(farm.global_position), farm.footprint)
	expect(home.grow(TouchEconomy.SITE_SEARCH_RADIUS + 1).intersects(plot), "guest Farm is on the home ring")
	expect(not plot.grow(TouchEconomy.SITE_SEARCH_RADIUS + 1).has_point(pocket), "guest Farm is away from the remote camp")
	var server: Node = NETWORK.new()
	main.add_child(server)
	server.setup(main)
	server._register_server_entities()
	var packet: Dictionary = server._snapshot_for(1)
	var farm_id: int = NetworkSession.entity_id(farm)
	expect(packet.actors.any(func(actor: Dictionary) -> bool:
		return actor.id == farm_id and actor.owner == 1 and actor.type == FARM and Vector2(actor.x, actor.y).is_equal_approx(farm.global_position)
	), "guest snapshot contains the Farm at its authoritative position")
	expect(packet.bank.wood == guest_wood - cost, "guest pays for exactly one Farm")
	expect(ResourceManager.get_all_resources(0) == host_bank, "host pays nothing")
	# Keep a second food worker at the camp, outside the bell's shelter radius.
	var waiting := spawn_at(UnitData.UnitType.VILLAGER, 1, free_tile(pocket + Vector2i(-2, 1))) as Villager
	waiting.command_stop()
	town.bell_active = true
	economy._maybe_found_farm(waiting, {"resource": "food"})
	expect(waiting.build_target == null and ResourceManager.get_resource(1, "wood") == guest_wood - cost, "guest bell blocks a second automatic Farm without spending")
	town.bell_active = false
