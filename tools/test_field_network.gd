extends "res://tools/test_foundation_rescue_ui.gd"
## Exercise the server's ordinary place packet, including an army-only Recruit
## selection and explicit villager orders. Both seats use real map validation.

const NETWORK := preload("res://scripts/network/network_match.gd")
const STABLE := BuildingData.BuildingType.STABLE
const HOUSE := BuildingData.BuildingType.HOUSE

var _server := NETWORK.new()


func _run() -> void:
	AudioManager.set_all_enabled(false)
	NetworkSession.set_process(false)
	NetworkSession.set_physics_process(false)
	await _start_match(Vector2i(844, 390))
	_main.process_mode = Node.PROCESS_MODE_DISABLED
	_main.add_child(_server)
	_server.main = _main
	_server.game_map = _map
	NetworkSession.online = true
	NetworkSession.server_mode = true
	for owner: int in 2:
		_profile = "seat %d" % owner
		_check_seat(owner)
	NetworkSession.online = false
	NetworkSession.server_mode = false
	_main.free()
	await get_tree().process_frame
	for failure: String in _failures:
		push_error("[FAIL] field_network: " + failure)
	if _failures.is_empty():
		print("[PASS] field_network: both seats, paid army placement, preserved work, idle and gatherer fallback, explicit reassignment")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _packet(owner: int, kind: int, town: BuildingBase, unit: UnitBase) -> Dictionary:
	var site: Variant = TouchEconomy.of(_main).find_site(kind, owner, [town])
	_expect(site != null, "room for " + BuildingData.get_building_name(kind))
	if site == null:
		return {}
	var point: Vector2 = _map.tile_to_world(site)
	var packet := {"command": "place", "ids": [NetworkSession.entity_id(unit)], "type": kind, "position": [point.x, point.y]}
	return JSON.parse_string(JSON.stringify(packet))


func _paid(owner: int, packet: Dictionary, worker: Villager) -> void:
	var before: int = _main._player_buildings[owner].size()
	var bank := ResourceManager.get_all_resources(owner)
	var rival := ResourceManager.get_all_resources(1 - owner)
	var price := BuildingData.get_building_cost(int(packet.type), owner)
	for resource: String in price:
		bank[resource] -= price[resource]
	var result: String = _server.execute_command(owner, packet)
	_expect(result.is_empty(), "placement rejected: " + result)
	_expect(ResourceManager.get_all_resources(owner) == bank and ResourceManager.get_all_resources(1 - owner) == rival, "charge only the owner once")
	_expect(_main._player_buildings[owner].size() == before + 1, "one new foundation")
	var site: BuildingBase = _main._player_buildings[owner].back()
	_expect(site.building_type == int(packet.type) and site.state == BuildingBase.State.CONSTRUCTING and site.global_position == Vector2(packet.position[0], packet.position[1]), "foundation at confirmed spot")
	_expect(worker.has_active_build_order() and worker.build_target == site, "expected builder assigned")
	_expect(not _server.execute_command(owner, packet).is_empty() and ResourceManager.get_all_resources(owner) == bank, "repeat cannot buy occupied ground")


func _check_no_route(owner: int, packet: Dictionary, worker: Villager) -> void:
	# The only idle worker stands on a one-tile island well outside the
	# requested footprint. Occupancy at the building site remains unchanged.
	var original := worker.global_position
	var grid: Pathfinding = _map.pathfinding
	var anchor: Vector2i = _map.world_to_tile(Vector2(packet.position[0], packet.position[1]))
	var island := anchor + Vector2i(8 if anchor.x < MapData.MAP_WIDTH / 2 else -8, 0)
	var saved := {}
	for y: int in range(-1, 2):
		for x: int in range(-1, 2):
			var tile := island + Vector2i(x, y)
			saved[tile] = not grid.is_walkable(tile)
			grid.set_solid(tile, tile != island)
	worker.command_stop()
	worker.global_position = _map.tile_to_world(island)
	var bank := ResourceManager.get_all_resources(owner)
	_expect(_server.execute_command(owner, packet) == "No worker can reach this site", "distinguish an unreachable worker from a busy roster")
	_expect(worker.current_state == UnitBase.State.IDLE and ResourceManager.get_all_resources(owner) == bank, "no route means no order or cost")
	worker.global_position = original
	for tile: Vector2i in saved:
		grid.set_solid(tile, saved[tile])


