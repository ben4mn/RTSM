extends "res://tools/test_fall_back.gd"
## Reuse the More tray's native ScreenTouch fixture and layout checks. Freeze
## combatants so a change in orders can only come from an input in this test.

var _half: Button
var _troops_in_battle: Array[Node2D] = []
var _raiders: Array[Node2D] = []
var _enemy: UnitBase


func _run() -> void:
	AudioManager.set_all_enabled(false)
	SoloSave.set_process(false)
	Input.emulate_mouse_from_touch = true
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		_synthetic_notch = false
		await _set_up_match(phone)
		get_window().content_scale_size = phone
		GameManager.increase_population_cap(0, 50)
		GameManager.increase_population_cap(1, 10)
		_home = _main.get("_player_buildings")[0][0]
		_more = _hud.get("_unit_more_button")
		_back = _hud.get("_unit_fall_back_button")
		_half = _hud.get("_select_half_button")
		_selection.attack_move_command.connect(func(_tile: Vector2i) -> void: _orders += 1)
		_hud.select_half_requested.connect(func(_revision: int) -> void: _requests += 1)
		await _check_contacts()
		_stage_battle()
		for scale: float in [1.0, 1.15]:
			GameManager.ui_scale = scale
			get_window().content_scale_factor = scale
			_synthetic_notch = scale > 1.0
			await _frames(6)
			await _check_battle()
		await _tear_down_match()
	for failure: String in _failures:
		push_error("[FAIL] split_force: " + failure)
	if _failures.is_empty():
		print("[PASS] split_force: 36 fighters, balanced selection, untouched orders, denied and stale input, two phones and scales")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _check_contacts() -> void:
	var troops := await _stage()
	var worker: UnitBase = _main.get("_player_units")[0][0]
	var scout: UnitBase = _main._spawn_unit(UnitData.UnitType.SCOUT, 0, _home.global_position)
	scout.set_process(false)
	for group: Array in [[troops[0]], [troops[0], worker], [troops[0], scout]]:
		var mixed: Array[Node2D] = []
		mixed.assign(group)
		_selection.select_many(mixed)
		await _button(_more)
		_expect(not _half.visible, "only two or more fighters qualify")
	_selection.select_many(troops)
	_main._arm_move_command()
	await _button(_more)
	_expect(not _half.visible and _selection.unit_command_armed, "never replace an armed order")
	_selection.select_many(troops)
	await _button(_more)
	var point := _half.get_global_rect().get_center()
	await _contact(point, true)
	await _contact(point, false, true)
	await _contact(point, true)
	await _contact(point + Vector2.UP * 70.0, false)
	await _contact(point, true)
	_selection.select_many(troops)
	await _contact(point, false)
	_expect(_requests == 0 and not _half.visible, "cancel, drag off and same-group reselection retire contacts")
	await _button(_more)
	await _contact(point, true)
	_selection.select_single(worker)
	await _contact(point, false)
	_expect(_requests == 0 and _selection.selected == [worker], "replacement selection cannot inherit release")
	_selection.select_many(troops)
	await _button(_more)
	await _contact(point, true)
	troops.pop_back().take_damage(10000)
	await _frames(5)
	await _contact(point, false)
	_expect(_requests == 0 and _selection.selected == troops and _half.visible, "even a casualty leaving the same half-count needs a fresh tap")
	_expect(_more.focus_next == _more.get_path_to(_half) and _half.focus_mode == Control.FOCUS_ALL, "reachable from More")
	_half.grab_focus()
	await _action("ui_accept")
	_expect(_requests == 1 and _selection.selected.size() == 1, "keyboard selects one of two")


