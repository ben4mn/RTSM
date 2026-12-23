extends "res://tools/test_occlusion_touch_orders.gd"
## Main and ScreenTouch with staged positions. No echo: the actual painted
## flank of a cavalry unit must be targetable when it is in front of a roof.

var _fighters: Array[Node2D] = []
var _attacks: Array[Node2D] = []
var _moves: Array[Vector2i] = []
var _enemy: UnitBase
var _worker: UnitBase
var _scout: UnitBase
var _site: Node2D


func _run() -> void:
	AudioManager.set_all_enabled(false)
	Input.emulate_mouse_from_touch = true
	GameManager.selected_civilization = CivilizationData.Civilization.CROWNLANDS
	GameManager.selected_opponent_civilization = GameManager.selected_civilization
	GameManager.selected_map_seed = 101
	GameManager.guided_opening_enabled = false
	get_window().size = Vector2i(844, 390)
	get_window().content_scale_size = get_window().size
	_main = load("res://scenes/main/main.tscn").instantiate()
	add_child(_main)
	for frame: int in 900:
		if _main.get("_building_placement") != null:
			break
		await get_tree().process_frame
	_main.set_process(false)
	_main.ai_controller.set_process(false)
	_main.ai_controller.get("_decision_timer").stop()
	_main.get_node("StrategyController").set_process(false)
	_map = _main.game_map
	_map.fog_of_war.set_process(false)
	_map.fog_of_war.reveal_all()
	_map.camera.set_process(false)
	_map.camera.position_smoothing_enabled = false
	_map.set("_user_zoom_override", true)
	_map.set("_touch_input_detected", true)
	_map.get_node("UnitOcclusionOverlay").set_process(false)
	_selection = _map.selection_mgr
	_selection.attack_command.connect(func(target: Node2D) -> void: _attacks.append(target))
	_selection.move_command.connect(func(tile: Vector2i) -> void: _moves.append(tile))
	_site = _map.sacred_site
	_site.set_process(false)
	var point := _site.global_position + Vector2(96, 0)
	GameManager.increase_population_cap(0, 40)
	GameManager.increase_population_cap(1, 40)
	for offset: int in [180, 220]:
		_fighters.append(_main._spawn_unit(UnitData.UnitType.INFANTRY, 0, point + Vector2(offset, 0)))
	_enemy = _main._spawn_unit(UnitData.UnitType.CAVALRY, 1, point)
	_worker = _main._player_units[0][0]
	_scout = _main._spawn_unit(UnitData.UnitType.SCOUT, 0, point + Vector2(280, 0))
	for unit: UnitBase in get_tree().get_nodes_in_group("units"):
		unit.set_process(false)
		unit.command_stop()
	var flank := _flank_offset()
	_expect(flank.is_finite(), "real cavalry art extends beyond the central body")
	if flank.is_finite():
		for zoom: float in [0.42, 1.25, 2.2]:
			_profile = "zoom %.2f" % zoom
			_map.camera.zoom = Vector2.ONE * zoom
			await _check_overlaps(point, flank)
			await _check_sacred()
	for failure: String in _failures:
		push_error("[FAIL] aim_overlap: " + failure)
	print("[aim_overlap] checks=%d failures=%d" % [_checks, _failures.size()])
	get_tree().quit(0 if _failures.is_empty() else 1)


func _flank_offset() -> Vector2:
	var sprite: Sprite2D = _enemy.get_node("UnitSprite")
	var ink := KingdomArt.ink_rect(sprite.texture)
	ink.position += sprite.get_rect().position
	for x: int in 25:
		for side: float in [-1.0, 1.0]:
			for y: int in range(20, 78):
				var local := ink.get_center() + ink.size * Vector2(side * (0.49 - x * 0.01), y * 0.01 - 0.5)
				if not sprite.is_pixel_opaque(local):
					continue
				var world := sprite.to_global(local)
				if not _selection._is_touch_on_unit_body(_enemy, world):
					return world - _enemy.global_position
	return Vector2.INF


func _army() -> void:
	_selection.select_many(_fighters)
	_attacks.clear()
	_moves.clear()
	await _frames(3)


