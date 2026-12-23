extends "res://tools/deck_fixture.gd"
## Escape, P, B, F2, plus and minus in a real match, sent through the viewport: each press
## of Back takes away one layer, from the building in hand to the pause menu,
## its Guide and its Settings. A finished match hears none of them.

const SETTINGS := preload("res://scripts/ui/settings_panel.gd")

var _orders: int = 0


func run_cases() -> void:
	case_name = "deck_keys"
	map.selection_mgr.order_given.connect(func(_order: TapRules.Order, _target: Node2D) -> void: _orders += 1)
	await _test_back_layers()
	await _test_pause_layers()
	await _test_guide()
	await _test_pause_menu_fits()
	await _test_saving_is_told()
	await _test_speed()
	await _test_after_the_end()


func _test_back_layers() -> void:
	var men: Array[Node2D] = []
	for index: int in 3:
		men.append(place(UnitData.UnitType.INFANTRY, 0, tc.global_position + Vector2(200 + index * 25, 200)))
	map.selection_mgr.select_many(men)
	await _key(KEY_B)
	expect(deck.bar_name == &"build", "B opens %s" % deck.bar_name)
	await _key(KEY_ESCAPE)
	expect(deck.bar_name == &"" and _picked() == 3 and _playing(), "Escape over Build must only close it")
	var bank: Dictionary = ResourceManager.get_all_resources(0).duplicate()
	var town: int = main._player_buildings[0].size()
	main._on_building_selected_for_placement(BuildingData.BuildingType.HOUSE)
	await frames(2)
	expect(main._placement_active, "no House in hand")
	await _key(KEY_ESCAPE)
	expect(not main._placement_active and _playing(), "Escape must only put the House away")
	expect(ResourceManager.get_all_resources(0) == bank and main._player_buildings[0].size() == town, "a House put away was paid for")
	await _key(KEY_ESCAPE)
	expect(_picked() == 0 and _playing(), "then Escape lets go of the soldiers")
	await _key(KEY_ESCAPE)
	expect(_paused(), "with nothing left Escape opens the pause menu")
	await _key(KEY_ESCAPE)
	expect(_playing(), "and closes it again")
	expect(_orders == 0, "the keys gave %d orders" % _orders)
	remove(men)


func _test_pause_layers() -> void:
	for key: int in [KEY_ESCAPE, KEY_P]:
		await _key(KEY_P)
		expect(_paused(), "P must pause")
		var settings: Control = SETTINGS.open(main.hud._pause_overlay, true)
		await frames(2)
		await _key(key)
		expect(not is_instance_valid(settings) and _paused(), "%s in Settings must only close them" % OS.get_keycode_string(key))
		await _key(key)
		expect(_playing(), "%s in the pause menu must go on" % OS.get_keycode_string(key))
	await _key(KEY_P)
	var clock: float = GameManager.game_time
	for key: int in [KEY_B, KEY_H, KEY_A]:
		await _key(key)
	await wait(0.3)
	expect(deck.bar_name == &"" and GameManager.game_time == clock, "the match goes on under the pause menu")
	await _key(KEY_P)


func _test_guide() -> void:
	await _key(KEY_F2)
	var guide: Control = main.hud._hotkey_panel
	expect(guide != null and guide.is_visible_in_tree() and main.hud.get_secondary_surface_name() == "help", "F2 must open the Guide")
	_inside(guide)
	await _key(KEY_ESCAPE)
	expect(not guide.is_visible_in_tree() and _playing(), "Escape must only close the Guide")
	await _key(KEY_P)
	_button("FieldGuideButton").pressed.emit()
	await frames(3)
	expect(guide.is_visible_in_tree() and _paused(), "the pause menu must open the Guide")
	await _key(KEY_ESCAPE)
	expect(not guide.is_visible_in_tree() and _paused(), "and Escape goes back to the pause menu")
	await _key(KEY_ESCAPE)
	expect(_playing(), "then to the match")


