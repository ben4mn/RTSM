extends Node
## Run through tools/run_levy_journey.py only. The scene survives match changes.
## Freeze production and gathering, but keep NetworkSession polling live sockets.

const BARRACKS := BuildingData.BuildingType.BARRACKS
const INFANTRY := UnitData.UnitType.INFANTRY
const LEVY := {"food": 200, "wood": 0, "gold": 0}
const REGULAR := {"food": 50, "wood": 20, "gold": 0}
var phase: String
var checks := 0
var failures: Array[String] = []
var producers: Array[BuildingBase] = []
var requested := false
var rejections: Array[String] = []
var paid_tick := -1


func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	call_deferred("_run")


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok and label not in failures:
		failures.append(label)
		print("FAILED ", label)


func _finish() -> void:
	var report := {"phase": phase, "checks": checks, "failures": failures}
	if phase in ["client", "server"]:
		report.paid_tick = paid_tick
	if phase == "client":
		report.slot = NetworkSession.player_slot
	print("LEVY_RESULT ", JSON.stringify(report))
	get_tree().quit(0 if failures.is_empty() else 1)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty() or not OS.get_user_data_dir().get_file().begins_with("levy-journey-"):
		push_error("Use tools/run_levy_journey.py with a private user directory")
		get_tree().quit(1)
		return
	phase = args[0]
	get_tree().current_scene = null
	AudioManager.set_all_enabled(false)
	GameManager.guided_opening_enabled = false
	get_tree().create_timer(30.0).timeout.connect(func() -> void:
		_check(false, "timeout in " + NetworkSession.state)
		_finish())
	match phase:
		"write", "refund", "complete":
			await _solo()
			_finish()
		"server":
			# The deployment entry point listens on all interfaces. Supply the
			# same transport with an OS-assigned loopback-only listener instead.
			NetworkSession.server_mode = true
			UnitBase.presentation_enabled = false
			NetworkSession._server = TCPServer.new()
			if NetworkSession._server.listen(0, "127.0.0.1") != OK:
				_check(false, "loopback listen")
				_finish()
				return
			NetworkSession.status_changed.connect(_server_status)
			NetworkSession.snapshots_broadcast.connect(_broadcast)
			print("LEVY_PORT ", NetworkSession._server.get_local_port())
		"client":
			NetworkSession.command_rejected.connect(func(reason: String) -> void: rejections.append(reason))
			NetworkSession.snapshot_received.connect(_snapshot)
			NetworkSession.match_ended.connect(_ended)
			NetworkSession.find_match("ws://127.0.0.1:%d" % int(args[1]))


func _fixture(main: Node, player: int) -> BuildingBase:
	var center: Vector2i = main.game_map.map_generator.get_expansion_pocket_centers()[0]
	# Adjacent, mutually visible Barracks ensure privacy is checked through fog.
	var building: BuildingBase = main._spawn_building(BARRACKS, player, center + Vector2i(3 * player - 2, 0))
	building.complete_instantly()
	GameManager.players[player].age = 2
	ResourceManager.initialize_player(player, {"food": 400 + player, "wood": 5, "gold": 7})
	return building


func _ledger(owner: int, food: int, wood: int, reserved: int) -> bool:
	return ResourceManager.get_all_resources(owner) == {"food": food, "wood": wood, "gold": 7} \
		and GameManager.get_reserved_population(owner) == reserved


