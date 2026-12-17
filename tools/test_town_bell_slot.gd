extends "res://tools/test_recruit_stability.gd"
## Stage an affordable Feudal tech and expire an actual alert in a live HUD.
## Replay the old Bell position through Godot's normal touch dispatch.

var _feedback: Control
var _tc: BuildingBase
var _row: HBoxContainer
var _actions: Array[String] = []


func _run() -> void:
	AudioManager.set_all_enabled(false)
	Input.emulate_mouse_from_touch = true
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		await _set_up_match(phone)
		_feedback = _main.get("_battlefield_feedback")
		_tc = _main.get("_player_town_center")
		_actions.clear()
		_hud.building_action_requested.connect(func(_building: Node2D, id: String) -> void: _actions.append(id))
		GameManager.players[0].age = 2
		ResourceManager.initialize_player(0, {"food": 600, "wood": 300, "gold": 367})
		_expect(GameManager.try_start_research(0, _tc, "wheelbarrow"), "paid Barrow running")
		_selection.select_single(_tc)
		await _frames(6)
		_row = _hud.get("_train_buttons_container")
		await _check_alert()
		await _check_production()
		await _check_tower()
		await _tear_down_match()
	for failure: String in _failures:
		push_error("[FAIL] town_bell_slot: " + failure)
	if _failures.is_empty():
		print("[PASS] town_bell_slot: Bell remains through raid expiry, Barrow completion and paid training at 667x375 and 844x390")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _targets() -> Dictionary:
	var targets := {}
	var scroll: Rect2 = _hud.get("command_scroll").get_global_rect()
	for button: Button in _row.get_children():
		if not button.is_visible_in_tree() or button.is_queued_for_deletion():
			continue
		var rect := button.get_global_rect()
		_expect(scroll.encloses(rect) and rect.size.x >= 48 and rect.size.y >= 48, "unclipped target " + str(button.name))
		targets[str(button.get_meta("action_id", button.name))] = rect
	return targets


func _expire() -> void:
	for front: Dictionary in _feedback.fronts:
		front.last_hit = GameManager.game_time - _feedback.FRONT_LIFETIME - 1.0
	await _frames(5)
	_expect(_feedback.fronts.is_empty() and not _hud.get("_battlefield_alerts_active"), "last alert expired")


func _check_alert() -> void:
	var quiet := _targets()
	_feedback.report_attack("House", _tc.global_position)
	await _frames(5)
	var alert := _targets()
	_expect(_hud.get("_battlefield_alerts_active") and alert.has(Garrison.ACTION_BELL), "active raid shows Bell")
	_expect(alert == quiet, "opening an alert keeps all targets")
	if not alert.has(Garrison.ACTION_BELL):
		return
	var point: Vector2 = alert[Garrison.ACTION_BELL].get_center()
	await _expire()
	_expect(_targets() == alert, "closing the last alert keeps all targets")
	_tc.advance_research(_tc.research_duration)
	await _frames(6)
	var after := _targets()
	_expect(GameManager.has_research(0, "wheelbarrow") and GameManager.can_research(0, _tc, "loom"), "Barrow done and Loom available")
	_expect(after.get(Garrison.ACTION_BELL) == alert[Garrison.ACTION_BELL] and after.has("research:loom"), "Bell still occupies its slot beside Loom")
	await _tap(point)
	var gold := ResourceManager.get_resource(0, "gold")
	print("BELL_SLOT ", _profile, " point=", get_viewport().get_final_transform() * point, " requests=", _actions, " gold=", gold)
	_expect(_actions == [Garrison.ACTION_BELL] and _tc.bell_active and gold == 367 and _tc.research_id.is_empty(), "old Bell point rings once without buying Loom")
	if _tc.bell_active:
		await _tap(point)
		_expect(not _tc.bell_active and _actions == [Garrison.ACTION_BELL, Garrison.ACTION_BELL], "same spot calls All Clear")
		_feedback.report_attack("House", _tc.global_position)
		await _frames(4)
		var press := InputEventScreenTouch.new()
		_contact_id += 1
		press.index = _contact_id
		press.position = get_viewport().get_final_transform() * point
		press.pressed = true
		Input.parse_input_event(press)
		await _frames(2)
		await _expire()
		press.pressed = false
		Input.parse_input_event(press)
		await _frames(4)
		_expect(_tc.bell_active and _actions.size() == 3 and ResourceManager.get_resource(0, "gold") == 367, "expiry during press preserves one Bell release")
		await _tap(point)


func _check_production() -> void:
	var queue := _tc.get_production_queue() as ProductionQueue
	for role: int in [UnitData.UnitType.VILLAGER, UnitData.UnitType.SCOUT]:
		await _button(_row.get_node("TrainButton_%d" % role))
	_expect(queue.queue == [UnitData.UnitType.VILLAGER, UnitData.UnitType.SCOUT], "both training buttons pay once")
	var nav: Button = _hud.get("_queue_navigation_button")
	var targets := _targets()
	var queue_rect := nav.get_global_rect()
	_feedback.report_attack("House", _tc.global_position)
	await _frames(5)
	_expect(_targets() == targets and nav.get_global_rect() == queue_rect, "queue and training stay put on raid")
	await _button(nav)
	await _frames(5)
	var undo: Button = _hud.get("queue_container").get_node("QueueClearLastButton")
	var undo_rect := undo.get_global_rect()
	await _expire()
	_expect(_hud.call("get_secondary_surface_name") == "queue" and undo.get_global_rect() == undo_rect and nav.get_global_rect() == queue_rect, "open queue stable on expiry")
	await _button(undo)
	_expect(queue.queue == [UnitData.UnitType.VILLAGER], "Undo only refunds Scout")
	await _button(nav)
	await _frames(5)
	_expect(_targets() == targets, "training returns to the same positions")


func _check_tower() -> void:
	var tower: BuildingBase = _main.call("_spawn_building", BuildingData.BuildingType.WATCH_TOWER, 0, _map.world_to_tile(_barracks_position()))
	tower.complete_instantly()
	var archer: UnitBase = _main.call("_spawn_unit", UnitData.UnitType.ARCHER, 0, tower.global_position)
	_expect(Garrison.enter(tower, archer), "tower occupied")
	_selection.select_single(tower)
	await _frames(6)
	var row: Control = _hud.get("_research_container")
	var visible_actions: Array[String] = []
	for child: Control in row.get_children():
		if child.is_visible_in_tree() and child.has_meta("action_id"):
			visible_actions.append(child.get_meta("action_id"))
	_expect(visible_actions == [Garrison.ACTION_RELEASE], "occupied tower keeps Out without adding a Bell")
	Garrison.ungarrison(tower)
