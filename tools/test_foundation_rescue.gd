extends "res://tools/test_foundation_rescue_ui.gd"
## Real Main, roster, navigation and network adapters. Synthetic obstructions
## isolate a closer idle worker. Both owner snapshots cross a JSON boundary.

const NETWORK := preload("res://scripts/network/network_match.gd")


func _run() -> void:
	AudioManager.set_all_enabled(false)
	NetworkSession.set_process(false)
	NetworkSession.set_physics_process(false)
	await _start_match(Vector2i(844, 390))
	_main.process_mode = Node.PROCESS_MODE_DISABLED
	_selection.select_single(_workers[0])
	var farm := _place(BuildingData.BuildingType.FARM)
	var house := _place(BuildingData.BuildingType.HOUSE)
	if farm != null and house != null:
		_check_protected(farm, house)
		_check_routes(farm)
		_check_authority(farm, house)
		_check_blocked_snapshot(farm)
	NetworkSession.online = false
	NetworkSession.server_mode = false
	NetworkSession.player_slot = 0
	_main.free()
	await get_tree().process_frame
	for failure: String in _failures:
		push_error("[FAIL] foundation_rescue: " + failure)
	if _failures.is_empty():
		print("[PASS] foundation_rescue: guarded jobs, reachable dispatch, cargo, stowed builders, both authority seats, Undo and owner-only replicas")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _rescue_action(site: BuildingBase, player: int = 0) -> Dictionary:
	for action: Dictionary in site.get_context_actions(player):
		if FoundationRescue.is_action(action.id): return action
	return {}


func _check_protected(farm: BuildingBase, house: BuildingBase) -> void:
	var town: BuildingBase = _main._player_town_center
	var bank := ResourceManager.get_all_resources(0).duplicate()
	var first := _workers[0]
	_expect(_rescue_action(house).is_empty() and not house.perform_context_action(0, SEND).is_empty(), "travel counts as assigned")
	first.take_damage(1)
	_expect(first.is_auto_recovering() and _rescue_action(house).is_empty(), "retreat preserves the construction job")
	_expect(first.command_garrison(town) and _rescue_action(house).is_empty(), "inbound preserves the job")
	_expect(Garrison.enter(town, first) and not first.is_inside_tree(), "builder physically stowed")
	_expect(_rescue_action(house).is_empty() and not house.perform_context_action(0, SEND).is_empty(), "stowed builder still assigned")
	Garrison.eject(town, first)
	_expect(first.has_active_build_order() and first.build_target == house, "ejection restores original order")
	var destination := town.global_position + Vector2(80, 30)
	var wood: Node2D = _map.get_nearest_reachable_resource_node("wood", first.global_position, 0)
	_workers[1].command_move(destination)
	_expect(_workers[2].command_gather(wood) and _workers[2].enqueue_order({"kind": "move", "position": destination}), "gather then move")
	var raider: UnitBase = _main._spawn_unit(UnitData.UnitType.INFANTRY, 1, _workers[3].global_position + Vector2(20, 0))
	_workers[3].command_attack(raider)
	_expect(_workers[3].current_state == UnitBase.State.ATTACKING, "explicit attack active")
	_expect(_workers[4].command_garrison(town), "another worker inbound")
	_expect(_rescue_action(farm).get("disabled_reason") == "No worker" and not farm.perform_context_action(0, SEND).is_empty(), "no stealing from builders, movement, queued work, combat or shelter")
	_expect(_workers[1].move_target == destination and _workers[2].queued_orders.size() == 1 and first.build_target == house, "protected orders intact")
	Garrison.enter(town, _workers[4])
	_expect(not farm.perform_context_action(0, SEND).is_empty() and _workers[4].current_state == UnitBase.State.GARRISONED, "no pulling workers out of shelter")
	Garrison.eject(town, _workers[4])
	_workers[4].command_gather(wood)
	_workers[4].take_damage(1)
	_expect(_workers[4].is_auto_recovering() and not farm.perform_context_action(0, SEND).is_empty(), "do not cancel another villager's recovery")
	_workers[4].command_stop()
	_expect(Garrison.ring(town), "ring bell")
	_expect(_rescue_action(farm).get("disabled_reason") == "Bell active" and not farm.perform_context_action(0, SEND).is_empty() and town.bell_active, "no bell override")
	Garrison.release(town)
	for worker: Villager in _workers:
		worker.command_move(destination)
	var gatherer := _workers[1]
	_expect(gatherer.command_gather(wood), "ordinary gather accepted")
	gatherer.carried_amount = 4
	gatherer._cargo = {"wood": 4}
	var close_job: Node2D = gatherer.gather_target
	_expect(not farm.perform_context_action(0, SEND).is_empty(), "stale idle order cannot take a gatherer")
	var nested := func(_building: Node2D) -> void:
		_expect(not farm.perform_context_action(0, FoundationRescue.GATHER_ACTION).is_empty(), "no reentrant dispatch from building_started")
	gatherer.building_started.connect(nested, CONNECT_ONE_SHOT)
	_expect(farm.perform_context_action(0, FoundationRescue.GATHER_ACTION).is_empty() and _assigned(farm) == [gatherer], "one eligible woodcutter")
	var undo: Dictionary = _main._worker_order_undo.status(0)
	_expect(not farm.perform_context_action(0, FoundationRescue.GATHER_ACTION).is_empty() and _main._worker_order_undo.status(0).id == undo.id, "duplicate has no effect on Undo")
	_main._on_worker_order_undo(undo.id)
	_expect(gatherer.gather_target == close_job and gatherer.has_active_gather_order() and gatherer.get_carried_resources() == {"wood": 4}, "Undo restores exact job and current cargo")
	_expect(ResourceManager.get_all_resources(0) == bank, "dispatch and Undo preserve bank")
	_expect(gatherer.command_dropoff(town) and not farm.perform_context_action(0, SEND).is_empty(), "do not supersede manual drop-off")
	_expect(_rescue_action(farm, 1).is_empty() and not farm.perform_context_action(1, SEND).is_empty(), "wrong owner")
	GameManager.current_state = GameManager.GameState.PAUSED
	_workers[4].command_stop()
	_expect(not farm.perform_context_action(0, SEND).is_empty(), "paused")
	GameManager.current_state = GameManager.GameState.PLAYING


