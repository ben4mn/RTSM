extends "res://tools/test_sacred_march.gd"
## Real HUD touch and Main dispatch with staged fighters. Run with a display
## to check actual marker spawns. Headless production skips all VFX nodes.

var _markers: Array[String] = []
var _rendered := DisplayServer.get_name() != "headless"


func _run() -> void:
	AudioManager.set_all_enabled(false)
	Input.emulate_mouse_from_touch = true
	SoloSave.set_process(false)
	child_entered_tree.connect(_record_marker)
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		GameManager.selected_match_mode = SkirmishData.MatchMode.STANDARD
		await _set_up_match(phone)
		get_window().content_scale_size = phone
		GameManager.increase_population_cap(0, 16)
		_clock = _hud.get("_sacred_site_button")
		_march = _hud.get("_sacred_march")
		_site = _map.get("sacred_site")
		_site.set_process(false)
		var army := await _stage(12)
		var tile: Vector2i = _map.world_to_tile(_site.global_position)
		_markers.clear()
		_check_refusals(tile, army)
		await _button(_clock)
		var camera: Camera2D = _map.get("camera")
		camera.zoom = Vector2.ONE * float(_map.get("_camera_zoom_min"))
		camera.force_update_scroll()
		await _button(_march)
		_expect(_march.disabled and "Sent" in _march.text, "HUD confirms the order")
		_expect(not _map.is_tile_visible_to_player(tile, 0), "order does not reveal the destination")
		for unit: UnitBase in army:
			_expect(unit.attack_move, "each fighter marches")
		_expect(_map.get_node("CommandPaths").get_display_route().is_empty(), "a group shows a line")
		if _rendered:
			_expect(_markers == ["attack"], "one touch confirmation for the whole formation")
			await _capture("order")
		await _tear_down_match()
	for failure: String in _failures:
		push_error("[FAIL] order_confirmation: " + failure)
	if _failures.is_empty():
		print("[PASS] order_confirmation rendered_spawns=", _rendered)
	get_tree().quit(0 if _failures.is_empty() else 1)


func _record_marker(child: Node) -> void:
	if child is VFX.OrderMarker:
		_markers.append(child.kind)


func _check_refusals(tile: Vector2i, army: Array[Node2D]) -> void:
	_selection.deselect_all()
	_expect(_main._on_touch_attack_move_command(tile) == 0, "no recipients")
	_selection.select_many(army)
	for unit: Node2D in army:
		unit.set_meta("network_id", unit.get_instance_id())
	NetworkSession.online = true
	NetworkSession.state = "playing"
	_expect(NetworkSession._socket == null, "disconnected fixture")
	_expect(_main._on_touch_attack_move_command(tile) == 0, "failed network send")
	_expect(_main._on_move_command(tile) == 0, "failed move")
	_main._on_queue_order_command(_site.global_position, null)
	_main._on_attack_command(_barracks)
	_expect(not _main._set_production_rally(_barracks, tile), "failed rally")
	NetworkSession.online = false
	NetworkSession.state = "idle"
	_expect(_markers.is_empty(), "no marker on synchronous refusal")
	for unit: UnitBase in army:
		unit.remove_meta("network_id")
		_expect(not unit.attack_move, "failed dispatch does not start movement")
