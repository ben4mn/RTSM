extends "res://tools/test_ux_redesign_journey.gd"
## Reuse the ordinary GUI journey's real ScreenTouch and geometry helpers.
## The opening is paid from the starting bank. Only the separate Castle Age
## example is funded. No worker positions or build progress are injected.

const SEND := FoundationRescue.ACTION
var _workers: Array[Villager] = []
var _requests := 0


func _run() -> void:
	AudioManager.set_all_enabled(false)
	GameManager.hold_shortcuts_enabled = true
	Input.emulate_mouse_from_touch = true
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		await _start_match(phone)
		await _opening()
		await _workshop()
		_expect(_orders == 0, "no orders through the HUD into the world")
		_main.free()
		_hud = null
		GameManager.set_state(GameManager.GameState.MENU)
		await _frames(2)
	for failure: String in _failures:
		push_error("[FAIL] foundation_rescue_ui: " + failure)
	if _failures.is_empty():
		print("[PASS] foundation_rescue_ui: paid Farm, House and Workshop, visible touch states and worker Undo at 667 and 844")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _start_match(phone: Vector2i) -> void:
	_profile = str(phone)
	get_window().size = phone
	get_window().content_scale_size = Vector2i(844, 390)
	GameManager.ui_scale = 1.0
	get_window().content_scale_factor = GameManager.display_scale_for_screen(Vector2(phone), Vector2(get_window().content_scale_size), 1.0)
	GameManager.selected_civilization = CivilizationData.Civilization.CROWNLANDS
	GameManager.selected_map_seed = 1612
	GameManager.guided_opening_enabled = false
	await _frames(3)
	_main = load("res://scenes/main/main.tscn").instantiate()
	add_child(_main)
	for frame: int in 900:
		if _main._building_placement != null and GameManager.current_state == GameManager.GameState.PLAYING:
			break
		await get_tree().process_frame
	_map = _main.game_map
	_hud = _main.hud
	_selection = _map.selection_mgr
	_main.set_process(false)
	_main.ai_controller.process_mode = Node.PROCESS_MODE_DISABLED
	_main.get_node("StrategyController").set_process(false)
	for unit: Node in get_tree().get_nodes_in_group("units"):
		unit.set_process(false)
	await _frames(5)
	_main._update_fog_of_war()
	_workers.assign(_main._player_units[0].filter(func(u: UnitBase) -> bool: return u is Villager))
	_requests = 0
	_hud.building_action_requested.connect(func(_b: Node2D, action: String) -> void:
		if FoundationRescue.is_action(action): _requests += 1)
	_selection.move_command.connect(func(_tile: Vector2i) -> void: _orders += 1)
	_selection.build_command.connect(func(_target: Node2D) -> void: _orders += 1)
	_selection.gather_command.connect(func(_target: Node2D) -> void: _orders += 1)


func _place(kind: int) -> BuildingBase:
	var home: Vector2i = _map.map_generator.spawn_positions[0]
	for radius: int in range(4, 11):
		for y: int in range(-radius, radius + 1):
			for x: int in range(-radius, radius + 1):
				if maxi(absi(x), absi(y)) != radius: continue
				var point: Vector2 = _map.tile_to_world(home + Vector2i(x, y))
				if not _main._building_placement.revalidate_confirmation(kind, point, 0): continue
				var bank := ResourceManager.get_all_resources(0).duplicate()
				var cost := BuildingData.get_building_cost(kind, 0)
				_main._on_placement_confirmed(kind, point)
				for key: String in cost:
					_expect(ResourceManager.get_resource(0, key) == bank[key] - cost[key], "paid " + BuildingData.get_building_name(kind))
				return _main._player_buildings[0].back()
	_expect(false, "no legal site for " + BuildingData.get_building_name(kind))
	return null


