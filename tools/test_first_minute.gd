extends Node
## The first 90 seconds of a normal opening, on three maps, villagers first and
## soldiers first: for every second, can something useful be paid, or does
## somebody wait for an order? A hole is a stretch in which neither is true. The
## player here acts once in ACT_SECONDS.

const U := UnitData.UnitType
const B := BuildingData.BuildingType
const SECONDS := 90
const ACT_SECONDS := 2.5
const HOLE := 10
## So many of a kind wait in line, about a minute of work, and more is of no use.
const AHEAD := 6
const SEEDS: Array[int] = [101, 7, 1711]

var _failures: Array[String] = []
var main: Node
var _longest: Array[int] = []
var _visited: Array[Node2D] = []


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	AudioManager.set_all_enabled(false)
	GameManager.guided_opening_enabled = false
	GameManager.selected_population_limit = 100
	GameManager.selected_match_mode = SkirmishData.MatchMode.STANDARD
	GameManager.selected_rival = 1
	GameManager.selected_difficulty = 0
	SkirmishData.town_only = false
	for seed_value: int in SEEDS:
		for soldiers_first: bool in [false, true]:
			await _play(0, seed_value, soldiers_first)
	Engine.time_scale = 1.0
	# One match differs from the next by a load or two, and the mean by two seconds.
	var mean: float = float(_longest.reduce(func(sum: int, each: int) -> int: return sum + each, 0)) / _longest.size()
	if mean > HOLE + 2 or _longest.max() > HOLE * 2:
		_failures.append("nothing to do for so many seconds: %s" % [_longest])
	for failure: String in _failures:
		push_error("[FAIL] first_minute: " + failure)
	if _failures.is_empty():
		print("[PASS] first_minute")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _play(map_type: int, seed_value: int, soldiers_first: bool) -> void:
	GameManager.selected_map_seed = seed_value
	GameManager.selected_map_archetype = map_type
	main = (load("res://scenes/main/main.tscn") as PackedScene).instantiate()
	add_child(main)
	while not is_instance_valid(main.get("_building_placement")) or GameManager.current_state != GameManager.GameState.PLAYING:
		await get_tree().process_frame
	Engine.time_scale = 6.0
	_visited.clear()
	var next_act: float = 3.0
	var look: int = 0
	var quiet: int = 0
	var holes: Array[String] = []
	var longest: int = 0
	var empty: int = 0
	var stocks: Array[String] = []
	while look < SECONDS:
		await get_tree().process_frame
		if GameManager.game_time >= next_act:
			next_act = GameManager.game_time + ACT_SECONDS
			_act(soldiers_first)
		if GameManager.game_time < look + 1:
			continue
		look += 1
		if look % 15 == 0:
			stocks.append("%d/%d/%d" % [_has("food"), _has("wood"), _has("gold")])
		if _choices().is_empty() and _waiting().is_empty():
			quiet += 1
			empty += 1
			longest = maxi(longest, quiet)
			if look < SECONDS:
				continue
		if quiet >= 5:
			holes.append("%d-%d" % [look - quiet, look])
		quiet = 0
	var label: String = "map %d seed %d %s" % [map_type, seed_value, "soldiers" if soldiers_first else "villagers"]
	print("[E3] %s: longest %d, empty %d of %d, holes %s, stock each 15 s %s" % [label, longest, empty, SECONDS, holes, stocks])
	_longest.append(longest)
	main.free()
	Engine.time_scale = 1.0


func _has(kind: String) -> int:
	return ResourceManager.get_resource(0, kind)


