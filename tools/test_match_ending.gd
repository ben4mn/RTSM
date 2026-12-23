extends Node
## The seconds between the result and its card, in a real match.
## Run via tools/run_focused_tests.py --only test_match_ending.

const MAIN := "res://scenes/main/main.tscn"
var _failures: Array[String] = []
var _case: String = ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()


func _run() -> void:
	AudioManager.set_all_enabled(false)
	GameManager.guided_opening_enabled = false
	GameManager.selected_map_seed = 101
	GameManager.selected_difficulty = 1
	GameManager.selected_civilization = CivilizationData.Civilization.VERDANT_LEAGUE
	GameManager.selected_opponent_civilization = 2
	await _town_center_win()
	await _defeat()
	await _still_tapping()
	await _sacred_win()
	await _reduced_motion()
	await _surrender()
	for failure: String in _failures:
		push_error("[FAIL] match_ending: " + failure)
	if _failures.is_empty():
		print("[PASS] match_ending: glide, collapse, cheer, frozen rules, tap guard, steady tapping, placement, skip, speed, records and reduced motion")
	get_tree().paused = false
	get_tree().quit(0 if _failures.is_empty() else 1)


func _town_center_win() -> void:
	_case = "town center win"
	var main: Node = await _start()
	var home: Vector2 = main._match_story.town_center_places[0]
	var rival: BuildingBase = main._match_story.find_town_center(1)
	var place: Vector2 = rival.global_position
	var soldier: UnitBase = _spawn(main, UnitData.UnitType.INFANTRY, 0, place + Vector2(260, 60))
	var loser: UnitBase = _spawn(main, UnitData.UnitType.INFANTRY, 1, place + Vector2(330, 60))
	main.game_map.camera.position = home
	GameManager.game_time = 200.0
	Engine.time_scale = 2.0
	var bank: Dictionary = ResourceManager.get_all_resources(0).duplicate()
	main._on_building_selected_for_placement(BuildingData.BuildingType.HOUSE)
	_expect(main._building_placement.active, "no House preview to begin with")
	rival.take_damage(1000000.0)
	var ending: Node = main.get_node("MatchEnding")
	_expect(not main._building_placement.active and not main._building_placement.visible and main._building_placement._ghost_sprite == null, "the House preview stays over the ending")
	_expect(get_tree().paused and GameManager.current_state == GameManager.GameState.GAME_OVER, "the result was not final at once")
	_expect(ending._title.text == "Victory" and _line(ending) == "The Mongol Town Center has fallen", "wrong words: " + _line(ending))
	_expect(SoloSave.SLOTS.is_empty() or FileAccess.file_exists(main.SOLO_RECORDS.file_path()), "the record waits for the card")
	# The deck leaves with the rest of the interface and takes no more touches.
	var deck: ControlDeck = main.hud.deck
	_expect(deck != null, "the match has no deck")
	# A second conclusion must change nothing.
	main._conclude_match(1, "Sacred Site held for 5:00")
	_expect(main._victory_reason == "Town Center destroyed", "a second result replaced the first")
	var before: Array = [soldier.hp, loser.hp, soldier.global_position, loser.global_position, GameManager.game_time]
	await _tap()
	_expect(not ending.done, "a tap from the fight skipped the ending")
	var hop: float = 0.0
	var loser_hop: float = 0.0
	var began: int = Time.get_ticks_msec()
	while not ending.done and Time.get_ticks_msec() - began < 8000:
		await get_tree().process_frame
		if is_instance_valid(soldier):
			hop = minf(hop, soldier._sprite.position.y)
			loser_hop = minf(loser_hop, loser._sprite.position.y)
	_expect(not deck.is_visible_in_tree() or deck.get_parent().modulate.a < 0.05 or deck.get_parent_control().modulate.a < 0.05, "the deck stays over the ending")
	var seconds: float = (Time.get_ticks_msec() - began) / 1000.0
	_expect(seconds > 2.6 and seconds < 5.0, "game speed changed the hold: %.1f s" % seconds)
	_expect(hop < -2.0, "the winner did not cheer (%.1f)" % hop)
	_expect(loser_hop > -2.0, "the loser cheered")
	_expect(main.game_map.camera.position.distance_to(place) < 120.0, "the camera did not reach the fallen Town Center")
	_expect(before == [soldier.hp, loser.hp, soldier.global_position, loser.global_position, GameManager.game_time], "the match went on")
	_expect(ResourceManager.get_all_resources(0) == bank, "income after the result")
	_expect(is_equal_approx(Engine.time_scale, 2.0), "game speed was not restored")
	_expect(_cards(main) == 1, "expected one card, got %d" % _cards(main))
	ending.finish()
	_expect(_cards(main) == 1, "the ending finished twice")
	var card: Node = main.get_node("GameOverScreen")
	_expect(card.visible and card.result_label.text == "Victory" and card.rematch_button.visible, "the card is incomplete")
	var record: Label = card.facts.get_child(0).get_child(1)
	_expect(record.text.ends_with(" on Medium"), "the time does not name its difficulty: " + record.text)
	_expect(card.harder_button.visible, "a Medium win has no harder rival")
	Engine.time_scale = 1.0
	await _close(main)


