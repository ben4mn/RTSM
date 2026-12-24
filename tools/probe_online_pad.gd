extends SceneTree
## The squad pad against a real match server. Start the server, then this twice:
##   AOEM_MATCH_PORT=9181 godot --headless --path . res://scenes/network/server_lobby.tscn -- --aoem-server
##   AOEM_MATCH_URL=ws://127.0.0.1:9181/match godot --headless --path . --script res://tools/probe_online_pad.gd
## Each client pays for a Barracks and two Warriors, then commands them with the
## deck and checks what the server makes of it.

const BARRACKS := 2
const WARRIOR := 1

var session: Node
var failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	session = root.get_node("NetworkSession")
	root.get_node("AudioManager").set_all_enabled(false)
	create_timer(300.0).timeout.connect(func() -> void: _finish("timeout"))
	session.find_match()
	await _until(func() -> bool: return session.state == "playing" and is_instance_valid(session.adapter) and current_scene != null and current_scene.get("deck_orders") != null, 40.0, "no match")
	await create_timer(2.0).timeout
	var main: Node = current_scene
	var map: Node = main.game_map
	var town: Node2D = main._player_buildings[0][0]
	var worker: Node2D = main._player_units[0].filter(func(unit: Node2D) -> bool: return unit.unit_type == 0)[0]
	_place_barracks(main, map, session.entity_id(worker))
	var done: Callable = func() -> Array: return main._player_buildings[0].filter(func(each: Node2D) -> bool: return is_instance_valid(each) and each.building_type == BARRACKS and each.state == 2)
	await _until(func() -> bool: return not done.call().is_empty(), 90.0, "no Barracks")
	for turn: int in 2:
		session.send_command("train", {"target": session.entity_id(done.call()[0]), "type": WARRIOR})
	var men: Callable = func() -> Array: return main._player_units[0].filter(func(unit: Variant) -> bool: return is_instance_valid(unit) and unit.unit_type == WARRIOR)
	await _until(func() -> bool: return men.call().size() == 2, 60.0, "no Warriors")
	await create_timer(1.0).timeout
	var deck: Control = main.hud.deck
	var select: Node = map.selection_mgr
	var army: RefCounted = main.deck_orders.handlers[&"army"]
	var resting: Node = main.get_node("Resting")
	var pair: Array = men.call()
	# March: Army, then the ground.
	deck.card(&"army:all").press(&"tap")
	_expect(select.selected.size() == 2, "Army picks both, picked %d" % select.selected.size())
	var start: Vector2 = pair[0].global_position
	var goal: Vector2 = map.tile_to_world(map.sacred_site.tile_position)
	main._on_touch_attack_move_command(map.world_to_tile(start.lerp(goal, 0.1)))
	await _until(func() -> bool: return pair[0].global_position.distance_to(start) > 40.0, 6.0, "the server does not march them")
	# A pull up: the server keeps the second place and sends them on together.
	select._carry_out(TapRules.Order.NEXT, null, select._world_to_screen(start.lerp(goal, 0.35)))
	await _until(func() -> bool: return pair.all(func(unit: Node2D) -> bool: return unit.queued_orders.size() == 1), 3.0, "the server does not keep what comes next")
	await _until(func() -> bool: return pair.all(func(unit: Node2D) -> bool: return unit.queued_orders.is_empty()), 25.0, "they do not go on to the next place")
	# A pull down behind them turns them.
	await _until(func() -> bool: return pair[0].global_position.distance_to(town.global_position) > 400.0, 20.0, "they never leave the town")
	var far: float = pair[0].global_position.distance_to(town.global_position)
	select._carry_out(TapRules.Order.RUN, null, select._world_to_screen(town.global_position.lerp(pair[0].global_position, 0.3)))
	await _until(func() -> bool: return pair[0].global_position.distance_to(town.global_position) < far - 60.0, 8.0, "a pull down does not turn them on the server: from %.0f" % far)
	# Save hurt: the server owns health, so the red bar lasts for this frame only.
	deck.card(&"army:all").press(&"tap")
	map.camera.position = pair[0].global_position
	await process_frame
	await create_timer(1.0).timeout
	pair[0].hp = pair[0].max_hp * 0.3
	army._save_hurt()
	_expect(resting.is_resting(pair[0]) and select.selected == [pair[1]], "Save hurt online: resting %s, picked %d" % [resting.is_resting(pair[0]), select.selected.size()])
	await create_timer(1.5).timeout
	_expect(not resting.is_resting(pair[0]), "whole again by the server's word, he still rests")
	await _pull_back(main, pair, town)
	# Dropped on the town they go inside.
	army._dragged.assign(pair)
	army._drop({"kind": &"inside", "node": town, "place": town.global_position})
	await _until(func() -> bool: return pair.all(func(unit: Variant) -> bool: return not is_instance_valid(unit) or unit.current_state == 6), 70.0, "they do not go inside")
	main.deck_orders.refresh()
	_expect(int(deck.snapshot["army"]["would"]) == 0, "men inside count as free: %s" % [deck.snapshot["army"]])
	_finish("")


## Both pairs march to the site and meet. The first seat taps behind the fight:
## the server runs them away from it, without a stop.
func _pull_back(main: Node, pair: Array, town: Node2D) -> void:
	var map: Node = main.game_map
	var select: Node = map.selection_mgr
	main.hud.deck.card(&"army:all").press(&"hold")
	_expect(select.selected.size() == 2, "a held Army picks both, picked %d" % select.selected.size())
	main._on_touch_attack_move_command(map.sacred_site.tile_position)
	var fights: Callable = func() -> bool: return pair.any(func(unit: Variant) -> bool: return is_instance_valid(unit) and unit.current_state == 2)
	await _until(fights, 90.0, "the two pairs never meet")
	if session.player_slot == 1 or not failures.is_empty():
		await create_timer(5.0).timeout
		return
	map.camera.position = pair[0].global_position
	await create_timer(0.3).timeout
	var start: Vector2 = pair[0].global_position
	var back: Vector2 = start + (town.global_position - start).normalized() * 170.0
	var orders: Array = []
	select.order_given.connect(func(order: int, _target: Node2D) -> void: orders.append(order))
	select._handle_tap(select._world_to_screen(back), true)
	_expect(orders == [3], "a tap behind the fight is order %s, not RUN" % [orders])
	await _until(func() -> bool: return not fights.call(), 2.0, "the server lets them fight on")
	await _until(func() -> bool: return is_instance_valid(pair[0]) and pair[0].global_position.distance_to(start) > 60.0, 5.0, "the server does not run them back")
	print("ONLINE_PULL_BACK %.0f px" % (pair[0].global_position.distance_to(start) if is_instance_valid(pair[0]) else -1.0))


func _place_barracks(main: Node, map: Node, worker: int) -> void:
	var spawn: Vector2i = map.map_generator.spawn_positions[session.player_slot]
	for radius: int in range(4, 9):
		for dx: int in range(-radius, radius + 1):
			for dy: int in [-radius, radius]:
				var world: Vector2 = map.tile_to_world(spawn + Vector2i(dx, dy))
				if main._building_placement.revalidate_confirmation(BARRACKS, world, 0):
					session.send_command("place", {"type": BARRACKS, "ids": [worker], "position": [world.x, world.y]})
					return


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
		push_error("[FAIL] online_pad slot %d: %s" % [session.player_slot, failure])
	if failures.is_empty():
		print("[PASS] online_pad slot %d" % session.player_slot)
	# The other client may still be busy; a closed socket would end its match.
	await create_timer(12.0).timeout
	quit(0 if failures.is_empty() else 1)
