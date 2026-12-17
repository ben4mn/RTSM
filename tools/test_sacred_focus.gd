extends "res://tools/test_sacred_march.gd"
## Real lesson, Site, notices and Skip. Stage production, time and troop
## positions to replay a guarded finish and a simultaneous Town Center push.

var _hint: Label
var _chip: Label
var _lane: ToastLane
var _guard: UnitBase
var _warrior: UnitBase
var _rival: UnitBase
var _completed: Array[String] = []


func _run() -> void:
	AudioManager.set_all_enabled(false)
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
		_lane = _hud.get("_notification_container")
		# An error can abort an awaited helper and still resume this runner.
		_completed.clear()
		_prepare_fighters()
		await _check_hold()
		await _check_siege()
		_expect(_completed == ["hold", "siege"], "both checks must run to completion, got %s" % str(_completed))
		GameManager.set_process(true)
		await _tear_down_match()
	_finish("sacred_focus")


func _prepare_fighters() -> void:
	GameManager.increase_population_cap(0, 4)
	for resource: String in ["food", "wood"]:
		ResourceManager.add_resource(0, resource, 500)
	var range_building: BuildingBase = _main._spawn_building(BuildingData.BuildingType.ARCHERY_RANGE, 0, _map.world_to_tile(_barracks_position()))
	range_building.complete_instantly()
	_warrior = _train_fighter(_barracks, UnitData.UnitType.INFANTRY)
	_guard = _train_fighter(range_building, UnitData.UnitType.ARCHER)
	# Only the Site advances in this fixture. Keep production busy so the
	# jump in match time cannot put an idle-town offer ahead of the warning.
	var home: BuildingBase = _main._player_buildings[0][0]
	var workers := home.get_production_queue() as ProductionQueue
	var food := ResourceManager.get_resource(0, "food")
	_main._on_train_unit_requested(home, UnitData.UnitType.VILLAGER)
	_expect(workers.queue == [UnitData.UnitType.VILLAGER] and workers.is_training, "Town Center is training a Villager")
	_expect(food - ResourceManager.get_resource(0, "food") == int(UnitData.get_unit_cost(UnitData.UnitType.VILLAGER, 0).food), "Villager paid for")
	_guard.global_position = _site.global_position
	_rival = _main._spawn_unit(UnitData.UnitType.INFANTRY, 1, _site.global_position + Vector2(500, 0))
	_rival.set_process(false)
	_selection.deselect_all()
	_controller._refresh(true)
	_main._on_minimap_clicked(_site.global_position)
	_main._update_fog_of_war()
	_main._update_fog_entity_visibility()
	_main._start_match_learning()
	_lane.clear()


func _train_fighter(building: BuildingBase, role: int) -> UnitBase:
	_main._on_train_unit_requested(building, role)
	var queue := building.get_production_queue() as ProductionQueue
	_expect(queue.queue == [role], "paid fighter queued")
	queue.advance(queue.current_train_time)
	var troop: UnitBase = _main._player_units[0].back()
	troop.set_process(false)
	troop.command_stop()
	return troop