func _check_opening(owner: int, crew: Array[Villager]) -> void:
	var initial := _server._automatic_builders(owner)
	_expect(not initial.is_empty() and initial[0].has_active_gather_order(), "opening gatherers available")
	var delivered := {}
	for worker: Villager in crew:
		worker.resource_deposited.connect(func(_kind: String, _amount: int) -> void:
			delivered[worker.get_instance_id()] = true, CONNECT_ONE_SHOT)
	var saw_delivery := false
	for tick: int in 1200:
		for worker: Villager in crew:
			worker._process(0.05)
			if not saw_delivery and worker.is_returning_resources():
				_expect(worker not in _server._automatic_builders(owner), "protect the delivery trip")
				saw_delivery = true
		if delivered.size() >= 2:
			for worker: Villager in _server._automatic_builders(owner):
				if worker.has_active_gather_order() and delivered.has(worker.get_instance_id()):
					_expect(saw_delivery, "observed delivery in motion")
					return
	_expect(false, "opening gatherers can build again after two deliveries")


func _check_seat(owner: int) -> void:
	var town: BuildingBase = _main._player_buildings[owner][0]
	GameManager.players[owner].age = 3
	GameManager.increase_population_cap(owner, 10)
	ResourceManager.initialize_player(owner, {"food": 500, "wood": 500, "gold": 500})
	var crew: Array[Villager] = []
	for unit: UnitBase in _main._player_units[owner]:
		if unit is Villager:
			crew.append(unit)
	_check_opening(owner, crew)
	for worker: Villager in crew:
		worker.command_stop()
	while crew.size() < 6:
		crew.append(_main._spawn_unit(UnitData.UnitType.VILLAGER, owner, crew[0].global_position))
	var soldier: UnitBase = _main._spawn_unit(UnitData.UnitType.INFANTRY, owner, crew[0].global_position)
	_server._register_server_entities()
	var initial := _packet(owner, HOUSE, town, crew[0])
	if initial.is_empty(): return
	_paid(owner, initial, crew[0])
	var old_site: BuildingBase = crew[0].build_target
	_expect(Garrison.enter(town, crew[1]), "stowed")
	crew[2]._begin_recovery()
	var wood: Node2D = _map.get_nearest_reachable_resource_node("wood", crew[3].global_position, owner)
	_expect(crew[3].command_gather(wood) and crew[3].enqueue_order({"kind": "move", "position": town.global_position}), "gather then move")
	_expect(crew[4].command_garrison(town), "shelter inbound")
	for i: int in range(5, crew.size()):
		crew[i].command_move(town.global_position + Vector2(128, 32))
	var packet := _packet(owner, STABLE, town, soldier)
	if packet.is_empty(): return
	var bank := ResourceManager.get_all_resources(owner)
	var count: int = _main._player_buildings[owner].size()
	_expect(_server.execute_command(owner, packet).contains("No free worker"), "refuse when every job is protected")
	var stale := packet.duplicate(true)
	stale.ids = [NetworkSession.entity_id(crew[1]), NetworkSession.entity_id(crew[2])]
	_expect(not _server.execute_command(owner, stale).is_empty(), "stale worker selection cannot pull from shelter or recovery")
	_expect(ResourceManager.get_all_resources(owner) == bank and _main._player_buildings[owner].size() == count, "no worker means no debit or foundation")
	_expect(crew[4]._garrison_target == town and crew[5].current_state == UnitBase.State.MOVING, "shelter route and movement intact")
	_check_no_route(owner, packet, crew[5])
	_expect(crew[4].command_gather(wood), "ordinary gatherer available")
	crew[4]._process(0.05)
	_expect(not crew[4].get_remaining_navigation_path().is_empty() and crew[4].has_active_gather_order(), "worker traveling to gather")
	town.bell_active = true
	_expect(_server.execute_command(owner, packet).contains("All clear"), "automatic placement respects an active Town Bell")
	town.bell_active = false
	ResourceManager.try_spend(owner, bank)
	_expect(_server.execute_command(owner, packet) == "Not enough resources", "recheck affordability")
	_expect(crew[5].current_state == UnitBase.State.IDLE and _main._player_buildings[owner].size() == count, "rejected placement assigns nobody")
	ResourceManager.refund(owner, bank)
	_paid(owner, packet, crew[5])
	_expect(crew[4].has_active_gather_order(), "idle worker chosen ahead of gatherer")
	var second := _packet(owner, HOUSE, town, soldier)
	if second.is_empty(): return
	_paid(owner, second, crew[4])
	_expect(crew[0].build_target == old_site and crew[0].has_active_build_order(), "original builder kept working")
	_expect(not crew[1].is_inside_tree() and crew[1].current_state == UnitBase.State.GARRISONED and crew[2].is_auto_recovering(), "shelter and recovery preserved")
	_expect(crew[3].queued_orders.size() == 1 and crew[3].gather_target == wood, "queued gather job intact")
	var explicit := _packet(owner, HOUSE, town, crew[0])
	if not explicit.is_empty():
		_paid(owner, explicit, crew[0])
		_expect(crew[0].build_target != old_site, "explicit order moves the selected builder")
	Garrison.eject(town, crew[1])
