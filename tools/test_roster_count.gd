extends "res://tools/test_army_chip_stability.gd"
## Recreate 20 cavalry, one archer and one warrior. Larger counts below
## are HUD-only typography stress cases. No larger army is simulated.

var _completed: Array[String] = []


func _run() -> void:
	GameManager.audio_enabled = false
	AudioManager.apply_preferences()
	SoloSave.set_process(false)
	Input.emulate_mouse_from_touch = true
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		await _set_up_match(phone)
		GameManager.increase_population_cap(0, 40)
		_selection.attack_move_command.connect(func(_target: Vector2i) -> void: _orders += 1)
		await _check_counts()
		await _tear_down_match()
	_expect(_completed == ["667x375", "844x390"], "both roster profiles completed")
	_finish("roster_count")


func _check_counts() -> void:
	var riders := _spawn(HORSE, 20)
	_selection.select_many(riders + _spawn(FOOT, 1) + _spawn(BOW, 1))
	_controller.call("_refresh", true)
	await _frames(5)
	var chip := _chip(HORSE)
	var bounds := chip.get_global_rect()
	_check_bounds([chip, _chip(FOOT), _chip(BOW)])
	_expect(_selection.selected.size() == 22 and chip.text == "×20", "twenty riders among twenty-two fighters")
	await _capture("roster-20")
	var reference: Image
	for count: int in [9, 10, 20, 28, 99, 100, 108, 188]:
		var total := count + 2
		_hud.call("show_unit_selection", "Army", total, total, "Idle", total, {
			"role_counts": {HORSE: count, FOOT: 1, BOW: 1}, "selected_fighters": total})
		await _frames(3)
		_expect(chip == _chip(HORSE) and bounds == chip.get_global_rect() and bounds.size == Vector2(60, 48), "fixed slot at %d" % count)
		_expect(chip.text == "×%d" % count and ("%d Chevalier" % count) in chip.accessibility_name, "visible and spoken count %d" % count)
		var font_size := chip.get_theme_font_size("font_size")
		var text_width := chip.get_theme_font("font").get_string_size(chip.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		var icon_width := chip.get_theme_constant("icon_max_width")
		_expect(font_size >= 13 and icon_width >= 16 and chip.icon != null, "legible text and portrait at %d" % count)
		for state: String in ["normal", "hover", "pressed", "hover_pressed"]:
			var padding := chip.get_theme_stylebox(state).get_minimum_size().x
			var room := bounds.size.x - padding - icon_width - chip.get_theme_constant("h_separation")
			_expect(room >= ceilf(text_width), "%s %s needs %.1f px, available %.1f px" % [chip.text, state, text_width, room])
		if count == 100:
			await _capture("roster-100")
		if DisplayServer.get_name() != "headless" and count in [20, 28, 100, 108]:
			await RenderingServer.frame_post_draw
			var frame := get_viewport().get_texture().get_image()
			if count in [20, 100]:
				reference = frame
			else:
				var changes := _last_digit_pixels(reference, frame, bounds)
				print("ROSTER_DIGIT ", _profile, " ", count, " changed_pixels=", changes)
				_expect(changes >= 5, "changing only the last digit changes the rendered count at %d" % count)
	# Return to Main's real count before the native press and release.
	_main.call("_on_selection_changed", _selection.selected)
	await _frames(4)
	_expect(chip.text == "×20" and chip.get_global_rect() == bounds, "actual cavalry count restored")
	await _touch(bounds.get_center(), true)
	_expect(chip.is_pressed(), "original cavalry target still takes the press")
	await _touch(bounds.get_center(), false)
	await _frames(3)
	_expect(_selection.selected == riders, "only the twenty riders selected")
	_completed.append(_profile)


func _last_digit_pixels(a: Image, b: Image, chip: Rect2) -> int:
	var tail := Rect2(chip.end.x - 16, chip.get_center().y - 8, 13, 16)
	var native := Rect2i(get_viewport().get_final_transform() * tail)
	var changed := 0
	for y: int in range(native.position.y, native.end.y):
		for x: int in range(native.position.x, native.end.x):
			if absf(a.get_pixel(x, y).r - b.get_pixel(x, y).r) > 0.1:
				changed += 1
	return changed