func _solo() -> void:
	if phase == "write":
		GameManager.selected_map_seed = 1613
		GameManager.selected_map_archetype = MapData.MapArchetype.WOODLAND_FLANKS
		get_tree().change_scene_to_file("res://scenes/main/main.tscn")
	elif not SoloSave.has_save() or not SoloSave.resume_match():
		_check(false, "fresh process could not resume checkpoint")
		return
	var main: Node
	while main == null or main.get("_building_placement") == null:
		await get_tree().process_frame
		main = get_tree().current_scene
	main.process_mode = PROCESS_MODE_DISABLED
	var building: BuildingBase
	if phase == "write":
		building = _fixture(main, 0)
		main.hud.building_action_requested.emit(building, EmergencyLevy.ACTION)
		_check(_ledger(0, 200, 5, 1), "levy charge")
		building.get_production_queue().advance(3.25)
		ResourceManager.add_resource(0, "wood", 20)
		main.hud.train_unit_requested.emit(building, INFANTRY)
	else:
		for candidate: BuildingBase in main._player_buildings[0]:
			if candidate.building_type == BARRACKS: building = candidate
		if building == null:
			_check(false, "missing restored Barracks")
			return
	var queue: ProductionQueue = building.get_production_queue()
	_check(queue.queue == [INFANTRY, INFANTRY] and queue.paid_costs == [LEVY, REGULAR], "mixed receipts")
	_check(queue.is_training and queue.current_progress == 3.25 and queue.current_train_time == 12.0, "training clock")
	_check(_ledger(0, 150, 5, 2), "mixed bank and reservations")
	if phase == "write":
		_check(SoloSave.save_current("levy_journey") and SoloSave.get_status().durable, "durable checkpoint")
	elif phase == "refund":
		main.hud.cancel_queue_requested.emit(building, 0)
		_check(_ledger(0, 350, 5, 1) and queue.paid_costs == [REGULAR], "levy refund returns no wood")
		main.hud.cancel_queue_requested.emit(building, 0)
		_check(_ledger(0, 400, 25, 0) and queue.queue.is_empty(), "normal refund returns wood")
	else:
		var count: int = main._player_units[0].size()
		var population: int = GameManager.players[0].population
		queue.advance(8.5)
		_check(main._player_units[0].size() == count and _ledger(0, 150, 5, 2), "no early completion")
		queue.advance(0.25)
		_check(main._player_units[0].size() == count + 1 and main._player_units[0].back().unit_type == INFANTRY, "one levy spawned")
		_check(_ledger(0, 150, 5, 1) and GameManager.players[0].population == population + 1 and queue.paid_costs == [REGULAR], "completion consumes only its reservation")


func _server_status(state: String, _message: String) -> void:
	if state != "playing" or not producers.is_empty(): return
	var main := get_tree().current_scene
	main.process_mode = PROCESS_MODE_DISABLED
	for slot: int in 2:
		producers.append(_fixture(main, slot))
	main._update_fog_of_war()


func _broadcast(_tick: int) -> void:
	for building: BuildingBase in producers:
		if building.get_production_queue().queue.is_empty(): return
	for slot: int in 2:
		var queue: ProductionQueue = producers[slot].get_production_queue()
		_check(queue.queue == [INFANTRY] and queue.paid_costs == [LEVY] and _ledger(slot, 200 + slot, 5, 1), "authority charge slot %d" % slot)
	# End sends one final complete snapshot to both recipients before the result.
	var adapter := NetworkSession.adapter
	NetworkSession.end_match(-1, "Levy probe complete")
	paid_tick = adapter._snapshot_number
	while not NetworkSession._peers.is_empty():
		await get_tree().process_frame
	_finish()


func _snapshot(packet: Dictionary) -> void:
	var slot := NetworkSession.player_slot
	var own: Dictionary = {}
	var enemy: Dictionary = {}
	for actor: Dictionary in packet.actors:
		if actor.kind != "building" or int(actor.type) != BARRACKS: continue
		if int(actor.owner) == slot: own = actor
		else: enemy = actor
	if own.is_empty() or enemy.is_empty():
		_check(false, "both Barracks must be visible")
		return
	_check(not enemy.has("queue") and not enemy.has("paid"), "opponent production leaked")
	var opponent: BuildingBase = NetworkSession.adapter.entities[int(enemy.id)]
	_check(opponent.player_owner == 1 and opponent.get_production_queue().paid_costs.is_empty(), "enemy replica receipts")
	var replica: BuildingBase = NetworkSession.adapter.entities[int(own.id)]
	var queue: ProductionQueue = replica.get_production_queue()
	_check(replica.player_owner == 0, "local owner remap")
	if not requested:
		requested = true
		_check(queue.queue.is_empty() and _ledger(0, 400 + slot, 5, 0), "opening bank and queue")
		_check(NetworkSession.send_command("building_action", {"target": int(enemy.id), "action": EmergencyLevy.ACTION}), "foreign request sent")
		get_tree().current_scene.hud.building_action_requested.emit(replica, EmergencyLevy.ACTION)
		_check(queue.queue.is_empty() and _ledger(0, 400 + slot, 5, 0), "no speculative purchase")
	elif not queue.queue.is_empty():
		var paid: Array = own.queue.get("paid", [])
		_check(paid.size() == 1 and paid[0].food == 200 and paid[0].wood == 0 and paid[0].gold == 0, "private wire receipt")
		_check(queue.paid_costs == [LEVY], "private replica receipt")
		_check(queue.queue == [INFANTRY] and queue.is_training and _ledger(0, 200 + slot, 5, 1), "replicated levy charge")
		paid_tick = int(packet.tick)


func _ended(_winner: int, reason: String) -> void:
	_check(reason == "Levy probe complete" and paid_tick > 0, "missing authoritative purchase")
	_check(rejections == ["Select your building"], "reject only foreign levy")
	_finish()
