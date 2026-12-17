extends "res://tools/garrison_fixture.gd"
## Stage combat timestamps in a real match. Use native touch dispatch and the
## original camera callback, including the no-longer-visible row above a raid.

var _feedback: Control
var _visits: Array[Vector2] = []
var _orders := 0
var _profile := ""


func run_cases() -> void:
	case_name = "raid_anchors"
	Input.emulate_mouse_from_touch = true
	for index: int in 7:
		spawn(UnitData.UnitType.INFANTRY, 0, Vector2i(5, 0), index)
	await step(0.5)
	Engine.time_scale = 0.0
	main.set_process(false)
	Garrison.get_director().set_process(false)
	_feedback = main._battlefield_feedback
	var focus: Callable = _feedback._focus
	_feedback._focus = func(point: Vector2) -> void:
		_visits.append(point)
		focus.call(point)
	map.selection_mgr.move_command.connect(func(_tile: Vector2i) -> void: _orders += 1)
	map.selection_mgr.attack_move_command.connect(func(_tile: Vector2i) -> void: _orders += 1)
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		await _scenario(phone, 1.0)
	await _scenario(Vector2i(667, 375), 1.15)


func _scenario(phone: Vector2i, scale: float) -> void:
	# A native resize immediately computes touch scaling from the authored
	# size. Set that first so the previous profile cannot leak into this one.
	GameManager.ui_scale = scale
	get_window().content_scale_size = phone
	get_window().size = phone
	get_window().content_scale_factor = scale
	_profile = "%dx%d" % [phone.x, phone.y] + ("-xl" if scale > 1.0 else "")
	await _frames()
	var view := get_viewport().get_visible_rect().size
	expect((view * scale).distance_to(Vector2(phone)) < 2.0, _profile + " viewport matches profile: " + str(view))
	_feedback.fronts.clear()
	_feedback._refresh()
	_visits.clear()
	map.selection_mgr.select_single(tc)
	var home: Vector2 = tc.global_position
	var battle: Vector2 = map.tile_to_world(Vector2i(53, 61))
	main._on_minimap_clicked(home)
	await _frames()
	_feedback.report_loss("Horseman", battle)
	_feedback.fronts[0].last_hit -= 15.0
	_feedback.report_attack("Villager", home)
	await _frames()
	await _capture("history")
	Garrison.get_director()._offer_raid_prompt()
	await _frames()
	var first: Button = _feedback._buttons[0]
	var second: Button = _feedback._buttons[1]
	var bell: Button = _feedback.get_node("Response_town_bell")
	var old := first.get_global_rect()
	var raid := second.get_global_rect()
	var ring := bell.get_global_rect()
	expect(bell.visible and not raid.intersects(ring) and not old.intersects(ring), _profile + " bell beside two rows")
	var active_copy := "Hit now" if scale > 1.0 else "Under fire"
	expect("RAID 2" in second.text and active_copy in second.text, _profile + " active raid identified beside bell: " + second.text)
	expect((ring.end.y <= old.position.y) == (scale > 1.0), _profile + " stack the bell only for the compact column")
	expect("Villager" in second.accessibility_name and "Tap to view" in second.accessibility_name, _profile + " full accessible target")
	var fresh: Color = second.get_theme_stylebox("normal").bg_color
	expect(first.get_theme_stylebox("normal").bg_color != fresh, _profile + " raid distinct from history")
	for card: Button in [first, second]:
		var font := card.get_theme_font("font")
		var text_size := font.get_multiline_string_size(card.text, HORIZONTAL_ALIGNMENT_LEFT, -1, card.get_theme_font_size("font_size"))
		var required := text_size + card.get_theme_stylebox("normal").get_minimum_size()
		expect(required.x <= card.size.x + 0.5 and required.y <= card.size.y + 0.5 and card.size.y == 48, _profile + " both lines fit: " + card.text)
	await _capture("bell")
	var army: Button = main.hud._strategy_overview.rail.get_node("ArmyButton")
	await _tap(army.get_global_rect().get_center())
	var defenders: Array = map.selection_mgr.selected.duplicate()
	expect(defenders.size() == 7 and tc not in defenders, _profile + " Army selects seven defenders, got " + str(defenders))
	expect(not main.hud._strategy_overview.panel.visible, _profile + " Army tap leaves the field open")
	main._on_minimap_clicked(battle)
	_feedback.fronts[0].last_hit -= 6.0
	_feedback._process(0.0)
	expect(_feedback._is_retired_target(old.get_center()), _profile + " departed row gets the brief guard")
	await _contact(old.get_center(), true)
	expect(map._touch_points.is_empty() and map.selection_mgr._active_touch_indices.is_empty(), _profile + " late press stays off ground")
	# The guard uses real ticks even when rendering runs at a fixed FPS.
	var deadline: int = Time.get_ticks_msec() + _feedback.RETIRED_TARGET_MSEC + 20
	while Time.get_ticks_msec() < deadline:
		OS.delay_msec(5)
		await get_tree().process_frame
	await _contact(old.get_center(), false)
	expect(not first.visible and second.visible and second.get_global_rect() == raid, _profile + " surviving raid keeps its row past the guard")
	expect(bell.get_global_rect() == ring and _feedback.get_visible_bounds() == [raid, ring], _profile + " no invisible occlusion")
	expect(_visits.is_empty() and _orders == 0, _profile + " late release stays guarded")
	await _tap(raid.get_center())
	expect(_visits == [home] and map.world_to_tile(map.camera.position) == tc_tile(), _profile + " original Raid 2 point visits home exactly once")
	expect(map.selection_mgr.selected == defenders and _orders == 0, _profile + " Army then Raid keeps defenders in place")
	await _capture("survivor")
	await _contact(old.get_center(), true)
	expect(not map._touch_points.is_empty(), _profile + " former first row returns to the field")
	await _contact(old.get_center(), false, true)

	# Build captures the same lone lower row through its dismissal shield.
	main.hud.open_build_menu()
	await _frames()
	# At XL the sheet overlays the middle of the stacked lower row. Its
	# controls win there, so use the visible strip to the left of the sheet.
	var sheet: Rect2 = main._build_menu.get_global_rect()
	var exposed := raid.get_center()
	if sheet.has_point(exposed):
		exposed.x = (sheet.position.x + raid.position.x) * 0.5
	expect(main.hud.is_build_menu_open() and raid.has_point(exposed) and not sheet.has_point(exposed), _profile + " Build exposes the alert at " + str(exposed))
	await _tap(exposed)
	expect(not main.hud.is_build_menu_open() and _visits == [home, home], _profile + " dismissal visits lone lower row once: " + str(_visits))
	main.hud.close_build_menu()
	_feedback.fronts[0].last_hit -= 4.0
	await _frames()
	expect(second.get_theme_stylebox("normal").bg_color != fresh and "4s" in second.text, _profile + " old raid goes quiet")
	_feedback.report_attack("Villager", home)
	var pings: int = _feedback._ping_count
	_feedback.report_attack("Archer", battle)
	await _frames()
	expect(_feedback._last_ping_index == 0 and _feedback._ping_count == pings + 1, _profile + " offscreen battle pings the vacant first slot")
	expect(first.get_theme_stylebox("normal").bg_color != fresh and second.get_theme_stylebox("normal").bg_color == fresh, _profile + " fresh raid distinct from live battle")
	expect(second.get_global_rect() == raid and bell.get_global_rect() == ring, _profile + " refill keeps raid and bell anchored")
	await _capture("battle")
	_feedback.fronts[1].last_hit -= 5.0
	_visits.clear()
	await _contact(old.get_center(), true)
	expect(first.is_pressed(), _profile + " first card has the press before replacement")
	_feedback.report_attack("House", map.tile_to_world(Vector2i(75, 13)))
	await _contact(old.get_center(), false)
	expect(_visits == [battle], _profile + " replacing a held card preserves the down location: " + str(_visits))
	expect(second.get_global_rect() == raid and "RAID 2 · Villager" in second.accessibility_name, _profile + " third front replaces only the oldest row")
	expect(_orders == 0 and not tc.bell_active, _profile + " no accidental movement or shelter")


func _tap(point: Vector2) -> void:
	# Five software-rendered frames can cross Army's 450 ms hold threshold.
	# Flush both halves of a tap before advancing, and stage holds separately.
	_send_touch(point, true)
	_send_touch(point, false)
	await _frames()


func _contact(point: Vector2, pressed: bool, canceled: bool = false) -> void:
	_send_touch(point, pressed, canceled)
	await _frames()


func _send_touch(point: Vector2, pressed: bool, canceled: bool = false) -> void:
	var event := InputEventScreenTouch.new()
	event.position = get_viewport().get_final_transform() * point
	event.pressed = pressed
	event.canceled = canceled
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _frames() -> void:
	for frame: int in 5:
		await get_tree().process_frame


func _capture(stage: String) -> void:
	var output := OS.get_environment("AOEM_CAPTURE_UX_DIR")
	if output.is_empty() or DisplayServer.get_name() == "headless":
		return
	DirAccess.make_dir_recursive_absolute(output)
	await RenderingServer.frame_post_draw
	var path := output.path_join("raid-" + _profile + "-" + stage + ".png")
	expect(get_viewport().get_texture().get_image().save_png(path) == OK, "capture " + path)