func _check_routes(site: BuildingBase) -> void:
	var grid: Pathfinding = _map.pathfinding
	var anchor: Vector2i = _map.world_to_tile(site.global_position)
	var home: Vector2 = _main._player_town_center.global_position
	for worker: Villager in _workers:
		worker.command_move(home)
	var near := _workers[0]
	var far := _workers[1]
	var other := _workers[2]
	# A 1-tile island cannot reach any construction edge.
	var island := anchor + Vector2i(4, 0)
	var saved := {}
	for y: int in range(-1, 2):
		for x: int in range(-1, 2):
			var tile := island + Vector2i(x, y)
			saved[tile] = not grid.is_walkable(tile)
			grid.set_solid(tile, tile != island)
	near.global_position = _map.tile_to_world(island)
	near.command_stop()
	_expect(_rescue_action(site).get("disabled_reason") == "No route" and not site.perform_context_action(0, SEND).is_empty(), "no dispatch across sealed terrain")
	far.global_position = _map.tile_to_world(anchor + Vector2i(0, 7))
	other.global_position = _map.tile_to_world(anchor + Vector2i(0, 10))
	far.command_stop()
	other.command_stop()
	_expect(site.perform_context_action(0, SEND).is_empty() and _assigned(site) == [far], "skip the island and choose the closest reachable idle worker")
	for tile: Vector2i in saved: grid.set_solid(tile, saved[tile])
	_selection.select_single(other)
	_main._on_build_command(site)
	_expect(_assigned(site).size() == 2, "explicit manual order can still add a second builder")
	for worker: Villager in _workers:
		worker.command_stop()


