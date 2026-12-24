extends SceneTree
## The Scout against a real match server, once for each seat:
##   python3 tools/run_online_tests.py --scouts-only
## He explores without an order, a tap on ground this client has seen keeps him
## there, and a tap into this client's fog makes him go on from there.

var session: Node
var failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	session = root.get_node("NetworkSession")
	root.get_node("AudioManager").set_all_enabled(false)
	create_timer(200.0).timeout.connect(func() -> void: _finish("timeout"))
	session.find_match()
	await _until(func() -> bool: return session.state == "playing" and is_instance_valid(session.adapter) and current_scene != null and current_scene.get("deck_orders") != null, 40.0, "no match")
	var main: Node = current_scene
	var map: Node = main.game_map
	await _until(func() -> bool: return main._player_units[0].any(_is_scout), 10.0, "no Scout")
	var scout: Node2D = main._player_units[0].filter(_is_scout)[0]
	var start: Vector2 = scout.global_position
	await _until(func() -> bool: return scout.global_position.distance_to(start) > 150.0, 8.0, "he does not leave by himself")
	_expect(main.get_node("ScoutRides")._rides.is_empty(), "a client leads the Scout itself")
	# Seen ground: he stays.
	var town: Node2D = main._player_buildings[0][0]
	map.selection_mgr.select_single(scout)
	var seen: Vector2i = map.world_to_tile(town.global_position) + Vector2i(6, 6)
	main._on_move_command(seen)
	await _until(func() -> bool: return _tiles(map, scout, seen) < 3.0, 30.0, "he does not come to seen ground")
	await create_timer(8.0).timeout
	_expect(_tiles(map, scout, seen) < 3.0, "he does not stay on seen ground, %.0f tiles away" % _tiles(map, scout, seen))
	# Into the fog this client shows: he goes there and on.
	var dark: Vector2i = _dark_tile(map, seen)
	main._on_move_command(dark)
	await _until(func() -> bool: return _tiles(map, scout, dark) < 3.0, 40.0, "he does not get into the dark")
	# A stray sheep beside it may keep him near for a while.
	await _until(func() -> bool: return _tiles(map, scout, dark) > 4.0, 15.0, "he does not go on from the dark")
	_finish("")


func _is_scout(unit: Variant) -> bool:
	return is_instance_valid(unit) and unit.unit_type == UnitData.UnitType.SCOUT


func _tiles(map: Node, unit: Node2D, tile: Vector2i) -> float:
	return Vector2(map.world_to_tile(unit.global_position)).distance_to(tile)


## Dark ground a few steps behind the edge of the fog.
func _dark_tile(map: Node, from: Vector2i) -> Vector2i:
	for radius: int in range(10, 50):
		for step: int in 24:
			var tile := Vector2i(Vector2(from) + Vector2.from_angle(TAU * step / 24.0) * radius)
			if Rect2i(4, 4, 80, 80).has_point(tile) and map.is_tile_walkable(tile) and not map.fog_of_war.is_explored(tile) \
					and map.get_navigation_world_path(map.tile_to_world(from), map.tile_to_world(tile)).size() < radius * 2:
				return tile
	failures.append("no dark ground")
	return from


func _until(test: Callable, seconds: float, message: String) -> void:
	var until: int = Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until:
		if test.call():
			return
		await process_frame
	failures.append(message)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func _finish(message: String) -> void:
	if message != "":
		failures.append(message)
	for failure: String in failures:
		push_error("[FAIL] online_scout slot %d: %s" % [session.player_slot, failure])
	if failures.is_empty():
		print("[PASS] online_scout slot %d" % session.player_slot)
	# The other client may still be busy; a closed socket would end its match.
	await create_timer(12.0).timeout
	quit(0 if failures.is_empty() else 1)
