extends "res://tools/test_sacred_army_march.gd"
## plains24 shots 057–058. View to Army took 6.090 s, Army to March 474 ms.
## Age the View deadline instead of waiting six seconds in each profile.

const VIEW_TO_ARMY_MSEC := 6090
const ARMY_TO_MARCH_SEC := 0.474


func _run() -> void:
	AudioManager.set_all_enabled(false)
	Input.emulate_mouse_from_touch = true
	SoloSave.set_process(false)
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		GameManager.selected_match_mode = SkirmishData.MatchMode.STANDARD
		await _set_up_match(phone)
		get_window().content_scale_size = phone
		GameManager.increase_population_cap(0, 24)
		_clock = _hud.get("_sacred_site_button")
		_march = _hud.get("_sacred_march")
		_army = _overview.rail.get_node("ArmyButton")
		_site = _map.get("sacred_site")
		_site.set_process(false)
		_hud.sacred_march_requested.connect(func() -> void: _requests += 1)
		_hud.sacred_site_pressed.connect(func() -> void: _views += 1)
		_selection.attack_move_command.connect(func(_tile: Vector2i) -> void: _orders += 1)
		await _check_reinforcement(phone)
		await _check_boundaries()
		await _tear_down_match()
	_finish("steady_march")


func _check_reinforcement(phone: Vector2i) -> void:
	var fighters := await _stage(12)
	await _button(_clock)
	var slot := _march.get_global_rect()
	var target := Vector2(535, 24) if phone.x == 667 else slot.get_center()
	_expect(_march.is_visible_in_tree() and "12" in _march.text and slot.has_point(target), "visible twelve-fighter offer at the recorded target")
	var reinforcement: UnitBase = _main._spawn_unit(UnitData.UnitType.ARCHER, 0, _barracks.global_position)
	reinforcement.set_process(false)
	fighters.append(reinforcement)
	_controller._refresh(true)
	_march.set("_army_until", int(_march.get("_army_until")) - VIEW_TO_ARMY_MSEC)
	await _frames(4)
	var army_point := _army.get_global_rect().get_center()
	await _contact(army_point, true)
	_expect(_march.is_visible_in_tree() and _march.get_global_rect() == slot, "Army press keeps the existing target")
	await _contact(army_point, false)
	_expect(_selection.selected == fighters and _views == 1 and _requests == 0 and _orders == 0, "Army only selects all thirteen")
	await get_tree().create_timer(ARMY_TO_MARCH_SEC, true, false, true).timeout
	_expect(_march.is_visible_in_tree() and not _march.disabled and _march.get_global_rect() == slot and "13" in _march.text, "refreshed roster at the old slot")
	await _tap(target)
	await _tap(target)
	_expect(_requests == 1 and _orders == 0 and _march.disabled and "Sent" in _march.text, "one explicit March and no leaked world order on repeat")
	for fighter: UnitBase in fighters:
		_expect(fighter.attack_move and fighter.move_target.distance_to(_site.global_position) <= _site.get_capture_radius_world(), "each fighter heads to the ring")
	print("STEADY_MARCH ", _profile, " slot=", slot, " target=", target, " requests=", _requests, " world=", _orders)
	_main._stop_selected_units()


func _check_boundaries() -> void:
	await _button(_army)
	_expect(not _march.visible and _requests == 1, "Army cannot rearm a sent receipt")
	await _button(_clock)
	await _button(_army)
	var extra: UnitBase = _main._spawn_unit(UnitData.UnitType.INFANTRY, 0, _barracks.global_position)
	extra.set_process(false)
	await _button(_army)
	_expect(_march.is_visible_in_tree() and "14" in _march.text and extra in _selection.selected, "a further reinforcement can join the same preview")
	await _tap(get_viewport().get_visible_rect().get_center() + Vector2(-108, 0))
	_expect(not _march.visible and _requests == 1 and _orders == 1, "an intentional field tap still commands immediately")
	_orders = 0
	_main._stop_selected_units()
	# A second thumb landing before Army releases cannot send the old
	# roster, inherit the new one, or begin a field command.
	await _button(_clock)
	var rail := _army.get_global_rect().get_center()
	await _contact(rail, true)
	var army_id := _contact_id
	await _tap(_march.get_global_rect().get_center())
	var release := InputEventScreenTouch.new()
	release.position = get_viewport().get_final_transform() * rail
	release.index = army_id
	release.pressed = false
	Input.parse_input_event(release)
	await _frames(4)
	_expect(_requests == 1 and _orders == 0, "overlapping Army and March contacts cannot issue orders")
	_selection.deselect_all()
	_site.owning_player = 1
	_site.state = 2
	_main._refresh_sacred_site_status()
	await _button(_clock)
	_march.set("_army_until", int(_march.get("_army_until")) - VIEW_TO_ARMY_MSEC)
	await _button(_army)
	_expect(not _march.visible and _selection.selected.size() == 14 and _requests == 1, "a hidden View still expires")
