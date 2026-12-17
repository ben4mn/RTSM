extends "res://tools/test_fall_back.gd"
## Staged battlefield with real Main, HUD and ScreenTouch. Freeze the units so
## order changes can only come from this fixture's routed presses.

var _wounded: Button
var _half: Button
var _retreats := 0
var _army: Array[Node2D] = []
var _archers: Array[Node2D] = []
var _enemy: UnitBase
var _reserve: UnitBase


func _run() -> void:
	AudioManager.set_all_enabled(false)
	SoloSave.set_process(false)
	Input.emulate_mouse_from_touch = true
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		_synthetic_notch = false
		await _set_up_match(phone)
		get_window().content_scale_size = phone
		GameManager.increase_population_cap(0, 60)
		GameManager.increase_population_cap(1, 8)
		_home = _main.get("_player_buildings")[0][0]
		_more = _hud.get("_unit_more_button")
		_back = _hud.get("_unit_fall_back_button")
		_half = _hud.get("_select_half_button")
		_wounded = _hud.get("_select_wounded_button")
		_hud.select_wounded_requested.connect(func(_rev: int, _ids: PackedInt64Array) -> void: _requests += 1)
		_hud.unit_fall_back_requested.connect(func(_home_id: int) -> void: _retreats += 1)
		_selection.attack_move_command.connect(func(_tile: Vector2i) -> void: _orders += 1)
		_stage_archers()
		for scale: float in [1.0, 1.15]:
			GameManager.ui_scale = scale
			get_window().content_scale_factor = scale
			_synthetic_notch = scale > 1.0
			_profile = "%dx%d-scale%.2f" % [phone.x, phone.y, scale]
			await _frames(6)
			await _rescue()
		await _check_rushed_rescue()
		await _check_stale_contacts()
		await _tear_down_match()
	for failure: String in _failures:
		push_error("[FAIL] wounded_selection: " + failure)
	if _failures.is_empty():
		print("[PASS] wounded_selection: More → Wounded → Fall back, phone bounds, order isolation and stale touches")
	get_tree().quit(0 if _failures.is_empty() else 1)


# Keep More below the chooser threshold even during a slow native capture.
func _tap(position: Vector2) -> void:
	_contact_id += 1
	for down: bool in [true, false]:
		var event := InputEventScreenTouch.new()
		event.index = _contact_id
		event.position = get_viewport().get_final_transform() * position
		event.pressed = down
		Input.parse_input_event(event)
		Input.flush_buffered_events()
	await _frames(3)


func _stage_archers() -> void:
	_army.clear()
	_archers.clear()
	var center: Vector2 = _map.sacred_site.global_position
	for index: int in 8:
		var role := UnitData.UnitType.ARCHER if index < 6 else UnitData.UnitType.CAVALRY
		var offset := Vector2(-108 + (index % 4) * 36, -10 if index < 4 else 26)
		var unit: UnitBase = _main._spawn_unit(role, 0, center + offset)
		unit.set_process(false)
		if index in [1, 3, 4]:
			unit.hp = unit.max_hp * [0.6, 0.22, 0.49][_archers.size()]
			_archers.append(unit)
		if index == 6:
			unit.hp = unit.max_hp * 0.601
		_army.append(unit)
	_enemy = _main._spawn_unit(UnitData.UnitType.INFANTRY, 1, center + Vector2(36, 5))
	_enemy.set_process(false)
	_reserve = _main._spawn_unit(UnitData.UnitType.ARCHER, 0, center + Vector2(-145, 10))
	_reserve.set_process(false)
	_reserve.hp *= 0.2
	_main._update_fog_of_war()
	_map.camera.position = center + Vector2(-36, 20)
	_map.camera.reset_smoothing()
	_controller._refresh(true)