func _opening() -> void:
	var first := _workers[0]
	_selection.select_single(first)
	var farm := _place(BuildingData.BuildingType.FARM)
	if farm == null: return
	_expect(first.has_active_build_order() and first.build_target == farm and _selection.selected == [first], "first foundation assigned to selected worker")
	var house := _place(BuildingData.BuildingType.HOUSE)
	if house == null: return
	_expect(first.build_target == house and FoundationRescue.needs_builder(farm), "second explicit placement interrupts first")
	var bank := ResourceManager.get_all_resources(0).duplicate()
	var previous := {}
	for worker: Villager in _workers:
		previous[worker] = worker.gather_target
	_selection.select_single(farm)
	await _frames(6)
	var button := _tile("Gatherer", false)
	if button == null: return
	var camera: Vector2 = _map.camera.position
	var point := button.get_global_rect().get_center()
	await _contact(point, true)
	await _contact(point, false, true)
	await _contact(point, true)
	await _contact(point + Vector2(0, -72), false)
	await _contact(point, true)
	await get_tree().create_timer(0.55).timeout
	var hold: HUDHoldControl = button.get_meta("hud_hold_control")
	_expect(hold.has_node("HoldInfo") and "already paid" in hold.get_info().body, "hold explains selection and cost")
	await _contact(point, false)
	await _contact(point, true)
	_expect(_requests == 0 and FoundationRescue.needs_builder(farm), "canceled, outside, hold and press send nobody")
	_hud._notification_container.clear()
	await _contact(point, false)
	var sent := _assigned(farm)
	_expect(_requests == 1 and sent.size() == 1 and first.build_target == house, "release sends exactly one and leaves House staffed")
	if sent.size() != 1: return
	var helper := sent[0]
	_expect(_selection.selected == [farm] and _map.camera.position == camera, "selection and camera retained")
	_expect(_hud._notification_container.current_text() == "Builder sent" and _find_tile() == null, "receipt visible, staffed action gone")
	_expect(_hud.selection_details.text == "Building 0%" and farm.build_progress == 0, "no instant progress")
	_expect(ResourceManager.get_all_resources(0) == bank and _main._worker_order_undo.status(0).count == 1, "no further spend, one worker Undo")
	await _button(_hud._worker_undo_button)
	_expect(helper.has_active_gather_order() and helper.gather_target == previous[helper] and _assigned(farm).is_empty(), "Undo returns to the original opening job")
	_expect(_selection.selected == [farm] and ResourceManager.get_all_resources(0) == bank, "Undo keeps foundation, camera selection and bank")
	_workers[1].command_stop()
	_main._on_selection_changed(_selection.selected)
	await _frames(4)
	var idle_button := _tile("Idle worker", false)
	if idle_button == null: return
	var idle_point := idle_button.get_global_rect().get_center()
	await _contact(idle_point, true)
	_workers[1].command_move(_main._player_town_center.global_position)
	_main._on_selection_changed(_selection.selected)
	await _frames(3)
	await _contact(idle_point, false)
	_expect(_assigned(farm).is_empty() and _requests == 1, "Idle press cannot take a Gatherer after refresh")
	_tile("Gatherer", false)
	_workers[1].command_stop()
	_main._on_selection_changed(_selection.selected)
	await _frames(3)
	await _contact(idle_point, true)
	_workers[1].command_move(_main._player_town_center.global_position)
	await _contact(idle_point, false)
	_expect(_assigned(farm).is_empty(), "Idle press cannot take a Gatherer before the next refresh")
	_workers[1].command_stop()
	_main._on_selection_changed(_selection.selected)
	await _frames(3)
	var prior_requests := _requests
	await _button(_tile("Idle worker", false))
	_expect(_workers[1].build_target == farm and _requests == prior_requests + 1, "idle before gatherers")
	# Drive the production worker's normal travel and work clock at 20 Hz.
	var elapsed := 0.0
	var started := -1.0
	while elapsed < 80.0 and farm.state == BuildingBase.State.CONSTRUCTING:
		_workers[1]._process(0.05)
		elapsed += 0.05
		if started < 0 and farm.build_progress > 0: started = elapsed
	_expect(farm.state == BuildingBase.State.ACTIVE and _workers[1].gather_target == farm, "real completion assigns the farmer")
	_expect(started > 0 and absf(elapsed - started - farm.build_time / UnitData.VILLAGER_BUILD_SPEED) < 0.25, "ordinary construction timing")
	_expect(ResourceManager.get_all_resources(0) == bank and first.build_target == house, "Farm finishes on the original debit with House still staffed")


