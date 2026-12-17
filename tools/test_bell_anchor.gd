extends "res://tools/garrison_fixture.gd"
## Actual HUD and touch dispatch. Only the raid timestamps and clock are staged.

var _feedback: Control
var _plate: Button
var _overview: StrategyOverview
var _orders := 0
var _profile := ""


func run_cases() -> void:
	case_name = "bell_anchor"
	Input.emulate_mouse_from_touch = true
	Engine.time_scale = 0.0
	main.set_process(false)
	_feedback = main._battlefield_feedback
	_overview = main.hud._strategy_overview
	var fighter := spawn(UnitData.UnitType.INFANTRY, 0, Vector2i(4, 0))
	map.selection_mgr.select_single(fighter)
	map.selection_mgr.move_command.connect(func(_tile: Vector2i) -> void: _orders += 1)
	_feedback.report_attack("Town Center", tc.global_position)
	Garrison.get_director()._offer_raid_prompt()
	_plate = _feedback.get_node("Response_town_bell")
	await _frames()
	var ring := _plate.get_global_rect()
	await _tap(ring.get_center())
	expect(tc.bell_active and "All clear" in _plate.text and _plate.get_global_rect() == ring, "Ring and All clear share one target")
	await _tap(ring.get_center())
	expect(tc.bell_active, "rapid second contact keeps workers sheltered")
	for phone: Vector2i in [Vector2i(844, 390), Vector2i(667, 375)]:
		for scale: float in [1.0, 1.075, 1.15]:
			await _check_profile(phone, scale)
	expect(map.selection_mgr.selected == [fighter] and _orders == 0, "no world selection or orders during sheet changes")
	var point := _plate.get_global_rect().get_center()
	await get_tree().create_timer(0.5, true, false, true).timeout
	Garrison.get_director()._offer_raid_prompt()
	await _tap(point)
	expect(not tc.bell_active and not _plate.visible, "last All clear retires")
	await _contact(point, true)
	expect(map._touch_points.is_empty() and map.selection_mgr._active_touch_indices.is_empty(), "late double tap stays off the map")
	await get_tree().create_timer(0.4, true, false, true).timeout
	await _contact(point, false)
	expect(_orders == 0 and map.selection_mgr.selected == [fighter], "late release stays owned after the grace period")
	await _contact(point, true)
	expect(not map._touch_points.is_empty(), "retired button returns its exact space to the field")
	await _contact(point, false, true)


func _check_profile(phone: Vector2i, scale: float) -> void:
	_profile = "%s scale %.3f" % [phone, scale]
	get_window().size = phone
	get_window().content_scale_size = phone
	GameManager.ui_scale = scale
	get_window().content_scale_factor = scale
	_feedback.report_attack("Town Center", tc.global_position)
	main.hud.set_match_learning_active(true)
	main.hud.set_progression_hint("Tap Home, then train a Villager.")
	await _frames()
	var anchor := _plate.get_global_rect()
	expect(anchor.size == Vector2(58, 48) and "All clear" in _plate.accessibility_name, _profile + " compact named response")
	_feedback.report_attack("Villager", tc.global_position + Vector2(800, 0))
	await _frames()
	_check_bounds(anchor, "two fronts")
	main.hud.set_progression_hint("")
	await _frames()
	_check_bounds(anchor, "guide hidden")
	for launcher: String in ["ArmyButton", "EconomyButton", "Research"]:
		if launcher == "Research":
			_overview.open_research()
			await _frames()
		else:
			var point: Vector2 = _overview.rail.get_node(launcher).get_global_rect().get_center()
			if launcher == "ArmyButton":
				await _tap(point)
				expect(not _overview.panel.visible, _profile + " first Army tap keeps the field clear")
				_check_bounds(anchor, "Army selection")
			await _tap(point)
		expect(_overview.panel.is_visible_in_tree(), _profile + " opened " + launcher)
		_check_bounds(anchor, launcher)
		await _contact(anchor.get_center(), true)
		expect(_plate.is_pressed(), _profile + " response reachable on " + launcher)
		await _contact(anchor.get_center(), false, true)
		expect(tc.bell_active and _overview.panel.is_visible_in_tree(), _profile + " canceled press leaves " + launcher + " open")
		main.hud.close_secondary_surface()
		await _frames()
		_check_bounds(anchor, "closed " + launcher)
	var second: Vector2 = _feedback._buttons[1].get_global_rect().get_center()
	_feedback.fronts[1].last_hit -= 21.0
	await _frames()
	_check_bounds(anchor, "one front")
	await _contact(second, true)
	expect(map._touch_points.is_empty() and map.selection_mgr._active_touch_indices.is_empty(), _profile + " departing raid cannot become a move")
	await _contact(second, false)
	_feedback.fronts[0].last_hit -= 21.0
	await _frames()
	_check_bounds(anchor, "standalone")
	expect(_feedback.get_visible_bounds() == [anchor], _profile + " no invisible alert column")
	print("BELL_ANCHOR ", _profile, " field, Army, Economy, Research and standalone ", anchor)


func _check_bounds(expected: Rect2, stage: String) -> void:
	var label := _profile + " " + stage
	expect(_plate.is_visible_in_tree() and _plate.get_global_rect() == expected and expected.size == Vector2(58, 48), label + " stable response")
	var alerts: Array[Rect2] = _feedback.get_visible_bounds()
	for rect: Rect2 in alerts:
		expect(main.hud.get_world_safe_rect().encloses(rect) and rect.size.x >= 48 and rect.size.y >= 48, label + " safe alert " + str(rect))
		for obstacle: Rect2 in main.hud.get_world_occlusion_rects():
			if obstacle != rect:
				expect(not rect.intersects(obstacle), "%s overlap %s / %s" % [label, rect, obstacle])


func _tap(point: Vector2) -> void:
	await _contact(point, true)
	await _contact(point, false)


func _contact(point: Vector2, down: bool, canceled: bool = false) -> void:
	var event := InputEventScreenTouch.new()
	event.position = get_viewport().get_final_transform() * point
	event.pressed = down
	event.canceled = canceled
	Input.parse_input_event(event)
	await _frames()


func _frames() -> void:
	for frame: int in 5:
		await get_tree().process_frame
