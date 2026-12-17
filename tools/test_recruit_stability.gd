extends "res://tools/test_army_recruit.gd"
## Replays the same tap before and after a training receipt expires. Native
## ScreenTouch inputs, normal bank and orders. Only construction/time controlled.

var _controller: Node
var _overview: StrategyOverview
var _barracks: BuildingBase


func _run() -> void:
	AudioManager.set_all_enabled(false)
	Input.emulate_mouse_from_touch = true
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		await _set_up_match(phone)
		await _check_sheet()
		await _tear_down_match()
	_finish("recruit_stability")


func _set_up_match(phone: Vector2i) -> void:
	_profile = "%dx%d" % [phone.x, phone.y]
	get_window().size = phone
	get_window().content_scale_size = Vector2i(844, 390)
	get_window().content_scale_factor = 1.0
	GameManager.ui_scale = 1.0
	GameManager.selected_civilization = CivilizationData.Civilization.CROWNLANDS
	GameManager.selected_map_seed = 1612
	GameManager.selected_population_limit = 80
	GameManager.guided_opening_enabled = false
	await _frames(3)
	_main = load("res://scenes/main/main.tscn").instantiate()
	add_child(_main)
	for frame: int in range(900):
		if _main.get("_building_placement") != null and GameManager.current_state == GameManager.GameState.PLAYING:
			break
		await get_tree().process_frame
	_map = _main.get_node("GameMap")
	_hud = _main.get_node("HUD")
	_selection = _map.get("selection_mgr")
	_main.set_process(false)
	_main.get_node("AIController").set_process(false)
	_main.get_node("AIController").get("_decision_timer").stop()
	for unit: Node in get_tree().get_nodes_in_group("units"):
		unit.set_process(false)
	_controller = _main.get_node("StrategyController")
	_controller.set_process(false)
	_overview = _hud.get("_strategy_overview")
	await _frames(6)
	_main.call("_update_fog_of_war")
	_barracks = _build_barracks()
	_barracks.complete_instantly()
	_orders = 0
	_selection.move_command.connect(func(_tile: Vector2i) -> void: _orders += 1)
	_selection.attack_command.connect(func(_target: Node2D) -> void: _orders += 1)
	_selection.build_command.connect(func(_target: Node2D) -> void: _orders += 1)
	_selection.gather_command.connect(func(_target: Node2D) -> void: _orders += 1)


func _build_barracks() -> BuildingBase:
	var point := _barracks_position()
	_expect(point != Vector2.ZERO, "legal Barracks placement")
	var wood := ResourceManager.get_resource(0, "wood")
	_main.call("_on_placement_confirmed", BuildingData.BuildingType.BARRACKS, point)
	var building: BuildingBase = _main.get("_player_buildings")[0].back()
	_expect(building.building_type == BuildingData.BuildingType.BARRACKS and ResourceManager.get_resource(0, "wood") == wood - 120, "one paid Barracks")
	return building


func _tear_down_match() -> void:
	_expect(_orders == 0, "no world commands from GUI contacts")
	_main.free()
	_main = null
	_hud = null
	GameManager.set_state(GameManager.GameState.MENU)
	await _frames(3)


