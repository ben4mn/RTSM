extends "res://tools/test_recruit_stability.gd"
## Stage losses in a real match, dispatch ScreenTouch at the original positions
## and let SelectionManager prune normally. No direct HUD action callbacks.

var _more: Button
var _tray: PanelContainer
var _requests: Array[String] = []
var _ground: Vector2


func _run() -> void:
	AudioManager.set_all_enabled(false)
	Input.emulate_mouse_from_touch = true
	GameManager.hold_shortcuts_enabled = true
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		await _set_up_match(phone)
		GameManager.increase_population_cap(0, 40)
		_more = _hud.get("_unit_more_button")
		_tray = _hud.get("_advanced_command_panel")
		_selection.attack_move_command.connect(func(_tile: Vector2i) -> void: _orders += 1)
		for action: String in ["move", "attack_move", "stop", "patrol", "stance"]:
			_hud.connect("unit_%s_requested" % action, func() -> void: _requests.append(action))
		_ground = _empty_ground(_main.get("_player_units")[0][0])
		_expect(_ground != Vector2.ZERO, "legal destination")
		await _read_then_move()
		await _mixed_launcher()
		for action: String in ["move", "attack_move", "stop", "patrol", "stance"]:
			await _lose_during_action(action)
		await _held_chooser()
		await _invalidations()
		await _tear_down_match()
	for failure: String in _failures:
		push_error("[FAIL] survivor_orders: " + failure)
	if _failures.is_empty():
		print("[PASS] survivor_orders: More, five actions, held destination, mixed and lost selections at 667x375 and 844x390")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _stage(count: int) -> Array[Node2D]:
	var troops: Array[Node2D] = []
	for index: int in count:
		var unit: UnitBase = _main.call("_spawn_unit", UnitData.UnitType.ARCHER if index == 0 else UnitData.UnitType.INFANTRY, 0, _barracks_position())
		unit.set_process(false)
		troops.append(unit)
	_selection.select_many(troops)
	_controller.call("_refresh", true)
	_requests.clear()
	await _frames(5)
	return troops


func _contact(point: Vector2, down: bool) -> void:
	if down:
		_contact_id += 1
	var event := InputEventScreenTouch.new()
	event.index = _contact_id
	event.pressed = down
	event.position = get_viewport().get_final_transform() * point
	Input.parse_input_event(event)
	await _frames(3)


func _targets() -> Dictionary:
	var targets := {}
	for button: Button in _hud.get("_advanced_command_container").get_children():
		if button.is_visible_in_tree() and not button.disabled:
			targets[button.name] = button.get_global_rect()
	return targets


func _read_then_move() -> void:
	var troops := await _stage(6)
	await _button(_more)
	var targets := _targets()
	_expect(targets.size() == 5, "five available orders")
	var point: Vector2 = _hud.get("_unit_move_button").get_global_rect().get_center()
	for loss: int in 3:
		await get_tree().create_timer(3.5 / 3.0, true, false, true).timeout
		troops.pop_front().take_damage(10000)
		await _frames(5)
		_expect(_selection.selected == troops and _targets() == targets, "stable orders after loss %d" % (loss + 1))
	await _tap(point)
	_expect(_requests == ["move"] and _orders == 0 and _selection.unit_command_armed, "old Move target arms once without world order")
	await _contact(_ground, true)
	troops.pop_front().take_damage(10000)
	await _frames(4)
	await _contact(_ground, false)
	_expect(_orders == 1 and not _selection.unit_command_armed, "exactly one destination")
	for survivor: UnitBase in troops:
		_expect(survivor.current_state == UnitBase.State.MOVING and not survivor.attack_move and survivor.get("_force_move_active"), "survivor retreats without fighting")
	_orders = 0


func _mixed_launcher() -> void:
	var troops := await _stage(2)
	var worker: UnitBase = _main.get("_player_units")[0][0]
	_selection.select_many([worker, troops[0], troops[1]])
	await _frames(5)
	var rect := _more.get_global_rect()
	await _contact(rect.get_center(), true)
	worker.take_damage(10000)
	await _frames(5)
	_expect(_selection.selected == troops and _more.get_global_rect() == rect, "worker loss keeps More under finger")
	await _contact(rect.get_center(), false)
	_expect(_tray.is_visible_in_tree() and _orders == 0, "More release still opens tray")
	await _button(_more)
	_expect(not _tray.is_visible_in_tree(), "More toggles closed")


