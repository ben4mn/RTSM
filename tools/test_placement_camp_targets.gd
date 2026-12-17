extends "res://tools/test_field_counter.gd"
## Reproduce a Camp at the fog boundary with the army selected. Control just
## one footprint tile and the camera between real touch presses and releases.

const CAMP := BuildingData.BuildingType.RESOURCE_CAMP


func _run() -> void:
	AudioManager.set_all_enabled(false)
	Input.emulate_mouse_from_touch = true
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		await _prepare(phone)
		await _check_camp()
		await _tear_down_match()
	_finish("placement_camp_targets")


func _check_camp() -> void:
	var placement: BuildingPlacement = _main.get("_building_placement")
	var card: PlacementGhostCard = _hud.get_placement_ghost_card()
	var camera: Camera2D = _map.get("camera")
	var fog: FogManager = _map.get("fog_of_war")
	var home: Vector2 = _main.get("_player_town_center").global_position
	await _tap(_hud.minimap_bg.get_global_rect().get_center())
	_selection.select_single(_troop(WARRIOR, 0, home))
	_main.call("_on_minimap_clicked", home)
	_controller.call("plan_building", CAMP)
	await _frames(4)
	_expect(placement.active and placement.is_valid_placement and card.is_build_visible(), "visible legal Camp with Build")
	if not placement.active or not placement.is_valid_placement:
		return
	fog.set_process(false)
	_map.set_process(false)
	var site := placement.ghost_position
	var tile: Vector2i = _map.world_to_tile(site)
	var bank := ResourceManager.get_all_resources(0).duplicate()
	var buildings: int = _main.get("_player_buildings")[0].size()
	# At this height the old hint would push Build from below to above the Camp.
	camera.zoom = Vector2(0.42, 0.42)
	camera.force_update_scroll()
	var foot := placement.get_ghost_footprint_screen_rect()
	var view := get_viewport().get_visible_rect()
	camera.position += (Vector2(foot.get_center().x, foot.end.y) - Vector2(view.get_center().x, view.end.y - 128.0)) / camera.zoom
	camera.reset_smoothing()
	camera.force_update_scroll()
	await _frames(4)
	var build := card.get_build_button_rect()
	var cancel := card.get_cancel_button_rect()
	_expect(build.has_area() and cancel.has_area(), "both controls available")
	fog.set_debug_tile_state(tile, MapData.FogState.EXPLORED)
	placement._process(0.13)
	await _frames(4)
	_expect(not placement.is_valid_placement and card.build_button.text == "Not in sight", "the reason replaces the price")
	_expect(card.get_build_button_rect().is_equal_approx(build) and card.get_cancel_button_rect().is_equal_approx(cancel), "fog keeps both slots fixed")
	var hint: Control = _hud.get("_placement_status_panel")
	_expect(hint.is_visible_in_tree() and not hint.get_global_rect().intersects(build.merge(cancel)), "readable sight hint clear of both buttons")
	await _tap(build.get_center())
	_expect(placement.active and placement.ghost_position == site and ResourceManager.get_all_resources(0) == bank, "the old Build center cannot move or buy the hidden Camp")
	await _contact(build.get_center(), true)
	fog.set_debug_tile_state(tile, MapData.FogState.VISIBLE)
	placement._process(0.13)
	await _frames(3)
	await _contact(build.get_center(), false)
	_expect(placement.active and placement.is_valid_placement and ResourceManager.get_all_resources(0) == bank, "a held explanation never becomes a purchase")
	_expect(card.get_build_button_rect().is_equal_approx(build) and card.get_cancel_button_rect().is_equal_approx(cancel), "renewed sight keeps both slots fixed")
	await _contact(build.get_center(), true)
	await _contact(build.get_center(), false, true)
	_expect(placement.active and ResourceManager.get_all_resources(0) == bank, "a canceled Build spends nothing")
	_check_activation(placement, home, site)
	await _contact(build.get_center(), true)
	camera.position.x += 180.0
	camera.force_update_scroll()
	await _frames(3)
	_expect(card.get_build_button_rect().is_equal_approx(build), "camera movement leaves a held Build under the finger")
	await _contact(build.get_center(), false)
	bank.wood -= BuildingData.get_building_cost(CAMP, 0).wood
	var last: BuildingBase = _main.get("_player_buildings")[0].back()
	_expect(not placement.active and last.building_type == CAMP and last.global_position == site, "fresh Build places at the previewed site")
	_expect(_main.get("_player_buildings")[0].size() == buildings + 1 and ResourceManager.get_all_resources(0) == bank, "exactly one paid Camp")


func _check_activation(placement: BuildingPlacement, home: Vector2, site: Vector2) -> void:
	# Observe confirmations without spending the real Camp needed by the touch test.
	var probe := PlacementGhostCard.new()
	add_child(probe)
	probe.set_placement_source(placement)
	probe.set_placement(CAMP)
	probe.set_preview(true, "")
	var confirmations: Array[bool] = []
	probe.confirm_requested.connect(func() -> void: confirmations.append(true))
	var button := probe.build_button
	button.button_down.emit()
	placement.update_preview_at_world(home)
	placement.update_preview_at_world(site)
	button.pressed.emit()
	button.button_up.emit()
	_expect(confirmations.is_empty(), "leaving and returning to the same tile revokes the held Build")
	button.button_down.emit()
	probe.set_placement(-1)
	probe.set_placement(CAMP)
	button.pressed.emit()
	button.button_up.emit()
	_expect(confirmations.is_empty(), "restarting placement revokes a held Build")
	button.button_down.emit()
	probe.set_preview(false, "Blocked")
	probe.set_preview(true, "")
	button.button_up.emit()
	button.pressed.emit()
	_expect(confirmations.size() == 1, "a fresh standalone activation can confirm after a revoked contact")
	probe.free()
