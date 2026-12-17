extends "res://tools/test_army_repeat.gd"
## Real Army contacts with periodic snapshots suspended. Only the three-digit
## badge is staged directly, to exercise type fit on the two phone sizes.

var _completed: Array[String] = []


func _run() -> void:
	AudioManager.set_all_enabled(false)
	Input.emulate_mouse_from_touch = true
	SoloSave.set_process(false)
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		await _set_up_match(phone)
		get_window().content_scale_size = phone
		_selection.attack_move_command.connect(func(_tile: Vector2i) -> void: _orders += 1)
		var speed := Engine.time_scale
		Engine.time_scale = 2.0 if phone.x == 667 else 1.5
		await _check_cue()
		Engine.time_scale = speed
		await _tear_down_match()
	_expect(_completed == ["667x375", "844x390"], "both Army cue journeys completed")
	_finish("army_cue")


func _check_cue() -> void:
	var army := _overview._army_button
	var cue := _overview._army_cue
	var badge: Label = army.get_node("CommandIconBadge")
	var queue := _barracks.get_production_queue() as ProductionQueue
	_selection.select_single(_barracks)
	_controller.call("_refresh")
	await _frames(5)
	_expect(not cue.visible and not badge.visible, "quiet empty roster")
	_train_fighter(queue)
	# No refresh yet. The first fighter must offer Groups even though the
	# last snapshot only had Scouts.
	await _button(army)
	var slot := army.get_global_rect()
	_expect(slot.size == Vector2(48, 48) and _selection.selected.size() == 1 and not _overview.panel.visible, "one tap keeps the field open")
	var started := _overview._army_selected_msec
	_expect(_overview._army_repeat_active(started + 1000) and not _overview._army_repeat_active(started + 1001), "inclusive one-second deadline")
	_controller.call("_refresh", true)
	await _check_face("Groups", "1", slot, "army-groups-cue")
	while Time.get_ticks_msec() <= started + 1000:
		await get_tree().process_frame
	await _frames(2)
	_expect(cue.visible and cue.text == "Hold…" and "Hold for Groups" in army.accessibility_name, "expiry teaches hold until the next action")
	await _capture("army-hold-cue")
	await _button(army)
	_expect(not _overview.panel.visible and cue.text == "Groups", "late tap reselects")
	_send_tap(army.get_global_rect().get_center(), true)
	await _frames(1)
	_expect(not cue.visible and not _overview.panel.visible, "cancel retires the cue")
	await _button(army)
	_train_fighter(queue)
	await _frames(2)
	_expect(not cue.visible and badge.text == "2" and _selection.selected.size() == 1, "reinforcement retires the promise before a snapshot")
	await _button(army)
	_expect(_selection.selected.size() == 2 and not _overview.panel.visible, "first tap gathers both")
	await _tap(cue.get_global_rect().get_center())
	_expect(_overview._groups_tab.button_pressed and _overview.panel.visible and not cue.visible, "gold label opens its named tab")
	await _button(_overview._recruit_tab)
	await _button(army)
	await _button(army)
	await _check_face("Recruit", "2", slot, "army-recruit-cue")
	await _tap(badge.get_global_rect().get_center())
	_expect(_overview._recruit_tab.button_pressed and _overview.panel.visible and not cue.visible, "badge opens remembered Recruit")
	await _button(army)
	await _button(army)
	var sample := _overview._snapshot.duplicate()
	sample.merge({"fighters": 108, "selected_fighters": 108}, true)
	_overview.update_snapshot(sample, true)
	await _check_face("Recruit", "108", slot, "army-count-cue")
	_controller.call("_refresh", true)
	await _action("select_all_military")
	_expect(not cue.visible and badge.text == "2", "other actions restore the shield and real count")
	_selection.select_single(_barracks)
	await _frames(3)
	await _press_for(army, 0.58)
	_expect(_overview.panel.visible and _overview._recruit_tab.button_pressed and _selection.selected == [_barracks], "full hold opens the remembered tab without selecting")
	_completed.append(_profile)


func _tap(position: Vector2) -> void:
	_send_tap(position)
	await _frames(1)


func _send_tap(point: Vector2, canceled: bool = false) -> void:
	# A few software-rendered frames can exceed the 450 ms hold threshold.
	# Flush both edges at this point, keeping the deliberate hold separate.
	_contact_id += 1
	for down: bool in [true, false]:
		var touch := InputEventScreenTouch.new()
		touch.index = _contact_id
		touch.position = get_viewport().get_final_transform() * point
		touch.pressed = down
		touch.canceled = canceled and not down
		Input.parse_input_event(touch)
		Input.flush_buffered_events()
		if canceled and down:
			OS.delay_msec(50)


func _train_fighter(queue: ProductionQueue) -> void:
	_main.call("_on_train_unit_requested", _barracks, UnitData.UnitType.INFANTRY)
	queue.advance(queue.current_train_time)
	var fighter: UnitBase = _main.get("_player_units")[0].back()
	fighter.set_process(false)
	_expect(fighter.unit_type == UnitData.UnitType.INFANTRY, "paid Warrior ready")


func _check_face(page: String, count: String, slot: Rect2, shot: String) -> void:
	var army := _overview._army_button
	var cue := _overview._army_cue
	var badge: Label = army.get_node("CommandIconBadge")
	_expect(army.get_global_rect() == slot and not _overview.panel.visible, "same field target for " + page)
	_expect(cue.text == page and ("Tap again for " + page) in army.accessibility_name and badge.text == count, "visible and spoken action with count " + count)
	_expect(not badge.get_global_rect().intersects(cue.get_global_rect()), "caption clear of badge")
	for label: Label in [cue, badge]:
		var font := label.get_theme_font("font")
		var size := font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size"))
		_expect(label.is_visible_in_tree() and label.mouse_filter == Control.MOUSE_FILTER_IGNORE, "decoration cannot intercept contact")
		_expect(slot.encloses(label.get_global_rect()) and size.x <= label.size.x and size.y <= label.size.y, "label fits: " + label.text)
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		print("ARMY_CUE ", _profile, " ", shot, " at ", Time.get_ticks_msec() - _overview._army_selected_msec, " ms, text=", cue.text, " count=", badge.text)
		var frame := get_viewport().get_texture().get_image()
		# Save the exact frame inspected below. A second capture after three
		# more frames can land past the one-second repeat deadline.
		var folder := OS.get_environment("AOEM_CAPTURE_UX_DIR")
		if not folder.is_empty():
			DirAccess.make_dir_recursive_absolute(folder)
			_expect(frame.save_png(folder.path_join(_profile + "-" + shot + ".png")) == OK, "capture " + shot)
		var native := Rect2i(get_viewport().get_final_transform() * cue.get_global_rect().grow(-3))
		var gold := 0
		var ink := 0
		for y: int in range(native.position.y, native.end.y):
			for x: int in range(native.position.x, native.end.x):
				var color := frame.get_pixel(x, y)
				if color.r > 0.75 and color.g > 0.55 and color.b < 0.62:
					gold += 1
				elif color.r < 0.4 and color.g < 0.45:
					ink += 1
		_expect(gold > 80 and ink > 12, "rendered gold action with dark lettering: %s %d/%d" % [page, gold, ink])
