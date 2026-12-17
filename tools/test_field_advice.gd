extends "res://tools/test_field_counter.gd"
## The Recruit tray's witnessed counter survives competing toasts, losses,
## live price changes and a fresh entry from the last-fighter tip.


func _run() -> void:
	AudioManager.set_all_enabled(false)
	Input.emulate_mouse_from_touch = true
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		await _prepare(phone)
		await _check_tray_advice()
		await _tear_down_match()
		await _prepare(phone)
		await _check_last_tip()
		await _tear_down_match()
	_finish("field_advice")


func _check_tray_advice() -> void:
	var home: Vector2 = _main.get("_player_town_center").global_position
	var fighter := _troop(CAVALRY, 0, home)
	var launcher: Button = _hud.get("_unit_recruit_button")
	_selection.select_single(fighter)
	_controller.call("_refresh", true)
	await _button(launcher)
	var advice := _overview._field_advice
	var archer: Button = _overview._field_tiles[ARCHER]
	var targets := _targets()
	_lane.clear()
	_hud.show_notification("Wood is running out · tap next wood", Color.WHITE, 30.0)
	for index: int in 10:
		_history.record_loss(0, CAVALRY, WARRIOR, false)
	_controller.call("_refresh", true)
	_expect(not advice.is_visible_in_tree(), "hidden killers give no advice")
	_summary([[CAVALRY, WARRIOR, 2]])
	_expect(not advice.is_visible_in_tree(), "two losses give no advice")
	_summary([[CAVALRY, WARRIOR, 7]])
	await _frames(4)
	_check_advice("Warriors beat 7 Chevaliers · Try Archers", ARCHER)
	_expect(_lane.current_text().begins_with("Wood") and archer.disabled and archer.get_node("TileStatus").text == "Build Range", "wood toast and unavailable tile stay readable")
	var bank := ResourceManager.get_all_resources(0)
	var camera: Vector2 = _map.camera.position
	await _tap(advice.get_global_rect().get_center())
	await _tap(archer.get_global_rect().get_center())
	_expect(_selection.selected == [fighter] and _map.camera.position == camera and ResourceManager.get_all_resources(0) == bank, "advice and unavailable tile cannot move or pay")
	var production := _add_range()
	_controller.call("_refresh", true)
	_expect(not archer.disabled and archer.get_node("TileCosts").visible, "recommended costs available")
	var spot := archer.get_global_rect().get_center()
	await _contact(spot, true)
	_summary([[CAVALRY, WARRIOR, 10]])
	await _frames(4)
	_expect(targets == _targets() and production.queue.is_empty(), "new evidence leaves all held targets fixed")
	await _contact(spot, false)
	_expect(production.queue == [ARCHER] and archer.get_node("CommandIconBadge").text == "1" and archer.get_node("ProductionSeam").visible, "one ordinary purchase with its count and progress")
	fighter.take_damage(10000)
	await _frames(5)
	_controller.call("_refresh", true)
	_check_advice("Warriors beat 10 Chevaliers · Try Archers", ARCHER)
	_expect(_selection.selected.is_empty() and targets == _targets(), "last casualty leaves an open tray in place")
	await _button(_overview._field_recruit.find_child("CloseFieldRecruit", true, false))
	_expect(not advice.is_visible_in_tree(), "standalone close removes the advice")
	var mixed: Array[Node2D] = [_main.get("_player_units")[0][0], _main.get("_player_units")[0].back()]
	for role: int in [WARRIOR, ARCHER, CAVALRY, UnitData.UnitType.SIEGE]:
		mixed.append(_troop(role, 0, home))
	_selection.select_many(mixed)
	GameManager.players[0].civilization = CivilizationData.Civilization.VERDANT_LEAGUE
	_summary([[ARCHER, CAVALRY, 9999]])
	await _button(launcher)
	await _frames(4)
	_check_advice("Outriders beat 9999 Longbows · Try Warriors", WARRIOR)
	for scale: float in [1.075, 1.15]:
		for notch: bool in [false, true]:
			_synthetic_notch = notch
			GameManager.ui_scale = scale
			get_window().content_scale_factor = scale
			await _frames(6)
			_check_advice("Outriders beat 9999 Longbows · Try Warriors", WARRIOR)
	GameManager.players[0].civilization = CivilizationData.Civilization.SUNSTRIDE_CLANS
	GameManager.players[1].civilization = CivilizationData.Civilization.VERDANT_LEAGUE
	_summary([[WARRIOR, ARCHER, 13]])
	await _frames(4)
	_check_advice("Longbows beat 13 Warriors · Try Outriders", CAVALRY)
	_summary([])
	await _frames(3)
	_expect(not advice.is_visible_in_tree() and not _overview._field_tiles[CAVALRY].get_node("CounterOutline").visible, "empty history clears both surfaces")


