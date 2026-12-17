extends Node
## Controlled Standard skirmish. Producers, deployment and the public clock
## are fixtures. Both armies pay from their starting banks and use Main's
## production, GameMap navigation, UnitBase movement and Sacred census.

const SAVE := preload("res://scripts/main/solo_match_state.gd")
const STEP := 0.05
const DEPARTURE := 900.0
var main: Node
var map: Node2D
var site: Node2D
var ai: AIController
var rider: UnitBase
var bows: Array[UnitBase] = []
var failures: Array[String] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	AudioManager.set_all_enabled(false)
	SoloSave.set_process(false)
	GameManager.guided_opening_enabled = false
	GameManager.selected_map_seed = 1611
	GameManager.selected_map_archetype = MapData.MapArchetype.OPEN_PLAINS
	GameManager.selected_difficulty = AIController.Difficulty.EASY
	GameManager.selected_population_limit = 80
	GameManager.selected_match_mode = SkirmishData.MatchMode.STANDARD
	GameManager.selected_civilization = CivilizationData.Civilization.CROWNLANDS
	GameManager.selected_opponent_civilization = CivilizationData.Civilization.VERDANT_LEAGUE
	main = load("res://scenes/main/main.tscn").instantiate()
	add_child(main)
	for frame in 900:
		if main.get("_building_placement") != null:
			break
		await get_tree().process_frame
	if main.get("_building_placement") == null:
		_expect(false, "Main did not initialize")
		_finish()
		return
	main.process_mode = Node.PROCESS_MODE_DISABLED
	ai = main.ai_controller
	ai._decision_timer.stop()
	map = main.game_map
	site = map.sacred_site
	if _train_armies():
		_test_choices()
		var first := _approach(-INF)
		var relief := _approach(DEPARTURE)
		print("[easy_relief_arrival] first and recovered arrival times within two seconds of contact: ", first, " / ", relief)
		_expect(first.size() == 1, "first challenge still has an isolated rider")
		_expect(relief.size() == 3, "three paid challengers physically enter within two seconds after regroup")
		_test_casualty()
	_finish()


func _train_armies() -> bool:
	GameManager.players[1].age = 2
	var house: BuildingBase = main._spawn_building(BuildingData.BuildingType.HOUSE, 1, Vector2i(70, 24))
	house.complete_instantly()
	var before := ResourceManager.get_all_resources(1)
	for order in [
		[1, BuildingData.BuildingType.ARCHERY_RANGE, Vector2i(67, 19), UnitData.UnitType.ARCHER, 4],
		[1, BuildingData.BuildingType.STABLE, Vector2i(73, 20), UnitData.UnitType.CAVALRY, 1],
		[0, BuildingData.BuildingType.BARRACKS, Vector2i(18, 66), UnitData.UnitType.INFANTRY, 1],
	]:
		var producer: BuildingBase = main._spawn_building(order[1], order[0], order[2])
		producer.complete_instantly()
		var queue: ProductionQueue = producer.get_production_queue()
		for index in order[4]:
			if not queue.enqueue_unit(order[3]):
				_expect(false, "normal production payment failed")
				return false
			queue.advance(queue.current_train_time + 0.01)
	for unit: UnitBase in ai._get_fighting_units():
		if unit.unit_type == UnitData.UnitType.CAVALRY:
			rider = unit
		elif unit.unit_type == UnitData.UnitType.ARCHER:
			bows.append(unit)
	var defender: UnitBase = main._player_units[0].back()
	_expect(defender.unit_type == UnitData.UnitType.INFANTRY and rider != null and bows.size() == 4, "all paid births tracked")
	_expect(ResourceManager.get_all_resources(1) == {"food": before.food - 165, "wood": before.wood - 170, "gold": before.gold - 60}, "exact cost of four Longbows and a Horseman")
	_expect(GameManager.get_reserved_population(1) == 0, "all reservations consumed")
	defender.command_stop()
	defender.global_position = map.tile_to_world(Vector2i(42, 46))
	return failures.is_empty()


