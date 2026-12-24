extends Node
## Frozen solo match, in-memory save round trip and both network adapter seats.
## The private WebSocket pair is exercised separately by --timber-only.

const NETWORK := preload("res://scripts/network/network_match.gd")
const STATE := preload("res://scripts/main/solo_match_state.gd")
var main: Node
var checks := 0
var failures: Array[String] = []
var changes: Array = []


func _ready() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)


func _record(owner: int, resource: String, amount: int) -> void:
	changes.append([owner, resource, amount, ResourceManager.get_all_resources(owner)])


func _run() -> void:
	AudioManager.set_all_enabled(false)
	NetworkSession.set_process(false)
	NetworkSession.set_physics_process(false)
	SoloSave.set_process(false)
	GameManager.selected_map_seed = 424242
	GameManager.guided_opening_enabled = false
	main = load("res://scenes/main/main.tscn").instantiate()
	add_child(main)
	for frame: int in 900:
		if main.get("_building_placement") != null:
			break
		await get_tree().process_frame
	main.process_mode = Node.PROCESS_MODE_DISABLED
	GameManager.set_process(false)
	ResourceManager.resources_changed.connect(_record)
	var stats: Array = main._stats.duplicate(true)
	_test_solo()
	_check(main._stats == stats, "purchased wood is not gathered income")
	var saved: Dictionary = STATE.new().capture(main)
	var restored: Dictionary = SoloSave._unpack(SoloSave._envelope(saved, 1))
	_check(not restored.is_empty() and restored.data.resources == ResourceManager._player_resources, "unchanged save codec preserves both paid banks")
	_test_ai()
	_test_network()
	ResourceManager.resources_changed.disconnect(_record)
	NetworkSession.online = false
	NetworkSession.server_mode = false
	NetworkSession.state = "idle"
	NetworkSession.player_slot = 0
	main.queue_free()
	await get_tree().process_frame
	print(JSON.stringify({"test": "timber_trade", "checks": checks, "failures": failures}))
	get_tree().quit(0 if failures.is_empty() else 1)


func _blocked(owner: int, label: String) -> void:
	var before := ResourceManager._player_resources.duplicate(true)
	changes.clear()
	var reason := ResourceManager.timber_blocker(owner)
	_check(not reason.is_empty() and ResourceManager.try_buy_timber(owner) == reason, label)
	_check(changes.is_empty() and ResourceManager._player_resources == before, label + " has no side effects")


func _test_solo() -> void:
	_check(ResourceManager.TIMBER_GOLD_COST == 200 and ResourceManager.TIMBER_WOOD == 80, "published price")
	_blocked(-1, "invalid player")
	_blocked(2, "unknown player")
	ResourceManager.initialize_player(0, {"gold": 200})
	_blocked(0, "Dark Age with enough gold")
	GameManager.players[0].age = 2
	for state: int in [GameManager.GameState.MENU, GameManager.GameState.LOADING, GameManager.GameState.PAUSED, GameManager.GameState.GAME_OVER]:
		GameManager.current_state = state
		_blocked(0, "inactive state %d" % state)
	GameManager.current_state = GameManager.GameState.PLAYING
	ResourceManager._player_resources.erase(0)
	_blocked(0, "uninitialized bank")
	ResourceManager.initialize_player(0, {"gold": 200, "wood": 0x7fff_ffff_ffff_ffff})
	_blocked(0, "overflow")
	for owner: int in 2:
		GameManager.players[owner].age = 2 + owner
		ResourceManager.initialize_player(owner, {"food": 72, "wood": 7, "gold": 199})
		_check(ResourceManager.timber_blocker(owner) == "Need 1 more gold", "exact shortage")
		_blocked(owner, "one gold short")
		ResourceManager.add_resource(owner, "gold", 1)
		GameManager.players[owner].is_defeated = true
		_blocked(owner, "defeated")
		GameManager.players[owner].is_defeated = false
		var other := ResourceManager.get_all_resources(1 - owner)
		var paid := {"food": 72, "wood": 87, "gold": 0}
		changes.clear()
		_check(ResourceManager.timber_blocker(owner).is_empty() and changes.is_empty(), "eligible preflight is silent")
		_check(ResourceManager.try_buy_timber(owner).is_empty(), "exact payment")
		_check(changes == [[owner, "gold", 0, paid], [owner, "wood", 87, paid]], "both notifications see the complete bank")
		_check(ResourceManager.get_all_resources(1 - owner) == other, "preserve other player")
		_blocked(owner, "unfunded repeat")
	ResourceManager.initialize_player(0, {"wood": 0, "gold": 200})
	var spend_now := func(owner: int, _resource: String, _amount: int) -> void:
		_check(not ResourceManager.try_buy_timber(owner).is_empty(), "nested trade cannot reuse the payment")
		_check(ResourceManager.try_spend(owner, {"wood": 60}), "listener can spend the new wood immediately")
	ResourceManager.resources_changed.connect(spend_now, CONNECT_ONE_SHOT)
	_check(ResourceManager.try_buy_timber(0).is_empty(), "trade with synchronous listener")
	_check(ResourceManager.get_resource(0, "wood") == 20 and changes.back()[2] == 20, "second notification reflects nested spending")


