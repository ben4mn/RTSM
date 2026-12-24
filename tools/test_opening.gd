extends Node
## How both sides start, on every map: a finished House and Barracks, eight
## villagers at work, three Warriors on the way to a shrine, all reflected and
## all able to walk away. Then the first walk of each rival.

const OPENING_SEEDS: Array[int] = [101, 7, 424242, 1711]
var _failures: Array[String] = []


func _ready() -> void:
	_run.call_deferred()


func _expect(ok: bool, label: String) -> void:
	if not ok:
		_failures.append(label)


func _run() -> void:
	AudioManager.set_all_enabled(false)
	GameManager.guided_opening_enabled = false
	GameManager.selected_population_limit = 80
	GameManager.selected_match_mode = SkirmishData.MatchMode.STANDARD
	ScoutRides.enabled = false
	SkirmishData.town_only = false
	for map_type: int in MapData.MAP_ARCHETYPES:
		for seed_value: int in OPENING_SEEDS:
			var main: Node = await _open(seed_value, map_type, 1, 1)
			await _check_towns(main, "map %d seed %d" % [map_type, seed_value])
			if map_type == 0:
				_check_guide(main)
			main.free()
	for level: int in [0, 1, 2]:
		for rival: int in [1, 2]:
			await _check_first_walk(level, rival)
	Engine.time_scale = 1.0
	for failure: String in _failures:
		push_error("[FAIL] opening: " + failure)
	if _failures.is_empty():
		print("[PASS] opening")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _open(seed_value: int, map_type: int, level: int, rival: int) -> Node:
	GameManager.selected_map_seed = seed_value
	GameManager.selected_map_archetype = map_type
	GameManager.selected_difficulty = level
	GameManager.selected_rival = rival
	GameManager.selected_civilization = CivilizationData.ORDERED_IDS[2]  # two extra sheep on one side
	GameManager.selected_opponent_civilization = CivilizationData.ORDERED_IDS[0]
	var main: Node = (load("res://scenes/main/main.tscn") as PackedScene).instantiate()
	add_child(main)
	for frame: int in 900:
		if is_instance_valid(main.get("_building_placement")):
			break
		await get_tree().process_frame
	return main


func _check_towns(main: Node, label: String) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	var map: Node2D = main.game_map
	var generator: MapGenerator = map.map_generator
	var occupied: Dictionary = {}
	var layouts: Array = [[], []]
	for player_id: int in 2:
		var town: String = "%s player %d" % [label, player_id]
		var kinds: Dictionary = {}
		for building: BuildingBase in main._player_buildings[player_id]:
			kinds[building.building_type] = int(kinds.get(building.building_type, 0)) + 1
			_expect(building.state == BuildingBase.State.ACTIVE, town + ": every first building is finished")
			var origin: Vector2i = map.world_to_tile(building.global_position)
			layouts[player_id].append([building.building_type, origin if player_id == 0 else Vector2i(origin.y, origin.x)])
			for y: int in building.footprint.y:
				for x: int in building.footprint.x:
					var tile: Vector2i = origin + Vector2i(x, y)
					_expect(MapData.is_grass(generator.get_tile(tile)) and not occupied.has(tile), town + ": building on free grass at %s" % tile)
					occupied[tile] = true
		_expect(kinds == {BuildingData.BuildingType.TOWN_CENTER: 1, BuildingData.BuildingType.HOUSE: 1, BuildingData.BuildingType.BARRACKS: 1}, town + ": Town Center, House and Barracks")
		var units: Dictionary = {}
		var work: Dictionary = {}
		var far: Vector2 = map.tile_to_world(Vector2i(MapData.MAP_WIDTH / 2, MapData.MAP_HEIGHT / 2))
		for unit: UnitBase in main._player_units[player_id]:
			units[unit.unit_type] = int(units.get(unit.unit_type, 0)) + 1
			_expect(not map.get_navigation_world_path(unit.global_position, far, 200.0).is_empty(), town + ": %s can leave the town" % unit.unit_type)
			if unit is Villager:
				var target: Variant = (unit as Villager).gather_target
				var kind: String = str(target.get("resource_type")) if is_instance_valid(target) else "none"
				work[kind] = int(work.get(kind, 0)) + 1
		_expect(units == {UnitData.UnitType.VILLAGER: UnitData.STARTING_VILLAGERS, UnitData.UnitType.INFANTRY: 3, UnitData.UnitType.SCOUT: 1}, town + ": who stands there: %s" % units)
		_expect(int(work.get("wood", 0)) == SkirmishData.STARTING_WOODCUTTERS and int(work.get("food", 0)) == UnitData.STARTING_VILLAGERS - SkirmishData.STARTING_WOODCUTTERS, town + ": who works on what: %s" % work)
		if player_id == 0:
			_check_first_picture(main, town)
	layouts[0].sort()
	layouts[1].sort()
	_expect(layouts[0] == layouts[1], label + ": the towns are reflections: %s" % [layouts])
	for sheep: Node2D in WildlifeDirector.of(map).nodes:
		_expect(not occupied.has(map.world_to_tile(sheep.global_position)), label + ": no animal stands in a building")


