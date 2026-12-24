extends Node
## Exercise real orders and death signals without running a full skirmish.

const SAVE := preload("res://scripts/main/solo_match_state.gd")
var failures: Array[String] = []

class Arena extends Node2D:
	var sacred_site: Node2D
	func tile_to_world(_tile: Vector2i) -> Vector2:
		return sacred_site.position
	func is_entity_visible_to_player(_entity: Node2D, _player: int) -> bool:
		return true


func _unit(ai: AIController, owner: int, point: Vector2, kind: String = "infantry") -> UnitBase:
	var unit := load("res://scenes/units/" + kind + ".tscn").instantiate() as UnitBase
	unit.player_owner = owner
	unit.position = point
	add_child(unit)
	if owner == ai.player_id:
		ai.register_unit(unit)
	return unit


func _ready() -> void:
	AudioManager.set_all_enabled(false)
	GameManager.selected_population_limit = 80
	GameManager.selected_match_mode = SkirmishData.MatchMode.STANDARD
	GameManager.initialize_game(2)
	var map := Arena.new()
	add_child(map)
	var site := preload("res://scenes/map/sacred_site.tscn").instantiate()
	map.add_child(site)
	map.sacred_site = site
	site.position = Vector2(950, 300)
	site.state = 2
	site.owning_player = 0
	site.victory_wake_time = 0.0
	var ai := AIController.new()
	add_child(ai)
	ai.difficulty = AIController.Difficulty.EASY
	ai.game_map = map
	ai.start_ai(Vector2i.ZERO, Vector2.ZERO)
	ai._decision_timer.stop()
	ai._game_time = SkirmishData.SACRED_VICTORY_WAKE_SECONDS - 1.0
	_expect(not ai._uses_easy_site_squads() and not ai._may_assault_town_centers(), "opening and Town Center grace intact")
	ai._game_time = 900.0
	for level in [AIController.Difficulty.MEDIUM, AIController.Difficulty.HARD]:
		ai.difficulty = level
		_expect(not ai._uses_easy_site_squads(), "other difficulties unchanged")
	ai.difficulty = AIController.Difficulty.EASY
	GameManager.players[1].max_population = 60
	_expect(not ai._uses_easy_site_squads(), "compact unchanged")
	GameManager.players[1].max_population = 80
	var scout := _unit(ai, 1, ai._base_position, "scout")
	ai._game_time = 899.0
	site.state = site.SiteState.CAPTURING
	ai._check_scouting()
	ai._check_attack_or_defend()
	_expect(ai._objective_mode == AIController.ObjectiveMode.CONTEST and ai._objective_units == [scout], "fresh claim preempts neutral initiative even without a visible enemy")
	_expect(scout.current_state == UnitBase.State.MOVING and scout.move_target.distance_to(site.position) < site.get_capture_radius_world(), "lone scout intercepts the capture")
	scout.position = site.position
	site.state = site.SiteState.CAPTURED
	ai._game_time = 900.0
	for index in 2:
		_unit(ai, 1, site.position + Vector2(12 * index, 0))
	ai._check_scouting()
	ai._check_attack_or_defend()
	_expect(ai._objective_units.is_empty() and scout.move_target.distance_to(site.position) > site.get_capture_radius_world(), "two fighters wait and scout leaves the ring")
	for index in 4:
		_unit(ai, 1, site.position + Vector2(40 + index * 15, 0))
	var codec := SAVE.new()
	# Large Easy saves before this policy have an unused, expired deadline.
	codec._write(ai, SAVE.AI_FIELDS, {"_easy_regroup_until": -INF, "_sacred_armed_guard": {"$ref": 0}})
	ai._check_attack_or_defend()
	var squad := ai._objective_units.duplicate()
	_expect(squad.size() == 3 and scout not in squad, "old save can challenge with three fighters")
	if squad.size() >= 3:
		squad[0].take_damage(10000.0)
		var until := ai._easy_regroup_until
		ai._game_time += 1.0
		squad[1].take_damage(10000.0)
		_expect(is_equal_approx(until, 975.0) and ai._easy_regroup_until == until, "casualties start one 75-second recovery")
		site.state = site.SiteState.CAPTURING
		ai._check_attack_or_defend()
		_expect(ai._last_strategy_decision == "regroup_for_site", "recapture cannot bypass a real loss")
		site.state = site.SiteState.CAPTURED
		var saved := codec._read(ai, SAVE.AI_FIELDS)
		ai._easy_regroup_until = -INF
		codec._write(ai, SAVE.AI_FIELDS, {"_easy_regroup_until": saved._easy_regroup_until})
		ai._check_attack_or_defend()
		_expect(ai._last_strategy_decision == "regroup_for_site" and not ai._attack_in_progress and ai._objective_units.is_empty(), "restored regroup blocks field and objective orders")
		var raider := _unit(ai, 0, Vector2(20, 0))
		ai._check_attack_or_defend()
		_expect(ai._last_strategy_decision == "base_defense", "home defense wins over regroup")
		raider.free()
		ai._game_time = until
		ai._check_attack_or_defend()
		_expect(ai._count_easy_objective_fighters() == 3, "next squad can leave when recovered")
	site.owning_player = 1
	ai._check_sacred_site_strategy()
	var guard := ai._sacred_armed_guard
	_expect(guard != null and ai._objective_units.size() == 3, "owner retains a guard and escorts")
	if guard != null:
		guard.position = site.position
		var generation := guard._command_generation
		_unit(ai, 0, site.position + Vector2(200, 0))
		ai._check_sacred_site_strategy()
		_expect(guard.stance == UnitBase.Stance.STAND_GROUND and guard.attack_target == null and generation == guard._command_generation, "guard holds while escorts engage")
		_expect(ai._objective_units.any(func(unit: UnitBase) -> bool: return unit.attack_target != null), "escorts engage the visible threat")
	GameManager.selected_match_mode = SkirmishData.MatchMode.QUICK_CONTROL
	GameManager.initialize_game(2)
	_expect(not ai._uses_easy_site_squads(), "Control race unchanged")
	if failures.is_empty():
		print("[PASS] easy_regroup")
	get_tree().quit(0 if failures.is_empty() else 1)


func _expect(condition: bool, label: String) -> void:
	if not condition:
		failures.append(label)
		push_error(label)
