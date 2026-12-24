extends SceneTree
## One ordinary, paid trade per seat in a private two-client match. The runner's
## temporary directory passes only the room code and the host's finish flag.

var session: Node
var resources: Node
var shared: String
var host: bool
var elapsed := 0.0
var allocated := false
var advancing := false
var stopped := false
var before: Dictionary = {}
var deposits := 0
var verified := false
var surrendered := false


func _initialize() -> void:
	call_deferred("_start")


func _start() -> void:
	shared = OS.get_environment("AOEM_TIMBER_PAIR")
	host = OS.get_environment("AOEM_TIMBER_SEAT") == "0"
	session = root.get_node("NetworkSession")
	resources = root.get_node("ResourceManager")
	session.snapshot_received.connect(_snapshot)
	session.match_ended.connect(_ended)
	session.command_rejected.connect(_fail)
	if shared.is_empty() or not DirAccess.dir_exists_absolute(shared) or OS.get_environment("AOEM_MATCH_URL").is_empty():
		_fail("Use tools/run_online_tests.py --timber-only")
		return
	if host:
		session.room_changed.connect(_room)
		session.host_game(MapData.MapArchetype.OPEN_PLAINS)


func _room() -> void:
	if session.state != "lobby":
		return
	if session.room_players == 1:
		FileAccess.open(shared.path_join("room"), FileAccess.WRITE).store_string(session.room_code)
	elif not session.start_hosted_match():
		_fail("Host could not start the private match")


func _process(delta: float) -> bool:
	elapsed += delta
	if session == null:
		return false
	if not host and session.state == "idle" and FileAccess.file_exists(shared.path_join("room")):
		var code := FileAccess.get_file_as_string(shared.path_join("room"))
		if not code.is_empty():
			session.join_game(code)
	if elapsed > 220.0 or session.state == "error":
		_fail("Timeout or transport error: %s %s" % [session.status_text, resources.get_all_resources(0)])
	return false


func _snapshot(data: Dictionary) -> void:
	if session.state != "playing" or data.time < 2.0:
		return
	if session.player_slot != (0 if host else 1):
		_fail("Private match assigned the wrong seat")
		return
	if not allocated:
		# Most starting Villagers begin on food. Two of them mine the extra gold.
		for miner: int in 2:
			session.send_command("allocate", {"source": "food", "destination": "gold"})
		allocated = true
	if not advancing and resources.can_afford(0, root.get_node("GameManager").get_age_up_cost(0, 2)):
		advancing = session.send_command("age")
	if int(data.player.age) < 2 or not advancing:
		return
	if not stopped:
		if int(data.bank.gold) < resources.TIMBER_GOLD_COST:
			return
		var workers: Array[int] = []
		for actor: Dictionary in data.actors:
			if int(actor.owner) == session.player_slot and actor.kind == "unit" and int(actor.type) == UnitData.UnitType.VILLAGER:
				workers.append(int(actor.id))
		stopped = session.send_command("stop", {"ids": workers})
		return
	if before.is_empty():
		# Wait for the authority to stop gathering, so no deposit can hide a
		# partial debit or count the purchased wood as a delivery.
		for actor: Dictionary in data.actors:
			if int(actor.owner) == session.player_slot and actor.kind == "unit" and int(actor.type) == UnitData.UnitType.VILLAGER and int(actor.state) != 0:
				return
		before = resources.get_all_resources(0)
		deposits = int(data.stats.resources_gathered)
		var start := SkirmishData.STARTING_RESOURCES
		var feudal: Dictionary = root.get_node("GameManager").get_age_up_cost(0, 2)
		var earned := 0
		for kind: String in start:
			earned += int(before[kind]) + int(feudal.get(kind, 0)) - int(start[kind])
		if deposits != earned or before.gold < resources.TIMBER_GOLD_COST:
			_fail("Pre-trade bank does not match Villager deliveries and paid Feudal")
			return
		if not resources.timber_blocker(0).is_empty() or not session.send_command("buy_timber"):
			_fail("Could not order paid timber after earning Feudal and gold")
		if resources.get_all_resources(0) != before:
			_fail("Sending the order changed the replica")
		return
	if not verified and int(data.bank.wood) == int(before.wood):
		return
	var expected := {"food": before.food, "wood": before.wood + resources.TIMBER_WOOD, "gold": before.gold - resources.TIMBER_GOLD_COST}
	if resources.get_all_resources(0) != expected or int(data.stats.resources_gathered) != deposits:
		_fail("Incorrect paid bank or delivery stats: %s -> %s" % [before, data.bank])
		return
	if not verified:
		if not current_scene.hud.deck.line_shown().begins_with("Bought %d wood" % resources.TIMBER_WOOD):
			_fail("Missing authoritative trade confirmation")
			return
		verified = true
		print("ONLINE_TIMBER_VERIFIED slot=%d time=%.2f paid=1 before=%s after=%s gathered=%d" % [session.player_slot, data.time, before, data.bank, deposits])
		if host:
			FileAccess.open(shared.path_join("host-verified"), FileAccess.WRITE).store_string("ok")
	if not host and not surrendered and FileAccess.file_exists(shared.path_join("host-verified")):
		surrendered = session.send_command("surrender")


func _ended(winner: int, reason: String) -> void:
	print("ONLINE_TIMBER_RESULT slot=%d winner=%d reason=%s verified=%s" % [session.player_slot, winner, reason, verified])
	call_deferred("_finish", 0 if verified and winner == 0 and reason == "Surrender" else 1)


func _finish(code: int) -> void:
	# Let the result alert release the mixer's playback references before exit.
	root.get_node("AudioManager").stop_all()
	paused = false
	if is_instance_valid(current_scene):
		current_scene.queue_free()
		current_scene = null
	await process_frame
	await create_timer(0.15, true, false, true).timeout
	quit(code)


func _fail(message: String) -> void:
	push_error("ONLINE_TIMBER slot=%d %s" % [session.player_slot, message])
	quit(1)