func _lose_during_action(action: String) -> void:
	var troops := await _stage(2)
	var survivor := troops[1] as UnitBase
	var old_stance := survivor.stance
	if action == "stop":
		survivor.command_move(survivor.global_position + Vector2(100, 0))
	await _button(_more)
	var targets := _targets()
	var point: Vector2 = _hud.get("_unit_%s_button" % action).get_global_rect().get_center()
	await _contact(point, true)
	troops.pop_front().take_damage(10000)
	await _frames(5)
	_expect(_targets() == targets and _requests.is_empty(), action + " remains under finger")
	await _contact(point, false)
	_expect(_requests == [action] and not _tray.is_visible_in_tree() and _orders == 0, action + " released once")
	if action in ["move", "attack_move", "patrol"]:
		_expect(_main.call("_current_unit_command_mode") == action, action + " armed")
		await _tap(_ground)
		_expect(_orders == 1 and not _selection.unit_command_armed and survivor.attack_move == (action != "move") and survivor.get("_patrol_active") == (action == "patrol"), action + " reaches survivor exactly once")
		_orders = 0
	elif action == "stop":
		_expect(survivor.current_state == UnitBase.State.IDLE, "survivor stops")
	else:
		_expect(survivor.stance != old_stance, "survivor changes stance")


func _held_chooser() -> void:
	var troops := await _stage(2)
	var hold: HUDHoldControl = _more.get_meta("hud_hold_control")
	var point := _more.get_global_rect().get_center()
	await _contact(point, true)
	await get_tree().create_timer(0.50, true, false, true).timeout
	var choices := hold.get_choice_rects()
	_expect(choices.size() == 3, "More hold exposes three choices")
	for choice: Dictionary in choices:
		if choice.id == "stance":
			point = choice.rect.get_center()
	troops[0].take_damage(10000)
	await _frames(4)
	_expect(not _tray.visible and hold.get_choice_rects() == choices, "only the original hold chooser remains")
	await _contact(point, false)
	_expect(_requests == ["stance"] and _orders == 0, "one held choice for the survivor")


func _invalidations() -> void:
	var worker: UnitBase = _main.get("_player_units")[0][0]
	for rest: Node2D in [null, worker, _main.call("_spawn_unit", UnitData.UnitType.SCOUT, 0, _barracks_position())]:
		var troops := await _stage(1)
		if rest:
			_selection.select_many([troops[0], rest])
		await _button(_more)
		var point: Vector2 = _hud.get("_unit_patrol_button").get_global_rect().get_center()
		await _contact(point, true)
		troops[0].take_damage(10000)
		await _frames(5)
		await _contact(point, false)
		_expect(_requests.is_empty() and not _selection.unit_command_armed and not _tray.is_visible_in_tree(), "last fighter cannot transfer Patrol")
		_expect(_hud.get("_unit_commands_authorized") == (rest != null), "only remaining units retain their own commands")
	var troops := await _stage(2)
	_selection.select_many([troops[0], worker])
	await _button(_more)
	await _button(_hud.get("_unit_attack_move_button"))
	_expect(_selection.unit_command_armed, "mixed group prepares attack-move")
	await _contact(_ground, true)
	troops[0].take_damage(10000)
	await _frames(4)
	await _contact(_ground, false)
	_expect(_selection.selected == [worker] and _orders == 0 and not _selection.unit_command_armed, "last fighter lost during destination cannot redirect worker")
	troops = await _stage(2)
	await _button(_more)
	var point: Vector2 = _hud.get("_unit_move_button").get_global_rect().get_center()
	await _contact(point, true)
	_selection.select_many(troops)
	await _contact(point, false)
	_expect(_requests.is_empty() and not _tray.is_visible_in_tree() and not _selection.unit_command_armed, "explicit same-group reselection retires held order")
	await _button(_more)
	_selection.select_single(worker)
	_expect(not _tray.is_visible_in_tree(), "explicit worker selection retires More")
	_selection.select_many(troops)
	await _button(_more)
	_hud.call("set_placement_mode", true, "House")
	troops[0].take_damage(10000)
	await _frames(4)
	_hud.call("set_placement_mode", false)
	await _frames(4)
	_expect(not _tray.is_visible_in_tree() and _orders == 0, "placement and cleanup cannot reopen More or leak an order")
