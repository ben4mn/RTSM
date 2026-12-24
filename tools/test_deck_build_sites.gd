extends "res://tools/garrison_fixture.gd"
## Thirty buildings by one tap each on every map. All resources stay within
## reach, nobody is shut in, and the ways to the Town Center do not grow.

const B := BuildingData.BuildingType
const TAPS: Array[StringName] = [&"build:house", &"build:farm", &"build:barracks", &"build:farm", &"build:house", &"build:farm", &"build:watch_tower", &"build:house",
	&"build:farm", &"build:range", &"build:house", &"build:stable", &"build:farm", &"build:house", &"build:farm", &"build:watch_tower", &"build:house", &"build:farm",
	&"build:barracks", &"build:house", &"build:farm", &"build:range", &"build:house", &"build:house", &"build:farm", &"build:stable", &"build:house", &"build:house",
	&"build:farm", &"build:house"]

var _orders: BuildOrders


func run_cases() -> void:
	case_name = "deck_build_sites"
	for archetype: int in [MapData.MapArchetype.OPEN_PLAINS, MapData.MapArchetype.RIVER_CROSSINGS, MapData.MapArchetype.WOODLAND_FLANKS]:
		if archetype != MapData.MapArchetype.OPEN_PLAINS:
			main.free()
			await get_tree().process_frame
			GameManager.selected_map_archetype = archetype
			GameManager.selected_map_seed = 101 + archetype
			if not await boot():
				expect(false, "map %d did not load" % archetype)
				return
		await _fill_the_town(MapData.get_archetype_name(archetype))


func _fill_the_town(title: String) -> void:
	await step(2.0)
	_orders = main.deck_orders.handlers[&"build"]
	GameManager.players[0].age = 3
	# Room for all the Houses of this test.
	GameManager.players[0].max_population = 400
	ResourceManager._player_resources[0] = {"food": 90000, "wood": 90000, "gold": 90000}
	main.hud.deck.open_bar(&"build")
	var sources: Array[Vector2i] = []
	var near: Array[Vector2i] = []
	for tile: Vector2i in map.resource_nodes:
		if is_instance_valid(map.resource_nodes[tile]):
			sources.append(tile)
			if map.is_tile_visible_to_player(tile):
				near.append(tile)
	var home: int = map.pathfinding.region_of(_door())
	var reached_before: int = sources.filter(func(tile: Vector2i) -> bool: return map.pathfinding.region_of(tile) == home).size()
	var walks_before: Array[float] = _walks(near)
	var placed: int = 0
	var slowest: int = 0
	for id: StringName in TAPS:
		var count: int = main._player_buildings[0].size()
		var started: int = Time.get_ticks_usec()
		_orders.handle(id, {"kind": &"tap", "position": Vector2.ZERO, "count": 1})
		slowest = maxi(slowest, Time.get_ticks_usec() - started)
		if main._player_buildings[0].size() == count + 1:
			placed += 1
			(main._player_buildings[0].back() as BuildingBase).complete_instantly()
		else:
			print("[NOTE] %s: %s refused: %s" % [title, id, main.hud.deck.line_shown()])
		await step(0.2)
	home = map.pathfinding.region_of(_door())
	var shut: Array = sources.filter(func(tile: Vector2i) -> bool: return is_instance_valid(map.resource_nodes.get(tile)) and map.pathfinding.region_of(tile) != home)
	var walks_after: Array[float] = _walks(near)
	var worst: float = 0.0
	for index: int in near.size():
		worst = maxf(worst, walks_after[index] - walks_before[index])
	print("[METRIC] %s: %d placed, median walk %.1f -> %.1f tiles, worst single way +%.1f, slowest tap %.1f ms" %
		[title, placed, _median(walks_before), _median(walks_after), worst, slowest / 1000.0])
	await _measure_open_bar(title)
	expect(placed == TAPS.size(), "%s: %d of %d taps built" % [title, placed, TAPS.size()])
	expect(sources.size() - shut.size() >= reached_before, "%s: %d sources cannot be reached any more" % [title, reached_before - sources.size() + shut.size()])
	expect(_median(walks_after) <= _median(walks_before) + 0.01, "%s: the median walk grew" % title)
	for worker: Villager in own_villagers():
		var tile: Vector2i = map.world_to_tile(worker.global_position)
		expect(not map.pathfinding.is_walkable(tile) or map.pathfinding.region_of(tile) == home, "%s: a villager is shut in at %s" % [title, tile])
	for building: BuildingBase in main._player_buildings[0]:
		for tile: Vector2i in BuildSites._around(Rect2i(map.world_to_tile(building.global_position), building.footprint)):
			var source: Variant = map.resource_nodes.get(tile)
			if building.building_type != B.TOWN_CENTER and is_instance_valid(source):
				expect(source.resource_type == "wood", "%s: a building touches the %s at %s" % [title, source.resource_type, tile])


func _door() -> Vector2i:
	return map.pathfinding.get_walkable_tiles_near(tc_tile() + Vector2i(2, 4), 3, 1)[0]


func _walks(tiles: Array[Vector2i]) -> Array[float]:
	var walks: Array[float] = []
	for tile: Vector2i in tiles:
		var steps: Array[Vector2i] = _orders.sites.way(tile, tc)
		walks.append(BuildSites.way_length(steps) if not steps.is_empty() else 999.0)
	return walks


static func _median(values: Array[float]) -> float:
	var sorted: Array[float] = values.duplicate()
	sorted.sort()
	return sorted[sorted.size() / 2]


## The plan for the Camp runs once a second while the bar is open, a refresh five times.
func _measure_open_bar(title: String) -> void:
	var extra: Array[Villager] = []
	for index: int in 60:
		var worker: Villager = main._spawn_unit(UnitData.UnitType.VILLAGER, 0, tc.global_position + Vector2(200 + index * 3, 160))
		var source: Node2D = map.get_nearest_resource_node(["wood", "gold", "food"][index % 3], worker.global_position, 0, worker)
		if source != null:
			worker.command_gather(source)
		extra.append(worker)
	main.deck_orders._deck.open_bar(&"build")
	var started: int = Time.get_ticks_usec()
	for turn: int in 10:
		_orders.sites.camp_plan()
	var plan: float = float(Time.get_ticks_usec() - started) / 10000.0
	main.deck_orders.refresh()
	started = Time.get_ticks_usec()
	for turn: int in 20:
		main.deck_orders.refresh()
	print("[METRIC] %s, Build open, %d villagers: Camp plan %.2f ms, refresh %.2f ms" % [title, own_villagers().size(), plan, float(Time.get_ticks_usec() - started) / 20000.0])
	expect(plan < 25.0, "%s: planning a Camp costs %.1f ms" % [title, plan])
	for worker: Villager in extra:
		main._player_units[0].erase(worker)
		worker.free()