func _check_authority(farm: BuildingBase, house: BuildingBase) -> void:
	var server := NETWORK.new()
	_main.add_child(server)
	server.main = _main
	server.game_map = _map
	NetworkSession.online = true
	NetworkSession.server_mode = true
	_map.fog_of_war.reveal_all()
	var away: BuildingBase = _main._spawn_building(BuildingData.BuildingType.HOUSE, 1, _map.map_generator.get_expansion_pocket_centers()[1])
	away.start_construction()
	house.complete_instantly()
	for unit: UnitBase in _main._player_units[1]: unit.command_stop()
	server._register_server_entities()
	var sites: Array[BuildingBase] = [farm, away]
	var captures: Array[Dictionary] = []
	for slot: int in 2:
		var site := sites[slot]
		var id := NetworkSession.entity_id(site)
		var bank := ResourceManager.get_all_resources(slot).duplicate()
		var command := {"command": "building_action", "target": id, "action": SEND}
		var packet: Dictionary = server._snapshot_for(slot)
		var offers: Dictionary = packet.ext[FoundationRescue.SECTION]
		_expect(offers == {str(id): FoundationRescue.Offer.IDLE}, "only own abandoned site and availability, seat %d" % slot)
		packet.actors = packet.actors.filter(func(actor: Dictionary) -> bool: return actor.id == id)
		captures.append(JSON.parse_string(JSON.stringify(packet)))
		for invalid: Variant in [false, 1, 2.0, [], {}, null]:
			_expect(_main.ext.run_command("building_action", slot, {"action": invalid, "target": id}, [], site, Vector2.ZERO) == "Invalid order", "reject non-string action before comparing")
		_expect(not server.execute_command(1 - slot, command).is_empty(), "opponent cannot send")
		var gather_order := command.merged({"action": FoundationRescue.GATHER_ACTION}, true)
		_expect(not server.execute_command(slot, gather_order).is_empty(), "forged Gatherer cannot bypass idle priority")
		var villagers: Array = _main._player_units[slot].filter(func(unit: UnitBase) -> bool: return unit is Villager)
		for villager: Villager in villagers:
			villager.command_move(site.global_position)
		_expect(FoundationRescue._snapshot(slot)[str(id)] == FoundationRescue.Offer.BUSY, "protected jobs disable the owner preview")
		var worker: Villager = villagers[0]
		var wood: Node2D = _map.get_nearest_reachable_resource_node("wood", worker.global_position, slot)
		_expect(worker.command_gather(wood), "authority gather job")
		_expect(FoundationRescue._snapshot(slot)[str(id)] == FoundationRescue.Offer.GATHERER, "owner preview switches to Gatherer")
		_expect(not server.execute_command(slot, command).is_empty() and worker.gather_target == wood and worker.has_active_gather_order(), "stale Idle request cannot take a Gatherer")
		_expect(server.execute_command(slot, gather_order).is_empty() and worker.build_target == site, "current Gatherer offer accepted")
		_expect(server.execute_command(slot, {"command": "undo_workers", "undo_id": _main._worker_order_undo.status(slot).id}).is_empty(), "gatherer Undo")
		for villager: Villager in villagers:
			villager.command_stop()
		_expect(not server.execute_command(slot, command.merged({"target": id + 0.5}, true)).is_empty(), "invalid target cannot round down to a real site")
		_expect(not server.execute_command(slot, command.merged({"target": NetworkSession.entity_id(house)}, true)).is_empty(), "completed structure rejected")
		_expect(server.execute_command(slot, command).is_empty(), "owner dispatch")
		var undo: Dictionary = _main._worker_order_undo.status(slot)
		_expect(not server.execute_command(slot, command).is_empty() and _main._worker_order_undo.status(slot).id == undo.id, "repeat rejected")
		server.reset_recipient(slot)
		var staffed: Dictionary = server._snapshot_for(slot)
		_expect(staffed.ext[FoundationRescue.SECTION].is_empty() and staffed.worker_undo.count == 1, "rejoin has current staffing and one Undo")
		_expect(server._snapshot_for(1 - slot).worker_undo.is_empty(), "no opponent Undo")
		_expect(server.execute_command(slot, {"command": "undo_workers", "undo_id": undo.id}).is_empty() and FoundationRescue.needs_builder(site), "restore authority job")
		_expect(ResourceManager.get_all_resources(slot) == bank, "no network debit or refund")
		if slot == 1:
			var opponent: Dictionary = server._snapshot_for(0)
			var visible: Array = opponent.actors.filter(func(actor: Dictionary) -> bool: return actor.id == id)
			_expect(visible.size() == 1 and not opponent.ext[FoundationRescue.SECTION].has(str(id)), "even visible enemy has no staffing detail")
	away.queue_free()
	_expect(not server.execute_command(1, {"command": "building_action", "target": int(away.get_meta("network_id")), "action": SEND}).is_empty(), "vanished target")
	NetworkSession.server_mode = false
	for slot: int in 2:
		NetworkSession.player_slot = slot
		var client := NETWORK.new()
		_main.add_child(client)
		client.main = _main
		client.game_map = _map
		var packet := captures[slot]
		var id := int(packet.actors[0].id)
		client.apply_snapshot(packet)
		var replica: BuildingBase = client.entities[id]
		_expect(replica.player_owner == 0 and _rescue_action(replica).get("desc") == "Idle worker", "owner remapped, seat %d" % slot)
		_expect(not replica.perform_context_action(0, SEND).is_empty(), "inert replica cannot assign")
		packet.ext[FoundationRescue.SECTION] = {}
		client.apply_snapshot(packet)
		_expect(_rescue_action(replica).is_empty() and _hud._building_purpose(replica) == "Building 0%", "cleared snapshot never infers missing labor")
		client._remove_replica(id)
		client.free()


