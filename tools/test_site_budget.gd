extends "res://tools/test_field_counter.gd"
## A paid Camp in the real match scene. Freeze ordinary deliveries and inject
## the competing expense and subsequent deposits between actual touch events.

const CAMP := BuildingData.BuildingType.RESOURCE_CAMP
var _confirmed: int
var _cancelled: int


func _run() -> void:
	AudioManager.set_all_enabled(false)
	Input.emulate_mouse_from_touch = true
	for phone: Vector2i in [Vector2i(844, 390), Vector2i(667, 375)]:
		await _prepare(phone)
		await _check_site()
		await _tear_down_match()
	_finish("site_budget")


func _check_site() -> void:
	var placement: BuildingPlacement = _main.get("_building_placement")
	var card: PlacementGhostCard = _hud.get_placement_ghost_card()
	var worker: Villager = _controller.call("_own_workers").back()
	var home: Vector2 = _main.get("_player_town_center").global_position
	await _tap(_hud.minimap_bg.get_global_rect().get_center())
	_main.call("_on_minimap_clicked", home)
	_selection.select_single(worker)
	_hud.clear_action_undo()
	_confirmed = 0
	_cancelled = 0
	placement.placement_confirmed.connect(func(_kind: int, _site: Vector2) -> void: _confirmed += 1)
	placement.placement_cancelled.connect(func() -> void: _cancelled += 1)
	var buildings: int = _main.get("_player_buildings")[0].size()
	var previous: int = _hud.get("_last_quick_build_type")
	var price: int = BuildingData.get_building_cost(CAMP, 0).wood
	var bank := ResourceManager.get_all_resources(0)
	_expect(ResourceManager.try_spend(0, {"wood": bank.wood - price - 10}), "start ten wood above the Camp cost")
	bank.wood = price + 10
	_controller.call("plan_building", CAMP)
	await _frames(5)
	_expect(placement.can_confirm_preview() and card.is_build_visible(), "legal Camp with touch controls")
	if not placement.can_confirm_preview() or not card.is_build_visible():
		return
	# Deliberately choose a different legal footprint. Restarting the normal
	# placement search must not pass by finding the same opening Camp.
	var initial := placement.ghost_position
	var site := _other_site(placement, worker)
	_expect(site != initial, "fixture finds a different reachable Camp")
	placement.update_preview_at_world(site)
	var camera: Camera2D = _map.get("camera")
	camera.position = site
	camera.reset_smoothing()
	camera.force_update_scroll()
	await _frames(4)
	var build := card.get_build_button_rect()
	var cancel := card.get_cancel_button_rect()
	var ghost := placement.get_ghost_footprint_screen_rect().get_center()
	var status: Label = _hud.get("_placement_status_label")
	var old_target := worker.build_target
	var old_state := worker.current_state
	# A valid Build contact loses funds before release.
	await _contact(build.get_center(), true)
	_expect(ResourceManager.try_spend(0, {"wood": 35}), "competing expense")
	bank.wood -= 35
	await _contact(build.get_center(), false)
	_expect(placement.active and placement.is_valid_placement and not placement.can_confirm_preview(), "valid ground remains selected without payment")
	_expect(card.build_button.text == "Need 25W" and card.build_button.icon == null and status.is_visible_in_tree() and status.text.contains("25 more wood"), "shortage replaces check and price")
	_expect(card.get_build_button_rect().is_equal_approx(build) and card.get_cancel_button_rect().is_equal_approx(cancel), "both touch targets stay put")
	ResourceManager.add_resource(0, "wood", 15)
	bank.wood += 15
	await _frames(4)
	_expect(card.build_button.text == "Need 10W" and card.build_button.accessibility_name.contains("10 more wood"), "partial delivery updates amount without motion")
	await _tap(build.get_center())
	await _tap(ghost)
	_expect(not placement.confirm_preview(), "standalone confirm cannot bypass the shortage")
	_expect(placement.active and placement.ghost_position == site and ResourceManager.get_all_resources(0) == bank, "inspecting either target neither nudges nor spends")
	_expect(_selection.selected == [worker] and worker.build_target == old_target and worker.current_state == old_state and not _selection.is_processing_unhandled_input(), "selection and existing job preserved, world orders suspended")
	_expect(_confirmed == 0 and _cancelled == 0 and not _hud.has_action_undo() and _hud.get("_last_quick_build_type") == previous, "no success, cancellation, Undo or recent-building change")
	# A shortage explanation held across recovery is never a purchase.
	for point: Vector2 in [build.get_center(), ghost]:
		await _contact(point, true)
		ResourceManager.add_resource(0, "wood", 10)
		await _frames(4)
		await _contact(point, false)
		_expect(placement.can_confirm_preview() and placement.ghost_position == site and _confirmed == 0, "held shortage cannot confirm on recovery")
		_expect(ResourceManager.try_spend(0, {"wood": 10}), "restore shortfall")
		await _frames(3)
	ResourceManager.add_resource(0, "wood", 10)
	await _frames(4)
	for point: Vector2 in [build.get_center(), ghost]:
		await _contact(point, true)
		ResourceManager.try_spend(0, {"wood": 10})
		ResourceManager.add_resource(0, "wood", 10)
		await _contact(point, false)
		_expect(placement.can_confirm_preview() and _confirmed == 0, "even a same-frame loss and recovery revokes the contact")
	# Simulate a stale display by replacing the bank without a change signal.
	ResourceManager.initialize_player(0, bank)
	_expect(not placement.confirm_preview() and placement.active and placement.ghost_position == site and _confirmed == 0, "final payment rejection retains the site and emits no completion")
	ResourceManager.add_resource(0, "wood", 10)
	bank.wood += 10
	await _frames(5)
	_expect(card.build_button.text.contains("Build") and card.build_button.icon != null and not status.is_visible_in_tree(), "normal Build returns without another plan")
	_expect(_main.get("_player_buildings")[0].size() == buildings and ResourceManager.get_all_resources(0) == bank and _selection.selected == [worker], "recovery alone creates no order or charge")
	await _button(card.build_button)
	bank.wood -= price
	var last: BuildingBase = _main.get("_player_buildings")[0].back()
	_expect(not placement.active and _confirmed == 1 and _cancelled == 0 and _main.get("_player_buildings")[0].size() == buildings + 1, "one fresh Build confirms exactly once")
	_expect(last.building_type == CAMP and last.global_position == site and worker.build_target == last and ResourceManager.get_all_resources(0) == bank, "one normal charge at the retained site with the chosen builder")
	_expect(_selection.selected == [worker] and _hud.has_action_undo(), "paid order keeps selection and offers normal Undo")
	ResourceManager.add_resource(0, "wood", price)
	_controller.call("plan_building", CAMP)
	await _frames(4)
	ResourceManager.try_spend(0, {"wood": 1})
	await _frames(3)
	_expect(placement.active and card.is_cancel_visible() and card.build_button.text == "Need 1W", "cancel available while short")
	await _button(card.cancel_button)
	ResourceManager.add_resource(0, "wood", 1)
	bank.wood += price
	await _frames(4)
	_expect(not placement.active and _cancelled == 1 and _confirmed == 1 and _selection.is_processing_unhandled_input(), "cancel ends the preview and restores world input")
	_expect(ResourceManager.get_all_resources(0) == bank and _main.get("_player_buildings")[0].size() == buildings + 1 and _selection.selected == [worker], "later delivery cannot revive a cancelled order")


func _other_site(placement: BuildingPlacement, worker: Villager) -> Vector2:
	var origin: Vector2i = _map.world_to_tile(placement.ghost_position)
	for radius: int in range(1, 7):
		for dx: int in range(-radius, radius + 1):
			for dy: int in range(-radius, radius + 1):
				if maxi(absi(dx), absi(dy)) != radius:
					continue
				var candidate: Vector2 = _map.tile_to_world(origin + Vector2i(dx, dy))
				if placement.revalidate_confirmation(CAMP, candidate) and _main.call("_can_ai_builder_reach", worker, candidate, placement.current_footprint):
					return candidate
	return placement.ghost_position
