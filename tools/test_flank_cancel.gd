extends "res://tools/test_type_move.gd"
## Replay two short downward slips through Main's real GUI. The phone traces
## are CSS pixels, while Control bounds and contact helpers are viewport units.

var _completed: Array[String] = []


func _run() -> void:
	AudioManager.set_all_enabled(false)
	SoloSave.set_process(false)
	Input.emulate_mouse_from_touch = true
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		await _set_up_match(phone)
		get_window().content_scale_factor = GameManager.display_scale_for_screen(Vector2(phone), Vector2(844, 390), 1.0)
		GameManager.increase_population_cap(0, 20)
		_moves.clear()
		_narrowed.clear()
		_selection.type_move_command.connect(func(tile: Vector2i, units: Array[UnitBase]) -> void:
			_moves.append(units.duplicate())
			_targets.append(tile))
		_selection.attack_move_command.connect(func(_tile: Vector2i) -> void: _orders += 1)
		_hud.selection_type_requested.connect(func(role: int) -> void: _narrowed.append(role))
		_targets.clear()
		await _check_slips(phone)
		await _tear_down_match()
	_expect(_completed == ["667x375", "844x390"], "both profiles reached the final tap, completed %s" % str(_completed))
	_finish("flank_cancel")


func _check_slips(phone: Vector2i) -> void:
	var riders: Array[Node2D] = []
	for index: int in 6:
		riders.append(_troop(HORSE))
	var bow := _troop(BOW)
	var army: Array[Node2D] = riders.duplicate()
	army.append(bow)
	army.append(_troop(UnitData.UnitType.INFANTRY))
	_main._on_minimap_clicked(_barracks.global_position)
	_selection.select_many(army)
	await _frames(5)
	var camera: Vector2 = _map.camera.position
	var css := get_viewport().get_visible_rect().size / Vector2(phone)
	var origin := Vector2(366, 288) * css if phone.x == 667 else _chip(HORSE).get_global_rect().get_center()
	var slip := origin + Vector2(2, 42) * css
	await _slip(origin, slip, army)
	await _capture("flank-cancel")
	await _contact(slip, false)
	_assert_no_dispatch(army, camera, "six riders")

	army.assign([riders[0], riders[1], bow])
	_selection.select_many(army)
	await _frames(5)
	origin = Vector2(425, 284) * css if phone.x == 667 else _chip(HORSE).get_global_rect().get_center()
	slip = origin + Vector2(1, 45) * css
	await _slip(origin, slip, army)
	await _contact(slip, false)
	_assert_no_dispatch(army, camera, "two riders")

	var bounds := _chip(HORSE).get_global_rect()
	var gap := Vector2(origin.x, bounds.end.y + 2.0)
	await _slip(Vector2(origin.x, bounds.position.y + 4.0), gap, army)
	await _contact(gap, false)
	_assert_no_dispatch(army, camera, "gap")

	var up := origin + Vector2(0, -45) * css
	var diagonal := origin + Vector2(-38, 45) * css
	var low := origin + Vector2(0, 72) * css
	for reason: String in ["release", "return", "action", "pinch"]:
		await _aim_type(HORSE, up)
		var drop := up
		match reason:
			"release": drop = slip # No intervening motion before touch-up.
			"return":
				await _slide(up, origin)
				await _slide(origin, up)
			"action":
				drop = _hud.get("_unit_more_button").get_global_rect().get_center()
				await _slide(up, drop)
			"pinch":
				var pinch := InputEventMagnifyGesture.new()
				pinch.position = get_viewport().get_final_transform() * up
				pinch.factor = 1.05
				Input.parse_input_event(pinch)
				await _frames(2)
		await _contact(drop, false)
		_assert_no_dispatch(army, camera, reason)

	# Move out of the cancel preview without lifting. The low target is
	# directly below the same chip, alongside the command dock.
	for destination: Vector2 in [diagonal, low, up]:
		if destination == up:
			await _aim_type(HORSE, up)
		else:
			await _slip(origin, slip, army)
			await _slide(slip, destination)
			_expect(_preview.visible and _aim.get("_can_send"), "can re-aim at " + str(destination))
		if destination == diagonal:
			await _capture("flank-allowed")
		var before := _moves.size()
		await _contact(destination, false)
		var tile: Vector2i = _map.world_to_tile(get_viewport().get_canvas_transform().affine_inverse() * destination)
		_expect(_moves.size() == before + 1 and _moves.back() == riders.slice(0, 2) and _targets.back() == tile, "exactly two riders sent to " + str(tile))
		_expect(_selection.selected == army and not bow._force_move_active and not riders[2]._force_move_active, "other troops and selection unchanged")
	await _tap(origin)
	_expect(_narrowed == [HORSE] and _selection.selected == riders.slice(0, 2), "next tap selects the riders")
	_completed.append(_profile)


func _slip(origin: Vector2, slip: Vector2, army: Array[Node2D]) -> void:
	var chip := _chip(HORSE).get_global_rect()
	_expect(chip.has_point(origin) and _hud._portrait_drop_allowed(slip), "trace starts on cavalry and ends on open ground: %s -> %s, chip %s" % [origin, slip, chip])
	_aim = _hud.get("_selection_chip_drags")[HORSE]
	_preview = _aim.get_node("MarchPreview")
	await _contact(origin, true)
	await _slide(origin, slip)
	_expect(_preview.visible and not _aim.get("_can_send") and _selection.selected == army, "release-to-cancel preview below the count")


func _assert_no_dispatch(army: Array[Node2D], camera: Vector2, reason: String) -> void:
	_expect(_moves.is_empty() and _narrowed.is_empty() and _selection.selected == army, reason + " sends no order or tap")
	_expect(not _preview.visible and not _aim.is_gesture_active() and _hud.get_secondary_surface_name() == "none", reason + " leaves no gesture or open menu")
	if reason != "pinch":
		_expect(_map.camera.position.is_equal_approx(camera), reason + " keeps camera still")
