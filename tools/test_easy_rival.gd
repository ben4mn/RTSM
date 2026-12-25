extends "res://tools/rival_fixture.gd"
## Easy, alive: he visits a player who can take it, with the horn and with few
## men, and after a lost battle his new men wait for each other and come out
## together. All of it is paid for and survives a save.

const INF_ := UnitData.UnitType.INFANTRY

var gentle: RefCounted


func run_cases() -> void:
	case_name = "easy_rival"
	_begin(140.0)
	await _check_who_is_visited()
	await _check_early_visit()
	await _check_visit()
	await _check_visit_from_a_town_under_attack()
	await _check_outmatched()
	await _check_visit_is_saved()
	await _check_no_battle_lost()
	await _check_breath()
	await _check_goes_home_and_he_follows()
	await _check_breath_is_saved()
	await _check_limits()
	await _check_other_levels()


func _begin(at_time: float) -> void:
	take_over(AIController.Difficulty.EASY, at_time)
	main._guided_opening_active = false
	gentle = ai._gentle


func fresh() -> void:
	await clear_soldiers()
	ai._release_objective_units()
	ai._raid_units.clear()
	ai._last_defense_threat_time = -INF
	ai._last_stand.restore({})
	ai._shrine.units.clear()
	gentle.restore({})


func player_army(count: int, at: Vector2i = tc_tile() + Vector2i(6, -6)) -> Array[UnitBase]:
	var result: Array[UnitBase] = []
	for index: int in count:
		result.append(spawn_at(INF_, 0, free_tile(at, index)))
	return result


func in_his_town() -> Vector2i:
	return map.world_to_tile(home.global_position) + Vector2i(-5, 5)


func men(count: int) -> Array[UnitBase]:
	var kinds: Array = []
	kinds.resize(count)
	kinds.fill(INF_)
	return rival_units(kinds, Vector2i(4, 4))


func decide() -> void:
	ai._cleanup_references()
	ai._update_enemy_memory()
	ai._check_attack_or_defend()


func _check_who_is_visited() -> void:
	await fresh()
	men(6)
	var army: Array[UnitBase] = player_army(6)
	ai._game_time = gentle.VISIT_FROM - 1.0
	decide()
	expect(not gentle.visiting, "nobody comes before 2:30")
	ai._game_time = gentle.VISIT_FROM
	main._guided_opening_active = true
	decide()
	expect(not gentle.visiting, "nobody comes during the guided start")
	main._guided_opening_active = false
	kill(army.pop_back())
	decide()
	expect(not gentle.visiting and not ai._attack_in_progress, "nobody comes to a player with five soldiers")
	ai._game_time = AIController.EASY_FIRST_ATTACK_SECONDS - 1.0
	decide()
	expect(not gentle.visiting and not ai._attack_in_progress, "nor before 4:30")
	ai._game_time = gentle.VISIT_FROM
	player_army(1, tc_tile() + Vector2i(-6, 6))
	decide()
	expect(gentle.visiting and ai._raid_units.size() == 3, "three come to a player with six")
	await fresh()
	men(6)
	player_army(12)
	decide()
	expect(ai._raid_units.size() == 4, "four come to a player with twelve")


## Eight soldiers in the first minutes are no beginner's.
func _check_early_visit() -> void:
	await fresh()
	men(6)
	var army: Array[UnitBase] = player_army(8)
	ai._game_time = gentle.EARLY_FROM - 1.0
	decide()
	expect(not gentle.visiting, "nobody comes before 1:25")
	ai._game_time = gentle.EARLY_FROM
	kill(army.pop_back())
	decide()
	expect(not gentle.visiting, "nor to a player with seven")
	player_army(1, tc_tile() + Vector2i(-6, 6))
	var before: int = main._player_units[1].size()
	decide()
	expect(gentle.visiting and ai._raid_units.size() == 3 and main._player_units[1].size() == before, "three of his own men come to one with eight (%d)" % ai._raid_units.size())
	await fresh()
	men(3)
	player_army(12)
	decide()
	expect(ai._raid_units.size() == 2, "two when he has three (%d)" % ai._raid_units.size())
	ai._game_time = gentle.VISIT_FROM


