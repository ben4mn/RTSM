extends "res://tools/garrison_fixture.gd"
## A scout saw the next mine, then died. Reproduce the phone alert tap with
## the player's escort selected and a miner carrying gold back to town.

const MINE := Vector2i(25, 46)
const OFFER := "Gold mine low · Tap to view next mine"


func boot() -> bool:
	GameManager.selected_map_seed = 1613
	GameManager.selected_map_archetype = MapData.MapArchetype.WOODLAND_FLANKS
	GameManager.selected_population_limit = 80
	GameManager.selected_difficulty = 2
	GameManager.selected_civilization = CivilizationData.Civilization.SUNSTRIDE_CLANS
	GameManager.selected_opponent_civilization = CivilizationData.Civilization.VERDANT_LEAGUE
	get_window().size = Vector2i(667, 375)
	get_window().content_scale_size = get_window().size
	return await super.boot()


## These notices belong to the old interface; the deck marks the stock itself.
func boot() -> bool:
	ProjectSettings.set_setting(HudDeck.SETTING, false)
	return await super()


func run_cases() -> void:
	case_name = "scout_camp"
	await step(0.5)
	var hints := EconomyHints.of(main)
	var lane := main.hud.get("_notification_container") as ToastLane
	var placement: BuildingPlacement = main._building_placement
	var fog: FogManager = map.fog_of_war
	var miner := own_villagers()[2]
	var gold := map.get_nearest_resource_node("gold", miner.global_position, 0, miner) as ResourceNode
	expect(gold != null and miner.command_gather(gold), "start a local miner")
	if gold == null:
		return
	for node: ResourceNode in hints._resource_nodes("gold"):
		if node.global_position.distance_to(gold.global_position) <= EconomyHints.LOCAL_RADIUS_TILES * MapData.TILE_WIDTH:
			node.remaining = 40 if node == gold else 1
	var escort := spawn(UnitData.UnitType.CAVALRY, 0, Vector2i(3, 2))
	map.selection_mgr.select_single(escort)
	var scout := spawn_at(UnitData.UnitType.SCOUT, 0, free_tile(MINE))
	main._update_fog_of_war()
	main._update_fog_entity_visibility()
	expect(fog.is_tile_visible(MINE), "the scout saw the next mine")
	kill(scout)
	main._update_fog_of_war()
	main._update_fog_entity_visibility()
	expect(fog.is_explored(MINE) and not fog.is_tile_visible(MINE), "the mine is now only a memory")
	var target := hints.assess("gold").next as ResourceNode
	expect(target != null and target.tile_position == MINE, "offer the recorded mine on Woodland Flanks")
	if target == null:
		return
	map.camera.zoom = Vector2(0.42, 0.42)
	main._on_minimap_clicked(map.tile_to_world(Vector2i(23, 23)))
	lane.clear()
	lane.set_hints_held(false)
	hints.refresh()
	expect(lane.is_showing(OFFER), "the warning is on screen")
	var delivering := await step_until(func() -> bool: return miner.is_returning_resources(), 45.0)
	expect(delivering, "miner carries the load home")
	hints.refresh()
	expect(lane.is_showing(OFFER), "the warning stays up during delivery")
	if not lane.is_showing(OFFER):
		return
	Engine.time_scale = 1.5
	var order := escort.get_command_generation()
	var buildings: int = main._player_buildings[0].size()
	var wood: int = ResourceManager.get_resource(0, "wood")
	var panel := lane._live_pills()[0]
	var answer: Callable = panel.get_meta("toast_entry").action
	await _tap(panel.get_global_rect().get_center())
	await get_tree().create_timer(0.5, true, false, true).timeout
	expect(map.camera.position.is_equal_approx(target.global_position), "center the exact remembered mine")
	expect(not placement.active and not main._placement_active and not main.hud._placement_mode_active, "leave no red ghost or placement controls")
	expect(lane.is_showing("Scout the mine before building a Camp"), "explain how to unlock the Camp")
	expect(map.selection_mgr.is_processing_unhandled_input() and escort.is_selected and escort.get_command_generation() == order, "the selected escort can still take an order")
	expect(not fog.is_tile_visible(MINE) and not target.visible, "camera grants no sight")
	expect(ResourceManager.get_resource(0, "wood") == wood and main._player_buildings[0].size() == buildings, "tap spends nothing")

	# The player's next field tap is an escort order, without a Cancel tap.
	await _tap(placement.get_canvas_transform() * target.global_position)
	expect(escort.get_command_generation() > order and escort.current_state == UnitBase.State.MOVING, "the escort moves on the very next tap")

	# The old action cannot answer a replacement offer or a recovered stock.
	main._on_minimap_clicked(tc.global_position)
	lane.clear()
	hints._running_out_msec.clear()
	hints.refresh()
	expect(lane.is_showing(OFFER), "new offer available")
	if not lane.is_showing(OFFER):
		return
	var replacement: Callable = lane._live_pills()[0].get_meta("toast_entry").action
	expect(not answer.call() and hints._running_out.has("gold"), "the original callback cannot consume the replacement")
	gold.remaining = 400
	expect(not replacement.call() and map.camera.position.is_equal_approx(tc.global_position), "a recovered patch invalidates a pending tap")
	expect(not placement.active, "a stale offer opens no Camp")

	# The separate 'send them' promise still orders a stranded crew using
	# only the remembered position. No live target is assigned through fog.
	gold.remaining = 5
	var crew: Array[Villager] = [miner, own_villagers()[3]]
	for worker: Villager in crew:
		worker.command_gather(gold)
	TouchEconomy.of(main)._remember_jobs()
	for worker: Villager in crew:
		worker.command_stop()
	lane.clear()
	hints.refresh()
	expect(hints.assess("gold").ran_out and hints.show_next_patch("gold"), "the stranded crew accepts the next mine")
	for worker: Villager in crew:
		expect(worker.is_selected and worker.gather_target == null and worker._gather_last_known_position == target.global_position and worker.get_economy_task() == "gold", "idle miner takes a position-only order")
	expect(not placement.active and lane.is_showing("Build a Camp when the workers arrive"), "workers on their way need no extra scouting order")


func _tap(point: Vector2) -> void:
	for pressed: bool in [true, false]:
		var touch := InputEventScreenTouch.new()
		touch.position = get_viewport().get_final_transform() * point
		touch.pressed = pressed
		Input.parse_input_event(touch)
		await get_tree().process_frame