func _finish(check_name: String) -> void:
	for failure: String in _failures:
		push_error("[FAIL] " + check_name + ": " + failure)
	if _failures.is_empty():
		print("[PASS] ", check_name, ": paid touch controls at 667x375 and 844x390")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _check_sheet() -> void:
	var tc: BuildingBase = _main.get("_player_buildings")[0][0]
	var scout_queue := tc.get_production_queue() as ProductionQueue
	_main.call("_on_train_unit_requested", tc, UnitData.UnitType.SCOUT)
	scout_queue.advance(scout_queue.current_train_time)
	var scout: UnitBase = _main.get("_player_units")[0].back()
	scout.set_process(false)
	_selection.select_single(scout)
	_controller.call("_refresh")
	await _frames(4)
	var camera: Vector2 = _map.get("camera").position
	await _button(_overview.rail.get_node("ArmyButton"))
	await _frames(5)
	var row: Dictionary = _overview._producer_rows[_barracks.get_instance_id()]
	var train: Button = row.train[UnitData.UnitType.INFANTRY]
	var buttons: Array[Button] = [train, row.queue_toggle, row.rally, row.sacred]
	var rects: Array[Rect2] = []
	for button: Button in buttons:
		rects.append(button.get_global_rect())
	var bank: Dictionary = ResourceManager.get_all_resources(0).duplicate()
	await _button(train)
	await _frames(4)
	var queue := _barracks.get_production_queue() as ProductionQueue
	_expect(queue.queue == [UnitData.UnitType.INFANTRY], "paid Warrior queued")
	_expect(ResourceManager.get_resource(0, "food") == int(bank.food) - 50 and ResourceManager.get_resource(0, "wood") == int(bank.wood) - 20, "exact Warrior cost")
	_check_anchors(buttons, rects, "receipt")
	_expect(row.paid.is_visible_in_tree() and row.paid.text.contains("Warrior"), "visible paid receipt")
	_expect(row.rally.text == "Army spot", "Rally names the army location")
	_expect(_map.world_to_tile(camera) != _map.world_to_tile(scout.global_position), "camera and selected troop are distinct rally targets")
	await _tap(rects[2].position + Vector2(16, 10))
	_expect(_barracks.has_custom_rally_point() and _map.world_to_tile(_barracks.rally_point) == _map.world_to_tile(scout.global_position), "same rally target during receipt")
	_expect(row.paid.text.contains("army’s current position"), "receipt explains the fixed destination")
	_overview._feedback_until_msec = 1
	_controller.call("_refresh")
	await _frames(4)
	_check_anchors(buttons, rects, "expiry")
	await _tap(rects[1].get_center())
	await _frames(4)
	_expect(row.undo.is_visible_in_tree(), "explicit refund disclosure")
	_check_anchors(buttons, rects, "expanded queue")
	await _tap(rects[1].get_center())
	_expect(not row.undo.is_visible_in_tree() and queue.queue.size() == 1, "same tap closes without refunding")
	await _button(train)
	await _button(row.queue_toggle)
	await _button(row.undo)
	_expect(queue.queue.size() == 1 and ResourceManager.get_resource(0, "food") == int(bank.food) - 50 and ResourceManager.get_resource(0, "wood") == int(bank.wood) - 20, "Refund last restores one purchase")
	_expect(row.paid.text == "Refunded 50 food · 20 wood", "Refund last replaces the stale paid receipt")
	_check_anchors(buttons, rects, "refund last")
	await _button(train)
	await _button(row.clear)
	_expect(queue.queue.is_empty() and ResourceManager.get_all_resources(0) == bank, "Refund all restores the full bank")
	_expect(row.paid.text == "Refunded 100 food · 40 wood", "Refund all shows confirmed resources returned")
	_check_anchors(buttons, rects, "refund all")
	# Suppress the local order handler for one contact to model an
	# unconfirmed request without pretending to run a network match.
	await _button(train)
	var pending := ResourceManager.get_all_resources(0)
	var cancel := Callable(_main, "_on_cancel_queue_requested")
	_hud.disconnect("cancel_queue_requested", cancel)
	await _button(row.undo)
	_hud.connect("cancel_queue_requested", cancel)
	_expect(queue.queue.size() == 1 and ResourceManager.get_all_resources(0) == pending, "unconfirmed cancel keeps the paid order")
	_expect(not row.paid.text.contains("Refunded") and not row.paid.text.contains("Paid training"), "unconfirmed cancel never claims a refund")
	_overview.show_feedback("Not enough food. Gather food, wait for another delivery and try again.", false)
	_controller.call("_refresh")
	await _frames(4)
	_check_anchors(buttons, rects, "long blocker")
	_expect(_selection.selected == [scout] and _map.get("camera").position == camera, "preserve selection and camera")


func _check_anchors(buttons: Array[Button], rects: Array[Rect2], phase: String) -> void:
	var scroll := _overview._scroll
	_expect(not scroll.get_v_scroll_bar().visible and scroll.scroll_vertical == 0, phase + " fits without scrolling")
	for index: int in buttons.size():
		var target: Rect2 = buttons[index].get_global_rect()
		_expect(target.is_equal_approx(rects[index]) and scroll.get_global_rect().encloses(target),
			"%s %s moved or clipped %s -> %s" % [phase, buttons[index].name, rects[index], target])