func _check_overlaps(point: Vector2, flank: Vector2) -> void:
	_scout.global_position = point + Vector2(280, 0)
	_worker.global_position = point + Vector2(240, 0)
	_enemy.global_position = point - flank
	await _center(point)
	var screen := _selection._world_to_screen(point)
	for kind: String in ["watch_tower", "resource_camp"]:
		var building: BuildingBase = load("res://scenes/buildings/%s.tscn" % kind).instantiate()
		building.state = BuildingBase.State.ACTIVE
		_map.get_node("BuildingsContainer").add_child(building)
		building.set_process(false)
		var facade: Sprite2D = building.get_node("BuildingSprite")
		var wall := _opaque_point(facade, Vector2(0.73, 0.83))
		building.global_position += point - wall
		_expect(facade.global_position.y < _enemy.global_position.y and _selection._is_touch_on_building_facade(building, point), kind + " behind cavalry")
		await _army()
		await _tap(screen)
		_expect(_attacks == [_enemy] and _moves.is_empty() and _selection.selected == _fighters, kind + " edge attacks once with army intact")
		if kind == "watch_tower" and _map.camera.zoom.x >= 1.25:
			# Move the same opaque rider pixel behind the tower's upper roof.
			var roof := _opaque_point(facade, Vector2(0.15, 0.30))
			building.global_position += point - roof
			_expect(facade.global_position.y > _enemy.global_position.y, "roof is in front")
			await _army()
			await _tap(screen)
			_expect(_attacks.is_empty() and _moves.size() == 1 and _selection.selected == _fighters, "a rider covered by the roof, out of a thumb's reach, is not attacked")
		_enemy.global_position += Vector2(300, 0)
		await _army()
		await _tap(screen)
		_expect(_selection.selected == _fighters and _attacks.is_empty() and _moves.size() == 1, kind + " wall is ground for soldiers")
		building.free()
		_enemy.global_position = point - flank

	# Press beside the flank, within a worker's discovery radius, then
	# settle onto the rider. The 5 px correction remains a single tap.
	var zoom: float = _map.camera.zoom.x
	var drift := Vector2(signf(flank.x) * 5.0, 0)
	_worker.global_position = point + (drift - Vector2(0, 9)) / zoom
	await _army()
	var down := _selection._screen_to_world(screen + drift)
	_expect(_selection._get_node_at(down, true) == _worker and not _selection._is_touch_on_unit_body(_worker, down), "drift starts on soft worker hit")
	await _contact(screen + drift, true)
	await _contact(screen, false)
	_expect(_attacks == [_enemy] and _selection.selected == _fighters, "soft worker press yields to direct enemy release")

	_worker.global_position = point
	await _army()
	var recruit: Button = _main.hud.get("_unit_recruit_button")
	var button_center := recruit.get_global_rect().get_center()
	await _tap(screen)
	_expect(_attacks == [_enemy] and _moves.is_empty() and _selection.selected == _fighters, "flank over worker attacks once")
	_expect(recruit.is_visible_in_tree(), "Recruit + stays visible")
	await _tap(button_center)
	_expect(_main.hud.get_secondary_surface_name() == "recruit", "fresh tap at previous Recruit + opens recruiting")
	_main.hud.close_secondary_surface()
	await _frames(3)

	var tile: Vector2i = _map.world_to_tile(_enemy.global_position)
	await _army()
	await _contact(screen, true)
	_map.fog_of_war.fog_grid[tile.y][tile.x] = MapData.FogState.EXPLORED
	await _contact(screen, false)
	_expect(_attacks.is_empty() and _moves.size() == 1 and _selection.selected == _fighters, "fog on release invalidates enemy art")
	_map.fog_of_war.fog_grid[tile.y][tile.x] = MapData.FogState.VISIBLE
	await _army()
	_selection.set_unit_command_armed(true)
	await _tap(screen)
	_expect(_attacks.is_empty() and _moves.size() == 1 and _selection.selected == _fighters, "armed destination stays a move")
	_selection.set_unit_command_armed(false)
	if zoom >= 2.2:
		await _army()
		await _contact(screen, true)
		_enemy.set_state(UnitBase.State.DEAD)
		await _contact(screen, false)
		_expect(_attacks.is_empty() and _moves.size() == 1 and _selection.selected == _fighters, "death on release invalidates enemy art")


func _check_sacred() -> void:
	_enemy.global_position += Vector2(300, 0)
	_worker.global_position = _site.global_position + Vector2(400, 0)
	_scout.global_position = _site.global_position
	await _center(_site.global_position)
	var screen := _selection._world_to_screen(_site.global_position)
	await _army()
	await _tap(screen)
	_expect(_moves == [_site.tile_position] and _attacks.is_empty() and _selection.selected == _fighters, "center under Scout sends army to Sacred")
	await _army()
	var scout_art := _opaque_point(_scout.get_node("UnitSprite"), Vector2(0.3, 0.6))
	await _tap(_selection._world_to_screen(scout_art))
	_expect(_selection.selected == _fighters and _moves.size() == 1, "an own Scout is ground for soldiers")
	_selection.deselect_all()
	await _tap(screen)
	_expect(_selection.selected == [_scout], "ordinary discovery still finds Scout at center")


func _contact(screen: Vector2, down: bool) -> void:
	if down:
		_contact_id += 1
	var event := InputEventScreenTouch.new()
	event.index = _contact_id
	event.pressed = down
	event.position = get_viewport().get_final_transform() * screen
	Input.parse_input_event(event)
	await _frames(3)
