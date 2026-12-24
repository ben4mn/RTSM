extends Node
## One frozen match, real producers, save codec and both network adapter seats.
## Commands and snapshots are exercised locally without opening sockets.

const NETWORK := preload("res://scripts/network/network_match.gd")
const CODEC := preload("res://scripts/main/solo_match_state.gd")
const INFANTRY := UnitData.UnitType.INFANTRY
const BARRACKS := BuildingData.BuildingType.BARRACKS
var main: Node
var checks := 0
var failures: Array[String] = []


func _ready() -> void:
	call_deferred("_run")


func _check(condition: bool, label: String) -> void:
	checks += 1
	if not condition: failures.append(label)


func _bank(owner: int, food: int, wood: int) -> void:
	ResourceManager.initialize_player(owner, {"food": food, "wood": wood, "gold": 334})


func _run() -> void:
	AudioManager.set_all_enabled(false)
	NetworkSession.set_process(false)
	NetworkSession.set_physics_process(false)
	GameManager.selected_map_seed = 1613
	GameManager.selected_map_archetype = MapData.MapArchetype.WOODLAND_FLANKS
	GameManager.selected_population_limit = 80
	GameManager.guided_opening_enabled = false
	main = load("res://scenes/main/main.tscn").instantiate()
	add_child(main)
	for frame: int in 900:
		if main.get("_building_placement") != null: break
		await get_tree().process_frame
	main.process_mode = Node.PROCESS_MODE_DISABLED
	GameManager.set_process(false)
	GameManager.current_state = GameManager.GameState.PLAYING
	EmergencyLevy.install(main)
	var sites: Array[Vector2i] = main.game_map.map_generator.get_expansion_pocket_centers()
	var home: BuildingBase = main._spawn_building(BARRACKS, 0, sites[0])
	var away: BuildingBase = main._spawn_building(BARRACKS, 1, sites[1])
	away.complete_instantly()
	GameManager.players[1].age = 2
	_bank(0, 200, 9)
	_check(not home.perform_context_action(0, EmergencyLevy.ACTION).is_empty(), "unfinished Barracks")
	home.complete_instantly()
	_check(not home.perform_context_action(0, EmergencyLevy.ACTION).is_empty(), "Dark Age")
	GameManager.players[0].age = 2
	_test_purchase(home)
	_test_defence(away)
	_test_limit(home, sites[0])
	_test_network([home, away])
	NetworkSession.online = false
	NetworkSession.server_mode = false
	NetworkSession.player_slot = 0
	main.queue_free()
	await get_tree().process_frame
	print(JSON.stringify({"test": "emergency_levy", "checks": checks, "failures": failures}))
	get_tree().quit(0 if failures.is_empty() else 1)