func _check_bounds() -> void:
	var bounds := _half.get_global_rect()
	var safe: Rect2 = _hud.get_world_safe_rect()
	_expect(_half.is_visible_in_tree() and safe.encloses(bounds) and bounds.size.x >= 48 and bounds.size.y >= 48, "target inside " + str(safe))
	for control: Control in [_hud.selection_panel, _hud.minimap_bg, _hud._advanced_command_panel, _overview.rail, _back]:
		if control.is_visible_in_tree():
			_expect(not bounds.intersects(control.get_global_rect()), "clear of " + str(control.name))
	for rect: Rect2 in _overview.get_visible_bounds():
		_expect(not bounds.intersects(rect), "clear of management controls")
	for line: String in _half.text.split("\n"):
		var width := _half.get_theme_font("font").get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, _half.get_theme_font_size("font_size")).x
		_expect(width + 8.0 <= bounds.size.x, "readable text " + line)


func _stage_battle() -> void:
	_troops_in_battle.clear()
	_raiders.clear()
	var center: Vector2 = _map.sacred_site.global_position
	var radius: float = _map.sacred_site.get_capture_radius_world()
	for role: int in [UnitData.UnitType.INFANTRY, UnitData.UnitType.ARCHER, UnitData.UnitType.CAVALRY]:
		for index: int in 12:
			var offset := Vector2(radius + 12 if index < 7 else 0.0, index)
			var fighter: UnitBase = _main._spawn_unit(role, 0, center + offset)
			fighter.set_process(false)
			_troops_in_battle.append(fighter)
			if index < 6:
				_raiders.append(fighter)
			if index in [5, 6]:
				fighter.hp *= 0.5 if index == 5 else 0.25
	_enemy = _main._spawn_unit(UnitData.UnitType.INFANTRY, 1, center)
	_enemy.set_process(false)
	_main._update_fog_of_war()
	var enemy_mix: Array[Node2D] = [_enemy, _troops_in_battle[0]]
	_expect(_main._balanced_half(enemy_mix).is_empty(), "deny enemy fighters")
	var odd: Array[Node2D] = [_troops_in_battle[8], _troops_in_battle[12], _troops_in_battle[30]]
	_expect(_main._balanced_half(odd) == [odd[1]], "round down and take the healthiest fighter outside Sacred")


func _check_battle() -> void:
	for fighter: UnitBase in _troops_in_battle:
		fighter.command_attack(_enemy)
	_selection.select_many(_troops_in_battle)
	_main._save_control_group(4)
	_controller._refresh(true)
	await _frames(5)
	var camera: Vector2 = _map.camera.position
	_requests = 0
	await _button(_more)
	_check_plate()
	_check_bounds()
	var point := _half.get_global_rect().get_center()
	_expect("18" in _half.text and "Select half" in _half.accessibility_name, "visible count and accessible label")
	await _button(_half)
	_check_bounds()
	_expect(_half.disabled and "18 selected" in _half.text and "18 left out" in _half.text, "clear local receipt")
	await _tap(point)
	_expect(_requests == 1 and _orders == 0 and not _selection.unit_command_armed, "single split with inert repeat")
	_expect(_map.camera.position == camera and _main.get("_control_groups")[4] == _troops_in_battle, "camera and saved group stay intact")
	_expect(_selection.selected.size() == 18, "half the army")
	for fighter: UnitBase in _troops_in_battle:
		_expect((fighter in _selection.selected) == (fighter in _raiders), "six per type, ring and lowest HP outside stay behind")
		_expect(fighter.attack_target == _enemy and fighter.current_state == UnitBase.State.ATTACKING, "selection preserves combat")
	var destination: Vector2i = _map.world_to_tile(_home.global_position) + Vector2i(4, 4)
	_expect(_main._on_touch_attack_move_command(destination) == 18, "follow-up order for half")
	for fighter: UnitBase in _troops_in_battle:
		if fighter not in _raiders:
			_expect(fighter.attack_target == _enemy and not fighter.attack_move, "other wing still fighting")
	print("SPLIT_FORCE ", _profile, " scale=", GameManager.ui_scale, " target=", point, " selected=", _selection.selected.size())