func _defeat() -> void:
	_case = "defeat"
	var main: Node = await _start()
	main._match_story.find_town_center(0).take_damage(1000000.0)
	var ending: Node = main.get_node("MatchEnding")
	_expect(ending._title.text == "Defeat" and _line(ending) == "Your Town Center has fallen", "wrong words")
	_expect(ending.DEFEAT_SECONDS < ending.VICTORY_SECONDS, "a defeat should be shorter")
	while ending._elapsed < 0.7:
		await get_tree().process_frame
	await _tap()
	_expect(ending.done and ending.skipped and _cards(main) == 1, "a tap did not skip")
	var card: Node = main.get_node("GameOverScreen")
	_expect(card._accept_actions_at_msec - Time.get_ticks_msec() > 450, "the skipping tap can fall through to the card")
	await _close(main)


## A player who goes on tapping the field sees the ending and keeps the card.
func _still_tapping() -> void:
	_case = "still tapping"
	var main: Node = await _start()
	main._match_story.find_town_center(1).take_damage(1000000.0)
	var ending: Node = main.get_node("MatchEnding")
	var began: int = Time.get_ticks_msec()
	while not ending.done and Time.get_ticks_msec() - began < 8000:
		await _tap()
		await _pause(250)
	_expect(not ending.skipped and ending._elapsed >= ending.VICTORY_SECONDS, "steady tapping skipped the ending")
	var card: Node = main.get_node("GameOverScreen")
	var asked: Array[String] = []
	for request: Signal in [card.rematch_requested, card.harder_requested, card.main_menu_requested]:
		for connection: Dictionary in request.get_connections():
			request.disconnect(connection.callable)
		request.connect(func() -> void: asked.append(request.get_name()))
	await _pause(20)
	var button: Vector2 = card.harder_button.get_global_transform_with_canvas() * (card.harder_button.size * 0.5)
	for tap: int in 5:
		await _tap(button)
		await _pause(250)
	_expect(asked.is_empty() and card.visible, "steady tapping pressed a button: %s" % [asked])
	_expect(card.harder_button.self_modulate.a < 0.9, "a button that does not answer yet looks ready")
	await _pause(800)
	_expect(card.harder_button.self_modulate.a == 1.0, "a ready button looks dim")
	await _tap(button)
	await _pause(50)
	_expect(asked == ["harder_requested"], "a tap after a pause does nothing: %s" % [asked])
	# Somebody who never pauses is heard two seconds after the card opened.
	asked.clear()
	card._configure_actions(true, true)
	card._animate_in(card.BATTLE_INPUT_GUARD_MSEC)
	var opened: int = Time.get_ticks_msec()
	while asked.is_empty() and Time.get_ticks_msec() - opened < 6000:
		await _tap(button)
		await _pause(200)
	_expect(not asked.is_empty() and Time.get_ticks_msec() - opened >= card.LONGEST_GUARD_MSEC, "impatient tapping is never heard, or too early")
	await _close(main)


