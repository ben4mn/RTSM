extends "res://tools/test_attack_drag.gd"
## Hold the last local patch in view while a selected army fights elsewhere.
## Stage supply and time in a frozen Main, then route real viewport contacts.

const FARM := BuildingData.BuildingType.FARM
var _finished_profiles: Array[String] = []
var _foragers: Array[Villager] = []
var _berry: ResourceNode
var _gold: Node2D
var _town: BuildingBase


func _run() -> void:
	GameManager.audio_enabled = false
	AudioManager.apply_preferences()
	SoloSave.set_process(false)
	Input.emulate_mouse_from_touch = true
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		for scale: float in [1.0, 1.15]:
			_synthetic_notch = false
			await _set_up_match(phone)
			get_window().content_scale_size = phone
			_synthetic_notch = scale > 1.0
			GameManager.ui_scale = scale
			get_window().content_scale_factor = GameManager.display_scale_for_screen(Vector2(phone), Vector2(phone), scale)
			_profile += "-large" if _synthetic_notch else "-plain"
			if phone.x == 844:
				GameManager.players[0].civilization = CivilizationData.Civilization.VERDANT_LEAGUE
			GameManager.increase_population_cap(0, 30)
			TouchEconomy.of(_main).set_process(false)
			_main.get_node("GarrisonDirector").set_process(false)
			_map.set("_touch_input_detected", true)
			_selection.attack_move_command.connect(func(_tile: Vector2i) -> void: _orders += 1)
			_town = _main.get("_player_town_center")
			var army := await _stage(4)
			await _forage_journey(army)
			await _tear_down_match()
	_expect(_finished_profiles.size() == 4, "all phone profiles completed")
	_finish("home_forage")


func _stage_drought() -> void:
	_foragers.clear()
	_berry = null
	_gold = _map.get_nearest_resource_node("gold", _town.global_position, 0)
	for node: ResourceNode in _map.resource_nodes.values():
		if not is_instance_valid(node) or node.resource_type != "food" or not _map.is_resource_target_visible_to_player(node, 0):
			continue
		node.remaining = 1
		if _berry == null or node.global_position.distance_to(_town.global_position) < _berry.global_position.distance_to(_town.global_position):
			_berry = node
	for animal: WildlifeNode in _map.get_wildlife_nodes():
		if _map.is_resource_target_visible_to_player(animal, 0):
			animal.remaining = 1
	_expect(_berry != null and _gold != null, "visible home patch and mine")
	var workers: Array[Villager] = _controller.call("_own_workers")
	while workers.size() < 7:
		var worker: Villager = _main._spawn_unit(UnitData.UnitType.VILLAGER, 0, workers[0].global_position)
		worker.set_process(false)
		workers.append(worker)
	for index: int in workers.size():
		var worker := workers[index]
		worker.command_stop()
		_expect(worker.command_gather(_berry if index < 5 else _gold), "staged assignment %d" % index)
		if index < 5:
			_foragers.append(worker)
	_expect(_foragers.back().enqueue_order({"kind": "move", "position": _town.global_position}), "queue a player order after foraging")
	_berry.remaining = 380
	GameManager.game_time = 240.0
	_controller.call("_refresh")


func _check_slot(chip: Button, slot: Rect2, label: String) -> void:
	_expect(chip.is_visible_in_tree() and not chip.disabled and chip.get_global_rect() == slot, "steady tap target " + label)
	_expect(_hud.get_world_safe_rect().encloses(slot) and slot.size.y >= 48.0, "touch target on screen " + label)
	_expect(_overview.get_visible_bounds().has(slot), "known camera obstruction " + label)
	for other: Rect2 in _hud.get_world_occlusion_rects():
		_expect(other == slot or not slot.intersects(other), "clear of %s at %s / %s" % [label, slot, other])


func _check_refund(label: String) -> void:
	var undo: Button = _hud.get("_worker_undo_button")
	var bounds := undo.get_global_rect()
	_expect(undo.is_visible_in_tree() and _hud.get_world_safe_rect().encloses(bounds) and bounds.size.y >= 48.0, label + " reachable")
	for other: Rect2 in _hud.get_world_occlusion_rects():
		_expect(other == bounds or not bounds.intersects(other), "%s clear at %s / %s" % [label, bounds, other])


