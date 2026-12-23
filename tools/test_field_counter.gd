extends "res://tools/test_field_recruit.gd"
## Native touch in a frozen, funded Main scene. Real lethal hit signals for
## the field journey, then controlled private summaries for edge cases.

const ARCHER := UnitData.UnitType.ARCHER
var _lane: ToastLane
var _history: RefCounted


func _run() -> void:
	AudioManager.set_all_enabled(false)
	Input.emulate_mouse_from_touch = true
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		await _prepare(phone)
		await _check_fight(phone.x == 667)
		await _tear_down_match()
		await _prepare(phone)
		await _check_restored_history()
		await _tear_down_match()
	_finish("field_counter")


func _prepare(phone: Vector2i) -> void:
	_synthetic_notch = false
	GameManager.selected_opponent_civilization = CivilizationData.Civilization.SUNSTRIDE_CLANS
	await _set_up_match(phone)
	GameManager.increase_population_cap(0, 40)
	GameManager.players[0].age = 3
	for resource: String in ["food", "wood", "gold"]:
		ResourceManager.add_resource(0, resource, 500)
	_selection.attack_move_command.connect(func(_tile: Vector2i) -> void: _orders += 1)
	_history = _main.get("_battle_receipts")
	_lane = _hud.get("_notification_container")
	# These deaths are staged. test_watching_fight covers advice around a fight.
	_main.get("_fight_report").set_process(false)
	_lane.clear()
	_controller.call("_refresh", true)


func _troop(role: int, owner: int, point: Vector2) -> UnitBase:
	var unit: UnitBase = _main.call("_spawn_unit", role, owner, point)
	unit.set_process(false)
	return unit


