extends "res://tools/test_selected_unit_cues.gd"
## Controlled Main scene. Stage a cavalry column and a fight on its right.
## The same fixture records before/after frames on old and new renderers.

var riders: Array[Node2D] = []
var echoes: Node
var center: Vector2


func _run() -> void:
	output_dir = OS.get_environment("AOEM_CAPTURE_UX_DIR")
	if not output_dir.is_empty():
		DirAccess.make_dir_recursive_absolute(output_dir)
	get_window().content_scale_size = Vector2i(844, 390)
	get_window().content_scale_factor = 1.0
	GameManager.ui_scale = 1.0
	GameManager.audio_enabled = false
	AudioManager.apply_preferences()
	GameManager.selected_map_seed = 101
	GameManager.selected_map_archetype = 1
	GameManager.selected_match_mode = SkirmishData.MatchMode.STANDARD
	GameManager.guided_opening_enabled = false
	GameManager.selected_civilization = CivilizationData.Civilization.CROWNLANDS
	GameManager.selected_opponent_civilization = CivilizationData.Civilization.VERDANT_LEAGUE
	GameManager.clearer_player_markers = true
	GameManager.reduced_motion = true
	GameManager.reduced_flashes = true
	main = load("res://scenes/main/main.tscn").instantiate()
	add_child(main)
	for frame: int in 900:
		if main.get("_building_placement") != null:
			break
		await get_tree().process_frame
	_expect(main.get("_building_placement") != null, "Main initializes")
	if failures.is_empty():
		await _stage()
		for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
			get_window().size = phone
			await _frames(3)
			for zoom: float in [0.42, 1.20]:
				await _profile_formation(phone, zoom)
		await _selection_contracts()
		selection.deselect_all()
	main.queue_free()
	await _frames(3)
	if not output_dir.is_empty():
		var receipt := {"renderer": DisplayServer.get_name(), "profiles": profiles, "failures": failures}
		FileAccess.open(output_dir.path_join("receipt.json"), FileAccess.WRITE).store_string(JSON.stringify(receipt, "  "))
	for failure: String in failures:
		push_error("[FAIL] formation_clarity: " + failure)
	if failures.is_empty():
		print("[PASS] formation_clarity: ", assertions, " checks")
	get_tree().quit(0 if failures.is_empty() else 1)


func _stage() -> void:
	GameManager.set_process(false)
	main.set_process(false)
	(main.get("ai_controller") as Node).process_mode = Node.PROCESS_MODE_DISABLED
	map = main.get("game_map")
	map.set_process(false)
	map.call("note_camera_interaction")
	selection = map.get("selection_mgr")
	overlay = map.get_node("CommandPaths")
	echoes = map.get_node("UnitOcclusionOverlay")
	echoes.set_process(false)
	echoes.set("allow_headless_fixture", true)
	center = (map.get("sacred_site") as Node2D).global_position
	for unit: Node in get_tree().get_nodes_in_group("units"):
		unit.set_process(false)
	for offset: Vector2 in [Vector2(-60,-23), Vector2(-54,-10), Vector2(-34,-17), Vector2(-28,-3),
			Vector2(-46,11), Vector2(-23,19), Vector2(65,-21), Vector2(75,43)]:
		riders.append(_unit("cavalry", 0, center + offset))
	# Control pair on the right: one rider behind a rival, one rival behind a rider.
	enemies.append(_unit("cavalry", 1, center + Vector2(65,-11)))
	enemies.append(_unit("cavalry", 1, center + Vector2(75,33)))
	_wound(riders[2] as UnitBase, 0.22)
	_wound(riders[4] as UnitBase, 0.52)
	_wound(enemies[0], 0.58)
	_refresh_vision()
	await _frames(4)
	main.process_mode = Node.PROCESS_MODE_DISABLED
	selection.select_many(riders)


func _wound(unit: UnitBase, fraction: float) -> void:
	unit.hp = unit.max_hp * fraction
	unit.queue_redraw()


func _profile_formation(phone: Vector2i, zoom: float) -> void:
	var camera: Camera2D = map.get("camera")
	camera.zoom = Vector2.ONE * zoom
	camera.position = center + Vector2(0, -16)
	camera.reset_smoothing()
	camera.force_update_scroll()
	await _frames(2)
	echoes.call("_process", 0.11)
	await _frames(2)
	var tag := "%dx%d-%.2f" % [phone.x, phone.y, zoom]
	var full_bars := 0
	var wounded_bars := 0
	var thin_echoes := 0
	for rider: UnitBase in riders:
		if rider._health_bar.is_visible_in_tree():
			if rider.hp == rider.max_hp:
				full_bars += 1
			else:
				wounded_bars += 1
		var echo := rider.get_node_or_null("OccludedUnitEcho") as Sprite2D
		if echo != null and echo.is_visible_in_tree() and echo.self_modulate.g < 0.5:
			thin_echoes += 1
	_expect(_points().size() == 8 * riders.size(), tag + " retains all foot brackets")
	_expect(full_bars == 0 and wounded_bars == 2, tag + " only wounds display bars")
	_expect(enemies[0]._health_bar.is_visible_in_tree(), tag + " wounded enemy bar")
	_expect(thin_echoes > 0, tag + " companions have quiet contours")
	for actor: UnitBase in [riders[2], riders[6], enemies[1]]:
		var echo := actor.get_node_or_null("OccludedUnitEcho") as Sprite2D
		_expect(echo != null and echo.is_visible_in_tree() and echo.self_modulate.g == 1.0, tag + " critical and cross-team contours retain contrast")
	var record := {"view": tag, "full_bars": full_bars, "wounded_bars": wounded_bars, "quiet_echoes": thin_echoes}
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		_expect(image.get_size() == phone, tag + " native phone raster")
		if not output_dir.is_empty():
			_expect(image.save_png(output_dir.path_join(tag + ".png")) == OK, tag + " frame saved")
	profiles.append(record)


func _selection_contracts() -> void:
	var first := riders[0] as UnitBase
	_wound(first, 0.68)
	await _frames(3)
	_expect(first._health_bar.visible, "new wound reveals a bar")
	first.heal(first.max_hp)
	await _frames(3)
	_expect(first._health_bar.visible, "freshly healed bar remains through fade")
	first._update_sprite_motion(0.6)
	await _frames(3)
	_expect(not first._health_bar.visible, "full health recedes again")
	selection.select_many(riders.slice(0, 3))
	(riders[2] as UnitBase).current_state = UnitBase.State.DEAD
	selection._prune_stale_selection()
	echoes.call("_process", 0.11)
	await _frames(3)
	_expect(selection.selected.size() == 2 and first._health_bar.visible and (riders[1] as UnitBase)._health_bar.visible, "casualty restores both bars")
	selection.select_single(first)
	await _frames(3)
	_expect(first._health_bar.visible and not (riders[1] as UnitBase)._health_bar.visible, "single and deselected healthy bars")
	_expect((riders[4] as UnitBase)._health_bar.visible, "deselected wound remains visible")