func _test_purchase(home: BuildingBase) -> void:
	var queue: ProductionQueue = home.get_production_queue()
	_check(not home.perform_context_action(1, EmergencyLevy.ACTION).is_empty(), "wrong owner")
	_check(not main._player_town_center.perform_context_action(0, EmergencyLevy.ACTION).is_empty(), "wrong building")
	home.research_id = "man_at_arms"
	_check(not queue.enqueue_levy(), "research")
	home.research_id = ""
	var reserved := GameManager.reserve_population(0, GameManager.players[0].population_cap - GameManager.get_committed_population(0))
	_check(reserved >= 0 and not queue.enqueue_levy(), "paid population counts")
	GameManager.release_population_reservation(reserved)
	_bank(0, 199, 9)
	_check(not queue.enqueue_levy(), "199 food")
	for wood: int in [10, 15, 19]:
		_bank(0, 200, wood)
		_check(not queue.enqueue_unit(INFANTRY), "ordinary training blocked at %d wood" % wood)
		_check(queue.enqueue_levy() and queue.get_paid_cost(0) == EmergencyLevy.COST, "levy available at %d wood" % wood)
		queue.cancel_last()
		_check(ResourceManager.get_all_resources(0) == {"food": 200, "wood": wood, "gold": 334}, "full levy refund at %d wood" % wood)
	_bank(0, 200, 20)
	_check(not queue.enqueue_levy(), "20 wood excludes levy")
	_check(queue.enqueue_unit(INFANTRY) and queue.get_paid_cost(0) == UnitData.get_unit_cost(INFANTRY, 0), "20 wood buys ordinary infantry")
	queue.cancel_last()
	_bank(0, 200, 9)
	GameManager.current_state = GameManager.GameState.PAUSED
	_check(not queue.enqueue_levy(), "paused match")
	GameManager.current_state = GameManager.GameState.PLAYING
	_check(not queue.enqueue_unit(INFANTRY), "regular button never buys levy")
	_check(home.perform_context_action(0, EmergencyLevy.ACTION).is_empty(), "exactly 200 food and 9 wood")
	_check(queue.current_train_time == float(UnitData.UNITS[INFANTRY].build_time) and GameManager.get_reserved_population(0) == 1, "one ordinary training slot")
	_check(ResourceManager.get_all_resources(0) == {"food": 0, "wood": 9, "gold": 334}, "only food charged")
	var copy := queue.get_paid_cost(0)
	copy.food = 0
	_check(queue.get_paid_cost(0) == EmergencyLevy.COST and queue.get_paid_cost(-1).is_empty(), "receipt is a copy")
	queue.advance(3.0)
	ResourceManager.add_resource(0, "food", 250)
	_check(not queue.enqueue_levy(), "duplicate tap while training")
	ResourceManager.add_resource(0, "wood", 20)
	_check(queue.enqueue_unit(INFANTRY), "normal infantry behind levy")
	var codec := CODEC.new()
	var saved: Dictionary = codec._capture_queue(queue)
	_check(CODEC._valid_queue_receipts(saved), "existing save format")
	queue.paid_costs.clear()
	queue.current_progress = 0
	codec._restore_queue(queue, saved)
	_check(queue.current_progress == 3.0 and queue.get_paid_cost(0) == EmergencyLevy.COST and queue.get_paid_cost(1) == UnitData.get_unit_cost(INFANTRY, 0), "restore mixed receipts")
	queue.cancel_unit(0)
	_check(ResourceManager.get_resource(0, "food") == 400 and ResourceManager.get_resource(0, "wood") == 9 and GameManager.get_reserved_population(0) == 1, "cancel levy returns no wood")
	queue.cancel_all()
	_check(ResourceManager.get_all_resources(0) == {"food": 450, "wood": 29, "gold": 334} and GameManager.get_reserved_population(0) == 0, "mixed refund conserves bank")
	_bank(0, 210, 5)
	GameManager.set_modifier(0, UnitData.tier_modifier_key(INFANTRY), 2.0)
	home.set_rally_point(main._player_town_center.global_position)
	var before: int = main._player_units[0].size()
	_check(queue.enqueue_levy(), "raid bank buys one")
	queue.advance(float(UnitData.UNITS[INFANTRY].build_time) - 0.01)
	_check(main._player_units[0].size() == before, "no instant spawn")
	queue.advance(0.02)
	var fighter: UnitBase = main._player_units[0].back()
	_check(main._player_units[0].size() == before + 1 and fighter.unit_type == INFANTRY and fighter.max_hp == UnitData.get_unit_stats(INFANTRY, 0).hp, "upgraded infantry spawned")
	_check(fighter.attack_move and not fighter.path.is_empty() and ResourceManager.get_resource(0, "food") == 10, "normal rally and payment")


func _test_defence(away: BuildingBase) -> void:
	var ai: AIController = main.ai_controller
	var queue: ProductionQueue = away.get_production_queue()
	ai.difficulty = AIController.Difficulty.EASY
	ai._is_under_pressure = false
	_bank(1, 250, 0)
	ai._check_military_production()
	_check(queue.queue.is_empty(), "no AI levy in peace")
	ai._is_under_pressure = true
	_bank(1, 249, 0)
	ai._check_military_production()
	_check(queue.queue.is_empty(), "preserve worker food")
	_bank(1, 250, 0)
	ai._saving_for_age_up = true
	ai._check_military_production()
	_check(queue.queue.is_empty(), "preserve age reserve")
	ai._saving_for_age_up = false
	ai._check_military_production()
	_check(queue.get_paid_cost(0) == EmergencyLevy.COST and ResourceManager.get_resource(1, "food") == 50, "AI pays same price under pressure")
	queue.cancel_all()
	_bank(1, 250, 19)
	ai._check_military_production()
	_check(queue.get_paid_cost(0) == EmergencyLevy.COST and ResourceManager.get_resource(1, "food") == 50, "AI can levy at 19 wood and keeps a worker reserve")
	queue.cancel_all()


