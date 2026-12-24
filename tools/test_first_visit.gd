extends Node
## The first fight of the guided match, on every map: two men of an Easy rival
## come to the shrine a while after the player's three, and those win by standing
## there. Then a player who stays at home, and one who has skipped the guide.

## More of them with FIRST_VISIT_SEEDS=7,1711,...
const SEEDS: Array[int] = [101, 424242]
const LONGEST := 130.0

var _failures: Array[String] = []


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	AudioManager.set_all_enabled(false)
	ScoutRides.enabled = false
	SkirmishData.town_only = false
	var seeds: Array = SEEDS
	if OS.get_environment("FIRST_VISIT_SEEDS") != "":
		seeds = Array(OS.get_environment("FIRST_VISIT_SEEDS").split(",")).map(func(text: String) -> int: return int(text))
	for map_type: int in MapData.MAP_ARCHETYPES:
		for seed_value: int in seeds:
			await _stand(seed_value, map_type)
	await _stay_home()
	await _skip()
	await _not_on_medium()
	Engine.time_scale = 1.0
	for failure: String in _failures:
		push_error("[FAIL] first_visit: " + failure)
	if _failures.is_empty():
		print("[PASS] first_visit")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _expect(ok: bool, label: String) -> void:
	if not ok:
		_failures.append(label)


func _open(seed_value: int, map_type: int, level: int = 0) -> Node:
	GameManager.guided_opening_enabled = true
	GameManager.selected_map_seed = seed_value
	GameManager.selected_map_archetype = map_type
	GameManager.selected_difficulty = level
	GameManager.selected_civilization = CivilizationData.ORDERED_IDS[posmod(seed_value, 3)]
	GameManager.selected_opponent_civilization = CivilizationData.ORDERED_IDS[posmod(seed_value + 1, 3)]
	var main: Node = (load("res://scenes/main/main.tscn") as PackedScene).instantiate()
	add_child(main)
	for frame: int in 900:
		if main.deck_orders != null and is_instance_valid(main.get("_building_placement")):
			break
		await get_tree().process_frame
	Engine.time_scale = 8.0
	return main


func _own(main: Node) -> Array:
	return main._player_units[0].filter(main._is_live_owned_fighter)


func _until(check: Callable, latest: float) -> void:
	while not check.call() and GameManager.game_time < latest:
		await get_tree().process_frame


func _visit(main: Node) -> FirstVisit:
	return main.deck_orders.handlers[&"start"].visit


func _stand(seed_value: int, map_type: int) -> void:
	var main: Node = await _open(seed_value, map_type)
	var label: String = "map %d seed %d" % [map_type, seed_value]
	await _until(func() -> bool: return false, 6.0)
	var shrine: Node2D = Opening.nearest_shrine(main.game_map)
	for man: UnitBase in _own(main):
		man.command_attack_move(shrine.global_position)
	var visit: FirstVisit = _visit(main)
	var radius: float = shrine.get_capture_radius_world()
	var there := func(men: Array) -> bool:
		return men.any(func(man: UnitBase) -> bool: return man.global_position.distance_to(shrine.global_position) <= radius + 60.0)
	await _until(func() -> bool: return there.call(_own(main)), LONGEST)
	var mine: float = GameManager.game_time
	await _until(func() -> bool: return there.call(visit._men()), LONGEST)
	var theirs: float = GameManager.game_time
	_expect(shrine.payments == 1 and shrine.get_player_id() == 0, label + ": the wood is the player's before they come")
	await _until(visit.is_over, LONGEST)
	print("%s: there at %.0f, they come at %.0f, over at %.0f, %d of 3 live" % [label, mine, theirs, GameManager.game_time, _own(main).size()])
	_expect(theirs - mine >= 8.0 and theirs - mine <= 16.0, label + ": they come %.1f s after the player" % (theirs - mine))
	_expect(visit.won and _own(main).size() >= 2, label + ": three who stand still win, %d live" % _own(main).size())
	_expect(GameManager.game_time < 90.0, label + ": the first fight is over at %.0f" % GameManager.game_time)
	main.free()


func _stay_home() -> void:
	var main: Node = await _open(101, 0)
	var visit: FirstVisit = _visit(main)
	await _until(func() -> bool: return visit.came, LONGEST)
	_expect(absf(GameManager.game_time - FirstVisit.LATEST_SECONDS) < 3.0, "nobody comes: they set off at %.0f" % GameManager.game_time)
	var shrine: Node2D = visit.shrine
	await _until(func() -> bool: return shrine.get_player_id() == 1 and shrine.get_capture_progress() >= 1.0, 150.0)
	_expect(shrine.get_player_id() == 1, "they do not take the empty shrine")
	await _until(func() -> bool: return false, GameManager.game_time + 15.0)
	_expect(visit._men().size() == FirstVisit.MEN and visit._men().all(func(man: UnitBase) -> bool: return man.global_position.distance_to(shrine.global_position) < FirstVisit.AT_SHRINE), "they do not wait there")
	for man: UnitBase in _own(main):
		man.command_attack_move(shrine.global_position)
	await _until(visit.is_over, GameManager.game_time + 80.0)
	_expect(visit.won and _own(main).size() >= 1, "the three lose against two who wait: %d live" % _own(main).size())
	main.free()


func _skip() -> void:
	var main: Node = await _open(101, 0)
	var visit: FirstVisit = _visit(main)
	for man: UnitBase in _own(main):
		man.command_attack_move(Opening.nearest_shrine(main.game_map).global_position)
	await _until(func() -> bool: return visit.came, LONGEST)
	await _until(func() -> bool: return false, GameManager.game_time + 4.0)
	var men: Array = visit._men()
	main.deck_orders.handlers[&"start"]._end()
	var home: Vector2 = main.ai_controller._base_position
	_expect(main.ai_controller._raid_units.is_empty() and men.all(func(man: UnitBase) -> bool: return man.move_target.distance_to(home) < man.move_target.distance_to(visit.shrine.global_position)), "Skip does not send them home")
	main.free()


func _not_on_medium() -> void:
	var main: Node = await _open(101, 0, 1)
	await _until(_visit(main).is_over, 5.0)
	_expect(_visit(main).is_over() and not _visit(main).came, "a rival who has plans of his own needs no visit")
	main.free()