## The Town Center and the three men, with no button over any of them.
func _check_first_picture(main: Node, label: String) -> void:
	var screen: Transform2D = main.get_viewport().get_canvas_transform()
	var buttons: Array[Rect2] = main.hud.get_world_occlusion_rects()
	for unit: UnitBase in main._player_units[0]:
		if unit.unit_type == UnitData.UnitType.INFANTRY:
			var seen: Rect2 = screen * unit.get_visual_bounds()
			_expect(main.get_viewport().get_visible_rect().encloses(seen), label + ": a first soldier is outside the first picture: %s" % seen)
			_expect(not buttons.any(func(button: Rect2) -> bool: return button.intersects(seen)), label + ": a button hides a first soldier")


## Everything the guided first match asks for can be done at once.
func _check_guide(main: Node) -> void:
	main.deck_orders.refresh()
	var guide: GuidedStart = main.deck_orders.handlers[&"start"]
	guide._villagers_goal = guide._villagers() + GuidedStart.NEW_VILLAGERS
	for stage: int in [GuidedStart.Stage.PICK_ARMY, GuidedStart.Stage.TAKE_SHRINE, GuidedStart.Stage.VILLAGERS, GuidedStart.Stage.ONE_WARRIOR, GuidedStart.Stage.MEET, GuidedStart.Stage.STOCK]:
		_expect(not guide._is_done(stage), "the guide still asks for step %d" % stage)
	_expect(guide._offer(UnitData.UnitType.INFANTRY)["state"] == TrainOffers.State.READY, "Warriors can be trained at once")
	_expect(not GuidedStart.is_house_due(main.deck_orders.build_snapshot()), "the first thing one needs is a House")


func _check_first_walk(level: int, rival: int) -> void:
	var main: Node = await _open(101, 0, level, rival)
	var label: String = "level %d rival %d" % [level, rival]
	var ai: AIController = main.ai_controller
	Engine.time_scale = 8.0
	var hit: Array[float] = [INF]
	for unit: UnitBase in main._player_units[0]:
		if unit is Villager:
			unit.damage_received.connect(func(_who: UnitBase, _loss: float) -> void: hit[0] = minf(hit[0], GameManager.game_time))
	var near: Node2D = Opening.nearest_shrine(main.game_map)
	var other: Node2D = main.game_map.shrines.filter(func(shrine: Node2D) -> bool: return shrine != near)[0]
	var at := func(shrine: Node2D) -> int:
		return ai._get_fighting_units().filter(func(unit: UnitBase) -> bool: return unit.global_position.distance_to(shrine.global_position) < 160.0).size()
	# Once it is taken they go on, so the most who stood there count.
	var most: Dictionary[Node2D, int] = {near: 0, other: 0}
	while GameManager.game_time < 50.0:
		await get_tree().process_frame
		for shrine: Node2D in most:
			most[shrine] = maxi(most[shrine], at.call(shrine))
	if level == 0:
		_expect(most[near] + most[other] == 0, label + ": Easy keeps its men at home")
	else:
		_expect(most[near if rival == 1 else other] >= 2, label + ": its men go to their shrine in the first 50 seconds")
	while GameManager.game_time < 89.0:
		await get_tree().process_frame
	_expect(hit[0] == INF or level == 2, label + ": nobody hits a villager before 1:30, first at %s" % hit[0])
	main.free()