func _test_limit(home: BuildingBase, site: Vector2i) -> void:
	var other: BuildingBase = main._spawn_building(BARRACKS, 0, site + Vector2i(5, 0))
	var archery: BuildingBase = main._spawn_building(BuildingData.BuildingType.ARCHERY_RANGE, 0, site + Vector2i(0, 5))
	other.complete_instantly()
	archery.complete_instantly()
	GameManager.increase_population_cap(0, 15)
	_bank(0, 600, 40)
	var range_queue: ProductionQueue = archery.get_production_queue()
	_check(range_queue.enqueue_unit(UnitData.UnitType.ARCHER), "another producer reserves one fighter")
	for unit_type: int in [UnitData.UnitType.TRADER, UnitData.UnitType.SIEGE, UnitData.UnitType.CAVALRY, UnitData.UnitType.ARCHER]:
		main._spawn_unit(unit_type, 0, home.global_position)
	var sheltered: UnitBase = main._player_units[0].back()
	_check(Garrison.enter(main._player_town_center, sheltered), "garrison one living archer")
	var queue: ProductionQueue = home.get_production_queue()
	var second: ProductionQueue = other.get_production_queue()
	var nested := func(_owner: int, _type: String, _amount: int) -> void:
		_check(not second.enqueue_levy(), "no nested sale from spend signal")
	ResourceManager.resources_changed.connect(nested, CONNECT_ONE_SHOT)
	_check(queue.enqueue_levy(), "four live plus one queued allow sixth")
	_check(not second.enqueue_levy() and second.queue.is_empty(), "all producers share limit")
	_check(ResourceManager.get_resource(0, "food") == 600 - int(UnitData.get_unit_cost(UnitData.UnitType.ARCHER, 0)["food"]) - int(EmergencyLevy.COST["food"]), "no double charge")
	Garrison.eject(main._player_town_center, sheltered)
	range_queue.cancel_all()
	queue.cancel_all()
	# Phone replay at 03:29. Five live fighters, upgraded Barracks, only 15 wood.
	GameManager.players[0].age = 3
	main._spawn_unit(INFANTRY, 0, home.global_position)
	_bank(0, 730, 15)
	_check(UnitData.get_kingdom_name(INFANTRY, 0) == "Man-at-Arms" and not queue.enqueue_unit(INFANTRY), "upgraded infantry still needs 20 wood")
	_check(home.perform_context_action(0, EmergencyLevy.ACTION).is_empty() and ResourceManager.get_all_resources(0) == {"food": 530, "wood": 15, "gold": 334}, "730 food, 15 wood, five fighters can levy the sixth")
	_check(not second.enqueue_levy(), "queued sixth defender closes the offer")
	queue.cancel_last()
	_bank(0, 200, 0)
	# No spawn consumer means the ordinary completion path must roll back.
	var callback := Callable(main, "_on_unit_trained").bind(0, second)
	second.unit_trained.disconnect(callback)
	_check(second.enqueue_levy(), "second producer eligible after cancellation")
	second.advance(12.0)
	_check(ResourceManager.get_resource(0, "food") == 200 and GameManager.get_reserved_population(0) == 0, "failed spawn refunds food and releases slot")
	second.unit_trained.connect(callback)