func _forage_journey(army: Array[Node2D]) -> void:
	ResourceManager.add_resource(0, "wood", 400)
	_stage_drought()
	var chip := _overview._home_farm
	var price: int = BuildingData.get_building_cost(FARM, 0).wood
	_expect(not chip.visible, "full patch stays quiet")
	_berry.remaining = 125
	_controller.call("_refresh")
	_expect(not chip.visible, "no flicker on first low sample")
	# Six game-time samples, with 15 food consumed between polls. The cue
	# stays actionable over 25 game seconds even with several workers.
	for sample: int in range(1, 7):
		GameManager.game_time = 240.0 + 5.0 * sample
		_berry.remaining -= 15
		_controller.call("_refresh")
		_expect(chip.is_visible_in_tree() and not chip.disabled, "forage warning sample %d" % sample)
	_expect("Forage low" in chip.text and "Home Farm %dW" % price in chip.text, "clear offer at the local price")
	if not chip.is_visible_in_tree():
		return
	_hud.open_build_menu()
	var menu: Control = _main.get("_build_menu")
	menu._on_category_pressed("Defence")
	await _frames(4)
	_expect(menu.visible and not chip.is_visible_in_tree(), "Defence gets its full row")
	_hud.close_build_menu()
	_selection.select_many(army)
	await _frames(5)
	var slot := chip.get_global_rect()
	var point := slot.get_center()
	var camera: Vector2 = _map.camera.position
	var bank := ResourceManager.get_all_resources(0)
	var feedback: Control = _main.get("_battlefield_feedback")
	feedback.report_attack("Archer", _map.tile_to_world(Vector2i(44, 44)))
	_hud.set_progression_hint("Sacred · Tap Army, View Sacred, then March. Hold from 12:00.")
	_hud.show_action_undo("House", 60.0, func() -> void: pass)
	await _frames(5)
	_controller.call("_refresh")
	_check_slot(chip, slot, "tutorial, alert and Undo")
	_check_refund("House Undo below tutorial")
	await _capture("forage-tutorial")
	_hud.set_progression_hint("")
	_hud.show_notification("2 room left · tap: House", KingdomTheme.AMBER, 8.0, func() -> void: pass)
	await _frames(4)
	_controller.call("_refresh")
	_check_slot(chip, slot, "House")
	_check_refund("House Undo beside housing reminder")
	# Slow renderers may finish the two pulses before this frame. Sample the
	# full-size first pulse too, with the pivot of a newly revealed card.
	var card: Button = feedback._buttons[0]
	var pivot := card.pivot_offset
	var original_scale := card.scale
	card.pivot_offset = Vector2.ZERO
	card.scale = Vector2(1.08, 1.08)
	_check_refund("House Undo during peak battle pulse")
	card.scale = original_scale
	card.pivot_offset = pivot
	await _capture("forage-house")
	await _button(_hud.get("_unit_more_button"))
	_expect(not chip.is_visible_in_tree(), "More owns the field")
	_hud.close_secondary_surface()
	await _button(_hud.get("_unit_recruit_button"))
	_expect(not chip.is_visible_in_tree(), "Recruit owns the field")
	_hud.close_secondary_surface()
	await _frames(4)
	_check_slot(chip, slot, "closed trays")
	await _contact(point, true)
	await _contact(point, false, true)
	await _contact(point, true)
	await _contact(point + Vector2(0, -60), false)
	_expect(ResourceManager.get_all_resources(0) == bank, "cancel and release off target never pay")
	await _contact(point, true)
	_town.bell_active = true
	await _contact(point, false)
	_expect(ResourceManager.get_all_resources(0) == bank and not _main._placement_active, "bell on release denies purchase and manual fallback")
	_town.bell_active = false
	_controller.call("_refresh")
	await _contact(point, true)
	_berry.remaining = 500
	await _contact(point, false)
	_expect(ResourceManager.get_all_resources(0) == bank, "restocked sightline blocks stale offer")
	_berry.remaining = 120
	_controller.call("_refresh")
	GameManager.game_time += 5.0
	_controller.call("_refresh")
	_check_slot(chip, slot, "next drought")
	_hud.dismiss_notification("2 room left · tap: House")
	_hud.set_progression_hint("Sacred · Stay in the ring. Hold time starts at 12:00.")
	await _frames(4)
	_check_slot(chip, slot, "tutorial restored")
	for count: int in range(1, 5):
		_tap_now(point)
		_expect(_main._count_player_buildings_of_type(0, FARM) == count, "one foundation per tap %d" % count)
		_expect(ResourceManager.get_resource(0, "wood") == bank.wood - price * count, "one displayed price per tap %d" % count)
		if count < 4:
			_check_slot(chip, slot, "burst %d" % count)
	_expect(chip.visible and chip.disabled and chip.get_global_rect() == slot, "final receipt absorbs extra tap")
	_tap_now(point)
	_expect(_main._count_player_buildings_of_type(0, FARM) == 4 and _orders == 0, "no stray buy or command after last worker")
	for worker: Villager in _controller.call("_own_workers"):
		if worker == _foragers.back():
			_expect(not worker.queued_orders.is_empty() and worker.gather_target == _berry, "queued job protected")
		elif worker in _foragers:
			_expect(worker.has_active_build_order(), "local forager builds")
		else:
			_expect(worker.has_active_gather_order() and worker.gather_target == _gold, "miners stay put")
	_expect(_selection.selected == army and camera.is_equal_approx(_map.camera.position), "selection and camera unchanged")
	_expect(_hud.has_action_undo(), "latest placement has Undo")
	await _frames(2)
	_check_refund("Farm Undo during tutorial")
	await _capture("forage-burst")
	await _button(_hud.get("_worker_undo_button"))
	_expect(_main._count_player_buildings_of_type(0, FARM) == 3 and ResourceManager.get_resource(0, "wood") == bank.wood - price * 3, "Undo refunds only the last Farm")
	_finished_profiles.append(_profile)
