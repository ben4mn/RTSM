extends Node
## Real scene changes and synthetic result contacts in an isolated test profile.
## Run via tools/run_focused_tests.py --only test_solo_rematch.

const MAIN := "res://scenes/main/main.tscn"
const RESULT := preload("res://scenes/ui/game_over_screen.tscn")
var _checks := 0
var _failures: Array[String] = []
var _finger := 410
var _requests := 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	# Keep this driver alive while changing the current scene, like test_solo_save.
	get_tree().current_scene = null
	AudioManager.set_all_enabled(false)
	Input.emulate_mouse_from_touch = true
	for path: String in SoloSave.SLOTS:
		if FileAccess.file_exists(path):
			_expect(false, "Use an empty test profile. An existing save was left alone.")
			_finish()
			return
	var screen: CanvasLayer = RESULT.instantiate()
	add_child(screen)
	_expect(screen.has_signal("rematch_requested"), "result has a distinct same-map action")
	if screen.has_signal("rematch_requested"):
		await _profiles(screen)
	screen.free()
	get_tree().paused = false
	await _real_matches()
	_finish()


func _profiles(screen: CanvasLayer) -> void:
	var stats := {"difficulty": 1, "game_time": "08:31", "victory_reason": "Sacred control banked for 3:00", "winner_id": 1, "learning": {"paid_army": 8, "army_losses": 6, "army_replacements": 0}}
	screen.show_defeat(stats)
	_expect(not screen.rematch_button.visible, "no rematch offered without a complete match")
	screen.rematch_requested.connect(func() -> void: _requests += 1)
	NetworkSession.online = true
	screen.show_defeat(stats)
	_expect(not screen.rematch_button.visible and screen.play_again_button.text == "New game", "online results keep their three actions")
	NetworkSession.online = false
	screen.harder_rival = "the Mason, Mongols"
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		for scale_factor: float in [1.0, 1.075, 1.15]:
			get_window().size = phone
			get_window().content_scale_size = Vector2i(844, 390)
			get_window().content_scale_factor = GameManager.display_scale_for_screen(Vector2(phone), Vector2(844, 390), scale_factor)
			await _frames()
			var logical: Vector2 = get_viewport().get_visible_rect().size
			var ratio := logical / Vector2(phone)
			for notch: bool in [false, true]:
				var inset := Vector2(44, 18) * ratio if notch else Vector2.ZERO
				var safe := Rect2(Vector2(inset.x, 0), logical - Vector2(2 * inset.x, inset.y))
				screen.show_victory(stats)
				# Result layout precedes the guard, so exclude it from the fade clock.
				var shown := Time.get_ticks_msec()
				# Reserve the mobile Web shell's 68 CSS pixels above the result.
				screen._fit_panel_to_size(logical, safe, 68.0 * ratio.y)
				await _frames()
				var panel: Rect2 = screen.panel.get_global_rect()
				var prefix := "%s x %.2f, notch %s: " % [phone, scale_factor, notch]
				_expect(safe.grow(0.5).encloses(panel), prefix + "safe result panel " + str(panel))
				_expect(panel.position.y >= 68.0 * ratio.y - 0.5 or panel.end.x <= logical.x - 290.0, prefix + "clear of browser tools")
				_expect(screen.report_button.text == "Report a bug", prefix + "identify the private bug report")
				var edge := panel.position.x
				for button: Button in [screen.main_menu_button, screen.harder_button, screen.rematch_button]:
					var box := button.get_global_rect()
					_expect(button.is_visible_in_tree() and button.can_process() and box.size.x >= 48 and box.size.y >= 48, prefix + button.name + " available while paused")
					_expect(panel.grow(0.5).encloses(box) and box.position.x >= edge, prefix + button.name + " in row")
					var font_size := button.get_theme_font_size("font_size")
					var text_width := button.get_theme_font("font").get_string_size(button.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
					var content_width := box.size.x - button.get_theme_stylebox("normal").get_minimum_size().x
					_expect(font_size >= 16 and text_width <= content_width + 0.5, prefix + button.text + " fits at full size")
					edge = box.end.x
				var point: Vector2 = screen.rematch_button.get_global_rect().get_center()
				var before: int = _requests
				var held_down := Time.get_ticks_msec()
				await _touch(point, true)
				_expect(Time.get_ticks_msec() - shown < 400 and held_down < screen._accept_actions_at_msec,
					prefix + "contact began during fade (down %d ms, deadline %d ms)" % [held_down, screen._accept_actions_at_msec])
				await _after_fade(shown, screen)
				await _touch(point, false)
				_expect(_requests == before and not screen.rematch_button.disabled and get_tree().paused, prefix + "early hold cannot start a rematch")
				await _touch(point, true)
				await _touch(point, false, true)
				_expect(_requests == before and not screen.rematch_button.disabled and get_tree().paused, prefix + "cancel keeps the result")
				await _touch(point, true)
				_expect(_requests == before and get_tree().paused, prefix + "down leaves result intact")
				await _touch(point, false)
				_expect(_requests == before + 1 and screen.rematch_button.disabled and screen.harder_button.disabled, prefix + "release locks all actions and requests one rematch")
				screen.rematch_button.pressed.emit()
				_expect(_requests == before + 1, prefix + "repeat activation ignored")
	screen.rematch_unavailable()
	_expect(not screen.rematch_button.visible and not screen.play_again_button.disabled and not screen.report_button.disabled and not screen.main_menu_button.disabled and get_tree().paused, "unavailable rematch restores original result actions")


func _real_matches() -> void:
	get_window().size = Vector2i(667, 375)
	get_window().content_scale_factor = 1.16
	GameManager.selected_map_seed = -1
	GameManager.selected_map_archetype = MapData.MapArchetype.RIVER_CROSSINGS
	GameManager.selected_match_mode = SkirmishData.MatchMode.QUICK_CONTROL
	GameManager.selected_population_limit = 40
	GameManager.selected_civilization = CivilizationData.Civilization.VERDANT_LEAGUE
	GameManager.selected_difficulty = 1
	GameManager.guided_opening_enabled = false
	GameManager.set_meta("auto_solo_opponent", true)
	get_tree().change_scene_to_file(MAIN)
	var main: Node = await _wait_main(0)
	if main == null: return
	var original: Dictionary = _match_facts(main)
	_expect(original.seed > 0 and GameManager.selected_map_seed == -1, "random start resolves without pinning a seed")
	var starting_bank: Dictionary = ResourceManager.get_all_resources(0).duplicate()
	var starting_count: int = main._player_units[0].size()
	# Future setup choices must survive replaying the concluded match.
	GameManager.selected_map_archetype = MapData.MapArchetype.TWIN_LAKES
	GameManager.selected_match_mode = SkirmishData.MatchMode.STANDARD
	GameManager.selected_population_limit = 100
	GameManager.selected_civilization = 2
	GameManager.selected_opponent_civilization = 1
	GameManager.selected_difficulty = 2
	var preferences := _preferences()
	for resumed: bool in [false, true]:
		ResourceManager.add_resource(0, "wood", 1000)
		GameManager.game_time = 511.0
		if resumed:
			_expect(SoloSave.save_current("manual"), "fresh match can create its own checkpoint")
			var previous: int = main.get_instance_id()
			GameManager.set_state(GameManager.GameState.MENU)
			_expect(SoloSave.resume_match(), "checkpoint is readable")
			main = await _wait_main(previous)
			if main == null: return
			_expect(GameManager.game_time >= 511.0 and _match_facts(main) == original, "resumed game retained its map and progress")
		var old: int = main.get_instance_id()
		main._conclude_match(0 if resumed else 1, "Sacred control banked for 3:00")
		main.get_node("MatchEnding").finish()
		var shown := Time.get_ticks_msec()
		await _frames()
		var screen: CanvasLayer = main.get_node("GameOverScreen")
		var button: Button = screen.get_node_or_null("%RematchButton")
		_expect(button != null and button.is_visible_in_tree(), "finished solo match offers Rematch")
		if button == null or not button.is_visible_in_tree(): return
		await _after_fade(shown, screen)
		var tap: Vector2 = button.get_global_rect().get_center()
		await _touch(tap, true)
		_expect(get_tree().current_scene == main and get_tree().paused, "press preserves result until release")
		await _touch(tap, false)
		main = await _wait_main(old)
		if main == null: return
		_expect(_match_facts(main) == original, "same resolved battlefield, actors and rules: " + str(_match_facts(main)))
		_expect(_preferences() == preferences and not GameManager.has_meta("auto_solo_opponent"), "next-game preferences survive rematch")
		_expect(ResourceManager.get_all_resources(0) == starting_bank and main._player_units[0].size() == starting_count, "fresh starting resources and units")
		_expect(GameManager.game_time < 3.0 and not get_tree().paused and not main._game_over_shown, "fresh clock and unpaused gameplay")
		_expect(not GameManager.players[0].is_defeated and not GameManager.players[1].is_defeated and not SoloSave.is_restoring(), "both seats reset")
		_expect(AudioManager.get_audio_diagnostics().music.mode == "peace", "music leaves result and combat")
		_expect(SoloSave.has_save() and SoloSave.get_summary().game_time < 3.0, "fresh rematch saved from the opening")
		print("[REMATCH] resumed=", resumed, " start=", original, " new=", _match_facts(main))
	# A win offers the next difficulty on a map of its own.
	var beaten: int = main.get_instance_id()
	main._conclude_match(0, "Sacred control banked for 3:00")
	main.get_node("MatchEnding").finish()
	var last_shown := Time.get_ticks_msec()
	await _frames()
	var result: CanvasLayer = main.get_node("GameOverScreen")
	_expect(result.harder_button.is_visible_in_tree() and not result.play_again_button.visible, "a Medium win offers a harder rival")
	await _after_fade(last_shown, result)
	var harder: Vector2 = result.harder_button.get_global_rect().get_center()
	var announced: String = result.harder_button.text
	await _touch(harder, true)
	await _touch(harder, false)
	main = await _wait_main(beaten)
	if main == null: return
	var next: Dictionary = _match_facts(main)
	_expect(next.difficulty == original.difficulty + 1 and next.seed != original.seed, "harder rival, new map: " + str(next))
	for kept: String in ["you", "mode", "cap"]:
		_expect(next[kept] == original[kept], "harder rival keeps " + kept)
	for other: String in ["style", "rival"]:
		_expect(next[other] != original[other], "the harder match has the same " + other)
	_expect(CivilizationData.get_civilization_name(next.rival) in announced, "the button named somebody else: " + announced)
	_expect(_preferences() == preferences, "next-game preferences survive a harder rival")
	main._conclude_match(0, "Sacred control banked for 3:00")
	main.get_node("MatchEnding").finish()
	_expect(not main.get_node("GameOverScreen").harder_button.visible, "nothing is harder than Hard")


func _match_facts(main: Node) -> Dictionary:
	var map: Node = main.game_map
	return {"seed": map.map_seed, "style": map.map_archetype, "terrain": hash(map.map_generator.grid), "spawns": map.map_generator.spawn_positions.duplicate(), "you": GameManager.get_player_civilization(0), "rival": GameManager.get_player_civilization(1), "difficulty": main.ai_controller.difficulty, "mode": GameManager.get_match_mode(), "cap": GameManager.get_match_population_limit()}


func _preferences() -> Dictionary:
	var result := {}
	for field: String in SoloSave.PREFERENCE_FIELDS:
		result[field] = GameManager.get(field)
	return result


func _wait_main(old_id: int) -> Node:
	for frame: int in 900:
		await get_tree().process_frame
		var current: Node = get_tree().current_scene
		if current != null and current.get_instance_id() != old_id and current.scene_file_path == MAIN and current.get("_building_placement") != null and GameManager.current_state == GameManager.GameState.PLAYING:
			return current
	_expect(false, "a fresh active Main scene loaded")
	return null


## An ignored press holds the card shut a little longer.
func _after_fade(started: int, card: Node) -> void:
	while Time.get_ticks_msec() - started < 410 or Time.get_ticks_msec() <= card._accept_actions_at_msec:
		await get_tree().process_frame


func _touch(point: Vector2, down: bool, canceled: bool = false) -> void:
	if down: _finger += 1
	var event := InputEventScreenTouch.new()
	event.index = _finger
	event.position = get_viewport().get_final_transform() * point
	event.pressed = down
	event.canceled = canceled
	Input.parse_input_event(event)
	await _frames()


func _frames() -> void:
	for frame: int in 3:
		await get_tree().process_frame


func _expect(ok: bool, message: String) -> void:
	_checks += 1
	if not ok: _failures.append(message)


func _finish() -> void:
	for failure: String in _failures:
		push_error("[FAIL] solo_rematch: " + failure)
	if _failures.is_empty():
		print("[PASS] solo_rematch: %d checks across phone profiles, Random, saved match, replay and New game" % _checks)
	get_tree().paused = false
	get_tree().quit(0 if _failures.is_empty() else 1)
