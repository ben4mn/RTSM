extends Node
## Rides of the Scout in one solo match whose player does nothing, as JSON for
## tools/scout_rides_report.py. Options: --seed --map --difficulty --civ --max-seconds --output

const DEV_HOOKS := preload("res://scripts/managers/dev_hooks.gd")

var options: Dictionary = {"seed": "100", "map": "0", "difficulty": "1", "civ": "0", "max-seconds": "480", "output": ""}
var main: Node
var map: Node2D
var result: Dictionary = {"path": [], "share": {}, "deaths": [], "sheep_home": -1.0, "sheep_all": -1.0, "sites": {}, "town": -1.0, "nearest_town": 999.0, "stood": 0.0}
var _known: Dictionary = {}


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	for argument: String in OS.get_cmdline_user_args():
		var parts: PackedStringArray = argument.trim_prefix("--").split("=", true, 1)
		if parts.size() == 2 and options.has(parts[0]):
			options[parts[0]] = parts[1]
	AudioManager.set_all_enabled(false)
	GameManager.guided_opening_enabled = false
	GameManager.selected_civilization = int(options["civ"])
	GameManager.selected_opponent_civilization = 1
	GameManager.selected_match_mode = SkirmishData.MatchMode.STANDARD
	GameManager.selected_difficulty = int(options["difficulty"])
	GameManager.selected_population_limit = 100
	GameManager.selected_map_seed = int(options["seed"])
	GameManager.selected_map_archetype = int(options["map"])
	main = load("res://scenes/main/main.tscn").instantiate()
	add_child(main)
	while main.get("_building_placement") == null or GameManager.current_state != GameManager.GameState.PLAYING:
		await get_tree().process_frame
	map = main.game_map
	PerfProbe.on = true
	var director: WildlifeDirector = WildlifeDirector.of(map)
	var home: Array = director.get_owned_nodes(0).map(func(node: Node) -> int: return node.get_instance_id())
	var frames: int = 0
	var next: float = 0.0
	while GameManager.game_time < float(options["max-seconds"]) and GameManager.current_state == GameManager.GameState.PLAYING:
		await get_tree().process_frame
		frames += 1
		if GameManager.game_time < next:
			continue
		next += 0.5
		_sample(director, home)
	result["frames"] = frames
	result["usec"] = PerfProbe.usec.get(&"scout.rides", 0)
	result["path_usec"] = PerfProbe.usec.get(&"path.nav", 0)
	result["end"] = GameManager.game_time
	result["options"] = options
	result["tiles"] = map.map_generator.grid.map(func(row: Array) -> Array: return row.map(func(tile: int) -> int: return tile))
	result["spawns"] = map.map_generator.spawn_positions.map(func(tile: Vector2i) -> Array: return [tile.x, tile.y])
	result["shrines"] = ([map.sacred_site] + map.shrines).map(func(site: Node2D) -> Array: return [site.tile_position.x, site.tile_position.y, site.owning_player, site.capture_progress])
	var file := FileAccess.open(str(options["output"]), FileAccess.WRITE)
	file.store_string(JSON.stringify(result))
	file.close()
	get_tree().quit()


func _sample(director: WildlifeDirector, home: Array) -> void:
	var now: float = snappedf(GameManager.game_time, 0.1)
	var alive: Dictionary = {}
	for unit: Variant in main._player_units[0]:
		if is_instance_valid(unit) and unit.unit_type == UnitData.UnitType.SCOUT and unit.current_state != UnitBase.State.DEAD:
			var tile: Vector2i = map.world_to_tile(unit.global_position)
			alive[unit.get_instance_id()] = tile
			for building: Variant in main._player_buildings[1]:
				if is_instance_valid(building) and building.building_type == BuildingData.BuildingType.TOWN_CENTER:
					result["nearest_town"] = minf(result["nearest_town"], unit.global_position.distance_to(building.global_position) / building.tower_attack_range)
			if not result["path"].is_empty() and result["path"].back()[1] == tile.x and result["path"].back()[2] == tile.y and result["path"].back()[3] == ScoutRides.Mode.EXPLORE and Vector2(tile).distance_to(Vector2(map.map_generator.spawn_positions[0])) > 10.0:
				result["stood"] += 0.5
			result["path"].append([now, tile.x, tile.y, ScoutRides.of(main).mode_of(unit) if ScoutRides.of(main) != null else -1, director.count_followers(unit), unit.hp])
	for id: int in _known:
		if not alive.has(id):
			result["deaths"].append([now, _known[id].x, _known[id].y])
	_known = alive
	if int(now * 2.0) % 60 == 0:
		var seen: int = 0
		for row: Array in map.fog_of_war.fog_grid:
			for cell: int in row:
				seen += int(cell != MapData.FogState.UNEXPLORED)
		result["share"][str(int(now))] = snappedf(float(seen) / (MapData.MAP_WIDTH * MapData.MAP_HEIGHT), 0.001)
	var found: int = director.get_owned_nodes(0).filter(func(node: WildlifeNode) -> bool:
		return node.get_instance_id() not in home and node.pasture_owner == 0).size()
	if found >= 1 and result["sheep_home"] < 0.0:
		result["sheep_home"] = now
	if found >= 4 and result["sheep_all"] < 0.0:
		result["sheep_all"] = now
	var sites: Array = [map.sacred_site] + map.shrines
	for index: int in sites.size():
		if not result["sites"].has(str(index)) and map.fog_of_war.is_explored(sites[index].tile_position):
			result["sites"][str(index)] = now
	if result["town"] < 0.0 and main._player_buildings[1].any(func(building: Variant) -> bool: return is_instance_valid(building) and map.is_entity_visible_to_player(building, 0)):
		result["town"] = now
