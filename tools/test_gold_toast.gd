extends "res://tools/garrison_fixture.gd"
## The gold offer opens Camp placement, replacing its own panel while the
## delayed retirement callback is still pending. Exercise the actual GUI tap.

class CaptureLog extends Logger:
	var errors: Array[String] = []

	func _log_error(_function: String, _file: String, _line: int, code: String, rationale: String, _editor_notify: bool, _error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if "Lambda capture" in code or "Lambda capture" in rationale:
			errors.append(code + rationale)


func boot() -> bool:
	GameManager.selected_map_seed = 1612
	GameManager.selected_map_archetype = MapData.MapArchetype.RIVER_CROSSINGS
	GameManager.selected_population_limit = 80
	GameManager.selected_difficulty = 1
	GameManager.selected_civilization = CivilizationData.Civilization.VERDANT_LEAGUE
	GameManager.selected_opponent_civilization = CivilizationData.Civilization.SUNSTRIDE_CLANS
	get_window().size = Vector2i(844, 390)
	get_window().content_scale_size = get_window().size
	return await super.boot()


## These notices belong to the old interface; the deck marks the stock itself.
func boot() -> bool:
	ProjectSettings.set_setting(HudDeck.SETTING, false)
	return await super()


func run_cases() -> void:
	case_name = "gold_toast"
	Engine.time_scale = 1.0
	await step(0.35)
	var hints := EconomyHints.of(main)
	var lane := main.hud.get("_notification_container") as ToastLane
	var miner := own_villagers()[2]
	var gold := map.get_nearest_resource_node("gold", miner.global_position, -1, miner) as ResourceNode
	expect(gold != null and miner.command_gather(gold), "worker starts mining local gold")
	if gold == null:
		return
	var radius: float = EconomyHints.LOCAL_RADIUS_TILES * MapData.TILE_WIDTH
	for node: ResourceNode in hints._resource_nodes("gold"):
		if node.global_position.distance_to(gold.global_position) <= radius:
			node.remaining = 10
	var destination := Vector2i(25, 44)
	spawn_at(UnitData.UnitType.SCOUT, 0, free_tile(destination))
	main._update_fog_of_war()
	map.camera.zoom = Vector2(0.42, 0.42)
	lane.clear()
	lane.set_hints_held(false)
	hints.refresh()
	await step(0.1)
	expect(lane.is_showing("Gold mine low · Tap to view next mine"), "next gold offer is visible")
	if lane.visible_count() == 0:
		return
	var panel := lane._live_pills()[0]
	var point: Vector2 = get_viewport().get_final_transform() * panel.get_global_rect().get_center()
	var log_capture := CaptureLog.new()
	OS.add_logger(log_capture)
	for pressed: bool in [true, false]:
		var touch := InputEventScreenTouch.new()
		touch.position = point
		touch.pressed = pressed
		Input.parse_input_event(touch)
		await get_tree().process_frame
	await get_tree().create_timer(0.55, true, false, true).timeout
	OS.remove_logger(log_capture)
	expect(not is_instance_valid(panel), "the original offer was freed")
	expect(lane.is_showing("Camp site found · Tap Build to confirm"), "the replacement survives the retirement delay")
	expect(main._placement_active and main._placement_type == BuildingData.BuildingType.RESOURCE_CAMP, "Camp placement opens")
	expect(map.world_to_tile(map.camera.position) == destination, "the camera jumps to explored gold")
	expect(log_capture.errors.is_empty(), "no stale lambda capture: " + str(log_capture.errors))
