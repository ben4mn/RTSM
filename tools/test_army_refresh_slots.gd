extends "res://tools/test_type_move.gd"
## Replay drags from the original screen coordinates, without looking up the
## new buttons to choose a source. Only the army and simulation time are staged.

const FOOT := UnitData.UnitType.INFANTRY


func _run() -> void:
	AudioManager.set_all_enabled(false)
	SoloSave.set_process(false)
	Input.emulate_mouse_from_touch = true
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		await _set_up_match(phone)
		get_window().content_scale_size = phone
		GameManager.increase_population_cap(0, 40)
		_moves.clear()
		_narrowed.clear()
		_selection.type_move_command.connect(func(_tile: Vector2i, units: Array[UnitBase]) -> void: _moves.append(units.duplicate()))
		_selection.attack_move_command.connect(func(_tile: Vector2i) -> void: _orders += 1)
		_hud.selection_type_requested.connect(func(role: int) -> void: _narrowed.append(role))
		await _check_army_refresh()
		await _tear_down_match()
	_finish("army_refresh_slots")


func _check_army_refresh() -> void:
	var worker: UnitBase = _main.get("_player_units")[0][0]
	_main._on_minimap_clicked(worker.global_position)
	var scout := _troop(SCOUT)
	var rider := _troop(HORSE)
	var losses := [_troop(HORSE), _troop(HORSE), _troop(HORSE), _troop(HORSE)]
	var bows: Array[Node2D] = [_troop(BOW), _troop(BOW)]
	var army := _overview.rail.get_node("ArmyButton") as Button
	_controller._refresh(true)
	await _frames(5)
	var camera: Vector2 = _map.camera.position
	var field := get_viewport().get_canvas_transform() * worker.global_position
	await _button(army)
	var left := _chip(HORSE).get_global_rect()
	var right := _chip(BOW).get_global_rect()
	_expect(left.end.x < right.position.x and _chip(HORSE).text == "×5" and _chip(BOW).text == "×2", "Army starts in count order")
	await _capture("army-ranks-before")
	for unit: UnitBase in losses:
		unit.take_damage(10000)
	await _frames(4)
	bows.append(_troop(BOW))
	_controller._refresh(true)
	_expect(_selection.selected.size() == 3 and _chip(HORSE).text == "×1" and _chip(BOW).text == "×2", "losses cleaned up before Army")
	await _button(army)
	_expect(_selection.selected == [rider] + bows and _chip(BOW).text == "×3", "Army adds the new archer and excludes Scouts")
	_expect(_chip(HORSE).get_global_rect() == left and _chip(BOW).get_global_rect() == right, "rank reversal keeps both original slots")
	await _capture("army-ranks-after")
	await _contact_drag(left.get_center(), field)
	_expect(_moves == [[rider]] and rider._force_move_active, "original left slot moves just the last rider")
	var flank := rider.move_target
	for bow: UnitBase in bows:
		_expect(not bow._force_move_active, "archer stayed out of the cavalry move")

	var foot := _troop(FOOT)
	_controller._refresh(true)
	await _button(army)
	var extra := _chip(FOOT).get_global_rect()
	_expect(extra.end.x < left.position.x and _chip(HORSE).get_global_rect() == left and _chip(BOW).get_global_rect() == right, "new type joins on the left")
	await _capture("army-ranks-reinforced")
	await _contact_drag(right.get_center(), field - Vector2(72, 0))
	_expect(_moves == [[rider], bows] and not foot._force_move_active, "original right slot moves all three archers")
	for bow: UnitBase in bows:
		_expect(bow._force_move_active, "each archer received Move")
	await _contact_drag(extra.get_center(), field)
	_expect(_moves == [[rider], bows, [foot]] and foot._force_move_active and rider.move_target == flank, "reinforcement moves independently")

	# A second finger cancels a drag. Use the Army shortcut to actually
	# replace the selection while a chip owns a stationary or aimed contact.
	var reserve := _troop(HORSE)
	await _aim_type(HORSE, field)
	await _action("select_all_military")
	await _contact(field, false)
	_expect(reserve in _selection.selected and not reserve._force_move_active and not is_instance_valid(_aim), "old aim drains after Army gains a rider")
	await _contact(left.get_center(), true)
	_expect(_chip(HORSE).is_pressed(), "old cavalry target received the press")
	await _action("select_all_military")
	await _contact(left.get_center(), false)
	_expect(_moves.size() == 3 and _narrowed.is_empty() and _selection.selected.size() == 6, "held releases cannot order or narrow a refreshed army")
	_expect(not scout._force_move_active and camera.is_equal_approx(_map.camera.position), "no Scout order or camera pan")
	var fresh := _troop(HORSE)
	await _tap(left.get_center())
	_expect(_selection.selected == [rider, reserve] and _chip(HORSE).get_global_rect() == left, "new tap narrows in place")
	await _tap(left.get_center())
	_expect(_narrowed == [HORSE, HORSE] and _selection.selected == [rider, reserve, fresh], "second tap still takes every rider")
	var regrouped := bows.duplicate()
	regrouped.append(rider)
	_selection.select_many(regrouped)
	await _frames(4)
	_expect(_chip(BOW).get_global_rect().position.x < _chip(HORSE).get_global_rect().position.x, "unrelated selection ranks afresh")
