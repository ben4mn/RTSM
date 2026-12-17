extends "res://tools/test_sacred_march.gd"
## Paid mixed army and replacement under controlled funds, range, time and
## positions. Real HUD contacts, ordinary orders and the player's own vision.

var _hint: Label
var _skip: Button


func _run() -> void:
	AudioManager.set_all_enabled(false)
	Input.emulate_mouse_from_touch = true
	SoloSave.set_process(false)
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390), Vector2i(932, 430)]:
		GameManager.selected_match_mode = SkirmishData.MatchMode.STANDARD
		await _set_up_match(phone)
		get_window().content_scale_size = phone
		_site = _map.sacred_site
		_site.set_process(false)
		_clock = _hud.get("_sacred_site_button")
		_march = _hud.get("_sacred_march")
		_hint = _hud.get("_progression_hint_label")
		_skip = _hud.get("_guidance_dismiss_button")
		await _journey_to_ring()
		await _tear_down_match()
	_finish("sacred_lesson")


func _journey_to_ring() -> void:
	GameManager.increase_population_cap(0, 8)
	for resource: String in ["food", "wood"]:
		ResourceManager.add_resource(0, resource, 1000)
	var archery: BuildingBase = _main._spawn_building(BuildingData.BuildingType.ARCHERY_RANGE, 0, _map.world_to_tile(_barracks_position()))
	archery.complete_instantly()
	_main._start_match_learning()
	_expect("Army" in _hint.text, "first Army lesson")
	var troop: Array[UnitBase] = []
	for index: int in 5:
		var building := archery if index % 2 else _barracks
		var role := UnitData.UnitType.ARCHER if index % 2 else UnitData.UnitType.INFANTRY
		_main._on_train_unit_requested(building, role)
		var queue := building.get_production_queue() as ProductionQueue
		_expect(queue.queue == [role], "paid recruit")
		queue.advance(queue.current_train_time)
		var fighter: UnitBase = _main._player_units[0].back()
		fighter.set_process(false)
		troop.append(fighter)
	# Production already gives newborn fighters an attack-move to their rally.
	# Check both an idle Warrior and the rest of the recruits still on that order.
	troop[0].command_stop()
	var orders: Array[int] = []
	for fighter: UnitBase in troop:
		orders.append(fighter.get_command_generation())
	_selection.deselect_all()
	_controller._refresh(true)
	_main._update_progression_hint()
	await _frames(5)
	var coach: RefCounted = _main._match_learning
	_expect(coach.paid_army == 5 and not _clock.is_visible_in_tree(), "five paid fighters and quiet early site")
	_check_hint("Tap Army, View Sacred, then March")
	_expect(_hud.get("_primary_action_focus") == "military_button", "highlight the Army icon")
	await _button(_overview.rail.get_node("ArmyButton"))
	_check_hint("Tap View Sacred, then March")
	_expect(_selection.selected.size() == 5 and "View Sacred" in _hud.get("_sacred_site_label").text and not _march.visible, "selection reveals the named locator")
	await _button(_clock)
	_check_hint("Tap March to enter the ring")
	_expect(_march.is_visible_in_tree() and not troop[0].attack_move, "View sends no troops")
	for index: int in troop.size():
		_expect(troop[index].get_command_generation() == orders[index], "Army and View preserve order %d" % index)
	_hud.set_ui_modal_state(_hud.UIModalState.PAUSE_MENU)
	await _frames(3)
	_expect(not _hint.is_visible_in_tree() and _hud.get("_match_learning_button").button_pressed, "Pause keeps Lessons on")
	_hud.set_ui_modal_state(_hud.UIModalState.NONE)
	await _frames(3)
	_check_hint("Tap View Sacred, then March")
	await _button(_clock)
	for index: int in troop.size():
		_expect(troop[index].get_command_generation() == orders[index], "second View preserves order %d" % index)
	await _button(_march)
	_check_hint("Heading to the ring")
	for fighter: UnitBase in troop:
		_expect(fighter.attack_move and fighter.move_target.distance_to(_site.global_position) <= _site.get_capture_radius_world(), "March orders every fighter into the ring")
	_expect(troop[0].attack_move and coach.objective_captures == 0 and coach.objective_contests == 0, "orders alone earn no objective credit")
	_expect(not _map.is_tile_visible_to_player(_map.world_to_tile(_site.global_position), 0), "viewing and sending preserve fog")
	for fighter: UnitBase in troop:
		fighter.command_stop()
	_selection.deselect_all()
	await _frames(3)
	_check_hint("Tap Army, View Sacred, then March")
	await _check_scaled_notch()
	await _check_town_attack(troop[0], troop[1])
	await _button(_skip)
	_main._update_progression_hint()
	_expect(not coach.active and not _hint.is_visible_in_tree(), "Skip survives refresh")


func _check_scaled_notch() -> void:
	_synthetic_notch = true
	get_window().content_scale_factor = 1.15
	await _frames(5)
	_main._update_progression_hint()
	await _frames(3)
	var last_tap := "March" if _march.get("slot_available") else "the ring"
	_check_hint("Tap Army, View Sacred, then " + last_tap)
	_site.configure_match_mode(SkirmishData.MatchMode.QUICK_CONTROL)
	_main._refresh_sacred_site_status()
	_main._update_progression_hint()
	await _frames(3)
	_expect("Army, Sacred Site" in _hint.text and "3:00" in _hint.text and "12:00" not in _hint.text and _hint.get_line_count() <= 2, "Control race locator and bank: " + _hint.text)
	_site.configure_match_mode(SkirmishData.MatchMode.STANDARD)
	_main._refresh_sacred_site_status()
	_synthetic_notch = false
	get_window().content_scale_factor = 1.0
	await _frames(5)


func _check_town_attack(warrior: UnitBase, archer: UnitBase) -> void:
	var town: BuildingBase = _main._player_buildings[1][0]
	_main._on_minimap_clicked(town.global_position)
	warrior.global_position = town.global_position + Vector2(0, -24)
	_main._update_fog_of_war()
	_main._update_fog_entity_visibility()
	await _frames(3)
	warrior.command_attack_building(town)
	_main._update_progression_hint()
	_expect(town.visible and warrior.attack_building_target == town and not _hint.is_visible_in_tree(), "visible close attack clears the card")
	archer.take_damage(10000)
	_main._update_progression_hint()
	_expect(_hint.is_visible_in_tree() and "Recruit" in _hint.text, "first loss still teaches recovery during a push")
	_main._on_train_unit_requested(_barracks, UnitData.UnitType.INFANTRY)
	var queue := _barracks.get_production_queue() as ProductionQueue
	_main._update_progression_hint()
	_expect("queued" in _hint.text and _main._match_learning.army_replacements == 0, "queued replacement is pending")
	queue.advance(queue.current_train_time)
	_main._update_progression_hint()
	_expect(_main._match_learning.army_replacements == 1 and not _hint.is_visible_in_tree(), "paid replacement restores quiet attack")
	warrior.command_stop()
	_main._update_progression_hint()
	await _frames(3)
	_check_hint("Tap Army, View Sacred, then March")


func _check_hint(cue: String) -> void:
	_expect(_hint.is_visible_in_tree() and cue in _hint.text and "12:00" in _hint.text, cue + " got " + _hint.text)
	_expect(_hint.get_line_count() <= 2 and _skip.is_visible_in_tree() and _skip.size.y >= 48.0, "two lines with Skip: " + _hint.text)