func _stage(deadline: float) -> void:
	ai._release_objective_units()
	ai._game_time = DEPARTURE
	GameManager.game_time = DEPARTURE
	SAVE.new()._write(ai, SAVE.AI_FIELDS, {"_easy_regroup_until": deadline})
	site.state = site.SiteState.CAPTURED
	site.owning_player = 0
	site.capture_progress = 1.0
	site.victory_timer = 120.0
	site._census_cooldown = 0.0
	for unit: UnitBase in ai._get_fighting_units():
		unit.command_stop()
		unit.stance = UnitBase.Stance.STAND_GROUND
	rider.global_position = map.tile_to_world(Vector2i(59, 29))
	for index in 3:
		var offset: int = (index - 1) * 2
		bows[index].global_position = map.tile_to_world(Vector2i(60 + offset, 28 + offset))
	bows[3].global_position = map.tile_to_world(Vector2i(71, 16)) # Home reserve.


func _test_choices() -> void:
	_stage(DEPARTURE)
	site.victory_timer = site.victory_hold_time - 5.0
	ai._check_attack_or_defend()
	_expect(ai._objective_units.size() == 5 and rider in ai._objective_units, "last chance still uses the urgent five")
	_stage(DEPARTURE)
	ai._healing_ids[bows[0].get_instance_id()] = true
	ai._check_attack_or_defend()
	_expect(rider in ai._objective_units, "no complete alternative among fit fighters preserves the ordinary response")
	ai._healing_ids.clear()
	_stage(DEPARTURE)
	ai._check_attack_or_defend()
	var original := ai._objective_units.duplicate()
	_expect(rider not in original and bows[3] not in original, "no lone rider or home reserve in the relief squad")
	# A nearer reinforcement can exceed the ordinary 800 px membership bonus.
	rider.global_position = map.tile_to_world(Vector2i(47, 41))
	ai._game_time += ai._decision_interval
	ai._check_attack_or_defend()
	_expect(ai._objective_units == original, "nearby reinforcement cannot displace a marching member")


func _approach(deadline: float) -> Array[float]:
	_stage(deadline)
	var arrivals: Array[float] = []
	var entered: Array[UnitBase] = []
	var decision_steps := roundi(ai._decision_interval / STEP)
	for step in 500:
		var elapsed := step * STEP
		ai._game_time = DEPARTURE + elapsed
		GameManager.game_time = ai._game_time
		if step % decision_steps == 0:
			ai._check_scouting()
			ai._check_attack_or_defend()
			_expect(ai._objective_units.size() == 3 and not ai._attack_in_progress, "single three-person objective assignment")
		for unit: UnitBase in ai._get_fighting_units():
			unit._process(STEP)
			if unit not in entered and unit.global_position.distance_to(site.global_position) <= site.get_capture_radius_world():
				entered.append(unit)
				arrivals.append(elapsed + STEP)
		site._process(STEP)
		if not arrivals.is_empty() and elapsed + STEP >= arrivals[0] + 2.0:
			break
	_expect(site.state == site.SiteState.CONTESTED, "actual ring census detects the challenge")
	_expect(not entered.is_empty() and (entered[0] == rider) != is_finite(deadline), "rider leads only the original challenge")
	return arrivals


func _test_casualty() -> void:
	var squad := ai._objective_units.duplicate()
	if squad.size() < 3:
		_expect(false, "missing squad at first casualty")
		return
	var expected := ai._game_time + 75.0
	squad[0].take_damage(10000.0)
	ai._game_time += 1.0
	squad[1].take_damage(10000.0)
	var codec := SAVE.new()
	var saved := codec._read(ai, SAVE.AI_FIELDS)
	ai._easy_regroup_until = -INF
	codec._write(ai, SAVE.AI_FIELDS, {"_easy_regroup_until": saved._easy_regroup_until})
	_expect(is_equal_approx(ai._easy_regroup_until, expected), "save keeps the first loss deadline without extending it")
	site.state = site.SiteState.CAPTURING
	ai._game_time = expected - 0.01
	ai._check_attack_or_defend()
	_expect(ai._last_strategy_decision == "regroup_for_site" and ai._objective_units.is_empty(), "a recapture cannot evade the restored cooldown")
	ai._game_time = expected
	ai._check_attack_or_defend()
	_expect(ai._count_easy_objective_fighters() == 3, "surviving fighters respond at the deadline")


func _expect(condition: bool, label: String) -> void:
	if not condition and label not in failures:
		failures.append(label)
		push_error("[FAIL] easy_relief_arrival " + label)


func _finish() -> void:
	main.free()
	if failures.is_empty():
		print("[PASS] easy_relief_arrival")
	get_tree().quit(0 if failures.is_empty() else 1)
