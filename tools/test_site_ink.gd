extends "res://tools/test_selected_unit_cues.gd"
## Controlled Main scene. Compare actual site depth with the same ground art
## forced behind the riders. AOEM_CAPTURE_UX_DIR stores native frames and counts.

const Site := preload("res://scripts/map/sacred_site.gd")
const PHONE := Vector2i(667, 375)
var site: Site
var horse: UnitBase
var rival: UnitBase


func _run() -> void:
	output_dir = OS.get_environment("AOEM_CAPTURE_UX_DIR")
	if not output_dir.is_empty():
		DirAccess.make_dir_recursive_absolute(output_dir)
	get_window().size = PHONE
	get_window().content_scale_size = Vector2i(844, 390)
	get_window().content_scale_factor = 1.0
	# Muting the master bus alone leaves the menu and match music decks running.
	GameManager.audio_enabled = false
	AudioManager.apply_preferences()
	GameManager.ui_scale = 1.0
	GameManager.selected_map_seed = 101
	GameManager.selected_map_archetype = 1
	GameManager.selected_match_mode = SkirmishData.MatchMode.STANDARD
	GameManager.guided_opening_enabled = false
	GameManager.reduced_motion = true
	GameManager.clearer_player_markers = true
	main = load("res://scenes/main/main.tscn").instantiate()
	add_child(main)
	for frame: int in 900:
		if main.get("_building_placement") != null:
			break
		await get_tree().process_frame
	_expect(main.get("_building_placement") != null, "Main initializes")
	if failures.is_empty():
		await _stage()
		for zoom: float in [1.20, 0.42]:
			await _view(zoom)
		selection.deselect_all()
	main.queue_free()
	await _frames(3)
	if not output_dir.is_empty():
		var receipt := {"renderer": DisplayServer.get_name(), "profiles": profiles, "failures": failures}
		FileAccess.open(output_dir.path_join("receipt.json"), FileAccess.WRITE).store_string(JSON.stringify(receipt, "  "))
	for failure: String in failures:
		push_error("[FAIL] site_ink: " + failure)
	if failures.is_empty():
		print("[PASS] site_ink: ", assertions, " checks")
	get_tree().quit(0 if failures.is_empty() else 1)


func _stage() -> void:
	GameManager.set_process(false)
	main.set_process(false)
	(main.get("ai_controller") as Node).process_mode = Node.PROCESS_MODE_DISABLED
	map = main.get("game_map")
	selection = map.get("selection_mgr")
	map.call("note_camera_interaction")
	site = map.get("sacred_site")
	site.set_process(false)
	site.victory_wake_time = 0.0
	for unit: Node in get_tree().get_nodes_in_group("units"):
		unit.set_process(false)
	# A Scout outside the perimeter sees the ground even during rival claims.
	scout = _unit("scout", 0, site.global_position + Vector2(-220, 0))
	horse = _unit("cavalry", 0, site.global_position)
	rival = _unit("cavalry", 1, site.global_position)
	var icon := site.get_node("Sprite/Icon") as Polygon2D
	_expect(icon.is_visible_in_tree() and Geometry2D.is_point_in_polygon(icon.to_local(site.global_position), icon.polygon), "central march target remains present")
	_expect(site.z_index > map.get_node("TerrainLayer").z_index and site.z_index < UnitBase.GROUND_MARK_Z, "site below units and their ground marks, above terrain")
	_expect(site.z_index < map.get_node("FogLayer").z_index, "site stays below fog")
	await _frames(3)


