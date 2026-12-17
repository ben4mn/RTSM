extends "res://tools/test_sacred_march.gd"
## Real ScreenTouch contacts on the public clock, Army rail and March slot.

var _army: Button


func _run() -> void:
	AudioManager.set_all_enabled(false)
	Input.emulate_mouse_from_touch = true
	SoloSave.set_process(false)
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		GameManager.selected_match_mode = SkirmishData.MatchMode.STANDARD
		await _set_up_match(phone)
		get_window().content_scale_size = phone
		GameManager.increase_population_cap(0, 8)
		GameManager.increase_population_cap(1, 8)
		_clock = _hud.get("_sacred_site_button")
		_march = _hud.get("_sacred_march")
		_army = _overview.rail.get_node("ArmyButton")
		_site = _map.get("sacred_site")
		_site.set_process(false)
		_site.owning_player = 1
		_site.state = 2
		_main._refresh_sacred_site_status()
		_hud.sacred_march_requested.connect(func() -> void: _requests += 1)
		_hud.sacred_site_pressed.connect(func() -> void: _views += 1)
		_selection.attack_move_command.connect(func(_target: Vector2i) -> void: _orders += 1)
		var scout: UnitBase = _main._spawn_unit(UnitData.UnitType.SCOUT, 0, _barracks.global_position)
		scout.set_process(false)
		var enemy: UnitBase = _main._spawn_unit(UnitData.UnitType.INFANTRY, 1, _site.global_position)
		enemy.set_process(false)
		_main._update_fog_entity_visibility()
		var fighters := await _stage(3)
		await _check_both_sequences(fighters, scout)
		_expect(not enemy.visible and not enemy.attack_move and not _map.is_tile_visible_to_player(_map.world_to_tile(_site.global_position), 0), "enemy at Sacred remains unseen and untouched")
		await _check_interruption(fighters)
		await _tear_down_match()
	_finish("sacred_army_march")


func _check_both_sequences(fighters: Array[Node2D], scout: UnitBase) -> void:
	_selection.deselect_all()
	await _frames(5)
	var clock := _clock.get_global_rect()
	await _button(_army)
	_expect(_selection.selected == fighters and not _march.visible, "Army alone selects fighters")
	await _tap(clock.get_center())
	var slot := _march.get_global_rect()
	_expect(_march.is_visible_in_tree() and _requests == 0, "Army then View offers March")
	await _button(_march)
	_expect(_requests == 1 and _march.disabled and _orders == 0, "original sequence sends once")
	_main._stop_selected_units()
	for prior: Array in [[], [scout], [fighters[0]]]:
		var selected: Array[Node2D] = []
		selected.assign(prior)
		_selection.select_many(selected)
		await _frames(4)
		var before := _requests
		var views := _views
		await _tap(clock.get_center())
		_expect(_views == views + 1 and _selection.selected == selected and _march.visible == (fighters[0] in prior), "View alone preserves selection")
		await _button(_army)
		_expect(_views == views + 1 and _requests == before and _orders == 0 and _selection.selected == fighters, "Army selects without ordering or locating again")
		_expect(_march.is_visible_in_tree() and not _march.disabled and "3" in _march.text and _march.get_global_rect() == slot and _clock.get_global_rect() == clock, "same March slot, fresh full roster")
		_expect(not fighters[0].attack_move and not scout.attack_move, "wait for explicit March")
		if not _march.visible:
			continue
		await _tap(slot.get_center())
		await _tap(slot.get_center())
		_expect(_requests == before + 1 and _march.disabled and _orders == 0 and not scout.attack_move, "one order and inert receipt, Scout unchanged")
		for fighter: UnitBase in fighters:
			_expect(fighter.attack_move and fighter.move_target.distance_to(_site.global_position) <= _site.get_capture_radius_world(), "each newly selected fighter heads to the ring")
		_main._stop_selected_units()
	print("ARMY_MARCH ", _profile, " clock=", clock, " march=", slot, " sent=", _requests, " world=", _orders)


func _check_interruption(fighters: Array[Node2D]) -> void:
	var before := _requests
	await _button(_clock)
	await _tap(get_viewport().get_visible_rect().get_center() + Vector2(-108, 0))
	_expect(_orders == 1 and not _march.visible, "field input retains the order")
	_orders = 0
	await _button(_army)
	_expect(not _march.visible, "intervening order consumes View")
	_main._stop_selected_units()
	_selection.deselect_all()
	await _button(_clock)
	await _action("select_all_military")
	_expect(not _march.visible and _selection.selected == fighters, "keyboard selection stays independent")
	for interruption: String in ["camera", "pinch", "pause", "placement", "resize", "expired", "cancel"]:
		_selection.deselect_all()
		await _button(_clock)
		match interruption:
			"camera":
				_main._on_minimap_clicked(_barracks.global_position)
				await _frames(4)
				_main._on_minimap_clicked(_site.global_position)
			"pinch":
				var zoom := InputEventMagnifyGesture.new()
				zoom.position = get_viewport().get_final_transform() * get_viewport().get_visible_rect().get_center()
				zoom.factor = 1.05
				Input.parse_input_event(zoom)
				await _frames(3)
			"pause":
				_hud.set_ui_modal_state(_hud.UIModalState.PAUSE_MENU)
				_hud.set_ui_modal_state(_hud.UIModalState.NONE)
			"placement":
				_hud.set_placement_mode(true, "House")
				_hud.set_placement_mode(false)
			"resize":
				_synthetic_notch = true
				await _frames(3)
				_synthetic_notch = false
			"expired":
				_march.set("_army_until", 0)
			"cancel":
				var point := _army.get_global_rect().get_center()
				await _contact(point, true)
				await _contact(point, false, true)
		await _button(_army)
		_expect(not _march.visible and _selection.selected == fighters, interruption + " prevents revival")
	await _button(_clock)
	var rail := _army.get_global_rect().get_center()
	await _contact(rail, true)
	var drag := InputEventScreenDrag.new()
	drag.index = _contact_id
	drag.position = get_viewport().get_final_transform() * (rail + Vector2(0, -80))
	drag.relative = Vector2(0, -80)
	Input.parse_input_event(drag)
	await _frames(3)
	await _contact(rail, false)
	_expect(not _march.visible, "drag away and release back on Army cannot restore March")
	await _button(_clock)
	await _button(_army)
	await _button(_army)
	_expect(_overview.panel.visible and _overview._groups_tab.button_pressed and not _march.visible, "second Army tap opens Groups")
	if _overview.panel.visible:
		await _overview_button(_overview, _overview._select_army_button)
		_expect(not _march.visible and _selection.selected == fighters, "selecting in Groups does not revive March")
	_selection.deselect_all()
	await _button(_clock)
	var army_point := _army.get_global_rect().get_center()
	await _contact(army_point, true)
	await get_tree().create_timer(0.58, true, false, true).timeout
	await _contact(army_point, false)
	_expect(_overview.panel.visible and _selection.selected.is_empty() and not _march.visible, "hold opens panel only")
	_hud.close_secondary_surface()
	await _button(_clock)
	await _button(_army)
	var march_point := _march.get_global_rect().get_center()
	await _contact(march_point, true)
	_selection.select_many(fighters)
	await _contact(march_point, false)
	_expect(not _march.visible and _requests == before, "held March cannot follow even same-roster replacement")
	for fighter: UnitBase in fighters:
		fighter.take_damage(10000)
	await _frames(4)
	await _button(_clock)
	await _button(_army)
	_expect(_overview.panel.visible and not _march.visible and _requests == before and _orders == 0, "empty Army opens management without orders")
