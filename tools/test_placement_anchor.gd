extends "res://tools/test_field_counter.gd"
## Recorded contacts are window pixels. Recreate their relation to the ghost
## on a funded, frozen map, then dispatch native touch through the real HUD.

const CAMP := BuildingData.BuildingType.RESOURCE_CAMP
const FARM := BuildingData.BuildingType.FARM
const HOUSE := BuildingData.BuildingType.HOUSE

var _completed_profiles: Array[String] = []


func _run() -> void:
	# Disable the music decks as well as muting the master bus.
	GameManager.audio_enabled = false
	AudioManager.apply_preferences()
	Input.emulate_mouse_from_touch = true
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		GameManager.selected_difficulty = 2 if phone.x == 667 else 0
		await _prepare(phone)
		# Use the physical touch minimum in headless runs too.
		get_window().content_scale_factor = GameManager.display_scale_for_screen(Vector2(phone), Vector2(get_window().content_scale_size), 1.0)
		await _frames(5)
		await _check_site_contacts(phone.x == 667)
		await _tear_down_match()
	_expect(_completed_profiles == ["667x375", "844x390"], "both placement profiles completed")
	_finish("placement_anchor")


func _check_site_contacts(compact: bool) -> void:
	var placement: BuildingPlacement = _main.get("_building_placement")
	var card: PlacementGhostCard = _hud.get_placement_ghost_card()
	var home: Vector2 = _main.get("_player_town_center").global_position
	await _tap(_hud.minimap_bg.get_global_rect().get_center())
	_main.call("_on_minimap_clicked", home)
	_selection.deselect_all()
	if compact:
		_controller.call("plan_building", HOUSE)
		await _button(card.build_button)
		_expect(card.is_repeat_visible(), "House bought before switching to Camp")
	var kind := CAMP if compact else FARM
	var bank := ResourceManager.get_all_resources(0).duplicate()
	var buildings: int = _main.get("_player_buildings")[0].size()
	var to_view := get_viewport().get_final_transform().affine_inverse()
	var choice := to_view * (Vector2(324, 324) if compact else Vector2(311, 335))
	var ground := to_view * (Vector2(380, 240) if compact else Vector2(298, 251))
	await _tap(_hud.build_menu_button.get_global_rect().get_center())
	var menu: Node = _main.get("_build_menu")
	menu.call("_on_category_pressed", "Economy")
	await _frames(4)
	var tile: Button = menu.get("_button_map")[kind]
	await _capture("placement-anchor-menu")
	_expect(tile.is_visible_in_tree() and tile.get_global_rect().has_point(choice), "recorded card %s visible %s rect %s choice %s viewport %s" % [kind, tile.is_visible_in_tree(), tile.get_global_rect(), choice, get_viewport().get_visible_rect()])
	await _tap(choice)
	_expect(placement.active and placement.current_building_type == kind and placement.can_confirm_preview(), "one card tap gives a legal site")
	if not placement.active or not placement.can_confirm_preview():
		return
	var site := placement.ghost_position
	# The Camp's old floating Build covered the next contact. The Farm's
	# contact was four pixels outside the left tip, inside drag padding.
	_map.set_process(false)
	var camera: Camera2D = _map.get("camera")
	camera.zoom = Vector2(0.42, 0.42)
	camera.force_update_scroll()
	var center := Vector2(453, 199) if compact else Vector2(328.93, 251.41)
	camera.position += (placement.get_ghost_footprint_screen_rect().get_center() - center) / camera.zoom
	camera.reset_smoothing()
	camera.force_update_scroll()
	await _frames(4)
	var build := card.get_build_button_rect()
	var cancel := card.get_cancel_button_rect()
	var foot := placement.get_ghost_footprint_screen_rect()
	_expect(foot.get_center().distance_to(center) < 1.0, "camera reproduces the reported projection")
	if compact:
		var old_build := Rect2(Vector2(foot.get_center().x - 90.0, foot.end.y + 10.0), Vector2(116, 48))
		_expect(old_build.has_point(ground), "Camp ground tap was inside the old moving action")
	else:
		_expect(placement.is_screen_point_on_ghost(ground) and not foot.has_point(ground), "Farm ground tap still grabs for a drag")
	_expect(not build.merge(cancel).has_point(ground), "reported ground contact is outside both buttons")
	_expect(card.build_button.text.contains("%dW" % BuildingData.get_building_cost(kind, 0).wood), "price visible")
	_check_edge(card, placement)
	await _capture("placement-anchor-before")
	await _tap(ground)
	_expect(placement.active and _main.get("_player_buildings")[0].size() == buildings and ResourceManager.get_all_resources(0) == bank, "next ground tap does not buy")
	if not placement.active:
		return
	_expect(placement.ghost_position != site and placement.can_confirm_preview(), "reported contact moves to another visible legal site")
	_expect(card.get_build_button_rect() == build and card.get_cancel_button_rect() == cancel, "no drift on the reported contact")
	_check_edge(card, placement)
	await _capture("placement-anchor-ground")
	# Also cover a longer move (into fog on the Farm map) and camera motion.
	var moved := get_viewport().get_visible_rect().size * Vector2(0.68, 0.41)
	await _tap(moved)
	_expect(placement.active and placement.ghost_position != site, "a distant tap moves the site")
	_expect(card.get_build_button_rect() == build and card.get_cancel_button_rect() == cancel, "no drift across the field")
	_check_edge(card, placement)
	await _capture("placement-anchor-after")
	camera.position.x += 96.0
	camera.force_update_scroll()
	placement.update_preview_at_world(site)
	await _frames(4)
	_expect(card.get_build_button_rect() == build and card.get_cancel_button_rect() == cancel, "camera motion and recovery keep both slots")
	await _contact(build.get_center(), true)
	await _contact(build.get_center(), false, true)
	_expect(placement.active and ResourceManager.get_all_resources(0) == bank, "canceled Build spends nothing")
	await _tap(cancel.get_center())
	_expect(not placement.active and not card.is_build_visible() and ResourceManager.get_all_resources(0) == bank, "Cancel ends placement for free")
	_controller.call("plan_building", kind)
	placement.update_preview_at_world(site)
	await _frames(4)
	_check_edge(card, placement)
	await _tap(card.get_build_button_rect().get_center())
	bank.wood -= BuildingData.get_building_cost(kind, 0).wood
	var last: BuildingBase = _main.get("_player_buildings")[0].back()
	_expect(not placement.active and last.building_type == kind and last.global_position == site, "first Build confirms the exact site")
	_expect(_main.get("_player_buildings")[0].size() == buildings + 1 and ResourceManager.get_all_resources(0) == bank, "one foundation and exact payment")
	if kind == FARM:
		_expect(card.is_repeat_visible() and not card.is_cancel_visible(), "Farm leaves a standalone +1")
		await _button(card.build_button)
		_expect(placement.active and ResourceManager.get_all_resources(0) == bank, "+1 starts another free preview")
	else:
		_controller.call("plan_building", HOUSE)
	_synthetic_notch = true
	await _frames(6)
	_check_edge(card, placement)
	await _button(card.cancel_button)
	_expect(not placement.active and ResourceManager.get_all_resources(0) == bank, "inset Cancel remains reachable")
	_completed_profiles.append(_profile)


