extends "res://tools/rival_fixture.gd"
## The two named rivals: who is picked, how their clocks and sizes differ, that
## the pick is announced, saved and carried into a rematch, and that Easy, small
## populations and older saves keep the standard rival.

const CODEC: GDScript = preload("res://scripts/main/solo_match_state.gd")
const PLAN := preload("res://scripts/ai/rival_plan.gd")


func run_cases() -> void:
	case_name = "rival_plan"
	take_over(AIController.Difficulty.MEDIUM, 0.0)
	_check_choice()
	await _check_wolf()
	await _check_mason()
	_check_standard()
	await _check_save_and_rematch()
	await _check_setup()
	_check_harder()


func _check_choice() -> void:
	var plan: RefCounted = ai._plan
	var seen: Dictionary = {}
	for map_seed: int in range(100, 110):
		plan.choose(PLAN.Id.NONE, map_seed)
		var first: int = plan.id
		plan.choose(PLAN.Id.NONE, map_seed)
		expect(plan.id == first and first != PLAN.Id.NONE, "the map seed always picks the same rival")
		seen[first] = true
	expect(seen.size() == 2, "different maps bring both rivals")
	plan.choose(PLAN.Id.WOLF, 101)
	expect(plan.id == PLAN.Id.WOLF and plan.introduction() == "Rival: the Wolf. Strikes early, strikes often.", "a chosen rival is the one you meet, and says so")
	plan.choose(PLAN.Id.MASON, 100)
	expect(plan.id == PLAN.Id.MASON and plan.rival_name() == "The Mason", "the other one too")


func _soldiers_wanted(at: float, age: int) -> int:
	ai._game_time = at
	GameManager.players[1].age = age
	ResourceManager._player_resources[1].merge({"food": 0, "wood": 0, "gold": 0}, true)
	return ai._plan.soldier_cap(3)


func _check_wolf() -> void:
	for level: int in [AIController.Difficulty.MEDIUM, AIController.Difficulty.HARD]:
		ai.difficulty = level as AIController.Difficulty
		ai._plan.id = PLAN.Id.NONE
		GameManager.players[1].age = 2
		var usual_wave: int = ai._get_attack_threshold()
		ai._plan.id = PLAN.Id.WOLF
		expect(ai._get_attack_threshold() < usual_wave, "the Wolf comes in small packs")
		expect(_soldiers_wanted(120.0, 1) >= 8, "it trains its pack before the second age")
		for age: int in [2, 3]:
			GameManager.players[1].age = age
			ai._plan.id = PLAN.Id.WOLF
			var villagers: int = ai._get_target_villager_count()
			ai._plan.id = PLAN.Id.MASON
			expect(villagers < ai._get_target_villager_count(), "the Wolf keeps fewer villagers than the Mason")
		ai._plan.id = PLAN.Id.WOLF
		GameManager.players[1].age = 3
		if level == AIController.Difficulty.MEDIUM:
			expect(_soldiers_wanted(900.0, 3) + ai._get_target_villager_count() <= GameManager.get_player_population_limit(1) * 0.9, "on Medium it never fills its houses and can be outgrown")
		GameManager.players[1].age = 2
	ai.difficulty = AIController.Difficulty.MEDIUM
	GameManager.players[1].age = 1
	ai._has_launched_field_attack = false
	var pack: Array[UnitBase] = rival_units([UnitData.UnitType.INFANTRY, UnitData.UnitType.INFANTRY, UnitData.UnitType.INFANTRY, UnitData.UnitType.INFANTRY, UnitData.UnitType.INFANTRY, UnitData.UnitType.INFANTRY, UnitData.UnitType.INFANTRY, UnitData.UnitType.INFANTRY])
	var first_at: float = ai._plan.value("first_attack_at", 0.0)
	expect(first_at >= 90.0, "nobody storms the town in the first minute and a half")
	ai._game_time = first_at - 2.0
	ai._check_attack_or_defend()
	expect(not ai._attack_in_progress, "no gathering before its time")
	ai._game_time = first_at + 2.0
	# They come to the shelter of the Town Center first.
	await drive(ai._check_attack_or_defend, func() -> bool: return ai._attack_in_progress, 30.0)
	expect(ai._attack_in_progress and ai._attack_wave_units.size() >= 4, "then the pack comes")
	for unit: UnitBase in pack:
		kill(unit)
	ai._clear_attack_wave()
	ai._has_launched_field_attack = false