func _check_visit() -> void:
	await fresh()
	ai._game_time = gentle.VISIT_FROM
	var own: Array[UnitBase] = men(6)
	player_army(6)
	decide()
	var visitors: Array = ai._raid_units.duplicate()
	expect(launches.size() == 1 and gentle.goal.distance_to(map.tile_to_world(tc_tile())) > ai._raiders.ARROW_RADIUS, "they do not go to the Town Center")
	expect(horns.is_empty(), "the horn waits until they are near")
	var hunted: Array = [false]
	var far: Array = [INF]
	await drive(func() -> void:
		decide()
		if not horns.is_empty() and far[0] == INF and gentle.visiting:
			far[0] = ai._get_closest_wave_distance(visitors, gentle.goal),
		func() -> bool: return not gentle.visiting, 200.0,
		func() -> void: hunted[0] = hunted[0] or visitors.any(func(unit: Variant) -> bool: return is_instance_valid(unit) and unit.attack_target is Villager and unit.current_state == UnitBase.State.ATTACKING))
	expect(horns.size() == 1 and far[0] > 500.0 and far[0] <= AIController.EASY_HORN_DISTANCE, "one horn, about ten seconds before they arrive (%s, %s)" % [horns.size(), far[0]])
	expect(not hunted[0], "they do not hunt villagers")
	expect(not gentle.visiting and ai._raid_units.is_empty(), "then they go home again")
	expect(own.filter(func(unit: Variant) -> bool: return is_instance_valid(unit) and unit not in visitors).size() == 3, "the others stayed")
	ai._game_time = gentle.visit_over_at + gentle.VISIT_REST - 1.0
	men(4)
	decide()
	expect(not gentle.visiting, "the next visit waits for 100 seconds")
	ai._game_time += 1.0
	decide()
	expect(gentle.visiting and ai._raid_units.size() == 4, "and is one man bigger")
	await fresh()
	gentle.visits = 9
	men(9)
	player_army(14)
	decide()
	expect(ai._raid_units.size() == gentle.MOST_VISITORS, "never more than six")


func _check_visit_from_a_town_under_attack() -> void:
	await fresh()
	ai._game_time = gentle.VISIT_FROM
	men(6)
	player_army(7, in_his_town())
	await step(0.5)
	decide()
	expect(gentle.visiting and ai._raid_units.size() == 2, "under attack two slip away (%d)" % ai._raid_units.size())
	expect(gentle.way.is_finite(), "by a way round")
	decide()
	expect(ai._raid_units.all(func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.MOVING), "and the defence of the town does not call them back")


func _check_outmatched() -> void:
	await fresh()
	ai._game_time = gentle.VISIT_FROM
	men(6)
	player_army(6)
	decide()
	var visitors: Array = ai._raid_units.duplicate()
	player_army(8, map.world_to_tile(visitors[0].global_position) + Vector2i(-2, 2))
	await step(0.3)
	decide()
	expect(gentle.visiting, "at home nobody holds them back")
	var place: Vector2i = map.world_to_tile(home.global_position.lerp(map.tile_to_world(tc_tile()), 0.35))
	for index: int in visitors.size():
		visitors[index].position = map.tile_to_world(free_tile(place, index))
	player_army(8, place + Vector2i(-2, 2))
	await step(0.3)
	decide()
	expect(not gentle.visiting and visitors.all(func(unit: UnitBase) -> bool: return unit not in ai._raid_units), "outmatched they turn back")
	expect(gentle.visits == 0 and is_equal_approx(gentle._next_visit_at, ai._game_time + gentle.TRY_AGAIN), "and try again soon, nobody has heard them")


func _check_visit_is_saved() -> void:
	await fresh()
	ai._game_time = gentle.VISIT_FROM
	men(6)
	player_army(6)
	decide()
	await step(2.0)
	var goal: Vector2 = gentle.goal
	await save_and_reload()
	_begin(main.ai_controller._game_time)
	expect(gentle.visiting and ai._raid_units.size() == 3 and gentle.goal.is_equal_approx(goal), "a visit goes on after a save")
	await drive(decide, func() -> bool: return not horns.is_empty(), 120.0)
	expect(horns.size() == 1, "with its horn")


## Four of six fall before the player's men.
func _lose_a_battle(foes: int = 8) -> void:
	await fresh()
	ai._game_time = 300.0
	gentle._next_visit_at = 399.0
	player_army(foes, in_his_town())
	for unit: UnitBase in men(5).slice(0, 4):
		kill(unit)
	await step(0.3)


func _check_no_battle_lost() -> void:
	await fresh()
	ai._game_time = 300.0
	gentle._next_visit_at = 399.0
	for unit: UnitBase in men(5).slice(0, 3):
		kill(unit)
	decide()
	expect(not gentle.is_gathering(), "three men are no lost battle")
	ai._game_time += gentle.LOST_SECONDS + 1.0
	kill(men(1)[0])
	decide()
	expect(not gentle.is_gathering(), "nor are four over a long time")