func _view(zoom: float) -> void:
	var camera: Camera2D = map.get("camera")
	var middle := get_viewport().get_visible_rect().size * 0.5
	map.call("_set_zoom_anchored", zoom, middle, middle, true)
	camera.position = site.global_position
	camera.reset_smoothing()
	camera.force_update_scroll()
	await _frames(3)
	_expect(is_equal_approx(camera.zoom.x, zoom), "requested camera zoom")
	for phase: String in ["neutral", "capturing", "friendly", "rival", "contested"]:
		selection.deselect_all()
		# Negative Y puts the horse on the far side of the original Y-sort seam.
		horse.global_position = site.global_position + (Vector2(0, -3) if phase in ["friendly", "contested"] else Vector2(-96, 12))
		rival.global_position = site.global_position + (Vector2(0, -3) if phase == "rival" else Vector2(56, 20))
		horse.visible = phase in ["capturing", "friendly", "contested"]
		_refresh_vision()
		rival.visible = rival.visible and phase in ["rival", "contested"]
		if horse.visible:
			selection.select_single(horse)
		site.owning_player = -1 if phase == "neutral" else (1 if phase == "rival" else 0)
		site.state = Site.SiteState.NEUTRAL if phase == "neutral" else Site.SiteState.CAPTURED
		if phase == "capturing":
			site.state = Site.SiteState.CAPTURING
		elif phase == "contested":
			site.state = Site.SiteState.CONTESTED
		site.capture_progress = 0.0 if phase == "neutral" else (0.45 if phase == "capturing" else 1.0)
		site.victory_timer = site.victory_hold_time * 0.35 if phase in ["friendly", "rival"] else 0.0
		site.clock_ticking = site.victory_timer > 0.0
		site._update_visuals()
		main.call("_refresh_sacred_site_status")
		await _frames(4)
		var label := "%.2f-%s" % [zoom, phase]
		_expect(map.call("is_tile_visible_to_player", site.tile_position, 0), label + " current vision")
		_expect(rival.is_visible_in_tree() == (phase in ["rival", "contested"]), label + " enemy setup")
		var record := {"profile": label, "site_z": site.z_index, "ground_marks_z": UnitBase.GROUND_MARK_Z}
		if DisplayServer.get_name() != "headless":
			await _measure(label, record)
		profiles.append(record)


func _measure(label: String, record: Dictionary) -> void:
	await RenderingServer.frame_post_draw
	var actual := get_viewport().get_texture().get_image()
	_expect(actual.get_size() == PHONE, label + " native phone raster")
	if not output_dir.is_empty():
		_expect(actual.save_png(output_dir.path_join(label + ".png")) == OK, label + " saved")
	var initial_z := site.z_index
	site.z_index = UnitBase.GROUND_MARK_Z - 1
	await _frames(2)
	await RenderingServer.frame_post_draw
	var reference := get_viewport().get_texture().get_image()
	site.z_index = initial_z
	var ratio := float(actual.get_width()) / get_viewport().get_visible_rect().size.x
	var center := site.get_global_transform_with_canvas().origin
	var area := Rect2(center - Vector2(80, 80), Vector2(160, 160))
	var changed := _changed_pixels(actual, reference, area, ratio)
	record["overpaint_pixels"] = changed
	_expect(changed == 0, label + " pixels changed by moving site beneath riders: " + str(changed))
	if site.state != Site.SiteState.NEUTRAL:
		# At 45% the clockwise sweep has crossed east but not west. Sample
		# rendered ground well outside the center, even at minimum zoom.
		var radius := site.get_capture_radius_world() * (map.get("camera") as Camera2D).zoom.x
		var east := _claim_pixels(actual, center * ratio, radius * ratio, 1)
		var west := _claim_pixels(actual, center * ratio, radius * ratio, -1)
		record["east_claim_pixels"] = east
		record["west_claim_pixels"] = west
		_expect(east > 12, label + " owner visible along east boundary: " + str(east))
		if site.state == Site.SiteState.CAPTURING:
			_expect(west <= 4, label + " unfilled west stays clear: " + str(west))
		else:
			_expect(west > 12, label + " completed claim reaches west: " + str(west))


func _claim_pixels(frame: Image, center: Vector2, radius: float, side: int) -> int:
	var pixels := 0
	for dy: int in range(-16, 17):
		var edge := roundi(center.x + side * sqrt(radius * radius - dy * dy))
		for inset: int in range(0, 7):
			var color := frame.get_pixel(edge - side * inset, roundi(center.y) + dy)
			var teal := minf(color.g, color.b) > 0.50 and minf(color.g, color.b) - color.r > 0.18
			var rust := color.r > 0.65 and color.r - maxf(color.g, color.b) > 0.23
			if (teal if site.owning_player == 0 else rust):
				pixels += 1
	return pixels