func _check_edge(card: PlacementGhostCard, placement: BuildingPlacement) -> void:
	var build := card.get_build_button_rect()
	var cancel := card.get_cancel_button_rect()
	var safe: Rect2 = _hud.get_placement_card_safe_rect()
	var row := build.merge(cancel)
	_expect(card.is_build_visible() and card.is_cancel_visible() and not _hud.get("_placement_cancel_button").is_visible_in_tree(), "one Build and one Cancel")
	_expect(safe.encloses(row) and row.position.x - safe.position.x <= 16 and safe.end.y - row.end.y <= 16, "bottom left inside safe field: %s / %s" % [row, safe])
	_expect(build.size.y >= 48 and cancel.size.y >= 48 and build.position.x - cancel.end.x >= 16, "separate thumb targets")
	_expect(not row.intersects(placement.get_ghost_screen_rect()), "site visible beside actions")
	for obstacle: Rect2 in _hud.get_world_occlusion_rects():
		_expect(not row.intersects(obstacle), "actions %s clear of %s" % [row, obstacle])


# The Build launcher and cards support a real-time hold. Keep quick taps
# quick even when drawing a single software-rendered frame takes 400 ms.
func _tap(position: Vector2) -> void:
	_contact_id += 1
	for pressed: bool in [true, false]:
		var event := InputEventScreenTouch.new()
		event.index = _contact_id
		event.position = get_viewport().get_final_transform() * position
		event.pressed = pressed
		Input.parse_input_event(event)
		Input.flush_buffered_events()
	await _frames(4)