func _check_breath() -> void:
	await _lose_a_battle()
	# The town stands for this test, and the player's men do not come to the gathering.
	for foe: UnitBase in main._player_units[0]:
		foe.process_mode = Node.PROCESS_MODE_DISABLED
	var barracks: BuildingBase = main._player_buildings[1].filter(func(building: BuildingBase) -> bool: return building.building_type == BuildingData.BuildingType.BARRACKS).front() if main._player_buildings[1].any(func(building: BuildingBase) -> bool: return building.building_type == BuildingData.BuildingType.BARRACKS) else null
	if barracks == null:
		barracks = main._spawn_building(BuildingData.BuildingType.BARRACKS, 1, free_tile(map.world_to_tile(home.global_position) + Vector2i(8, -8), 0))
		barracks.complete_instantly()
		ai.register_building(barracks)
	decide()
	expect(gentle.is_gathering() and gentle.is_catching_breath(), "after a lost battle he gathers")
	var before: Dictionary = ResourceManager.get_all_resources(1).duplicate()
	ai._is_under_pressure = true
	ai._check_military_production()
	var queued: int = ai._count_queued_military_units()
	expect(queued >= 1 and ResourceManager.get_resource(1, "food") <= int(before.food) - 50 * queued, "his new men are paid for (%d)" % queued)
	var recruits: Array[UnitBase] = men(2)
	await drive(decide, func() -> bool: return false, 8.0)
	expect(gentle.is_gathering() and horns.is_empty(), "three wait")
	expect(recruits.all(func(unit: UnitBase) -> bool: return unit.stance == UnitBase.Stance.STAND_GROUND and unit.global_position.distance_to(ai._muster.home_point()) < 260.0), "under the arrows of his Town Center")
	men(2)
	await drive(decide, func() -> bool: return not gentle.sally.is_empty(), 10.0)
	expect(gentle.sally.size() >= 4 and horns.size() == 1, "with five they come out together, and the horn says so")
	var foes: Array = gentle._foes_in_town()
	expect(ai._evaluate_units_strength(gentle.sally) <= ai._evaluate_units_strength(foes) * gentle.FAIR_SHARE + 0.1, "never with more than their fair share")
	expect(gentle.sally.all(func(unit: UnitBase) -> bool: return unit.attack_move), "against the men in his town")
	expect(gentle.breaths == 1 and ai._last_stand._rallies(), "the last charge waits for them")
	for unit: UnitBase in gentle.sally.duplicate():
		kill(unit)
	decide()
	expect(gentle.sally.is_empty() and not gentle.is_gathering(), "not twice within a minute")
	expect(ai._last_stand._rallies(), "nor does the last charge come right after them")
	ai._game_time += gentle.CHARGE_WAITS
	expect(not ai._last_stand._rallies(), "but it does not wait for long")
	main._stats[0].units_killed = 0  # Else it is time for the last charge.
	ai._game_time += gentle.BREATH_REST
	gentle.losses = [ai._game_time, ai._game_time, ai._game_time, ai._game_time]
	decide()
	expect(gentle.is_gathering(), "a second time after a minute")
	gentle._end_breath([])
	gentle.breaths = gentle.BREATHS
	ai._game_time += gentle.BREATH_REST
	gentle.losses = [ai._game_time, ai._game_time, ai._game_time, ai._game_time]
	decide()
	expect(not gentle.is_gathering(), "never a third time")


func _check_goes_home_and_he_follows() -> void:
	await _lose_a_battle()
	decide()
	expect(gentle.is_gathering(), "he gathers")
	for unit: Variant in main._player_units[0].duplicate():
		if is_instance_valid(unit) and not unit is Villager:
			kill(unit)
	player_army(12)
	men(4)
	gentle._set_off(men(1), gentle._choose_goal())
	await drive(decide, func() -> bool: return false, 3.0)
	expect(gentle.is_gathering(), "while others are on a visit they wait")
	gentle._turn_back()
	await drive(decide, func() -> bool: return gentle.visiting, 10.0)
	expect(gentle.visiting and gentle.sally.is_empty() and ai._raid_units.size() >= 4, "nobody is in his town any more: he goes to the player's")


func _check_breath_is_saved() -> void:
	await _lose_a_battle()
	for foe: UnitBase in main._player_units[0]:
		foe.process_mode = Node.PROCESS_MODE_DISABLED
	decide()
	var since: float = gentle.gathers_since
	ai._game_time += 10.0
	await save_and_reload()
	_begin(main.ai_controller._game_time)
	for foe: UnitBase in main._player_units[0]:
		foe.process_mode = Node.PROCESS_MODE_DISABLED
	expect(gentle.is_gathering() and is_equal_approx(gentle.gathers_since, since), "the gathering goes on after a save")
	men(4)
	await drive(decide, func() -> bool: return not gentle.sally.is_empty(), 10.0)
	expect(not gentle.sally.is_empty(), "and comes out")
	await save_and_reload()
	_begin(main.ai_controller._game_time)
	expect(not gentle.sally.is_empty() and gentle.breaths == 1, "those who came out are still together")


func _check_limits() -> void:
	await fresh()
	ai._is_under_pressure = false
	expect(ai._get_easy_army_cap() == AIController.EASY_ARMY_CAP, "ten soldiers in peace")
	ai._is_under_pressure = true
	expect(ai._get_easy_army_cap() == AIController.EASY_PRESSED_LEAST, "six at least when attacked")
	expect(ai._get_target_villager_count() == int(AIController.VILLAGER_TARGETS[0]), "an attack does not make his town smaller")
	ai._is_under_pressure = false


func _check_other_levels() -> void:
	for level: int in [AIController.Difficulty.MEDIUM, AIController.Difficulty.HARD]:
		ai.difficulty = level as AIController.Difficulty
		expect(not gentle.active() and not gentle.tick([]) and not gentle.visits_player() and not gentle.wants_wood(), "Medium and Hard do without it")