func _rescue() -> void:
	_requests = 0
	_retreats = 0
	var generations: Dictionary = {}
	for fighter: UnitBase in _army + [_reserve]:
		fighter.command_attack(_enemy)
		generations[fighter] = fighter.get_command_generation()
	_archers[0].enqueue_order({"kind": "move", "position": _home.global_position})
	var queue: Array = _archers[0].queued_orders.duplicate(true)
	_selection.select_many(_army)
	_main._save_control_group(4)
	await _frames(5)
	var camera: Vector2 = _map.camera.position
	_expect(not _wounded.visible, "no extra field target")
	await _capture("wounded-field")
	await _button(_more)
	_check_plate()
	_check_filter_bounds()
	var bounds := _wounded.get_global_rect()
	var back_bounds := _back.get_global_rect()
	var half_bounds := _half.get_global_rect()
	_expect("8" in _back.text, "retreat names all eight before filtering")
	_expect("Wounded" in _wounded.text and "3" in _wounded.text and "60%" in _wounded.text, "visible count and cutoff")
	_expect("Select" in _wounded.accessibility_name and "60%" in _wounded.accessibility_name, "spoken action and cutoff")
	await _capture("wounded-menu")
	var order_targets := _check_more_fit()
	await _button(_wounded)
	_expect(_selection.selected == _archers and _requests == 1, "exactly three archers, including 60% and excluding the other wounded archer")
	_expect("3" in _back.text and "Fall back" in _back.text, "retreat now names just the three selected")
	_expect(_hud.get_secondary_surface_name() == "more" and _wounded.disabled and "3 selected" in _wounded.text, "local confirmation with orders still available")
	_expect(_wounded.get_global_rect() == bounds and _back.get_global_rect() == back_bounds and _half.get_global_rect() == half_bounds, "same slots after narrowing")
	_check_filter_bounds()
	_expect(_check_more_fit() == order_targets, "order targets stay in place after narrowing")
	await _tap(bounds.get_center())
	_expect(_requests == 1 and _retreats == 0 and _orders == 0 and not _selection.unit_command_armed, "repeat never orders or rearms")
	_expect(_selection.selected == _archers and _map.camera.position == camera and _main.get("_control_groups")[4] == _army, "selection, camera and saved group")
	for fighter: UnitBase in _army + [_reserve]:
		_expect(fighter.attack_target == _enemy and fighter.get_command_generation() == generations[fighter], "selection preserves every fighter's attack")
	_expect(not queue.is_empty() and queue == _archers[0].queued_orders, "queued destination intact")
	await _capture("wounded-selected")
	_expect(_check_more_fit() == order_targets, "receipt keeps all orders in place")
	_main._on_selection_changed(_selection.selected)
	await _frames(4)
	_expect(_check_more_fit() == order_targets, "status refresh keeps all orders in place")
	await _tap(back_bounds.get_center())
	_expect(_retreats == 1 and _back.disabled and "Sent 3" in _back.text and not _wounded.visible, "one explicit retreat")
	for fighter: UnitBase in _army + [_reserve]:
		if fighter in _archers:
			_check_move(fighter)
		else:
			_expect(fighter.attack_target == _enemy and not fighter._force_move_active, "rest of army still fighting")
	await _capture("wounded-retreat")
	print("WOUNDED_SELECTION ", _profile, " target=", bounds, " half=", half_bounds, " retreat=", back_bounds)


func _check_more_fit() -> Dictionary:
	var safe: Rect2 = _hud.get_world_safe_rect()
	var tray: Rect2 = _hud._advanced_command_panel.get_global_rect()
	var targets := {}
	_expect(safe.encloses(tray), "More tray %s inside %s" % [tray, safe])
	for control: Control in [_half, _back, _wounded, _hud.selection_panel, _hud.minimap_bg]:
		if control.is_visible_in_tree():
			_expect(not tray.intersects(control.get_global_rect()), "tray clear of " + str(control.name))
	for bounds: Rect2 in _overview.get_visible_bounds():
		_expect(not tray.intersects(bounds), "tray clear of management controls " + str(bounds))
	for button: Button in _hud._advanced_command_container.get_children():
		if not button.is_visible_in_tree():
			continue
		var rect := button.get_global_rect()
		var name_text := str(button.name)
		_expect(safe.encloses(rect) and tray.encloses(rect), "%s %s inside actual tray %s" % [name_text, rect, tray])
		_expect(rect.size.x >= 48 and rect.size.y >= 48 and not button.disabled, "reachable " + name_text)
		for other: Rect2 in targets.values():
			_expect(not rect.intersects(other), "separate target for " + name_text)
		targets[button.name] = rect
	_expect(targets.size() == 5, "five visible orders")
	return targets