func _check_fight(last_fighter: bool) -> void:
	var range_building: BuildingBase = _main.call("_spawn_building", BuildingData.BuildingType.ARCHERY_RANGE, 0, _map.world_to_tile(_barracks_position()))
	range_building.complete_instantly()
	var queue := range_building.get_production_queue() as ProductionQueue
	var hidden: Vector2 = _main.get("_player_buildings")[1][0].global_position
	var foe := _troop(WARRIOR, 1, hidden)
	_expect(not _map.is_entity_visible_to_player(foe, 0), "hidden attacker fixture")
	for index: int in 3:
		Combat.resolve_unit_hit(foe, _troop(CAVALRY, 0, hidden), 1000, 1.5)
	_controller.call("_refresh", true)
	_expect(_history.get_summary(0).losses_by_matchup.is_empty() and _lane.current_text().is_empty(), "hidden killers give no advice")
	var home: Vector2 = _main.get("_player_town_center").global_position + Vector2(20, 0)
	foe = _troop(WARRIOR, 1, home)
	var troops: Array[Node2D] = []
	for index: int in (3 if last_fighter else 4):
		troops.append(_troop(CAVALRY, 0, home))
	_selection.select_many(troops)
	await _frames(5)
	_lane.clear()
	for index: int in 3:
		Combat.resolve_unit_hit(foe, troops.pop_front(), 1000, 1.5)
		await _frames(3)
		_controller.call("_refresh", true)
		if index < 2:
			_expect(_lane.current_text().is_empty(), "fewer than three witnessed losses stay quiet")
	await _frames(4)
	var pill := _counter_pill("Warriors beat 3 Chevaliers.\nTry Archers.  Tap for Recruit +", true)
	if pill == null:
		return
	var target := pill.get_global_rect().get_center()
	var bank := ResourceManager.get_all_resources(0).duplicate()
	var reserved := GameManager.get_reserved_population(0)
	var camera: Vector2 = _map.camera.position
	_expect(_selection.selected == troops and _hud.get_secondary_surface_name() == "none", "lesson never opens or selects for the player")
	_expect(_hud.get("_unit_recruit_button").is_visible_in_tree() != last_fighter, "ordinary launcher still needs fighters")
	await _contact(target, true)
	_expect(_hud.get_secondary_surface_name() == "none", "wait for the release")
	await _contact(target, false, true)
	await _contact(target, true)
	await _contact(target + Vector2(0, 68), false)
	_expect(_hud.get_secondary_surface_name() == "none" and _lane.visible_count() == 1, "cancel and release outside do nothing")
	await _tap(target)
	await _frames(4)
	var tray := _overview._field_recruit
	_expect(tray != null and tray.is_visible_in_tree() and not _overview.panel.visible, "one tap opens only the compact tray")
	if tray == null:
		return
	_expect(_selection.selected == troops and _map.camera.position == camera and not range_building.has_custom_rally_point(), "selection, camera and rally unchanged")
	_expect(queue.queue.is_empty() and ResourceManager.get_all_resources(0) == bank and GameManager.get_reserved_population(0) == reserved, "opening spends and reserves nothing")
	_expect(_hud.get_world_safe_rect().encloses(tray.get_global_rect()), "tray inside safe area")
	await _button(_overview._field_tiles[ARCHER])
	_expect(queue.queue == [ARCHER] and GameManager.get_reserved_population(0) == reserved + 1, "one paid Archer on a separate contact")
	var cost := UnitData.get_unit_cost(ARCHER, 0)
	for resource: String in cost:
		_expect(ResourceManager.get_resource(0, resource) == int(bank[resource]) - int(cost[resource]), "one ordinary payment in " + resource)
	for index: int in 7:
		_history.record_loss(0, CAVALRY, WARRIOR, true)
		_controller.call("_refresh", true)
	_expect(_lane.current_text().is_empty(), "ten losses to the same counter prompt once")
	# Keep Recruit open as a different observed matchup overtakes the first.
	_hud.show_notification("Waypoint added", Color.WHITE, 0.05)
	_summary([[CAVALRY, WARRIOR, 10], [ARCHER, CAVALRY, 11]])
	_expect(_lane.current_text() == "Waypoint added", "new advice waits behind ordinary feedback")
	await get_tree().create_timer(0.65).timeout
	_controller.call("_refresh", true)
	await _frames(4)
	_counter_pill("Outriders beat 11 Archers.\nTry Warriors.", false)
	_expect(tray.is_visible_in_tree() and queue.queue == [ARCHER], "open tray gets a read-only counter without another order")
	await _button(tray.find_child("CloseFieldRecruit", true, false))
	_expect(not tray.is_visible_in_tree(), "standalone exit works after casualties")
	if last_fighter:
		_hud.call("_set_secondary_surface", _hud.SecondarySurface.RECRUIT)
		_expect(not tray.is_visible_in_tree(), "ordinary entry remains revoked without fighters")
	_lane.clear()
	_summary([[CAVALRY, WARRIOR, 12], [ARCHER, CAVALRY, 11]])
	_expect(_lane.current_text().is_empty(), "returning leader does not repeat")
	_summary([[WARRIOR, ARCHER, 13]])
	await _frames(4)
	_counter_pill("Archers beat 13 Warriors.\nTry Chevaliers from the Stable.", false)


