extends "res://tools/test_foundation_rescue_ui.gd"
## Freeze simulation after spawn. Drive only the notice clock and real HUD input.
## The paid Range and subsequent Send builder use production commands.

const NOTICE := "Archery Range needs a builder · View"
var _economy: TouchEconomy
var _lane: ToastLane


func _run() -> void:
	AudioManager.set_all_enabled(false)
	Input.emulate_mouse_from_touch = true
	_profile = "667x375"
	get_window().size = Vector2i(667, 375)
	get_window().content_scale_size = Vector2i(844, 390)
	GameManager.ui_scale = 1.0
	get_window().content_scale_factor = GameManager.display_scale_for_screen(Vector2(get_window().size), Vector2(get_window().content_scale_size), 1.0)
	GameManager.selected_civilization = CivilizationData.Civilization.SUNSTRIDE_CLANS
	GameManager.selected_opponent_civilization = CivilizationData.Civilization.VERDANT_LEAGUE
	GameManager.selected_map_archetype = MapData.MapArchetype.WOODLAND_FLANKS
	GameManager.selected_difficulty = 2
	GameManager.selected_map_seed = 1613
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
	_economy = TouchEconomy.of(_main)
	_lane = _hud._notification_container
	_main.set_process(false)
	_main.ai_controller.process_mode = Node.PROCESS_MODE_DISABLED
	_main.get_node("StrategyController").set_process(false)
	_economy.set_process(false)
	GameManager.set_process(false)
	for unit: Node in get_tree().get_nodes_in_group("units"):
		unit.set_process(false)
	await _frames(5)
	_main._update_fog_of_war()
	_workers.assign(_main._player_units[0].filter(func(u: UnitBase) -> bool: return u is Villager))
	_selection.move_command.connect(func(_tile: Vector2i) -> void: _orders += 1)
	_selection.build_command.connect(func(_target: Node2D) -> void: _orders += 1)
	_selection.gather_command.connect(func(_target: Node2D) -> void: _orders += 1)
	await _exercise_notice()
	_expect(_orders == 0, "no world orders from notice or command shelf")
	_main.free()
	for failure: String in _failures:
		push_error("[FAIL] foundation_notice_ui: " + failure)
	if _failures.is_empty():
		print("[PASS] foundation_notice_ui: paid Range, one-shot View, busy lane, canceled/stale touch, explicit dispatch")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _poll_notice(seconds: float = 0.0) -> void:
	GameManager.game_time += seconds
	_economy._refresh_foundation_notice()


func _exercise_notice() -> void:
	GameManager.players[0].age = 2
	ResourceManager.initialize_player(0, {"food": 0, "wood": 120, "gold": 0})
	var worker := _workers[0]
	_selection.select_single(worker)
	var site := _place(BuildingData.BuildingType.ARCHERY_RANGE)
	if site == null: return
	var bank := ResourceManager.get_all_resources(0).duplicate()
	_lane.clear()
	_poll_notice()
	_poll_notice(10.0)
	_expect(_assigned(site) == [worker] and _lane.visible_count() == 0, "traveling builder counts")
	worker.command_stop()
	_selection.select_single(site)
	_poll_notice()
	_selection.select_single(worker)
	_poll_notice(7.9)
	_expect(_lane.visible_count() == 0, "grace period")
	_lane.push("Urgent", Color.WHITE, 10.0, Callable(), ToastLane.Priority.HIGH)
	_poll_notice(0.2)
	_expect(_lane.current_text() == "Urgent" and not _lane.is_hint_waiting(NOTICE), "no displacement or queued action")
	_lane.clear()
	_main._player_town_center.bell_active = true
	_poll_notice()
	_expect(_lane.visible_count() == 0, "bell")
	_main._player_town_center.bell_active = false
	_selection.set_unit_command_armed(true)
	_poll_notice()
	_expect(_lane.visible_count() == 0, "armed destination")
	_selection.set_unit_command_armed(false)
	_hud.set_ui_modal_state(_hud.UIModalState.BUILD_MENU)
	_poll_notice()
	_expect(_lane.visible_count() == 0, "modal")
	_hud.set_ui_modal_state(_hud.UIModalState.NONE)
	_poll_notice()
	await _frames(4)
	_expect(_lane.current_text() == NOTICE, "free lane shows the named foundation")
	if not _lane.is_showing(NOTICE): return
	var pill := _lane._live_pills()[0]
	var rect := pill.get_global_rect()
	_expect(rect.size.y == ToastLane.ACTION_HEIGHT and _hud.get_world_safe_rect().encloses(rect), "compact safe target")
	_expect(_hud.has_action_undo() and not rect.intersects(_hud._worker_undo_button.get_global_rect()), "placement Undo survives alongside View")
	var point := rect.get_center()
	await _contact(point, true)
	await _contact(point, false, true)
	await _contact(point, true)
	await _contact(point + Vector2.DOWN * 80.0, false)
	await _contact(point, true)
	_expect(_selection.selected == [worker] and _assigned(site).is_empty(), "cancel, slide out, press leave selection and orders alone")
	worker.command_build(site)
	await _contact(point, false)
	_expect(_selection.selected == [worker] and _assigned(site) == [worker], "new builder before release wins")
	_poll_notice()
	_expect(_lane.visible_count() == 0, "staffed site retires")
	worker.command_stop()
	_poll_notice()
	_poll_notice(8.1)
	await _frames(4)
	_expect(_lane.is_showing(NOTICE), "new abandonment has its own grace")
	if not _lane.is_showing(NOTICE): return
	_map.camera.position = _map.tile_to_world(Vector2i(44, 44))
	var before: Vector2 = _map.camera.position
	await _tap(_lane._live_pills()[0].get_global_rect().get_center())
	_expect(_selection.selected == [site] and _map.camera.position != before, "View selects and frames the Range")
	_expect(_assigned(site).is_empty() and ResourceManager.get_all_resources(0) == bank and _hud.has_action_undo(), "View preserves jobs, bank and Undo")
	_poll_notice()
	_selection.select_single(worker)
	_poll_notice(40.0)
	_expect(not _lane.is_showing(NOTICE), "no repeated notice after View")
	_selection.select_single(site)
	await _frames(4)
	await _button(_tile("Idle worker", false))
	_expect(_assigned(site) == [worker] and ResourceManager.get_all_resources(0) == bank, "only the explicit action sends a worker")