func _check_last_tip() -> void:
	_synthetic_notch = true
	GameManager.ui_scale = 1.15
	get_window().content_scale_factor = GameManager.ui_scale
	var queue := _add_range()
	var home: Vector2 = _main.get("_player_town_center").global_position
	var killer := _troop(WARRIOR, 1, home)
	var troops: Array[Node2D] = []
	for index: int in 3:
		troops.append(_troop(CAVALRY, 0, home))
	_selection.select_many(troops)
	await _frames(5)
	_lane.clear()
	for victim: UnitBase in troops:
		Combat.resolve_unit_hit(killer, victim, 1000, 1.5)
	await _frames(4)
	_controller.call("_refresh", true)
	await _frames(4)
	var pill := _counter_pill("Warriors beat 3 Chevaliers.\nTry Archers.  Tap for Recruit +", true)
	if pill == null:
		return
	await _tap(pill.get_global_rect().get_center())
	await _frames(4)
	_expect(_selection.selected.is_empty() and queue.queue.is_empty() and _lane.current_text().is_empty(), "tip after last loss opens without buying or retaining toast")
	_check_advice("Warriors beat 3 Chevaliers · Try Archers", ARCHER)


func _add_range() -> ProductionQueue:
	var building: BuildingBase = _main.call("_spawn_building", BuildingData.BuildingType.ARCHERY_RANGE, 0, _map.world_to_tile(_barracks_position()))
	building.complete_instantly()
	return building.get_production_queue() as ProductionQueue


func _targets() -> Dictionary:
	var result := _field_targets(_overview._field_tiles)
	for control: Control in _overview._field_rally.find_children("*", "Button", true, false):
		result[control.name] = control.get_global_rect()
	result["close"] = _overview._field_recruit.find_child("CloseFieldRecruit", true, false).get_global_rect()
	return result


func _check_advice(expected: String, recommended: int) -> void:
	var label := _overview._field_advice
	var rect := label.get_global_rect()
	var safe: Rect2 = _hud.get_world_safe_rect()
	_expect(label.is_visible_in_tree() and label.text == expected, "visible " + expected)
	_expect(label.get_line_count() == 1 and label.get_visible_line_count() == 1 and rect.size.x >= label.get_combined_minimum_size().x, "unclipped single line")
	_expect(safe.encloses(rect) and not rect.grow(24).has_point(get_viewport().get_visible_rect().get_center()), "advice in safe area and clear of center")
	for obstacle: Rect2 in _hud.get_world_occlusion_rects():
		if not obstacle.is_equal_approx(rect):
			_expect(not rect.intersects(obstacle), "advice %s overlaps %s" % [rect, obstacle])
	var roster: Control = _hud.get("_selection_type_chips")
	_expect(roster == null or not roster.is_visible_in_tree() or not rect.intersects(roster.get_global_rect()), "roster clear")
	for role: int in _overview._field_tiles:
		var tile: Button = _overview._field_tiles[role]
		var ring: Panel = tile.get_node("CounterOutline")
		_expect(ring.is_visible_in_tree() == (role == recommended) and ring.mouse_filter == Control.MOUSE_FILTER_IGNORE, "one noninteractive outline")
	print("FIELD_ADVICE ", _profile, " safe=", safe, " advice=", rect, " paid=", _overview._field_recruit.get_global_rect())