func _check_restored_history() -> void:
	_synthetic_notch = true
	GameManager.ui_scale = 1.15
	get_window().content_scale_factor = GameManager.ui_scale
	await _frames(5)
	GameManager.players[0].civilization = CivilizationData.Civilization.VERDANT_LEAGUE
	# As in restore_context, history arrives after the initial empty setup.
	_history.apply_local_summary({"losses_by_matchup": [[CAVALRY, WARRIOR, 6]]})
	_hud.refresh_match_state()
	_controller.call("_refresh", true)
	_controller.call("_refresh", true)
	_expect(_lane.current_text().is_empty(), "restored history is a baseline")
	_summary([[ARCHER, CAVALRY, 6], [CAVALRY, WARRIOR, 6]])
	_expect(_lane.current_text().is_empty(), "a different leader on an old count is silent")
	_hud.set_placement_mode(true, "House")
	_summary([[ARCHER, CAVALRY, 7]])
	_expect(_lane.current_text().is_empty(), "placement owns the field")
	_hud.set_placement_mode(false)
	_controller.call("_refresh", true)
	await _frames(4)
	var pill := _counter_pill("Outriders beat 7 Longbows.\nTry Warriors.  Tap for Recruit +", true)
	if pill == null:
		return
	var target := pill.get_global_rect().get_center()
	var bank := ResourceManager.get_all_resources(0).duplicate()
	await _contact(target, true)
	_barracks.take_damage(10000)
	await _contact(target, false)
	_controller.call("_refresh", true)
	_expect(_hud.get_secondary_surface_name() == "none" and _lane.current_text().is_empty(), "lost producer invalidates a held offer")
	_expect(ResourceManager.get_all_resources(0) == bank, "interrupted offer cannot spend")
	_hud.show_notification("Important feedback")
	_summary([[WARRIOR, ARCHER, 8]])
	_hud.get("_counter_offer").until = 1
	_lane.clear()
	_controller.call("_refresh", true)
	_expect(_lane.current_text().is_empty(), "a blocked offer expires instead of surfacing late")
	var stable: BuildingBase = _main.call("_spawn_building", BuildingData.BuildingType.STABLE, 0, _map.world_to_tile(_barracks_position()))
	stable.complete_instantly()
	var worker: UnitBase = _main.get("_player_units")[0][0]
	_selection.select_single(worker)
	await _frames(4)
	_lane.clear()
	_summary([[WARRIOR, ARCHER, 9]])
	await _frames(4)
	pill = _counter_pill("Archers beat 9 Warriors.\nTry Horsemen.  Tap for Recruit +", true)
	if pill == null:
		return
	target = pill.get_global_rect().get_center()
	await _contact(target, true)
	_hud.set_placement_mode(true, "House")
	await _frames(3)
	_hud.set_placement_mode(false)
	await _contact(target, false)
	_expect(_hud.get_secondary_surface_name() == "none" and _lane.current_text().is_empty(), "intervening placement revokes the held contact")
	_expect(_selection.selected == [worker] and not _hud.get("_unit_recruit_button").is_visible_in_tree(), "worker keeps the ordinary dock")
	_expect(stable.get_production_queue().queue.is_empty() and ResourceManager.get_all_resources(0) == bank, "interruption never buys cavalry")


func _summary(records: Array) -> void:
	_history.apply_local_summary({"losses_by_matchup": records})
	_controller.call("_refresh", true)


func _counter_pill(expected: String, tappable: bool) -> PanelContainer:
	_expect(_lane.current_text() == expected and _lane.visible_count() == 1, "expected " + expected + " got " + _lane.current_text())
	for pill: PanelContainer in _lane.get_children():
		if not pill.is_visible_in_tree() or pill.is_queued_for_deletion():
			continue
		var label := pill.get_child(0) as Label
		var bounds := pill.get_global_rect()
		_expect(bool(pill.get_meta("toast_tappable")) == tappable and (not tappable or bounds.size.y >= 48), "accurate tap affordance")
		_expect(_hud.get_world_safe_rect().encloses(bounds) and bounds.encloses(label.get_global_rect()), "message inside safe area and label inside pill")
		_expect(label.get_visible_line_count() == label.get_line_count() and label.get_line_count() <= 2, "two readable lines")
		for other: Rect2 in _hud.get_world_occlusion_rects():
			if not other.is_equal_approx(bounds):
				_expect(not bounds.intersects(other), "%s at %s overlaps %s" % [expected, bounds, other])
		return pill
	return null


func _contact(point: Vector2, pressed: bool, canceled: bool = false) -> void:
	if pressed:
		_contact_id += 1
	var event := InputEventScreenTouch.new()
	event.index = _contact_id
	event.position = get_viewport().get_final_transform() * point
	event.pressed = pressed
	event.canceled = canceled
	Input.parse_input_event(event)
	await _frames(3)
