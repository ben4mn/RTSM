extends "res://tools/test_attack_drag.gd"
## Real Main, dock and viewport contacts. Use the starting Scout, a second
## staged Scout and a visible enemy to distinguish Move from target picking.

var _moves: Array[Vector2i] = []
var _completed_steps: Array[String] = []


func _run() -> void:
	# Disable the music decks as well as muting the master bus.
	GameManager.audio_enabled = false
	AudioManager.apply_preferences()
	SoloSave.set_process(false)
	Input.emulate_mouse_from_touch = true
	var completed_profiles: Array[String] = []
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		await _set_up_match(phone)
		get_window().content_scale_size = phone
		GameManager.increase_population_cap(0, 1)
		GameManager.increase_population_cap(1, 1)
		_portrait = _hud.get("_selection_info_button")
		_aim = _hud.get("_portrait_drag")
		_preview = _aim.get_node("MarchPreview")
		_selection.move_command.connect(func(tile: Vector2i) -> void: _moves.append(tile))
		_selection.attack_move_command.connect(func(tile: Vector2i) -> void: _targets.append(tile))
		_hud.center_selection_requested.connect(func() -> void: _centers += 1)
		var worker: UnitBase = _main.get("_player_units")[0][0]
		var scout: UnitBase = _main.get("_player_units")[0].back()
		_expect(scout.unit_type == UnitData.UnitType.SCOUT, "opening Scout")
		var second: UnitBase = _main._spawn_unit(UnitData.UnitType.SCOUT, 0, _barracks.global_position)
		second.set_process(false)
		var enemy: UnitBase = _main._spawn_unit(UnitData.UnitType.INFANTRY, 1, worker.global_position + Vector2(64, 0))
		enemy.set_process(false)
		_main._update_fog_of_war()
		_main._on_minimap_clicked(worker.global_position)
		await _frames(4)
		_expect(_map.is_entity_visible_to_player(enemy, 0), "enemy inside ordinary friendly vision")
		_completed_steps.clear()
		await _check_move([scout], enemy)
		Input.emulate_mouse_from_touch = false
		await _check_move([scout, second], worker)
		Input.emulate_mouse_from_touch = true
		await _check_interruptions(scout, second, worker)
		await _check_scout_info(scout)
		_expect(_targets.is_empty() and _moves.is_empty(), "no extra moves or attack-moves")
		if _completed_steps == ["single", "group", "interruptions", "info"]:
			completed_profiles.append(_profile)
		await _tear_down_match()
	_expect(completed_profiles == ["667x375", "844x390"], "both Scout portrait profiles completed all steps")
	for failure: String in _failures:
		push_error("[FAIL] scout_portrait: " + failure)
	if _failures.is_empty():
		print("[PASS] scout_portrait: 667x375 and 844x390, single and group Move over units, cancellation, Info and center")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _check_move(scouts: Array[Node2D], target: UnitBase) -> void:
	_selection.select_many(scouts)
	await _frames(4)
	var origin := _portrait.get_global_rect().get_center()
	var camera: Vector2 = _map.camera.position
	var field := get_viewport().get_canvas_transform() * target.global_position
	var generation := target.get_command_generation()
	var hint: Label = _portrait.get_node("MoveHint")
	_expect(hint.is_visible_in_tree() and _portrait.get_global_rect().encloses(hint.get_global_rect()), "visible Move cue fits portrait")
	_expect(not _portrait.get_node("DragHint").visible and "drag to move" in _portrait.accessibility_name, "Move only, no fighter cue")
	await _contact(origin, true)
	await _slide(origin, field)
	_expect(_preview.visible and _preview.position.is_equal_approx(field) and _aim.get("_can_send"), "reticle tracks the unit")
	_expect(_aim.get("_order") == SelectionManager.PortraitOrder.MOVE and _orders == 0 and _targets.is_empty(), "aiming previews only a Move")
	await _capture("scout-aim" if scouts.size() == 1 else "scouts-aim")
	await _contact(field, false)
	_expect(_orders == 1 and _moves == [_map.world_to_tile(target.global_position)] and _targets.is_empty(), "one Move at the exact release tile")
	_expect(_selection.selected == scouts and camera.is_equal_approx(_map.camera.position), "selection and camera stay put")
	_expect(target.get_command_generation() == generation, "unit beneath finger keeps its orders")
	for scout: UnitBase in scouts:
		_expect(scout._force_move_active and not scout.attack_move and scout.attack_target == null, "ordinary noncombat Move for each Scout")
	_orders = 0
	_moves.clear()
	_assert_clear("Scout Move")
	_main._stop_selected_units()
	_completed_steps.append("single" if scouts.size() == 1 else "group")


func _check_interruptions(scout: UnitBase, second: UnitBase, worker: UnitBase) -> void:
	var field := get_viewport().get_canvas_transform() * worker.global_position
	for reason: String in ["return", "second finger", "OS", "minimap", "replace", "mixed", "owner"]:
		_selection.select_many([scout, second])
		await _frames(4)
		var origin := _portrait.get_global_rect().get_center()
		await _contact(origin, true)
		await _slide(origin, field)
		_expect(_preview.visible and _aim.get("_can_send"), reason + " begins with valid Move aim")
		var drop := field
		match reason:
			"return":
				await _slide(field, origin)
				await _slide(origin, field)
			"second finger":
				var primary := _contact_id
				await _contact(field + Vector2(64, 0), true)
				await _contact(field + Vector2(64, 0), false)
				_contact_id = primary
			"minimap":
				drop = _hud.minimap_rect.get_global_rect().get_center()
				await _slide(field, drop)
				_expect(not _aim.get("_can_send"), "minimap blocks Move")
			"replace": _selection.select_many([scout, second])
			"mixed": _selection.select_many([scout, worker])
			"owner": second.player_owner = 1
		await _contact(drop, false, reason == "OS")
		if reason == "owner":
			second.player_owner = 0
		_expect(_moves.is_empty() and _targets.is_empty() and not scout._force_move_active, reason + " cancels the order")
		_assert_clear(reason)
	_selection.select_many([scout, worker])
	await _frames(4)
	_expect(not _portrait.get_node("MoveHint").visible, "worker mix has no Move hint")
	await _contact_drag(_portrait.get_global_rect().get_center(), field)
	_assert_clear("worker mix")
	_completed_steps.append("interruptions")


func _check_scout_info(scout: UnitBase) -> void:
	_selection.select_single(scout)
	await _frames(4)
	var point := _portrait.get_global_rect().get_center()
	var centers := _centers
	_tap_now(point)
	var body: Label = _hud.get("_info_body")
	_expect(_hud.get_secondary_surface_name() == "info" and "cannot attack" in body.text and "Drag this portrait" in body.text, "tap explains scouting and Move")
	_tap_now(point)
	await _frames(3)
	_expect(_centers == centers + 1 and _selection.selected == [scout], "double tap centers exactly once")
	_assert_clear("Scout center")
	_completed_steps.append("info")
