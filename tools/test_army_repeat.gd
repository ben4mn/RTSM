extends "res://tools/test_recruit_stability.gd"
## Field orders keep every fighter selected. Only successive Army taps should
## open the sheet, regardless of game speed or the last roster snapshot.


func _run() -> void:
	AudioManager.set_all_enabled(false)
	Input.emulate_mouse_from_touch = true
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		await _set_up_match(phone)
		var speed := Engine.time_scale
		Engine.time_scale = 2.0 if phone.x == 667 else 1.5
		await _check_repeat()
		Engine.time_scale = speed
		await _tear_down_match()
	_finish("army_repeat")


func _check_repeat() -> void:
	var army: Button = _overview.rail.get_node("ArmyButton")
	var queue := _barracks.get_production_queue() as ProductionQueue
	_main.call("_on_train_unit_requested", _barracks, UnitData.UnitType.INFANTRY)
	queue.advance(queue.current_train_time)
	var first: UnitBase = _main.get("_player_units")[0].back()
	first.set_process(false)
	_expect(first.unit_type == UnitData.UnitType.INFANTRY, "paid Warrior ready")
	_selection.select_single(_barracks)
	_controller.call("_refresh")
	await _frames(4)
	var camera: Vector2 = _map.camera.position
	var bank := ResourceManager.get_all_resources(0)
	await _button(army)
	_expect(not _overview.panel.visible and _selection.selected == [first], "first tap selects the Warrior")
	await get_tree().create_timer(1.15, true, false, true).timeout
	await _button(army)
	_expect(not _overview.panel.visible and _selection.selected == [first], "late tap reselects instead of reopening")
	await _press_for(army, 0.05, true)
	_expect(not _overview.panel.visible, "a canceled repeat never opens Groups")
	# At accelerated speed, 350 ms must still be a tap and 680 ms between
	# taps must still count as a deliberate repeat.
	await _press_for(army, 0.35)
	_expect(not _overview.panel.visible and _selection.selected == [first], "fresh tap with the whole army selected stays in the field")
	await get_tree().create_timer(0.68, true, false, true).timeout
	await _button(army)
	_expect(_overview.panel.visible and _overview._groups_tab.button_pressed, "real-time second tap opens Groups")
	_hud.close_secondary_surface()
	await _button(army)
	_expect(not _overview.panel.visible, "closing Groups consumes the repeat")
	_expect(_orders == 0, "no field orders from Army contacts")
	var ground := _empty_ground(first)
	_expect(ground != Vector2.ZERO, "walkable order target")
	await _tap(ground)
	_expect(_orders == 1 and _selection.selected == [first], "ground receives exactly one order with the army still selected")
	_orders = 0
	await _button(army)
	_expect(not _overview.panel.visible and _selection.selected == [first], "an intervening order breaks the repeat immediately")
	await _action("select_all_military")
	await _button(army)
	_expect(not _overview.panel.visible and _selection.selected == [first], "a shortcut is not an Army tap")
	_expect(_map.camera.position == camera and ResourceManager.get_all_resources(0) == bank, "selection leaves camera and bank alone")

	# A paid recruit appears before the next roster refresh or tap.
	_main.call("_on_train_unit_requested", _barracks, UnitData.UnitType.INFANTRY)
	queue.advance(queue.current_train_time)
	var second: UnitBase = _main.get("_player_units")[0].back()
	second.set_process(false)
	await _button(army)
	_expect(not _overview.panel.visible and _selection.selected == [first, second], "a missing fighter takes precedence over the repeat")
	await _button(army)
	_expect(_overview.panel.visible, "repeat works after gathering the new fighter")
	await _button(army)
	_selection.select_single(first)
	await _press_for(army, 0.58)
	_expect(_overview.panel.visible and _selection.selected == [first], "hold opens once without selecting")


func _press_for(army: Button, seconds: float, canceled: bool = false) -> void:
	_contact_id += 1
	for pressed: bool in [true, false]:
		var touch := InputEventScreenTouch.new()
		touch.index = _contact_id
		touch.position = get_viewport().get_final_transform() * army.get_global_rect().get_center()
		touch.pressed = pressed
		touch.canceled = canceled and not pressed
		Input.parse_input_event(touch)
		if pressed:
			await get_tree().create_timer(seconds, true, false, true).timeout
		await _frames(3)