func _test_ai() -> void:
	var ai: AIController = main.ai_controller
	var tile: Vector2i = main.game_map.map_generator.get_expansion_pocket_centers()[1]
	var barracks: BuildingBase = main._spawn_building(BuildingData.BuildingType.BARRACKS, 1, tile)
	barracks.complete_instantly()
	var queue: ProductionQueue = barracks.get_production_queue()
	var reserve := maxi(200, ai._get_gold_bank_target())
	var before := {"food": 50, "wood": 0, "gold": 200 + reserve}
	ResourceManager.initialize_player(1, before)
	ai._game_time = AIController.TIMBER_TRADE_START_SECONDS - 1.0
	ai._check_military_production()
	_check(ResourceManager.get_all_resources(1) == before, "no early AI trade")
	ai._game_time = AIController.TIMBER_TRADE_START_SECONDS
	ai._saving_for_age_up = true
	ai._check_military_production()
	_check(ResourceManager.get_all_resources(1) == before, "AI preserves age savings")
	ai._saving_for_age_up = false
	for shortage: Dictionary in [{"food": 49}, {"gold": 199 + reserve}]:
		var bank := before.merged(shortage, true)
		ResourceManager.initialize_player(1, bank)
		ai._check_military_production()
		_check(ResourceManager.get_all_resources(1) == bank, "trade needs food and the full gold reserve")
	ResourceManager.initialize_player(1, before)
	var reservation := GameManager.reserve_population(1, int(GameManager.players[1].population_cap) - GameManager.get_committed_population(1))
	ai._check_military_production()
	_check(ResourceManager.get_all_resources(1) == before, "no trade without housing")
	GameManager.release_population_reservation(reservation)
	barracks.research_id = "man_at_arms"
	ai._check_military_production()
	_check(ResourceManager.get_all_resources(1) == before, "no trade for busy Barracks")
	barracks.research_id = ""
	var worker: Villager = ai._get_villagers()[0]
	var tree: Node2D = main.game_map.get_nearest_resource_node("wood", worker.global_position, 1, worker)
	_check(tree != null and worker.command_gather(tree), "AI assigns a woodcutter")
	ai._check_military_production()
	_check(ResourceManager.get_all_resources(1) == before, "wait for incoming wood")
	worker.command_stop()
	ai._check_military_production()
	_check(queue.queue == [UnitData.UnitType.INFANTRY], "stranded idle Barracks recruits the planned Warrior")
	_check(ResourceManager.get_all_resources(1) == {"food": 0, "wood": 60, "gold": reserve}, "same paid trade then ordinary recruit cost")
	queue.cancel_all()
	_check(ResourceManager.get_all_resources(1) == {"food": 50, "wood": 80, "gold": reserve}, "cancel returns ordinary cost only")
	var archery: BuildingBase = main._spawn_building(BuildingData.BuildingType.ARCHERY_RANGE, 1, tile + Vector2i(5, 0))
	archery.complete_instantly()
	var archer_bank := {"food": 25, "wood": 20, "gold": 210 + reserve}
	ResourceManager.initialize_player(1, archer_bank)
	_check(not ai._try_train_from_building(archery.building_type, UnitData.UnitType.ARCHER) and ResourceManager.get_all_resources(1) == archer_bank, "20 wood prevents a trade for a 40-wood Archer")
	ResourceManager.add_resource(1, "wood", -1)
	_check(ai._try_train_from_building(archery.building_type, UnitData.UnitType.ARCHER) and ResourceManager.get_all_resources(1) == {"food": 0, "wood": 59, "gold": reserve}, "19 wood allows a trade and protects reserve after Archer gold")


func _test_network() -> void:
	var adapter := NETWORK.new()
	main.add_child(adapter)
	adapter.main = main
	adapter.game_map = main.game_map
	NetworkSession.online = true
	NetworkSession.server_mode = true
	var snapshots: Array[Dictionary] = []
	for seat: int in 2:
		ResourceManager.initialize_player(seat, {"food": 10, "wood": 18 + seat, "gold": 400})
		var packet := {"command": "buy_timber", "owner": 1 - seat, "slot": 1 - seat, "gold": 0, "wood": 9999, "amount": 100}
		var other := ResourceManager.get_all_resources(1 - seat)
		for status: String in ["loading", "waiting", "ended"]:
			NetworkSession.state = status
			_check(not adapter.execute_command(seat, packet).is_empty(), "server rejects trade while " + status)
		NetworkSession.state = "playing"
		_check(adapter.execute_command(seat, packet).is_empty(), "server accepts seat %d" % seat)
		_check(ResourceManager.get_all_resources(seat) == {"food": 10, "wood": 98 + seat, "gold": 200}, "ignore spoofed price and quantity")
		_check(ResourceManager.get_all_resources(1 - seat) == other, "ignore spoofed owner")
		snapshots.append(JSON.parse_string(JSON.stringify(adapter._snapshot_for(seat))))
		_check(adapter.execute_command(seat, packet).is_empty() and not adapter.execute_command(seat, packet).is_empty(), "only fully funded repeats")
	NetworkSession.server_mode = false
	ResourceManager.initialize_player(1, {"gold": 400})
	for seat: int in 2:
		NetworkSession.player_slot = seat
		ResourceManager.initialize_player(0, {"wood": 0, "gold": 400})
		changes.clear()
		adapter.apply_snapshot(snapshots[seat])
		var paid := {"food": 10, "wood": 98 + seat, "gold": 200}
		_check(changes.size() == 3 and changes[0][3] == paid, "first replica listener sees the complete payment")
		_check(ResourceManager.timber_blocker(0).is_empty() and not ResourceManager.timber_blocker(1).is_empty(), "only local bank can preflight")
		_check(not ResourceManager.try_buy_timber(0).is_empty() and not adapter.execute_command(0, {"command": "buy_timber"}).is_empty(), "replica cannot spend")
		adapter.apply_snapshot(snapshots[seat])
		_check(ResourceManager.get_all_resources(0) == paid, "same snapshot cannot duplicate credit")