func _check_filter_bounds() -> void:
	var rect := _wounded.get_global_rect()
	var safe: Rect2 = _hud.get_world_safe_rect()
	_expect(_wounded.is_visible_in_tree() and safe.encloses(rect) and rect.size.x >= 48 and rect.size.y >= 48, "visible 48px target " + str(safe))
	for control: Control in [_half, _back, _hud.selection_panel, _hud.minimap_bg, _hud._advanced_command_panel, _overview.rail]:
		if control.is_visible_in_tree():
			_expect(not rect.intersects(control.get_global_rect()), "filter clear of " + str(control.name))
	for bounds: Rect2 in _overview.get_visible_bounds():
		_expect(not rect.intersects(bounds), "clear of management controls")
	for line: String in _wounded.text.split("\n"):
		var width := _wounded.get_theme_font("font").get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, _wounded.get_theme_font_size("font_size")).x
		_expect(width + 8.0 <= rect.size.x, "unclipped " + line)


# Replay two real full-army withdrawals. The next touch after a failed
# filter is on Fall back, without waiting for the player to read the count.
func _check_rushed_rescue() -> void:
	_retreats = 0
	for fighter: UnitBase in _army:
		fighter.hp = fighter.max_hp
		fighter.command_attack(_enemy)
	_archers[0].hp *= 0.5
	var seven: Array[Node2D] = _army.slice(0, 7)
	_selection.select_many(seven)
	await _button(_more)
	var point := _wounded.get_global_rect().get_center()
	var back := _back.get_global_rect()
	await _contact(point, true)
	_archers[0].hp = _archers[0].max_hp
	_archers[1].hp *= 0.45
	_main._on_selection_changed(seven)
	await _contact(point, false)
	_expect(_selection.selected == seven and "Tap again" in _wounded.text, "same count different identities signals retry")
	await _capture("wounded-retry")
	await _check_retreat_blocked(seven, "one of seven changed")
	await _tap(point)
	_expect(_selection.selected == [_archers[1]] and _back.get_global_rect() == back, "fresh tap confirms only the current patient")
	await _tap(back.get_center())
	_expect(_retreats == 1 and "Sent 1" in _back.text, "fresh filter restores immediate retreat")
	_check_move(_archers[1])

	_retreats = 0
	for fighter: UnitBase in _archers:
		fighter.hp = fighter.max_hp * 0.4
		fighter.command_attack(_enemy)
	_selection.select_many(_army)
	await _button(_more)
	await _contact(point, true)
	# A fourth wound is newer than the last HUD frame. Main must reject it.
	_army[0].hp *= 0.5
	await _contact(point, false)
	_expect(_selection.selected == _army and "4" in _wounded.text, "late fourth wound keeps eight selected")
	_army.pop_back().take_damage(10000)
	await _frames(4)
	await _check_retreat_blocked(_army, "four of eight then casualty")
	# Ordinary full retreat remains available after reviewing the whole force.
	await get_tree().create_timer(0.55, true, false, true).timeout
	_check_plate()
	_expect("Fall back" in _back.text and "7" in _back.text, "seven survivors named before deliberate withdrawal")
	await _button(_back)
	_expect(_retreats == 1 and "Sent 7" in _back.text, "deliberate full retreat still works")
	for fighter: UnitBase in _army:
		_check_move(fighter)


func _check_retreat_blocked(troops: Array[Node2D], reason: String) -> void:
	_check_plate()
	var back := _back.get_global_rect()
	_expect("Review" in _back.text and str(troops.size()) in _back.text, reason + " shows affected count")
	await _tap(back.get_center())
	_expect(_retreats == 0 and _selection.selected == troops and _hud.get_secondary_surface_name() == "more", reason + " never retreats on the follow-up tap")
	_expect(_back.is_visible_in_tree() and _back.get_global_rect() == back, reason + " preserves the slot")
	for fighter: UnitBase in troops:
		_expect(not fighter._force_move_active, reason + " preserves orders")


