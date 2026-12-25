extends SceneTree
## The Scout against a real match server, once for each seat:
##   python3 tools/run_online_tests.py --scouts-only
## Nobody sends him and he stands. A tap into this client's fog with nobody picked
## sends him there, and there he stays. Then the other jobs of a bare tap.

var session: Node
var failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	session = root.get_node("NetworkSession")
	root.get_node("AudioManager").set_all_enabled(false)
	create_timer(200.0).timeout.connect(func() -> void: _finish("timeout"))
	session.command_rejected.connect(func(reason: String) -> void: print("REJECTED ", reason))
	session.find_match()
	await _until(func() -> bool: return session.state == "playing" and is_instance_valid(session.adapter) and current_scene != null and current_scene.get("deck_orders") != null, 40.0, "no match")
	var main: Node = current_scene
	var map: Node = main.game_map
	await _until(func() -> bool: return main._player_units[0].any(_is_scout), 10.0, "no Scout")
	var scout: Node2D = main._player_units[0].filter(_is_scout)[0]
	var start: Vector2 = scout.global_position
	await create_timer(6.0).timeout
	_expect(scout.global_position.distance_to(start) < 60.0, "he leaves by himself")
	# Into the fog this client shows: he goes there, and stays.
	var town: Node2D = main._player_buildings[0][0]
	var dark: Vector2i = _dark_tile(map, map.world_to_tile(town.global_position) + Vector2i(6, 6))
	map.selection_mgr.deselect_all()
	_tap(map, map.tile_to_world(dark))
	_expect(map.selection_mgr.selected.is_empty(), "he is picked by it")
	await _until(func() -> bool: return _tiles(map, scout, dark) < 3.0, 45.0, "he does not get into the dark")
	await create_timer(6.0).timeout
	_expect(_tiles(map, scout, dark) < 3.0, "he does not stay there, %.0f tiles away" % _tiles(map, scout, dark))
	# Idle villagers go to the tree.
	var villagers: Array = main._player_units[0].filter(func(unit: Variant) -> bool: return is_instance_valid(unit) and unit.unit_type == UnitData.UnitType.VILLAGER)
	main._dispatch_network_units("stop", {}, villagers)
	await _until(func() -> bool: return villagers.all(func(worker: Node2D) -> bool: return worker.get_economy_task() == ""), 6.0, "they do not stop")
	var tree: Node2D = _open_tree(map, town.global_position)
	_tap(map, tree.global_position)
	await _until(func() -> bool: return villagers.filter(func(worker: Node2D) -> bool: return worker.get_economy_task() == "wood").size() == 6, 8.0, "nobody cuts the tree")
	# Three soldiers take a shrine.
	var shrine: Node2D = map.shrines[0]
	map.fog_of_war.remember_explored(map.world_to_tile(shrine.global_position))
	await create_timer(0.5).timeout
	_tap(map, shrine.global_position)
	var soldiers: Array = main._player_units[0].filter(func(unit: Variant) -> bool: return is_instance_valid(unit) and unit.damage > 0.0 and not _is_scout(unit) and unit.unit_type != UnitData.UnitType.VILLAGER)
	var away: Array = soldiers.map(func(unit: Node2D) -> float: return unit.global_position.distance_to(shrine.global_position))
	await _until(func() -> bool: return range(soldiers.size()).all(func(index: int) -> bool: return soldiers[index].global_position.distance_to(shrine.global_position) < away[index] - 60.0), 10.0, "nobody marches to the shrine")
	_finish("")


## What the map does with a finger there and nobody picked.
func _tap(map: Node, world: Vector2) -> void:
	map.camera.position = world
	map.camera.reset_smoothing()
	map.camera.force_update_scroll()
	map.selection_mgr._handle_tap(root.get_canvas_transform() * world, true)


## A tree near the town with nobody and no building in front of it. Farther away
## nobody is sent.
func _open_tree(map: Node, town: Vector2) -> Node2D:
	var trees: Array = get_nodes_in_group("resources").filter(func(node: Node2D) -> bool:
		return node.has_method("get_resource_type") and node.get_resource_type() == "wood" and map.is_resource_target_visible_to_player(node, 0) \
			and _tiles(map, node, map.world_to_tile(town)) <= 11.0)
	trees.sort_custom(func(a: Node2D, b: Node2D) -> bool: return a.global_position.distance_squared_to(town) < b.global_position.distance_squared_to(town))
	for tree: Node2D in trees:
		map.camera.position = tree.global_position
		map.camera.reset_smoothing()
		map.camera.force_update_scroll()
		if map.selection_mgr._find_under(tree.global_position, true, 0, null)["node"] == tree:
			return tree
	failures.append("no open tree among %d" % trees.size())
	return map.get_nearest_resource_node("wood", town, 0)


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
	var hud: Variant = current_scene.get("hud") if current_scene != null else null
	failures.append(message if hud == null else "%s (the line says: %s)" % [message, hud.deck.line_shown()])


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