## What a player would spend on now, the best first.
func _choices(soldiers_first: bool = false) -> Array[StringName]:
	var offers: Dictionary[int, Dictionary] = TrainOffers.survey(main)
	var can: Array[StringName] = []
	if _room() <= 4 and ResourceManager.can_afford(0, BuildingData.get_building_cost(B.HOUSE, 0)):
		can.append(&"house")
	for type: int in [U.INFANTRY, U.VILLAGER] if soldiers_first else [U.VILLAGER, U.INFANTRY]:
		if offers[type]["state"] == TrainOffers.State.READY and offers[type]["queued"] < AHEAD:
			can.append(StringName(str(type)))
	if not _is_coming(B.RESOURCE_CAMP) and not _owns(B.RESOURCE_CAMP) and ResourceManager.can_afford(0, BuildingData.get_building_cost(B.RESOURCE_CAMP, 0)):
		can.append(&"camp")
	# The home flock lasts about a minute and a half.
	if GameManager.game_time >= 45.0 and _owns(B.RESOURCE_CAMP) and not _owns(B.FARM) and ResourceManager.can_afford(0, BuildingData.get_building_cost(B.FARM, 0)):
		can.append(&"farm")
	return can


## The Scout stands: into the dark near home with him, where the sheep are.
func _send_scout() -> void:
	var jobs: MapJobs = main.deck_orders.handlers[&"jobs"]
	var scout: UnitBase = jobs._nearest_scout(Vector2.ZERO)
	if scout == null or scout.current_state != UnitBase.State.IDLE:
		return
	var home: Vector2i = main.game_map.world_to_tile(main._player_town_center.global_position)
	for radius: int in range(16, 40, 4):
		for step: int in 12:
			var tile := Vector2i(Vector2(home) + Vector2.from_angle(TAU * step / 12.0) * radius)
			if tile == main.game_map.clamp_tile_to_map(tile) and main.game_map.is_tile_walkable(tile) and not main.game_map.fog_of_war.is_explored(tile):
				jobs._ride_into_dark(main.game_map.tile_to_world(tile))
				return


func _act(soldiers_first: bool) -> void:
	_send_scout()
	var waiting: Array = _waiting()
	if not waiting.is_empty():
		var goal: Node2D = null
		for shrine: Node2D in main.game_map.shrines:
			if shrine not in _visited and (goal == null or shrine.global_position.distance_to(waiting[0].global_position) < goal.global_position.distance_to(waiting[0].global_position)):
				goal = shrine
		if goal != null:
			_visited.append(goal)
			for unit: UnitBase in waiting:
				unit.command_move(goal.global_position)
			return
	var can: Array[StringName] = _choices(soldiers_first)
	if can.is_empty():
		return
	match can[0]:
		&"house":
			main.deck_orders.handlers[&"build"].build_near_home(B.HOUSE)
		&"camp":
			main.deck_orders.handlers[&"build"].handle(&"build:camp", {"kind": &"tap"})
		&"farm":
			main.deck_orders.handlers[&"build"].build_near_home(B.FARM)
		_:
			var type: int = int(String(can[0]))
			(TrainOffers.survey(main)[type]["producer"] as BuildingBase).get_production_queue().enqueue_unit(type)


## Soldiers with nothing to do. Those at a shrine that is not full yet earn something there.
func _waiting() -> Array:
	return main._player_units[0].filter(func(unit: Variant) -> bool:
		if not is_instance_valid(unit) or unit.unit_type != U.INFANTRY or unit.current_state != UnitBase.State.IDLE:
			return false
		return not main.game_map.shrines.any(func(shrine: Node2D) -> bool: return shrine in _visited and shrine.global_position.distance_to(unit.global_position) < 260.0 and shrine.fill < 1.0) and _visited.size() < main.game_map.shrines.size())


## Free places, those of the Houses in work too.
func _room() -> int:
	var coming: int = main._player_buildings[0].filter(func(one: Variant) -> bool: return is_instance_valid(one) and one.building_type == B.HOUSE and one.state == BuildingBase.State.CONSTRUCTING).size()
	return int(GameManager.players[0]["population_cap"]) - GameManager.get_committed_population(0) + coming * int(BuildingData.get_building_stats(B.HOUSE)["pop_provided"])


func _is_coming(kind: int) -> bool:
	return main._player_buildings[0].any(func(one: Variant) -> bool: return is_instance_valid(one) and one.building_type == kind and one.state == BuildingBase.State.CONSTRUCTING)


func _owns(kind: int) -> bool:
	return main._player_buildings[0].any(func(one: Variant) -> bool: return is_instance_valid(one) and one.building_type == kind)