func _test_network(producers: Array[BuildingBase]) -> void:
	var server := NETWORK.new()
	main.add_child(server)
	server.main = main
	server.game_map = main.game_map
	server._register_server_entities()
	NetworkSession.online = true
	NetworkSession.server_mode = true
	main.game_map.fog_of_war.reveal_all()
	var captures: Array[Dictionary] = []
	for slot: int in 2:
		var id := NetworkSession.entity_id(producers[slot])
		var command := {"command": "building_action", "target": id, "action": EmergencyLevy.ACTION}
		_bank(slot, 400, 5)
		_check(not server.execute_command(1 - slot, command).is_empty(), "reject foreign command")
		_check(not server.execute_command(slot, {"command": "train", "target": id, "type": INFANTRY, "levy": true}).is_empty(), "ordinary order cannot opt in")
		_check(server.execute_command(slot, command.merged({"food": 0, "wood": -10})).is_empty() and ResourceManager.get_resource(slot, "food") == 200, "authority sets price")
		_check(not server.execute_command(slot, command).is_empty(), "repeated order denied")
		ResourceManager.add_resource(slot, "wood", 20)
		_check(server.execute_command(slot, {"command": "train", "target": id, "type": INFANTRY}).is_empty(), "normal train still works")
		server.reset_recipient(slot)
		var packet: Dictionary = server._snapshot_for(slot)
		packet.actors = packet.actors.filter(func(actor: Dictionary) -> bool: return actor.id == id)
		_check(packet.actors.size() == 1 and packet.actors[0].queue.paid.size() == 2, "mixed receipts on reconnect")
		if slot == 1:
			var visible: Array = server._snapshot_for(0).actors.filter(func(actor: Dictionary) -> bool: return actor.id == id)
			_check(visible.size() == 1 and not visible[0].has("queue"), "visible enemy has no queue or receipts")
		captures.append(JSON.parse_string(JSON.stringify(packet)))
		_check(server.execute_command(slot, {"command": "cancel", "target": id, "index": -1}).is_empty() and ResourceManager.get_all_resources(slot) == {"food": 400, "wood": 25, "gold": 334}, "authority refunds exact prices")
		_test_delayed_refunds(server, slot, producers[slot])
	NetworkSession.server_mode = false
	for slot: int in 2:
		NetworkSession.player_slot = slot
		var client := NETWORK.new()
		main.add_child(client)
		client.main = main
		client.game_map = main.game_map
		var packet := captures[slot]
		client.apply_snapshot(packet)
		client.apply_snapshot(packet)
		var id := int(packet.actors[0].id)
		var replica: BuildingBase = client.entities[id]
		var queue: ProductionQueue = replica.get_production_queue()
		_check(queue.order_revision == int(packet.actors[0].queue.revision) and queue.order_revision > 0, "private revision round trip")
		_check(replica.player_owner == 0 and queue.get_paid_cost(0) == EmergencyLevy.COST and queue.get_paid_cost(1) == UnitData.get_unit_cost(INFANTRY, 0), "private receipt round trip")
		packet.actors[0].queue.items = []
		packet.actors[0].queue.erase("paid")
		packet.actors[0].queue.training = false
		client.apply_snapshot(packet)
		_check(queue.paid_costs.is_empty() and not queue.enqueue_levy(), "no stale receipt or client purchase")
		client._remove_replica(id)
		client.free()


func _test_delayed_refunds(server: Node, slot: int, producer: BuildingBase) -> void:
	var queue: ProductionQueue = producer.get_production_queue()
	_bank(slot, 400, 15)
	_check(queue.enqueue_levy(), "delayed refund setup")
	ResourceManager.add_resource(slot, "wood", 20)
	_check(queue.enqueue_unit(INFANTRY), "delayed ordinary order")
	var undo := {"command": "cancel", "target": NetworkSession.entity_id(producer), "index": 1, "queue_revision": float(queue.order_revision)}
	var clear := undo.duplicate()
	clear.index = -1
	_check(not server.execute_command(1 - slot, clear).is_empty(), "other seat cannot refund")
	_check(not server.execute_command(slot, {"command": "cancel", "target": undo.target}).is_empty(), "missing index never implies Clear")
	_check(not server.execute_command(slot, undo.merged({"index": -1.1}, true)).is_empty(), "fractional index never rounds to Clear")
	_check(not server.execute_command(slot, undo.merged({"queue_revision": "invalid"}, true)).is_empty(), "invalid revision rejected")
	_check(server.execute_command(slot, undo).is_empty() and queue.queue == [INFANTRY] and ResourceManager.get_resource(slot, "food") == 200, "first tap returns ordinary price")
	_check(not server.execute_command(slot, undo).is_empty() and queue.get_paid_cost(0) == EmergencyLevy.COST, "second tap on the same snapshot cannot refund the levy")
	_check(queue.enqueue_unit(INFANTRY) and not server.execute_command(slot, undo).is_empty(), "a replacement at the same index with the same price is safe")
	_check(not server.execute_command(slot, clear).is_empty() and queue.queue.size() == 2, "stale clear denied")
	clear.queue_revision = queue.order_revision
	_check(server.execute_command(slot, clear).is_empty() and queue.queue.is_empty() and ResourceManager.get_all_resources(slot) == {"food": 400, "wood": 35, "gold": 334}, "fresh clear refunds both prices")
	_bank(slot, 400, 15)
	_check(queue.enqueue_levy(), "head completion setup")
	ResourceManager.add_resource(slot, "wood", 20)
	_check(queue.enqueue_unit(INFANTRY), "head completion follower")
	undo.queue_revision = queue.order_revision
	queue.advance(queue.current_train_time)
	_check(not server.execute_command(slot, undo).is_empty() and queue.queue == [INFANTRY], "in-flight Undo reports a changed queue after the levy finishes")
	undo.queue_revision = queue.order_revision
	undo.index = 0
	_check(server.execute_command(slot, undo).is_empty() and queue.queue.is_empty() and ResourceManager.get_all_resources(slot) == {"food": 200, "wood": 35, "gold": 334}, "fresh Undo returns only the new head's ordinary price")
