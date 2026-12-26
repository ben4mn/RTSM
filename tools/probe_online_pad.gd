extends SceneTree
## The squad pad against a real match server. Start the server, then this twice:
##   AOEM_MATCH_PORT=9181 godot --headless --path . res://scenes/network/server_lobby.tscn -- --aoem-server
##   AOEM_MATCH_URL=ws://127.0.0.1:9181/match godot --headless --path . --script res://tools/probe_online_pad.gd
## Each client commands the Warriors it starts with through the deck and checks
## what the server makes of it.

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
	var deck: Control = main.hud.deck
	var select: Node = map.selection_mgr
	var army: RefCounted = main.deck_orders.handlers[&"army"]
	var resting: Node = main.get_node("Resting")
	var men: Array = main._player_units[0].filter(func(unit: Variant) -> bool: return is_instance_valid(unit) and unit.unit_type == WARRIOR)
	_expect(men.size() == load("res://scripts/main/opening.gd").GUARDS.size(), "%d Warriors at the start" % men.size())
	# March: Army, then the ground.
	deck.card(&"army:all").press(&"tap")
	_expect(select.selected.size() == men.size(), "Army picks all, picked %d" % select.selected.size())
	var start: Vector2 = men[0].global_position
	var goal: Vector2 = map.tile_to_world(map.sacred_site.tile_position)
	main._on_touch_attack_move_command(map.world_to_tile(start.lerp(goal, 0.1)))
	await _until(func() -> bool: return men[0].global_position.distance_to(start) > 40.0, 6.0, "the server does not march them")
	# A pull up: the server keeps the second place and sends them on together.
	select._carry_out(TapRules.Order.NEXT, null, select._world_to_screen(start.lerp(goal, 0.35)))
	await _until(func() -> bool: return men.all(func(unit: Node2D) -> bool: return unit.queued_orders.size() == 1), 3.0, "the server does not keep what comes next")
	await _until(func() -> bool: return men.all(func(unit: Node2D) -> bool: return unit.queued_orders.is_empty()), 25.0, "they do not go on to the next place")
	# A pull down behind them turns them.
	await _until(func() -> bool: return men[0].global_position.distance_to(town.global_position) > 400.0, 20.0, "they never leave the town")
	var far: float = men[0].global_position.distance_to(town.global_position)
	# They were let go on the long way here.
	map.camera.position = men[0].global_position
	await process_frame
	deck.card(&"army:all").press(&"hold")
	select._carry_out(TapRules.Order.RUN, null, select._world_to_screen(town.global_position.lerp(men[0].global_position, 0.3)))
	await _until(func() -> bool: return men[0].global_position.distance_to(town.global_position) < far - 60.0, 8.0, "a pull down does not turn them on the server: from %.0f" % far)
	# Save hurt: the server owns health, so the red bar lasts for this frame only.
	deck.card(&"army:all").press(&"tap")
	map.camera.position = men[0].global_position
	await process_frame
	await create_timer(1.0).timeout
	men[0].hp = men[0].max_hp * 0.3
	army._save_hurt()
	_expect(resting.is_resting(men[0]) and select.selected.size() == men.size() - 1 and men[0] not in select.selected, "Save hurt online: resting %s, picked %d, him too: %s" % [resting.is_resting(men[0]), select.selected.size(), men[0] in select.selected])
	await create_timer(1.5).timeout
	_expect(not resting.is_resting(men[0]), "whole again by the server's word, he still rests")
	await _pull_back(main, men, town)
	# Dropped on the town they go inside.
	men = men.filter(func(unit: Variant) -> bool: return is_instance_valid(unit))
	army._dragged.assign(men)
	army._drop({"kind": &"inside", "node": town, "place": town.global_position})
	await _until(func() -> bool: return men.all(func(unit: Variant) -> bool: return not is_instance_valid(unit) or unit.current_state == 6), 70.0, "they do not go inside")
	_expect(army.picker.census()["free"].is_empty(), "men inside count as free: %s" % [army.picker.census()])
	_finish("")


## Both sides march to the site and meet. The first seat taps behind the fight:
## the server runs them away from it, without a stop. Nearer than PullBack.STEP_TILES
## it would be a step back in the fight.
func _pull_back(main: Node, men: Array, town: Node2D) -> void:
	var map: Node = main.game_map
	var select: Node = map.selection_mgr
	main.hud.deck.card(&"army:all").press(&"hold")
	_expect(select.selected.size() == men.size(), "a held Army picks all, picked %d" % select.selected.size())
	# Theirs may come one by one. Three against one are winning and winners do not
	# run; two against one do.
	var pair: Array[Node2D] = [men[0], men[1]]
	select.select_many(pair)
	main._on_touch_attack_move_command(map.sacred_site.tile_position)
	var fights: Callable = func() -> bool: return men.any(func(unit: Variant) -> bool: return is_instance_valid(unit) and unit.current_state == 2)
	await _until(fights, 90.0, "the two sides never meet")
	if session.player_slot == 1 or not failures.is_empty():
		await create_timer(5.0).timeout
		return
	map.camera.position = men[0].global_position
	await create_timer(0.3).timeout
	if not is_instance_valid(men[0]) or not is_instance_valid(men[1]):
		failures.append("one of the two is dead before the tap")
		return
	# A long march let go of them.
	select.select_many(pair)
	var start: Vector2 = men[0].global_position
	var back: Vector2 = start + (town.global_position - start).normalized() * 280.0
	var orders: Array = []
	select.order_given.connect(func(order: int, _target: Node2D) -> void: orders.append(order))
	select._handle_tap(select._world_to_screen(back), true)
	_expect(orders == [3], "a tap behind the fight is order %s, not RUN" % [orders])
	await _until(func() -> bool: return not fights.call(), 2.0, "the server lets them fight on")
	await _until(func() -> bool: return is_instance_valid(men[0]) and men[0].global_position.distance_to(start) > 60.0, 5.0, "the server does not run them back")
	print("ONLINE_PULL_BACK %.0f px" % (men[0].global_position.distance_to(start) if is_instance_valid(men[0]) else -1.0))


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