## The owner's folded and open phone, and two small ones.
func _test_pause_menu_fits() -> void:
	for size: Vector2i in [Vector2i(594, 368), Vector2i(867, 669), Vector2i(667, 375), Vector2i(844, 390)]:
		get_window().size = size
		await frames(4)
		main._on_pause_requested()
		await frames(4)
		for name: String in ["ResumeButton", "SaveAndExitButton", "FieldGuideButton", "SettingsButton"]:
			var button: Button = _button(name)
			expect(button.size.x >= 48.0 and button.size.y >= 48.0, "%s: %s is too small %s" % [size, name, button.size])
			_inside(button)
		_button("ResumeButton").pressed.emit()
		await frames(2)
		expect(_playing(), "%s: Resume does not go on" % size)


## A save that failed says why, in full, and can be tried again.
func _test_saving_is_told() -> void:
	main._on_pause_requested()
	await frames(3)
	var leave: Button = _button("SaveAndExitButton")
	var told: Label = main.hud._save_status_label
	main.hud.set_save_status({"state": "saving"})
	expect(leave.disabled, "one can leave twice while it saves")
	main.hud.set_save_status({"state": "saved"})
	expect(not leave.disabled and told.text == "Saved", "a save is told as %s" % told.text)
	var reason := "Could not save. Storage may be full or blocked, or this save changed in another window. Keep the game open and retry; the previous save is kept."
	main.hud.set_save_status({"state": "failed", "error": reason})
	await frames(6)
	expect(not leave.disabled and told.text == reason, "a failed save says %s" % told.text)
	expect(told.get_visible_line_count() == told.get_line_count(), "the reason is cut off")
	for name: String in ["ResumeButton", "SaveAndExitButton", "SurrenderButton"]:
		_inside(_button(name))
	await _key(KEY_P)


## Alone one may hurry; a match against somebody always runs at its own pace.
func _test_speed() -> void:
	Engine.time_scale = 1.0
	await _key(KEY_EQUAL)
	expect(Engine.time_scale == 2.0, "plus sets the speed to %s" % Engine.time_scale)
	await _key(KEY_MINUS)
	expect(Engine.time_scale == 1.0, "minus sets the speed to %s" % Engine.time_scale)
	var session: Node = load("res://scripts/network/network_session.gd").new()
	for side: Array in [[true, false], [false, true], [true, true]]:
		session.online = side[0]
		session.server_mode = side[1]
		Engine.time_scale = 3.0
		GameManager.game_speed = 3.0
		session._physics_process(0.01)
		expect(Engine.time_scale == 1.0 and GameManager.game_speed == 1.0, "online %s, server %s: the match runs at %s" % [side[0], side[1], Engine.time_scale])
	session.free()


func _test_after_the_end() -> void:
	GameManager.set_state(GameManager.GameState.GAME_OVER)
	get_tree().paused = true
	for key: int in [KEY_ESCAPE, KEY_P, KEY_F2, KEY_B]:
		await _key(key)
	expect(GameManager.current_state == GameManager.GameState.GAME_OVER and get_tree().paused, "a key woke a finished match")
	expect(main.hud.get_secondary_surface_name() == "none" and deck.bar_name == &"" and not main.hud._pause_overlay.visible, "a key opened something over the result")


func _key(code: Key) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.pressed = pressed
		get_viewport().push_input(event, true)
		await get_tree().process_frame


func _button(name: String) -> Button:
	return main.hud._pause_overlay.find_child(name, true, false)


func _inside(control: Control) -> void:
	expect(get_viewport().get_visible_rect().encloses(control.get_global_rect()), "%s leaves the screen: %s" % [control.name, control.get_global_rect()])


func _picked() -> int:
	return map.selection_mgr.selected.size()


func _playing() -> bool:
	return GameManager.current_state == GameManager.GameState.PLAYING and not get_tree().paused


func _paused() -> bool:
	return GameManager.current_state == GameManager.GameState.PAUSED and get_tree().paused
