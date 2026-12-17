extends "res://tools/test_sacred_focus.gd"
## Reuse the paid Warrior and Archer, controlled Site census, and touch helpers.
## Orders use the real planner. No movement is advanced to simulate an escape.


func _run() -> void:
	GameManager.audio_enabled = false
	AudioManager.apply_preferences()
	Input.emulate_mouse_from_touch = true
	SoloSave.set_process(false)
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		GameManager.selected_match_mode = SkirmishData.MatchMode.STANDARD
		await _set_up_match(phone)
		get_window().content_scale_size = phone
		GameManager.set_process(false)
		_site = _map.sacred_site
		_site.set_process(false)
		_hint = _hud.get("_progression_hint_label")
		_chip = _hud.get("_sacred_site_label")
		_clock = _hud.get("_sacred_site_button")
		_lane = _hud.get("_notification_container")
		_completed.clear()
		_prepare_fighters()
		await _check_income()
		await _check_fall_back()
		_check_new_injury()
		_expect(_completed == ["income", "order", "injury"], "all lesson checks ran")
		GameManager.set_process(true)
		await _tear_down_match()
	_finish("lessons_recall")


func _check_income() -> void:
	GameManager.game_time = 282.0 - _site.capture_time - 0.25
	_step()
	_step(_site.capture_time)
	await _frames(3)
	_expect("gold now" in _hint.text and _hint.is_visible_in_tree() and _lane.current_text().is_empty(), "early success without a third gold message")
	_expect("You earn gold" in _chip.text and "Scoring in 7:18" in _clock.accessibility_name, "spoken income clock")
	_step(10.0)
	_expect(not _hint.is_visible_in_tree() and _chip.is_visible_in_tree(), "only the clock persists")
	_rival.global_position = _site.global_position
	_step()
	_expect("Drive enemies out" in _hint.text, "contest remains actionable")
	_main._toggle_match_learning()
	_rival.global_position += Vector2(500, 0)
	_step()
	_step()
	_expect(_lane.current_text() == "Sacred claimed. Earn gold while the clock is closed.", "ordinary solo notice is unchanged")
	_rival.global_position = _site.global_position
	_step()
	_main._start_match_learning()
	GameManager.game_time = 669.5
	_rival.global_position += Vector2(500, 0)
	_step()
	_step()
	_expect(_main._match_learning.objective_captures == 3 and _lane.current_text().is_empty() and "captured" in _hint.text, "reclaim still counts without a third message")
	_completed.append("income")


func _check_fall_back() -> void:
	var home: BuildingBase = _main._fall_back_home()
	var home_id := home.get_instance_id()
	_warrior.global_position = _site.global_position
	_selection.select_single(_warrior)
	_controller._refresh(true)
	_warrior.take_damage(_warrior.max_hp * 0.5)
	_main._update_progression_hint()
	_expect("Fall back to town" in _hint.text, "first injury teaches the control in each fresh match")
	# Resolve the actual unoccupied home slot with a plain Move, then stage
	# the fighter there. A second order to that same slot has no travel.
	_main._arm_move_command()
	_main._on_move_command(_main._resolve_production_egress(home).tile)
	_warrior.global_position = _warrior.move_target
	_warrior.command_stop()
	_expect(_main._dispatch_fall_back(home_id) == 1 and _warrior.global_position == _warrior.move_target, "already home")
	_warrior.command_stop()
	_warrior.global_position = _site.global_position
	_expect(_main._dispatch_fall_back(0) == 0, "stale town refused")
	_main._update_progression_hint()
	_expect("Retreat" in _hint.text, "ordinary Move, settled order and rejection leave the lesson available")
	var back: Button = _hud.get("_unit_fall_back_button")
	await _button(_hud.get("_unit_more_button"))
	var point := back.get_global_rect().get_center()
	await _contact(point, true)
	await _contact(point, false, true)
	_main._update_progression_hint()
	_expect("Retreat" in _hint.text and not _warrior._force_move_active, "cancel does not teach the control")
	await _button(back)
	_expect(_warrior._force_move_active and "Sent 1" in back.text and back.disabled, "accepted Fall back touch")
	_expect(_main._match_learning.lesson == "objective" and _main._match_learning.retreats_completed == 0, "control learned before arrival, no escape credit")
	_completed.append("order")


func _check_new_injury() -> void:
	_warrior.command_stop()
	_main._toggle_match_learning()
	_main._start_match_learning()
	GameManager.game_time = _site.victory_wake_time
	_guard.take_damage(_guard.max_hp * 0.5)
	_step(1.0)
	_expect("Keep a fighter" in _hint.text and "Keep a fighter" in _chip.text, "a different injury leaves guard guidance visible after restarting Lessons")
	_step(10.0)
	_guard.take_damage(1.0)
	_step()
	_expect(not _hint.is_visible_in_tree() and "Keep a fighter" in _chip.text, "later injuries leave the clock clear")
	_rival.global_position = _site.global_position
	_step()
	_expect("draining" in _hint.text, "urgent contested guidance still interrupts")
	_warrior.take_damage(10000)
	_main._update_progression_hint()
	var summary: Dictionary = _main._match_learning.get_summary()
	_expect("Recover" in _hint.text and summary.army_losses == 1 and summary.retreats_completed == 0, "loss still teaches recovery and earns no retreat credit")
	_completed.append("injury")