func _check_mason() -> void:
	ai._plan.id = PLAN.Id.NONE
	GameManager.players[1].age = 2
	var usual_villagers: int = ai._get_target_villager_count()
	ai._plan.id = PLAN.Id.MASON
	expect(ai._get_target_villager_count() > usual_villagers, "the Mason wants many villagers")
	expect(_soldiers_wanted(60.0, 1) < _soldiers_wanted(200.0, 2) and _soldiers_wanted(200.0, 2) <= 22 and _soldiers_wanted(300.0, 2) <= 40 and _soldiers_wanted(480.0, 2) > 45, "a guard that grows, then a huge army, on Medium at a pace a player can match")
	ai._game_time = 240.0
	ai._feudal_reached_at = 160.0
	var targets: Dictionary = ai._get_target_building_counts(2)
	expect(targets[BuildingData.BuildingType.TOWN_CENTER] == 2 and targets[BuildingData.BuildingType.WATCH_TOWER] >= 2, "a second Town Center and towers")
	var order: Array = ai._plan.arrange([BuildingData.BuildingType.HOUSE, BuildingData.BuildingType.FARM, BuildingData.BuildingType.WATCH_TOWER])
	expect(order[1] == BuildingData.BuildingType.FARM, "the Town Center before the towers")
	expect(ai._get_attack_threshold() >= 16, "its army is big when it comes")
	var crowd: Array = range(42)
	ai._has_launched_field_attack = false
	expect(ai._plan.trim_first_wave(crowd).size() <= 26, "but on Medium its first attack is one a player can meet")
	ai._has_launched_field_attack = true
	expect(ai._plan.trim_first_wave(crowd).size() == 42, "and later ones bring everybody")
	ai._has_launched_field_attack = false
	await _check_mason_leaves_the_centre()


func _check_mason_leaves_the_centre() -> void:
	var site: Node2D = map.sacred_site
	var before: Array = [site.owning_player, site.state, site.victory_wake_time]
	var guard: Array[UnitBase] = rival_units([UnitData.UnitType.INFANTRY, UnitData.UnitType.INFANTRY, UnitData.UnitType.INFANTRY, UnitData.UnitType.INFANTRY, UnitData.UnitType.INFANTRY, UnitData.UnitType.INFANTRY])
	site.owning_player = 0
	site.state = site.SiteState.CAPTURED
	site.victory_wake_time = 0.0
	for id: int in [PLAN.Id.MASON, PLAN.Id.WOLF]:
		ai._plan.id = id as PLAN.Id
		var marches_at: float = ai._plan.value("first_attack_at", 0.0)
		for at: float in [200.0, marches_at + 100.0]:
			ai._game_time = at
			ai._check_sacred_site_strategy()
			expect(ai._objective_units.is_empty() == (at < marches_at), "%s at %d seconds: %d soldiers go for the centre" % [PLAN.NAMES[id], at, ai._objective_units.size()])
			ai._release_objective_units()
	# Holding the centre early, he does not put a tower there to be defended.
	site.owning_player = 1
	ai._plan.id = PLAN.Id.MASON
	var middle: Vector2i = map.world_to_tile(site.global_position)
	guard.append(spawn_at(UnitData.UnitType.INFANTRY, 1, free_tile(middle, 4)))
	await step(0.4)
	for at: float in [150.0, 400.0]:
		ai._game_time = at
		ai._build_site_search_cursors.clear()
		var tower: Vector2i = ai._find_build_location(BuildingData.BuildingType.WATCH_TOWER)
		expect((tower - middle).length() < 12.0 == (at > 320.0), "the Mason's tower at %d seconds stands at %s, the centre is %s" % [at, tower, middle])
	_check_trains_without_gold()
	for unit: UnitBase in guard:
		kill(unit)
	site.owning_player = before[0]
	site.state = before[1]
	site.victory_wake_time = before[2]


## Many Warriors and no gold for the other kinds: another Warrior, not nobody.
func _check_trains_without_gold() -> void:
	var stock: Dictionary = ResourceManager.get_all_resources(1)
	var age: int = GameManager.players[1].age
	GameManager.players[1].age = 2
	var house: BuildingBase = main._spawn_building(BuildingData.BuildingType.ARCHERY_RANGE, 1, ai._find_build_location(BuildingData.BuildingType.ARCHERY_RANGE))
	house.complete_instantly()
	for gold: int in [0, 200]:
		ResourceManager._player_resources[1].gold = gold
		var plan: Array = ai._get_scale_training_plan([UnitData.UnitType.INFANTRY, UnitData.UnitType.ARCHER, UnitData.UnitType.CAVALRY])
		expect(plan[0] == UnitData.UnitType.ARCHER and (UnitData.UnitType.INFANTRY in plan) == (gold == 0), "six Warriors and %d gold: it trains %s" % [gold, plan])
	GameManager.players[1].age = age
	ResourceManager._player_resources[1] = stock


