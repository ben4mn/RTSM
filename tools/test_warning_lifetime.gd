extends "res://tools/garrison_fixture.gd"
## Seed 1610 phone trace: the player reached for a visible shortage warning
## with an army selected. Change the worked patch during that same reach.

var _lane: ToastLane
var _hints: EconomyHints
var _worker: Villager
var _escort: UnitBase
var _orders := 0


func boot() -> bool:
	GameManager.selected_map_seed = 1610
	GameManager.selected_map_archetype = MapData.MapArchetype.OPEN_PLAINS
	GameManager.selected_population_limit = 80
	GameManager.selected_difficulty = 1
	GameManager.selected_civilization = CivilizationData.Civilization.CROWNLANDS
	GameManager.selected_opponent_civilization = CivilizationData.Civilization.VERDANT_LEAGUE
	get_window().size = Vector2i(844, 390)
	get_window().content_scale_size = get_window().size
	return await super.boot()


func run_cases() -> void:
	case_name = "warning_lifetime"
	Engine.time_scale = 1.5
	Input.emulate_mouse_from_touch = true
	main.set_process(false)
	TouchEconomy.of(main).process_mode = Node.PROCESS_MODE_DISABLED
	_hints = EconomyHints.of(main)
	_hints.process_mode = Node.PROCESS_MODE_DISABLED
	_lane = main.hud._notification_container
	_worker = own_villagers()[2]
	_worker.process_mode = Node.PROCESS_MODE_DISABLED
	_escort = spawn(UnitData.UnitType.INFANTRY, 0, Vector2i(4, 0))
	map.selection_mgr.select_single(_escort)
	map.selection_mgr.move_command.connect(func(_tile: Vector2i) -> void: _orders += 1)
	map.selection_mgr.attack_move_command.connect(func(_tile: Vector2i) -> void: _orders += 1)
	await _check_shortage("gold", Vector2(645, 78), "Gold · tap: show my miners")
	await _check_shortage("wood", Vector2(644, 80), "Wood · tap: show my woodcutters")


func _check_shortage(resource: String, point: Vector2, shortcut: String) -> void:
	var fog: FogManager = map.fog_of_war
	fog.reveal_all()
	var patch := map.get_nearest_resource_node(resource, _worker.global_position, -1, _worker) as ResourceNode
	expect(patch != null and _worker.command_gather(patch), "assigned to local " + resource)
	if patch == null:
		return
	for node: ResourceNode in _hints._resource_nodes(resource):
		if node.global_position.distance_to(patch.global_position) <= EconomyHints.LOCAL_RADIUS_TILES * MapData.TILE_WIDTH:
			node.remaining = 1
	var target := _hints.assess(resource).next as ResourceNode
	expect(target != null, "another explored " + resource + " patch exists")
	if target == null:
		return
	var offer := "Gold mine low · Tap to view next mine" if resource == "gold" else "Few trees left · Tap to view next grove"
	_lane.clear()
	_lane.push("Town under attack", Color.WHITE, 4.0)
	_hints.refresh()
	expect(_lane.is_hint_waiting(offer), "unseen warning waits")
	patch.remaining = 500
	_hints.refresh()
	_lane.dismiss("Town under attack")
	expect(_lane.current_text().is_empty() and not _lane.is_hint_waiting(offer), "no shortcut for a warning the player never saw")

	main._on_minimap_clicked(_worker.global_position)
	var home: Vector2 = map.camera.position
	main._on_minimap_clicked(map.tile_to_world(Vector2i(44, 44)))
	var away: Vector2 = map.camera.position
	patch.remaining = 1
	_hints.refresh()
	await get_tree().create_timer(0.2, true, false, true).timeout
	expect(_lane.is_showing(offer), "visible shortage " + offer)
	if not _lane.is_showing(offer):
		return
	var panel := _lane._live_pills()[0]
	var bounds := panel.get_global_rect()
	var old_answer: Callable = panel.get_meta("toast_entry").action
	expect(bounds.has_point(point), "reported tap is in " + str(bounds))
	patch.remaining = 500
	_hints.refresh()
	expect(_lane.is_showing(shortcut) and not old_answer.call(), "resolved offer retires its patch action")
	expect(map.camera.position.is_equal_approx(away) and not main._placement_active, "resolution alone does nothing")
	# A long startup frame can advance a newly created unscaled tween by
	# time spent loading the map. Force that case on faster machines too.
	var started := Time.get_ticks_msec()
	var shortcut_tween := panel.get_meta("toast_tween") as Tween
	shortcut_tween.custom_step(4.4)
	await _wait_until(started + 4250)
	print("SHORTCUT ", resource, " reach after ", Time.get_ticks_msec() - started, "ms: ", _lane.current_text())
	expect(_lane.is_showing(shortcut) and is_instance_valid(panel) and panel.get_global_rect().encloses(bounds), "same target after the recorded delay at 1.5x")
	var generation := _escort.get_command_generation()
	await _touch(point, true)
	await _touch(point, false)
	expect(map.camera.position.is_equal_approx(home) and not main._placement_active, "camera goes to own crew without a Camp")
	expect(_orders == 0 and _escort.is_selected and _escort.get_command_generation() == generation, "no army order or selection change")
	await get_tree().create_timer(0.45, true, false, true).timeout
	expect(not _lane.is_showing(shortcut), "tapped shortcut leaves")

	_lane.clear()
	patch.remaining = 1
	_hints.refresh()
	await get_tree().create_timer(0.2, true, false, true).timeout
	patch.remaining = 500
	_hints.refresh()
	expect(_lane.is_showing(shortcut), "next resolved warning is visible")
	_lane.push("Town under attack", Color.WHITE, 4.0, Callable(), ToastLane.Priority.HIGH)
	expect(_lane.is_showing("Town under attack") and not _lane.is_hint_waiting(shortcut), "urgent alerts win and the shortcut never returns")
	_lane.clear()
	if resource == "wood":
		patch.remaining = 1
		_hints.refresh()
		await get_tree().create_timer(0.2, true, false, true).timeout
		patch.remaining = 500
		_hints.refresh()
		expect(_lane.is_showing(shortcut), "unanswered camera shortcut is visible")
		if _lane.is_showing(shortcut):
			var deadline := Time.get_ticks_msec() + int(EconomyHints.CREW_FOCUS_SECONDS * 1000.0)
			await _wait_until(deadline + 950)
			expect(_lane.current_text().is_empty(), "unanswered shortcut expires without another poll")
			await _touch(point, true)
			expect(not map.selection_mgr._active_touch_indices.is_empty(), "the field owns a fresh press at the same spot")
			await _touch(point, false, true)
	fog.clear_vision_sources()
	fog.refresh_visibility_now()
	patch.remaining = 1
	expect(_worker.command_gather_last_observed(resource, target.global_position, target.get_instance_id(), false), "crew heads to a remembered patch")
	expect(_worker.gather_target == null and not _hints.assess(resource).running_out, "terrain en route is not a worked patch")


func _wait_until(deadline: int) -> void:
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame


func _touch(point: Vector2, pressed: bool, canceled: bool = false) -> void:
	var touch := InputEventScreenTouch.new()
	touch.pressed = pressed
	touch.canceled = canceled
	touch.position = get_viewport().get_final_transform() * point
	Input.parse_input_event(touch)
	await get_tree().process_frame