func _workshop() -> void:
	GameManager.players[0].age = 3
	ResourceManager.initialize_player(0, {"food": 200, "wood": 200, "gold": 150})
	_selection.select_single(_workers[0])
	var site := _place(BuildingData.BuildingType.SIEGE_WORKSHOP)
	if site == null: return
	var bank := ResourceManager.get_all_resources(0).duplicate()
	_expect(_workers[0].build_target == site, "paid Workshop assigned")
	for worker: Villager in _workers:
		worker.command_move(_main._player_town_center.global_position)
	_selection.select_single(site)
	await _frames(5)
	var button := _tile("No worker", true)
	if button == null: return
	var count := _requests
	var target := button.get_global_rect()
	await _tap(target.get_center())
	_expect(_requests == count and _assigned(site).is_empty(), "disabled tile sends no order")
	await _contact(target.get_center(), true)
	_workers[2].command_stop()
	_main._on_selection_changed(_selection.selected)
	await _frames(4)
	await _contact(target.get_center(), false)
	_expect(_requests == count and _assigned(site).is_empty(), "press while disabled cannot dispatch when a worker frees up")
	var ready := _tile("Idle worker", false)
	if ready == null: return
	_expect(ready.get_global_rect() == target, "changing availability keeps its target")
	await _contact(target.get_center(), true)
	_selection.select_single(_main._player_town_center)
	_selection.select_single(site)
	await _frames(3)
	await _contact(target.get_center(), false)
	_expect(_requests == count and _assigned(site).is_empty(), "selection replacement cancels the press")
	await _contact(target.get_center(), true)
	_workers[3].command_build(site)
	await _contact(target.get_center(), false)
	_expect(_assigned(site) == [_workers[3]], "manual order during contact wins")
	_workers[3].command_move(_main._player_town_center.global_position)
	_main._on_selection_changed(_selection.selected)
	await _frames(4)
	await _button(_tile("Idle worker", false))
	_expect(_assigned(site) == [_workers[2]] and ResourceManager.get_all_resources(0) == bank, "Workshop receives one idle worker at zero wood and gold")


func _assigned(site: BuildingBase) -> Array[Villager]:
	return _workers.filter(func(worker: Villager) -> bool: return worker.build_target == site and worker.has_active_build_order())


func _find_tile() -> Button:
	for action: String in [SEND, FoundationRescue.GATHER_ACTION]:
		var button := _hud.command_scroll.find_child(_hud._context_action_button_name(action), true, false) as Button
		if button != null: return button
	return null


func _tile(status: String, disabled: bool) -> Button:
	var button := _find_tile()
	_expect(button != null and button.is_visible_in_tree(), "missing visible Send builder")
	if button == null: return null
	_expect(button.disabled == disabled and _hud.selection_details.text == "Needs builder", "live availability and status")
	var rect := button.get_global_rect()
	var transform := get_viewport().get_final_transform()
	print("BUILDER_TARGET ", _profile, " ", status, " ", transform * rect)
	_expect(rect.size.x >= 48 and rect.size.y >= 48 and _hud.command_scroll.get_global_rect().encloses(rect) and _hud.get_world_safe_rect().encloses(rect), "complete target inside safe shelf")
	for label: Label in [button.get_node("TileName"), button.get_node("TileStatus"), _hud._selection_info_button.get_node("CommandIconBadge")]:
		var text_width := label.get_theme_font("font").get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size")).x
		_expect(label.is_visible_in_tree() and text_width <= label.size.x and label.get_parent().get_global_rect().encloses(label.get_global_rect()), "visible, unclipped " + label.text)
	_expect(button.get_node("TileName").text == "Send builder" and button.get_node("TileStatus").text == status, "explicit action and reason")
	for other: Button in _hud.command_scroll.find_children("*", "Button", true, false):
		if other != button and other.is_visible_in_tree():
			_expect(not other.get_global_rect().intersects(rect), "distinct from " + other.name)
	return button


func _contact(point: Vector2, pressed: bool, canceled: bool = false) -> void:
	if pressed: _contact_id += 1
	var touch := InputEventScreenTouch.new()
	touch.index = _contact_id
	touch.position = get_viewport().get_final_transform() * point
	touch.pressed = pressed
	touch.canceled = canceled
	Input.parse_input_event(touch)
	await _frames(3)