func _check_hold() -> void:
	GameManager.game_time = _site.victory_wake_time
	_step()
	_step(_site.capture_time)
	_step(1.0)
	await _frames(3)
	_expect("Keep a fighter" in _hint.text and _hud.get("_guidance_dismiss_button").is_visible_in_tree(), "initial guard lesson with Skip")
	_expect(_lane.current_text().is_empty(), "claim does not add a third instruction")
	_step(8.0)
	_expect(_hint.is_visible_in_tree(), "lesson stays up while learning the rule")
	_step(1.0)
	_expect(not _hint.is_visible_in_tree() and _chip.is_visible_in_tree() and "Keep a fighter" in _chip.text, "chip stands alone after ten seconds")
	# The pause overlay creates the Lessons button on first open.
	_hud.set_pause_display(true)
	await _frames(3)
	var lessons: Button = _hud.get("_match_learning_button")
	_expect(_main._match_learning.active and is_instance_valid(lessons) and lessons.is_visible_in_tree() and lessons.button_pressed, "quiet hold keeps Lessons on in Pause")
	_hud.set_pause_display(false)
	await _frames(3)
	_expect(_chip.is_visible_in_tree() and not _hint.is_visible_in_tree(), "resume keeps the quiet clock visible")
	_step(_site.victory_hold_time - 71.0)
	_expect(not _main._sacred_site_victory_notified and _lane.current_text().is_empty() and "1:01" in _chip.text, "no early minute warning")
	_step(1.0)
	_expect(_main._sacred_site_victory_notified and "1:00" in _chip.text, "minute event coincides with the clock")
	_expect(_hint.text.is_empty() and not _hint.is_visible_in_tree(), "no lesson at the boundary: " + _hint.text)
	var at_tick := _lane.current_text()
	_expect(_lane.visible_count() == 1 and at_tick == "Sacred victory · Final minute", "minute notice appears on the scoring tick, got " + at_tick)
	# _capture yields for HUD layout and the deferred lesson refresh even
	# without a display. Check the same frame the player sees.
	await _capture("sacred-minute")
	var notice := _lane.current_text()
	print("SACRED_MINUTE ", _profile, " at_tick=", at_tick, " rendered=", notice)
	_expect(_lane.visible_count() == 1 and _lane.is_visible_in_tree() and notice == "Sacred victory · Final minute", "single concise final minute event, got " + notice)
	_expect(_hint.text.is_empty() and not _hint.is_visible_in_tree(), "no lesson over the minute notice: " + _hint.text)
	_rival.global_position = _site.global_position
	_step()
	_expect("drain" in _hint.text and _lane.current_text().is_empty(), "contest interrupts the warning")
	_step(1.0)
	_rival.global_position += Vector2(500, 0)
	for frame: int in 3:
		_step()
		_expect(_hint.text.is_empty() and _lane.current_text().is_empty(), "no flash or repeat through reclaim frame %d" % frame)
	_expect(_site.clock_ticking and "You win in" in _chip.text and _main._match_learning.objective_captures == 2, "reclaim still scores and counts")
	_guard.global_position += Vector2(500, 0)
	_step()
	_expect("draining" in _hint.text and "Send a fighter" in _hint.text, "lost guard restores actionable lesson")
	_guard.global_position = _site.global_position
	_step()
	_expect(_hint.text.is_empty() and _lane.current_text().is_empty(), "guard return restores quiet hold")
	await _capture("sacred-reclaim")
	_completed.append("hold")


func _check_siege() -> void:
	var town: BuildingBase = _main._player_buildings[1][0]
	_main._on_minimap_clicked(town.global_position)
	_warrior.global_position = town.global_position + Vector2(0, -24)
	_main._update_fog_of_war()
	_main._update_fog_entity_visibility()
	await _frames(3)
	_warrior.take_damage(30)
	_main._update_progression_hint()
	_expect("Retreat" in _hint.text, "actual injury still teaches retreat outside a siege")
	_warrior.command_attack_building(town)
	_main._update_progression_hint()
	_expect(town.visible and _warrior.attack_building_target == town and not _hint.is_visible_in_tree(), "active siege clears the health bar")
	await _capture("sacred-siege")
	_warrior.command_stop()
	_main._update_progression_hint()
	_expect("Retreat" in _hint.text and _main._match_learning.retreats_completed == 0, "stopping restores the lesson without granting credit")
	await _button(_hud.get("_guidance_dismiss_button"))
	_step()
	_expect(not _main._match_learning.active and not _hint.is_visible_in_tree(), "Skip remains effective after the hold")
	_completed.append("siege")


func _step(seconds: float = 0.25) -> void:
	GameManager.game_time += seconds
	_site._process(seconds)
	_main._update_progression_hint()
