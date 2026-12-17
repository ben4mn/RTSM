extends "res://tools/test_recruit_stability.gd"
## Tap the real Scout and Army shortcut between strategy snapshots. Construction
## and training time are controlled, but all production uses the ordinary bank.


func _run() -> void:
	AudioManager.set_all_enabled(false)
	Input.emulate_mouse_from_touch = true
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		await _set_up_match(phone)
		await _check_switch()
		await _tear_down_match()
	_finish("army_switch")


func _check_switch() -> void:
	var army: Button = _overview.rail.get_node("ArmyButton")
	var tc: BuildingBase = _main.get("_player_buildings")[0][0]
	var scout_queue := tc.get_production_queue() as ProductionQueue
	_main.call("_on_train_unit_requested", tc, UnitData.UnitType.SCOUT)
	scout_queue.advance(scout_queue.current_train_time)
	var scout: UnitBase = _main.get("_player_units")[0].back()
	scout.set_process(false)
	# Isolate the Scout from the Town Center's touch silhouette.
	var clear_ground := _empty_ground(scout)
	_expect(clear_ground != Vector2.ZERO, "walkable space for the Scout")
	scout.global_position = get_viewport().get_canvas_transform().affine_inverse() * clear_ground
	_main.call("_update_fog_of_war")
	var camera: Camera2D = _map.get("camera")
	_map.note_camera_interaction()
	camera.position = scout.global_position
	_map._clamp_camera()
	camera.reset_smoothing()
	camera.force_update_scroll()
	_selection.deselect_all()
	_controller.call("_refresh")
	await _frames(4)
	var scout_point: Vector2 = get_viewport().get_canvas_transform() * scout.global_position
	await _tap(scout_point)
	print("ARMY_SWITCH_INPUT ", _profile, " Scout at ", scout_point, ", Army at ", army.get_global_rect().get_center())
	_expect(_selection.selected == [scout], "a map tap selects the Scout")
	await _button(army)
	_expect(_overview.panel.visible and _overview._recruit_tab.button_pressed, "Scout alone opens recruitment")
	var row: Dictionary = _overview._producer_rows[_barracks.get_instance_id()]
	var train: Button = row.train[UnitData.UnitType.INFANTRY]
	var queue := _barracks.get_production_queue() as ProductionQueue
	await _button(train)
	queue.advance(queue.current_train_time * 0.06)
	_controller.call("_refresh")
	await _button(_overview._info_button)
	var detail := _visible_detail_text(_overview)
	_expect(detail.contains("Warrior") and detail.contains("6%"), "Info identifies the paid unit and actual progress")
	_expect(not detail.contains("Training: ready") and detail.to_lower().contains("next"), "Info distinguishes the next order from ongoing training")
	await _button(army)
	queue.advance(queue.current_train_time)
	var first: UnitBase = _main.get("_player_units")[0].back()
	first.set_process(false)
	_expect(first != scout and first.unit_type == UnitData.UnitType.INFANTRY, "first paid fighter ready")
	_controller.call("_refresh")
	var bank := ResourceManager.get_all_resources(0)
	var before := camera.position
	await _button(army)
	_expect(_selection.selected == [first] and not _overview.panel.visible, "Army selects the first fighter")
	# Mirror a periodic snapshot in which the whole army was still selected.
	_controller.call("_refresh", true)
	await _tap(scout_point)
	_expect(_selection.selected == [scout], "switch back to the Scout")
	await _button(army)
	_expect(_selection.selected == [first] and not _overview.panel.visible, "an intervening Scout tap cancels Army repeat immediately")
	# No overview refresh before the next tap. It must see the live selection.
	await _button(army)
	_expect(_overview.panel.visible and _selection.selected == [first], "a deliberate second tap opens Army")
	await _button(army)
	_expect(not _overview.panel.visible, "third tap closes Army")
	_expect(ResourceManager.get_all_resources(0) == bank and camera.position == before, "switching does not spend or move the camera")

	_main.call("_on_train_unit_requested", _barracks, UnitData.UnitType.INFANTRY)
	queue.advance(queue.current_train_time)
	var second: UnitBase = _main.get("_player_units")[0].back()
	second.set_process(false)
	_expect(second != first, "second paid fighter ready")
	# A fresh recruit is missing from the selected army and the old snapshot.
	await _button(army)
	_expect(_selection.selected.size() == 2 and first in _selection.selected and second in _selection.selected and not _overview.panel.visible, "first tap includes a new recruit before the next snapshot")
	await _tap(scout_point)
	_controller.call("_refresh")
	_expect(_selection.selected == [scout], "Scout selected before hold")
	await _hold_army(army)
	_expect(_overview.panel.visible and _selection.selected == [scout], "holding opens without selecting")
	await _button(_overview._groups_tab)
	await _button(_overview._group_rows[1].save)
	_expect(_main.get("_control_groups")[1] == [scout], "explicit group still saves the Scout")
	await _button(army)
	await _button(army)
	_expect(not _overview.panel.visible and _selection.selected.size() == 2 and scout not in _selection.selected, "switch from Scout to both fighters")
	await _button(army)
	_expect(_overview.panel.visible and _overview._groups_tab.button_pressed, "immediate repeat remembers Groups")
	await _button(_overview._group_rows[1].recall)
	_expect(_selection.selected == [scout] and not _overview.panel.visible, "recall keeps its selection")
	await _button(army)
	_expect(_selection.selected.size() == 2 and scout not in _selection.selected and not _overview.panel.visible, "Army works immediately after a saved-group recall")
	# The original failure also occurred well after a Scout snapshot reached the UI.
	await _tap(get_viewport().get_canvas_transform() * scout.global_position)
	_expect(_selection.selected == [scout], "Scout selected before the delayed tap")
	_controller.call("_refresh", true)
	await get_tree().create_timer(2.6).timeout
	await _button(army)
	_expect(_selection.selected.size() == 2 and scout not in _selection.selected and not _overview.panel.visible, "Army reselects fighters after 2.6 seconds on the Scout")


func _hold_army(army: Button) -> void:
	_contact_id += 1
	var point := get_viewport().get_final_transform() * army.get_global_rect().get_center()
	for pressed: bool in [true, false]:
		var contact := InputEventScreenTouch.new()
		contact.index = _contact_id
		contact.position = point
		contact.pressed = pressed
		Input.parse_input_event(contact)
		if pressed:
			await get_tree().create_timer(0.6).timeout
		await _frames(3)