func _check_standard() -> void:
	for id: int in [PLAN.Id.WOLF, PLAN.Id.MASON]:
		ai.difficulty = AIController.Difficulty.EASY
		ai._plan.choose(id, 100)
		expect(ai._plan.id == PLAN.Id.NONE and ai._plan.introduction().is_empty(), "Easy has no named rival")
		ai._plan.id = id as PLAN.Id
		expect(ai._get_target_villager_count() == int(AIController.MATURE_VILLAGER_TARGETS[AIController.Difficulty.EASY]), "and never plays one")
	ai.difficulty = AIController.Difficulty.MEDIUM
	GameManager.players[1].max_population = 60
	var limit: int = GameManager._match_population_limit
	GameManager._match_population_limit = 60
	ai._plan.choose(PLAN.Id.WOLF, 100)
	expect(GameManager.get_player_population_limit(1) == 60 and ai._plan.id == PLAN.Id.NONE, "small battles have no named rival")
	GameManager._match_population_limit = limit
	GameManager.players[1].max_population = limit
	GameManager.players[1].age = 1


func _check_save_and_rematch() -> void:
	ai._plan.id = PLAN.Id.MASON
	GameManager.selected_rival = PLAN.Id.WOLF
	var data: Dictionary = bytes_to_var(var_to_bytes(CODEC.new().capture(main)))
	expect(CODEC.validate(data) == "", "the match can be saved: %s" % CODEC.validate(data))
	main.free()
	await get_tree().process_frame
	SoloSave._pending_restore = data.duplicate(true)
	expect(await boot(), "and loaded")
	expect(main.ai_controller._plan.id == PLAN.Id.MASON, "the same rival goes on, whatever the setup says now")
	main._game_over_shown = true
	GameManager.players[1].is_defeated = true
	var playing: int = GameManager.current_state
	GameManager.current_state = GameManager.GameState.GAME_OVER
	expect(main._solo_rematch_settings().get("selected_rival") == PLAN.Id.MASON, "a rematch meets the same rival")
	GameManager.current_state = playing as GameManager.GameState
	GameManager.players[1].is_defeated = false
	main.free()
	await get_tree().process_frame
	data.ext.rival.erase("plan")
	data.ext.rival.erase("last_stand")
	SoloSave._pending_restore = data
	expect(await boot() and main.ai_controller._plan.id == PLAN.Id.NONE, "a save from before the plans keeps the rival it had")


func _check_setup() -> void:
	main.free()
	GameManager.set_state(GameManager.GameState.MENU)
	GameManager.selected_rival = PLAN.Id.NONE
	GameManager.selected_population_limit = 80
	var menu: Control = (load("res://scenes/ui/main_menu.tscn") as PackedScene).instantiate()
	add_child(menu)
	await get_tree().process_frame
	var choice: OptionButton = menu._rival_option
	menu._on_difficulty_changed(AIController.Difficulty.EASY)
	expect(not choice.visible, "Easy offers no choice of rival")
	menu._on_difficulty_changed(AIController.Difficulty.MEDIUM)
	expect(choice.visible and choice.selected == 0, "Medium does, and starts with a surprise")
	menu._on_population_selected(40)
	expect(not choice.visible, "a small battle does not")
	menu._on_population_selected(80)
	choice.item_selected.emit(PLAN.Id.MASON)
	expect(GameManager.selected_rival == PLAN.Id.MASON and GameManager.save_preferences(), "the choice counts for the next match")
	GameManager.selected_rival = PLAN.Id.NONE
	GameManager._load_preferences()
	expect(GameManager.selected_rival == PLAN.Id.MASON, "and is remembered")
	menu.free()


## "Harder rival" is somebody else on another map, and the button knows who.
func _check_harder() -> void:
	for played_rival: int in [PLAN.Id.NONE, PLAN.Id.WOLF, PLAN.Id.MASON]:
		for map_seed: int in [7, 8]:
			var played := {"selected_map_seed": map_seed, "selected_map_archetype": map_seed % 5, "selected_difficulty": AIController.Difficulty.EASY if played_rival == PLAN.Id.NONE else AIController.Difficulty.MEDIUM,
				"selected_population_limit": 80, "selected_match_mode": SkirmishData.MatchMode.STANDARD, "selected_civilization": 0, "selected_opponent_civilization": 1, "selected_rival": played_rival}
			var next: Dictionary = PLAN.harder_than(played)
			expect(next.selected_difficulty == played.selected_difficulty + 1 and next.selected_civilization == 0, "one step up, with my own kingdom")
			expect(next.selected_rival in PLAN.NAMES and next.selected_rival != played_rival, "it is the same character again")
			expect(next.selected_opponent_civilization != 1 and next.selected_map_archetype != played.selected_map_archetype and next.selected_map_seed == -1, "the same kingdom or map again")
			expect(CivilizationData.get_civilization_name(next.selected_opponent_civilization) in PLAN.describe(next), "the button does not say who comes")