func _check_stale_contacts() -> void:
	_retreats = 0
	var troops := await _stage()
	var worker: UnitBase = _main.get("_player_units")[0][0]
	var scout: UnitBase = _main._spawn_unit(UnitData.UnitType.SCOUT, 0, _home.global_position)
	scout.set_process(false)
	for group: Array in [[troops[0]], [troops[0], worker], [troops[0], scout], [troops[0], _enemy]]:
		var mixed: Array[Node2D] = []
		mixed.assign(group)
		_selection.select_many(mixed)
		await _button(_more)
		_expect(not _wounded.visible, "only groups of owned fighters")
	_selection.select_many(_archers)
	await _button(_more)
	_expect(_wounded.visible and _wounded.disabled and "3" in _wounded.text, "all wounded are already selected")
	await _tap(_wounded.get_global_rect().get_center())
	_expect(_requests == 0 and _selection.selected == _archers, "no redundant selection")
	_selection.select_many(troops)
	_main._arm_move_command()
	await _button(_more)
	_expect(not _wounded.visible and _selection.unit_command_armed, "armed commands take priority")
	_selection.select_many(troops)
	await _button(_more)
	var point := _wounded.get_global_rect().get_center()
	_expect(_wounded.visible and _wounded.disabled and "0" in _wounded.text, "healthy selection has a fixed disabled slot")
	await _contact(point, true)
	troops[0].hp *= 0.4
	_main._on_selection_changed(troops)
	await _contact(point, false)
	_expect(_requests == 0 and not _wounded.disabled, "a new wound cannot enable a held press")
	await _check_retreat_blocked(troops, "disabled at contact")
	await _contact(point, true)
	await _contact(point, false, true)
	await _contact(point, true)
	await _contact(point + Vector2.UP * 72.0, false)
	await _contact(point, true)
	_selection.select_many(troops)
	await _contact(point, false)
	_expect(_requests == 0 and not _wounded.visible, "cancel, drag-off and replacement")
	await _button(_more)
	await _contact(point, true)
	troops[1].current_state = UnitBase.State.GARRISONED
	await _contact(point, false)
	_expect(_selection.selected == troops, "garrison invalidates the whole tap")
	troops[1].current_state = UnitBase.State.IDLE
	_main._on_selection_changed(troops)
	await _contact(point, true)
	troops[2].player_owner = 1
	await _contact(point, false)
	_expect(_selection.selected == troops, "ownership checked again at release")
	troops[2].player_owner = 0
	_main._on_selection_changed(troops)
	_requests = 0
	await _contact(point, true)
	troops[0].hp = troops[0].max_hp
	troops[1].hp *= 0.45
	_main._on_selection_changed(troops)
	await _contact(point, false)
	_expect(_requests == 0 and _selection.selected == troops, "same count, different fighters during a held press")
	await _contact(point, true)
	troops[1].hp = troops[1].max_hp
	troops[0].hp *= 0.5
	await _contact(point, false)
	_expect(_selection.selected == troops and not _wounded.disabled, "a change just before release cannot substitute another fighter")
	await _contact(point, true)
	troops.pop_back().take_damage(10000)
	await _frames(4)
	await _contact(point, false)
	_expect(_selection.selected == troops and _wounded.get_global_rect().get_center() == point, "casualty requires a fresh tap in the same slot")
	await _check_retreat_blocked(troops, "death during contact")
	await _contact(point, true)
	_hud.set_ui_modal_state(_hud.UIModalState.PAUSE_MENU)
	_hud.set_ui_modal_state(_hud.UIModalState.NONE)
	await _contact(point, false)
	_expect(_selection.selected == troops and not _wounded.visible, "pause cancels the contact")
	await _button(_more)
	_expect(_half.focus_next == _half.get_path_to(_wounded), "keyboard path through Select half")
	_wounded.grab_focus()
	await _action("ui_accept")
	_expect(_selection.selected == [troops[0]] and _wounded.disabled and _wounded.visible, "single survivor confirmed")
	await _tap(point)
	_expect(_selection.selected == [troops[0]] and _orders == 0, "repeat stays inert over a single fighter")
	await _button(_hud.get("_unit_move_button"))
	_expect(_selection.unit_command_armed and _selection.selected == [troops[0]] and not _wounded.visible, "ordinary Move still arms after narrowing")
	_selection.select_many(troops)
	troops[1].hp *= 0.5
	await _button(_more)
	_expect(_wounded.disabled and "2" in _wounded.text, "opening More samples fresh health between status ticks")
