extends "res://tools/test_selected_unit_cues.gd"
## Staged real-scene comparison. Hold the same actors, targets, ground marks
## and health bars still while changing only the foreground foot brackets.

const Overlay := preload("res://scripts/ui/command_path_overlay.gd")
var fighters: Array[Node2D] = []
var original: Node2D
var center: Vector2


func _run() -> void:
	output_dir = OS.get_environment("AOEM_CAPTURE_UX_DIR")
	if output_dir.is_empty():
		output_dir = "res://output/crowd-cues"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output_dir))
	AudioManager.set_all_enabled(false)
	GameManager.guided_opening_enabled = false
	GameManager.selected_map_seed = 101
	GameManager.selected_civilization = CivilizationData.Civilization.CROWNLANDS
	GameManager.selected_opponent_civilization = CivilizationData.Civilization.VERDANT_LEAGUE
	GameManager.selected_population_limit = 80
	GameManager.clearer_player_markers = true
	GameManager.reduced_motion = true
	main = load("res://scenes/main/main.tscn").instantiate()
	add_child(main)
	for frame: int in 900:
		if main.get("_building_placement") != null:
			break
		await get_tree().process_frame
	_expect(main.get("_building_placement") != null, "Main initializes")
	if failures.is_empty():
		await _stage_armies()
		for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
			get_window().size = phone
			await _frames(3)
			if DisplayServer.get_name() != "headless":
				_expect(get_window().size == phone, "requested phone size " + str(phone))
			for zoom: float in [0.42, 0.60, 0.95]:
				await _check_view(phone, zoom)
		selection.deselect_all()
		_expect(_points().is_empty(), "deselection clears compact cues")
		main.free()
	var receipt := {"renderer": DisplayServer.get_name(), "assertions": assertions, "profiles": profiles, "failures": failures}
	FileAccess.open(output_dir.path_join("receipt.json"), FileAccess.WRITE).store_string(JSON.stringify(receipt, "  "))
	for failure: String in failures:
		push_error("[FAIL] crowd_cues: " + failure)
	if failures.is_empty():
		print("[PASS] crowd_cues: ", assertions, " checks")
	get_tree().quit(0 if failures.is_empty() else 1)


func _stage_armies() -> void:
	GameManager.set_process(false)
	main.set_process(false)
	map = main.get("game_map")
	map.set_process(false)
	selection = map.get("selection_mgr")
	overlay = map.get_node("CommandPaths")
	center = (map.get("sacred_site") as Node2D).global_position
	map.call("note_camera_interaction")
	for i: int in 28:
		var offset := Vector2((i % 5 - 2) * 26 + (i % 3) * 4 - 18, floori(i / 5.0) * 21 - 40 + i % 7)
		fighters.append(_unit(["infantry", "cavalry", "archer"][i % 3], 0, center + offset))
	for i: int in 8:
		enemies.append(_unit("infantry", 1, center + Vector2(58 + i % 2 * 24, i * 14 - 41)))
	_refresh_vision()
	# Let the veil upload this vision before freezing the battlefield.
	await _frames(4)
	main.process_mode = Node.PROCESS_MODE_DISABLED
	selection.select_many(fighters)
	(fighters[4] as UnitBase).command_attack(enemies[2])
	original = Node2D.new()
	original.z_index = overlay.z_index
	original.draw.connect(_draw_original_feet)
	original.hide()
	map.add_child(original)


func _check_view(phone: Vector2i, zoom: float) -> void:
	var camera: Camera2D = map.get("camera")
	camera.zoom = Vector2.ONE * zoom
	camera.position = center
	camera.reset_smoothing()
	camera.force_update_scroll()
	await _frames(2)
	var label := "%dx%d-%.2f" % [phone.x, phone.y, zoom]
	var previous := 12.0
	for count: int in range(1, fighters.size() + 1):
		selection.select_many(fighters.slice(0, count))
		var points := _points()
		_expect(points.size() == count * 8, label + " every friendly foot marked")
		if points.size() < 8:
			return
		var width := _screen_bounds(points.slice(0, 8)).size.x
		_expect(width <= previous + 0.01 and width >= previous - 0.65, label + " gradual resizing per casualty")
		if count <= 2 or zoom >= 0.90:
			_expect(absf(width - 12.0) < 0.01, label + " original size for small groups or close camera")
		elif count >= 12:
			_expect(width >= 6.5 and width <= 8.5, label + " compact hollow brackets at overview")
		previous = width
	var record := {"view": label, "width": previous}
	_expect(overlay.call("get_combat_target_cues") == [enemies[2].get_visual_position()], label + " target preserved")
	if DisplayServer.get_name() != "headless":
		await _compare_pixels(label, zoom, record)
	profiles.append(record)


## Baseline reproduces the original atlas draw at full size. The real overlay
## continues to draw the same attack target beneath both sets of foot marks.
func _draw_original_feet() -> void:
	var size := Overlay.FOOT_CELL.size / original.get_canvas_transform().x.length()
	for unit: UnitBase in fighters:
		var foot := original.to_local(unit.get_visual_position())
		original.draw_texture_rect_region(Overlay._cue_texture, Rect2(foot - size * 0.5, size), Overlay.FOOT_REGION)


func _capture(markers: bool, full_size: bool) -> Image:
	GameManager.clearer_player_markers = markers
	original.visible = full_size
	original.queue_redraw()
	overlay.queue_redraw()
	await _frames(2)
	await RenderingServer.frame_post_draw
	return get_viewport().get_texture().get_image()


func _compare_pixels(label: String, zoom: float, record: Dictionary) -> void:
	var actual := await _capture(true, false)
	var baseline := await _capture(false, true)
	var reference := await _capture(false, false)
	GameManager.clearer_player_markers = true
	_expect(actual.get_size() == get_window().size, label + " requested window raster")
	var ratio := float(actual.get_width()) / get_viewport().get_visible_rect().size.x
	var anchor := overlay.get_global_transform_with_canvas() * overlay.to_local(center)
	var area := Rect2(anchor - Vector2(110, 90), Vector2(220, 180))
	var before := _changed_pixels(baseline, reference, area, ratio)
	var after := _changed_pixels(actual, reference, area, ratio)
	record["full_pixels"] = before
	record["actual_pixels"] = after
	_expect(after > fighters.size() * 5, label + " brackets remain visible")
	if zoom < 0.90:
		_expect(after < before * 0.60, label + " at least 40% fewer overlaid pixels")
	else:
		_expect(_changed_pixels(actual, baseline, area, ratio) == 0, label + " unchanged detail view")
	for pair: Array in [["before", baseline], ["after", actual], ["reference", reference]]:
		_expect(pair[1].save_png(output_dir.path_join(label + "-" + pair[0] + ".png")) == OK, label + " image saved")
	print(label, " foot pixels ", before, " -> ", after)
