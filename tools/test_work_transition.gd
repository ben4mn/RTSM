extends "res://tools/test_attack_drag.gd"
## A fixed camera and staged worker recovery in real Main. Dispatch both
## touch edges to the viewport with native mouse emulation, including a bell
## between press and release. The same fixture can run on the prior release.

var _completed: Array[String] = []


func _run() -> void:
	GameManager.audio_enabled = false
	AudioManager.apply_preferences()
	SoloSave.set_process(false)
	Input.emulate_mouse_from_touch = true
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		await _set_up_match(phone)
		_map.set("_touch_input_detected", true)
		_main.get_node("GarrisonDirector").set_process(false)
		TouchEconomy.of(_main).set_process(false)
		GameManager.increase_population_cap(0, 4)
		_selection.attack_move_command.connect(func(_tile: Vector2i) -> void: _orders += 1)
		var army := await _stage(4)
		await _work_journey(army)
		await _tear_down_match()
	_expect(_completed == ["667x375", "844x390"], "both profiles completed")
	for failure: String in _failures:
		push_error("[FAIL] work_transition: " + failure)
	if _failures.is_empty():
		print("[PASS] work_transition: both phones, bell at release, muted shelter count, repeat protection and restored terrain")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _stage_waiting(worker: Villager) -> void:
	if not worker.is_auto_recovering():
		worker._begin_recovery()
	worker._recovery_waiting = true
	worker.set_state(UnitBase.State.MOVING)


func _poll_workers() -> void:
	_controller.call("_refresh", true)
	TouchEconomy.of(_main)._refresh_back_to_work_offer(TouchEconomy.POLL_SECONDS)


func _work_journey(army: Array[Node2D]) -> void:
	var town: BuildingBase = _main.get("_player_town_center")
	var workers: Array[Villager] = []
	for unit: UnitBase in _main.get("_player_units")[0]:
		if unit is Villager and workers.size() < 2:
			workers.append(unit)
			_stage_waiting(unit)
	_expect(workers.size() == 2, "two displaced villagers")
	_poll_workers()
	await _frames(3)
	var chip := _overview.work_chip
	var slot := chip.get_global_rect()
	var point := slot.get_center()
	var camera: Vector2 = _map.camera.position
	_expect(chip.is_visible_in_tree() and not chip.disabled and chip.text == "Work 2", "two waiting jobs")
	_expect(not slot.intersects(_overview.idle_chip.get_global_rect()) and _hud.get_world_safe_rect().encloses(slot), "safe work slot")
	await _capture("work-ready")
	# No economy poll between the new threat and release.
	await _contact(point, true)
	_expect(chip.button_pressed, "gold chip owns the press")
	town.bell_active = true
	await _contact(point, false)
	_expect(workers.all(func(worker: Villager) -> bool: return worker.is_auto_recovering()), "bell at release blocks sending workers")
	# Reset the same input on an old build even if that release sent them.
	for worker: Villager in workers:
		_stage_waiting(worker)
	_poll_workers()
	await _frames(3)
	_expect(_overview.get_back_to_work_count() == 0 and chip.disabled and chip.is_visible_in_tree(), "no action during the bell")
	_expect(chip.get_global_rect() == slot and chip.text == "2 hiding" and _overview.get_visible_bounds().has(slot), "shelter status occupies the same slot")
	await _capture("work-shelter")
	_tap_now(point)
	await _frames(3)
	_expect(_orders == 0 and _selection.selected == army, "a stale Work tap leaves the army alone")
	print("WORK_SHELTER ", _profile, " pixel=", get_viewport().get_final_transform() * point, " world_orders=", _orders)
	_hud.set_placement_mode(true, "House")
	await _frames(3)
	_expect(not chip.is_visible_in_tree(), "placement hides the status")
	_hud.set_placement_mode(false)
	town.bell_active = false
	_poll_workers()
	await _frames(3)
	_expect(chip.is_visible_in_tree() and not chip.disabled and chip.get_global_rect() == slot, "quiet restores the gold chip")
	_tap_now(point)
	_expect(workers.all(func(worker: Villager) -> bool: return not worker.is_auto_recovering()), "one deliberate tap sends both")
	_poll_workers()
	_expect(chip.is_visible_in_tree() and chip.disabled and chip.get_global_rect() == slot and chip.text == "Work —", "real-time follow-up protection is visible")
	_tap_now(point)
	_expect(_orders == 0 and _selection.selected == army and camera.is_equal_approx(_map.camera.position), "immediate repeat does not order or pan")
	await _capture("work-ended")
	await get_tree().create_timer(1.0, true, false, true).timeout
	_expect(not chip.is_visible_in_tree() and not _overview.get_visible_bounds().has(slot), "temporary receipt clears")
	# Check that the exact same spot really was actionable terrain.
	var before := _orders
	_tap_now(point)
	await _frames(3)
	_expect(_orders == before + 1, "terrain returns to normal")
	print("WORK_RETURN ", _profile, " world_orders_before=", before, " after=", _orders)
	_orders -= 1
	_completed.append(_profile)