func _pause(msec: int) -> void:
	var until: int = Time.get_ticks_msec() + msec
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame


func _sacred_win() -> void:
	_case = "sacred win"
	var main: Node = await _start()
	var site: Node2D = main.game_map.sacred_site
	var inside: UnitBase = _spawn(main, UnitData.UnitType.INFANTRY, 0, site.global_position + Vector2(20, 10))
	var outside: UnitBase = _spawn(main, UnitData.UnitType.INFANTRY, 0, site.global_position + Vector2(site.get_capture_radius_world() + 200.0, 0))
	main._conclude_match(0, "Sacred Site held for 5:00")
	var ending: Node = main.get_node("MatchEnding")
	_expect(ending._light != null and ending._light.get_parent() == site, "the site is not lit")
	_expect(_line(ending) == "The Sacred Site is yours", "wrong words")
	_expect(ending._cheering.has(inside) and not ending._cheering.has(outside), "only the ring should cheer")
	ending.finish()
	await _close(main)


func _reduced_motion() -> void:
	_case = "reduced motion"
	GameManager.reduced_motion = true
	var main: Node = await _start()
	var rival: BuildingBase = main._match_story.find_town_center(1)
	var place: Vector2 = rival.global_position
	_spawn(main, UnitData.UnitType.INFANTRY, 0, place + Vector2(260, 60))
	main.game_map.camera.position = main._match_story.town_center_places[0]
	rival.take_damage(1000000.0)
	var ending: Node = main.get_node("MatchEnding")
	var there: Vector2 = main.game_map.camera.position
	_expect(there.distance_to(place) < 120.0, "the place was not shown")
	_expect(ending._cheering.is_empty(), "soldiers hop with reduced motion")
	for frame: int in 20:
		await get_tree().process_frame
	_expect(main.game_map.camera.position == there, "the camera glides with reduced motion")
	ending.finish()
	GameManager.reduced_motion = false
	await _close(main)


func _surrender() -> void:
	_case = "surrender"
	var main: Node = await _start()
	var there: Vector2 = main.game_map.camera.position
	main._conclude_match(0, "Surrender")
	var ending: Node = main.get_node("MatchEnding")
	_expect(_line(ending) == "The Mongols surrendered" and ending._camera_to == there, "a surrender has no place to visit")
	ending.finish()
	await _close(main)


func _start() -> Node:
	var main: Node = load(MAIN).instantiate()
	add_child(main)
	for frame: int in 900:
		await get_tree().process_frame
		if main.get("_building_placement") != null and GameManager.current_state == GameManager.GameState.PLAYING:
			break
	# The opening shot is framed a moment after the start.
	for frame: int in 10:
		await get_tree().process_frame
	main._match_story.sample()
	return main


func _close(main: Node) -> void:
	main.free()
	get_tree().paused = false
	await get_tree().process_frame


func _spawn(main: Node, type: UnitData.UnitType, owner_id: int, place: Vector2) -> UnitBase:
	main._spawn_unit(type, owner_id, place)
	var units: Array = main._player_units[owner_id]
	return units[units.size() - 1]


func _line(ending: Node) -> String:
	return (ending._title.get_parent().get_child(1) as Label).text


func _cards(main: Node) -> int:
	return main.get_children().filter(func(child: Node) -> bool: return child.scene_file_path.ends_with("game_over_screen.tscn")).size()


func _tap(place: Vector2 = Vector2(300, 200)) -> void:
	for down: bool in [true, false]:
		var event := InputEventScreenTouch.new()
		event.index = 77
		event.position = get_viewport().get_final_transform() * place
		event.pressed = down
		Input.parse_input_event(event)
		await get_tree().process_frame


func _expect(ok: bool, message: String) -> void:
	if not ok:
		_failures.append(_case + ": " + message)
