extends "res://tools/test_recruit_stability.gd"
## A remote House must leave the minimap usable when the camera stays with the army.


func _run() -> void:
	AudioManager.set_all_enabled(false)
	Input.emulate_mouse_from_touch = true
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		await _set_up_match(phone)
		ResourceManager.add_resource(0, "wood", 500)
		var house := _paid_house()
		_expect(house != null, "placed remote House")
		if house != null:
			await _check_remote_offer(house)
		await _tear_down_match()
	_finish("placement_repeat_clearance")


func _check_remote_offer(house: BuildingBase) -> void:
	var card: PlacementGhostCard = _hud.get_placement_ghost_card()
	var minimap: Control = _hud.get("minimap_bg")
	var camera: Camera2D = _map.get("camera")
	camera.zoom = Vector2(0.42, 0.42)
	camera.position = house.global_position + Vector2(1500, 0)
	camera.reset_smoothing()
	camera.force_update_scroll()
	await _frames(3)
	# Line up the default (below-foundation) fallback with the top of the map.
	var footprint: Rect2 = card.call("_foundation_screen_rect", house)
	camera.position.y += (footprint.end.y + PlacementGhostCard.GHOST_GAP - minimap.get_global_rect().position.y + 12.0) / camera.zoom.y
	camera.reset_smoothing()
	camera.force_update_scroll()
	await _frames(4)
	footprint = card.call("_foundation_screen_rect", house)
	_expect(footprint.end.x < 0.0 and minimap.is_visible_in_tree(), "offscreen foundation and visible minimap")
	var repeat := card.get_build_button_rect()
	_expect(card.is_repeat_visible() and _hud.get_hold_safe_rect().encloses(repeat), "free edge slot keeps +1 House usable")
	for obstacle: Rect2 in _hud.get_world_occlusion_rects():
		_expect(not repeat.intersects(obstacle), "+1 House %s overlaps %s" % [repeat, obstacle])
	var bank := ResourceManager.get_all_resources(0).duplicate()
	var before := camera.position
	await _tap(minimap.get_global_rect().position + Vector2(32, 12))
	_expect(camera.position != before, "top of minimap receives the tap")
	_expect(not _main.get("_building_placement").active and ResourceManager.get_all_resources(0) == bank, "minimap tap leaves placement closed and spends nothing")