func _check_blocked_snapshot(farm: BuildingBase) -> void:
	# Forty workers on their own island. All 24 foundations have open work
	# edges across the channel, so missing space cannot short-circuit routes.
	NetworkSession.server_mode = true
	farm.complete_instantly()
	var grid: Pathfinding = _map.pathfinding
	grid.set_area_solid(Vector2i.ZERO, Vector2i(MapData.MAP_WIDTH, MapData.MAP_HEIGHT), false)
	grid.set_area_solid(Vector2i(2, 2), Vector2i(10, 7))
	grid.set_area_solid(Vector2i(3, 3), Vector2i(8, 5), false)
	for index: int in 40:
		var position: Vector2 = _map.tile_to_world(Vector2i(3 + index % 8, 3 + floori(index / 8.0)))
		if index >= _workers.size():
			_workers.append(_main._spawn_unit(UnitData.UnitType.VILLAGER, 0, position, null, true))
		_workers[index].global_position = position
		_workers[index].command_stop()
	var sample: BuildingBase
	for index: int in 24:
		var anchor := Vector2i(30 + index % 6 * 5, 30 + floori(index / 6.0) * 5)
		var site: BuildingBase = _main._spawn_building(BuildingData.BuildingType.HOUSE, 0, anchor)
		site.start_construction()
		if index == 0: sample = site
	var server := NETWORK.new()
	_main.add_child(server)
	server.main = _main
	server.game_map = _map
	server._register_server_entities()
	PerfProbe.reset()
	PerfProbe.on = true
	var timings: Array[int] = []
	for tick: int in 20:
		var started := Time.get_ticks_usec()
		var offers := FoundationRescue._snapshot(0)
		timings.append(Time.get_ticks_usec() - started)
		_expect(offers.size() == 24 and offers.values().all(func(s: int) -> bool: return s == FoundationRescue.Offer.BLOCKED), "all sites blocked")
	PerfProbe.on = false
	var calls := int(PerfProbe.calls.get(&"path.work", 0))
	_expect(calls == 0, "no per-worker route searches for blocked walkable starts")
	var cold := timings.pop_front() as int
	timings.sort()
	print("RESCUE_SNAPSHOT 40 workers x 24 sites x 20 ticks: work_paths=", calls, " cold_us=", cold, " warm_median_us=", timings[9], " warm_max_us=", timings.back())
	grid.set_solid(Vector2i(11, 5), false)
	var open := FoundationRescue._snapshot(0)
	_expect(open.size() == 24 and open.values().all(func(s: int) -> bool: return s == FoundationRescue.Offer.IDLE), "opening the channel immediately updates all offers")
	var id := NetworkSession.entity_id(sample)
	var command := {"command": "building_action", "action": SEND, "target": id}
	grid.set_solid(Vector2i(11, 5))
	_expect(not server.execute_command(0, command).is_empty() and _assigned(sample).is_empty(), "closed route rechecked at dispatch")
	# A footprint can solidify under a villager. The canonical bounded start
	# recovery must be honored without repeating it every snapshot.
	grid.set_solid(Vector2i(6, 5))
	for worker: Villager in _workers:
		worker.global_position = _map.tile_to_world(Vector2i(6, 5))
	PerfProbe.reset()
	PerfProbe.on = true
	for tick: int in 4:
		var current := FoundationRescue._snapshot(0)
		_expect(current[str(id)] == FoundationRescue.Offer.BLOCKED, "displaced worker cannot leave island")
	PerfProbe.on = false
	_expect(int(PerfProbe.calls.get(&"path.work", 0)) <= 24, "displaced workers share one recovery check per start and site")
	grid.set_solid(Vector2i(11, 5), false)
	_expect(FoundationRescue._snapshot(0)[str(id)] == FoundationRescue.Offer.IDLE, "recovery cache invalidates when a route opens")
	_expect(server.execute_command(0, command).is_empty() and _assigned(sample).size() == 1, "reachable displaced worker can take the job")
