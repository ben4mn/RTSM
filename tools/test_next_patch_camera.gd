extends "res://tools/garrison_fixture.gd"
## A running-out offer names a specific explored patch. Reconcile fog explicitly
## before tapping so frame timing cannot decide whether that patch is in sight.


func run_cases() -> void:
	case_name = "next_patch_camera"
	await step(1.0)
	var hints := EconomyHints.of(main)
	var placement: BuildingPlacement = main._building_placement
	var fog: FogManager = map.fog_of_war
	var miner: Villager = own_villagers()[2]
	fog.reveal_all()
	var gold := map.get_nearest_resource_node("gold", miner.global_position, 0, miner) as ResourceNode
	expect(gold != null and miner.command_gather(gold), "the miner starts working local gold")
	if gold == null:
		return
	for node: ResourceNode in hints._resource_nodes("gold"):
		if node.global_position.distance_to(gold.global_position) <= EconomyHints.LOCAL_RADIUS_TILES * MapData.TILE_WIDTH:
			node.remaining = 1
	var facts: Dictionary = hints.assess("gold")
	var target := facts.next as ResourceNode
	expect(facts.running_out and target != null and hints.needs_camp_near(target.global_position), "the next gold needs a Camp")
	if target == null:
		return
	hints.refresh()
	fog.refresh_visibility_now()
	expect(fog.is_explored(target.tile_position) and not fog.is_tile_visible(target.tile_position), "the offered patch is now out of sight")
	var balance: Dictionary = ResourceManager.get_all_resources(0)
	var buildings: int = main._player_buildings[0].size()
	expect(hints.show_next_patch("gold"), "tap the offer after losing sight")
	expect(placement.active and placement.current_building_type == BuildingData.BuildingType.RESOURCE_CAMP, "the tap opens Camp placement")
	expect(not fog.is_tile_visible(target.tile_position), "planning grants no vision")
	expect(placement.is_valid_placement and placement.has_assisted_preview(), "the nearby visible ground still offers a legal Camp")
	expect(placement.ghost_position.distance_to(target.global_position) <= EconomyHints.CAMP_NEAR_TILES * MapData.TILE_WIDTH, "the Camp would serve the remembered gold")
	expect(ResourceManager.get_all_resources(0) == balance and main._player_buildings[0].size() == buildings, "planning spends and builds nothing")
	await step(0.2)
	expect(map.camera.position.is_equal_approx(target.global_position), "the Camp search keeps the camera on the offered patch")
	var field: Rect2 = main.hud.get_placement_search_safe_rect().intersection(main.hud.get_hold_safe_rect())
	expect(field.has_point(placement.get_canvas_transform() * target.global_position), "the remembered patch stays in view after Camp planning")
	expect(field.has_point(placement.get_ghost_footprint_screen_rect().get_center()), "the ghost stays in view with the patch")
	main._cancel_placement()

	main._on_minimap_clicked(tc.global_position)
	fog.reveal_all()
	balance = ResourceManager.get_all_resources(0)
	expect(hints.show_next_patch("gold"), "tap while the same patch is in sight")
	expect(placement.active and placement.is_valid_placement and placement.has_assisted_preview(), "visible gold keeps the automatic legal Camp preview")
	expect(placement.ghost_position.distance_to(target.global_position) < EconomyHints.CAMP_NEAR_TILES * MapData.TILE_WIDTH, "the Camp would serve the offered gold")
	expect(ResourceManager.get_all_resources(0) == balance and main._player_buildings[0].size() == buildings, "a legal preview also waits for payment and confirmation")
	main._cancel_placement()

	# With no visible ground the offer leaves the field ready for scouting.
	fog.clear_vision_sources()
	fog.refresh_visibility_now()
	main._on_minimap_clicked(tc.global_position)
	var lane := main.hud.get("_notification_container") as ToastLane
	lane.clear()
	expect(hints.show_next_patch("gold"), "explored gold stays actionable under full fog")
	expect(map.camera.position.is_equal_approx(target.global_position) and not placement.active, "the alert shows the mine without trapping the player in placement")
	expect(lane.is_showing("Scout the gold before building a Camp"), "the alert explains how to reveal a site")
	expect(ResourceManager.get_all_resources(0) == balance and main._player_buildings[0].size() == buildings, "scouting guidance spends and builds nothing")

	# Direct planning still shows only the visibility explanation and even
	# explicit confirmation must fail.
	main.get_node("StrategyController").plan_building(BuildingData.BuildingType.RESOURCE_CAMP, target)
	expect(map.camera.position.is_equal_approx(target.global_position) and placement.ghost_position.is_equal_approx(target.global_position), "the ghost stays at the remembered patch without a fallback to town")
	expect(placement.active and not placement.is_valid_placement and placement.get_invalid_reason() == BuildingPlacement.FOG_INVALID_REASON, "only the visibility restriction is shown")
	expect(not placement.confirm_preview(), "a hidden footprint cannot be confirmed")
	expect(ResourceManager.get_all_resources(0) == balance and main._player_buildings[0].size() == buildings, "fogged confirmation cannot spend or build")
	main._cancel_placement()

	ResourceManager.initialize_player(0, {"wood": 0})
	main._on_minimap_clicked(tc.global_position)
	expect(hints.show_next_patch("gold") and map.camera.position.is_equal_approx(target.global_position), "the hint still jumps to gold without enough wood")
	expect(not placement.active, "an unaffordable Camp stays closed")
