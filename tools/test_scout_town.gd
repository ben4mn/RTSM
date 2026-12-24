extends "res://tools/deck_fixture.gd"
## A Scout in the corner behind the rival's town leaves it along the edge of the
## map, on every map, and rides on without coming near the town. Two Scouts at
## home fetch different sheep.

## Map, seed, and whether the whole map is seen: then he rides home.
const CASES := [[2, 4207, true], [0, 100, true], [1, 318, false], [2, 100, false]]
const TOWN_TILES := 10.0


func _init() -> void:
	speed = 6.0
	scouts_ride = true
	rich = false


func _start() -> void:
	case_name = "scout_town"
	AudioManager.set_all_enabled(false)
	GameManager.selected_population_limit = 100
	GameManager.guided_opening_enabled = false
	for case: Array in CASES:
		GameManager.selected_map_archetype = case[0]
		GameManager.selected_map_seed = case[1]
		expect(await boot(), "the match does not start")
		await _test_leaves_the_corner("map %d seed %d" % case.slice(0, 2), case[2])
		main.free()
		await get_tree().process_frame
	expect(await boot(), "the match does not start")
	await _test_two_flocks()
	finish()


func _scout() -> UnitBase:
	return main._player_units[0].filter(func(unit: UnitBase) -> bool: return unit.unit_type == UnitData.UnitType.SCOUT)[0]


func _test_leaves_the_corner(label: String, all_seen: bool) -> void:
	if all_seen:
		for row: Array in map.fog_of_war.fog_grid:
			row.fill(MapData.FogState.EXPLORED)
	var scout: UnitBase = _scout()
	var town: BuildingBase = main._player_buildings[1].filter(func(building: BuildingBase) -> bool: return building.building_type == BuildingData.BuildingType.TOWN_CENTER)[0]
	var middle: Vector2 = Vector2(map.world_to_tile(town.global_position)) + Vector2(town.footprint) * 0.5
	scout.command_stop()
	scout.global_position = map.tile_to_world(free_tile(Vector2i(86, 2)))
	ScoutRides.of(main)._rides.clear()
	var nearest: float = INF
	var in_range: float = INF
	var away: float = INF
	var start: float = GameManager.game_time
	while GameManager.game_time < start + (45.0 if all_seen else 75.0):
		await step(0.25)
		var distance: float = Vector2(map.world_to_tile(scout.global_position)).distance_to(middle)
		nearest = minf(nearest, distance)
		in_range = minf(in_range, scout.global_position.distance_to(town.global_position) / town.tower_attack_range)
		if distance > 25.0:
			away = minf(away, GameManager.game_time - start)
	expect(nearest > TOWN_TILES, "%s: he rides through the town, %.1f tiles from its middle" % [label, nearest])
	expect(in_range > 1.2, "%s: the Town Center can shoot at him, %.2f of its range" % [label, in_range])
	expect(is_finite(away), "%s: he does not leave the corner" % label)


func _test_two_flocks() -> void:
	var first: UnitBase = _scout()
	var second: UnitBase = place(UnitData.UnitType.SCOUT, 0, tc.global_position + Vector2(60, 140))
	var rides: ScoutRides = ScoutRides.of(main)
	var home: Vector2 = rides._before(tc)
	var fetched: int = 0
	var start: float = GameManager.game_time
	while GameManager.game_time < start + 30.0:
		await step(0.25)
		var one: Vector2 = rides._rides[first.get_instance_id()].errand
		var two: Vector2 = rides._rides[second.get_instance_id()].errand
		fetched += int(one.is_finite() and one != home) + int(two.is_finite() and two != home)
		if one.is_finite() and one != home and two.is_finite() and two != home:
			expect(WildlifeData.tile_distance(one, two) > ScoutRides.SAME_FLOCK_TILES, "both ride to the same sheep")
	expect(fetched > 0, "nobody fetches a sheep")
