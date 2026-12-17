extends "res://tools/test_recruit_stability.gd"
## Actual screen contacts on More and Fall back. Stage combat, freeze the
## participants, then step their ordinary movement and check the wire request.

var _more: Button
var _back: Button
var _home: BuildingBase
var _requests := 0


func _run() -> void:
	AudioManager.set_all_enabled(false)
	Input.emulate_mouse_from_touch = true
	SoloSave.set_process(false)
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		_synthetic_notch = false
		await _set_up_match(phone)
		get_window().content_scale_size = phone
		GameManager.increase_population_cap(0, 40)
		GameManager.increase_population_cap(1, 10)
		_home = _main.get("_player_buildings")[0][0]
		_more = _hud.get("_unit_more_button")
		_back = _hud.get("_unit_fall_back_button")
		_hud.unit_fall_back_requested.connect(func(_id: int) -> void: _requests += 1)
		_selection.attack_move_command.connect(func(_tile: Vector2i) -> void: _orders += 1)
		await _guards()
		if phone.x == 667:
			await _loopback()
		for scale: float in [1.0, 1.15]:
			GameManager.ui_scale = scale
			get_window().content_scale_factor = scale
			_synthetic_notch = scale > 1.0
			await _frames(6)
			await _combat()
		await _tear_down_match()
	for failure: String in _failures:
		push_error("[FAIL] fall_back: " + failure)
	if _failures.is_empty():
		print("[PASS] fall_back: combat withdrawal, casualty and contact guards, loopback Move and receipt at both phone sizes and scales")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _stage() -> Array[Node2D]:
	var troops: Array[Node2D] = []
	for type: int in [UnitData.UnitType.INFANTRY, UnitData.UnitType.ARCHER, UnitData.UnitType.CAVALRY]:
		var unit: UnitBase = _main._spawn_unit(type, 0, _map.sacred_site.global_position + Vector2(4 * troops.size(), 0))
		unit.set_process(false)
		troops.append(unit)
	_selection.select_many(troops)
	_controller._refresh(true)
	await _frames(5)
	_requests = 0
	return troops


func _contact(point: Vector2, down: bool, canceled: bool = false) -> void:
	if down:
		_contact_id += 1
	var event := InputEventScreenTouch.new()
	event.index = _contact_id
	event.position = get_viewport().get_final_transform() * point
	event.pressed = down
	event.canceled = canceled
	Input.parse_input_event(event)
	await _frames(3)


func _check_plate() -> void:
	var safe: Rect2 = _hud.get_world_safe_rect()
	var bounds := _back.get_global_rect()
	_expect(_back.is_visible_in_tree() and safe.encloses(bounds) and bounds.size.x >= 48 and bounds.size.y >= 48, "visible retreat plate in " + str(safe))
	for control: Control in [_hud.selection_panel, _hud.minimap_bg, _hud._advanced_command_panel, _overview.rail]:
		_expect(not bounds.intersects(control.get_global_rect()), "clear of " + str(control.name))
	for rect: Rect2 in _overview.get_visible_bounds():
		_expect(not bounds.intersects(rect), "clear of the strategy controls")
	for line: String in _back.text.split("\n"):
		var width := _back.get_theme_font("font").get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, _back.get_theme_font_size("font_size")).x
		_expect(width + _back.get_theme_stylebox("normal").get_minimum_size().x <= bounds.size.x, "readable text " + line)


func _combat() -> void:
	var troops := await _stage()
	var enemy: UnitBase = _main._spawn_unit(UnitData.UnitType.INFANTRY, 1, _map.sacred_site.global_position + Vector2(18, 0))
	enemy.set_process(false)
	var reserve: UnitBase = _main._spawn_unit(UnitData.UnitType.INFANTRY, 0, _map.sacred_site.global_position + Vector2(-18, 0))
	reserve.set_process(false)
	_main._update_fog_of_war()
	for fighter: UnitBase in troops + [reserve]:
		fighter.command_attack(enemy)
		_expect(fighter.current_state == UnitBase.State.ATTACKING and fighter.attack_target == enemy, "fighting before retreat")
	var rally: Vector2 = _map.sacred_site.global_position
	_barracks.set_rally_point(rally)
	_home.set_rally_point(rally)
	_map.camera.position = rally
	_map.camera.reset_smoothing()
	var camera: Vector2 = _map.camera.position
	_expect(not _back.visible, "hidden on field")
	await _button(_more)
	_check_plate()
	var bounds := _back.get_global_rect()
	_expect(_back.text.contains("Fall back") and "Town Center" in _back.accessibility_name, "clear action and destination")
	await _contact(bounds.get_center(), true)
	troops.pop_front().take_damage(10000)
	await _frames(5)
	_expect(_selection.selected == troops and _back.get_global_rect() == bounds and _requests == 0, "stable target during casualty")
	await _contact(bounds.get_center(), false)
	_expect(_requests == 1 and _back.disabled and "Sent 2" in _back.text and _back.get_global_rect() == bounds, "one order and receipt for survivors")
	_check_plate()
	await _tap(bounds.get_center())
	_expect(_requests == 1 and _orders == 0 and not _selection.unit_command_armed, "second tap stays on receipt")
	_expect(_map.camera.position == camera and _selection.selected == troops and reserve.attack_target == enemy, "camera, selection and other fighters unaffected")
	_expect(_home.rally_point == rally and _barracks.rally_point == rally, "future rallies stay put")
	for fighter: UnitBase in troops:
		_check_move(fighter)
		var start := fighter.global_position
		for tick: int in 120:
			fighter._process(1.0 / 60.0)
		_expect(fighter._force_move_active and fighter.attack_target == null and fighter.global_position.distance_to(start) > 24.0, "leaves the fight under ordinary movement")
	print("FALL_BACK_TOUCH ", _profile, " scale=", GameManager.ui_scale, " safe=", _hud.get_world_safe_rect(), " action=", bounds, " survivors=", troops.size())
	troops.pop_front().take_damage(10000)
	await _frames(4)
	_expect(_back.is_visible_in_tree() and _back.disabled, "receipt survives another casualty")
	await _tap(bounds.get_center())
	_expect(_orders == 0 and _requests == 1 and troops.front()._force_move_active, "repeat after casualty is still inert")
	if GameManager.ui_scale > 1.0:
		await get_tree().create_timer(1.5, true, false, true).timeout
		_expect(not _back.visible, "receipt expires")


func _check_move(fighter: UnitBase) -> void:
	_expect(fighter.current_state == UnitBase.State.MOVING and fighter._force_move_active and not fighter.attack_move and fighter.attack_target == null, "ordinary force-move")
	var goal: Vector2i = _map.world_to_tile(fighter.move_target)
	var town := Rect2i(_map.world_to_tile(_home.global_position), _home.footprint)
	_expect(_map.is_tile_walkable(goal) and not town.has_point(goal) and town.grow(4).has_point(goal), "legal slot near home")
	_expect(fighter.get_remaining_navigation_path().size() > 1, "real path home")


func _guards() -> void:
	var troops := await _stage()
	var scout: UnitBase = _main._spawn_unit(UnitData.UnitType.SCOUT, 0, _home.global_position)
	scout.set_process(false)
	var worker: UnitBase = _main.get("_player_units")[0][0]
	for group: Array in [[worker], [scout], [worker, troops[0]], [troops[1], scout]]:
		var selection: Array[Node2D] = []
		selection.assign(group)
		_selection.select_many(selection)
		await _button(_more)
		_expect(not _back.visible, "no worker, Scout or mixed selection")
	_selection.select_many(troops)
	_home.state = BuildingBase.State.CONSTRUCTING
	_main._on_selection_changed(troops)
	await _button(_more)
	_expect(not _back.visible, "a foundation is no refuge")
	_home.state = BuildingBase.State.ACTIVE
	_selection.select_many(troops)
	await _button(_more)
	var point := _back.get_global_rect().get_center()
	await _contact(point, true)
	await _contact(point, false, true)
	await _contact(point, true)
	await _contact(point + Vector2(0, -80), false)
	await _contact(point, true)
	_selection.select_many(troops)
	await _contact(point, false)
	_expect(_requests == 0 and not _back.visible, "cancel, drag off and same-group reselection")
	await _button(_more)
	await _contact(point, true)
	_selection.select_single(worker)
	await _contact(point, false)
	_expect(_requests == 0 and not _back.visible and not worker._force_move_active, "stale release cannot order a worker")
	_selection.select_many(troops)
	await _button(_more)
	await _contact(point, true)
	_hud.set_placement_mode(true, "House")
	_hud.set_placement_mode(false)
	await _contact(point, false)
	_expect(not _back.visible and _requests == 0, "placement retires the held order")
	await _button(_more)
	await _contact(point, true)
	_hud.set_ui_modal_state(_hud.UIModalState.PAUSE_MENU)
	_hud.set_ui_modal_state(_hud.UIModalState.NONE)
	await _contact(point, false)
	_expect(not _back.visible and _requests == 0, "pause retires the held order")
	await _button(_more)
	await _contact(point, true)
	_home.state = BuildingBase.State.DESTROYED
	await _contact(point, false)
	_expect(_back.disabled and "not sent" in _back.text and not troops[0]._force_move_active, "lost town invalidates the stale destination")
	_home.state = BuildingBase.State.ACTIVE
	_selection.select_single(troops[0])
	await _button(_more)
	await _contact(point, true)
	troops[0].take_damage(10000)
	await _frames(4)
	await _contact(point, false)
	_expect(not _back.visible and _selection.selected.is_empty() and _requests == 1, "loss of last fighter retires the contact")


func _loopback() -> void:
	var troops := await _stage()
	var authority := preload("res://scripts/network/network_match.gd").new()
	_main.add_child(authority)
	authority.main = _main
	authority.game_map = _map
	authority._register_server_entities()
	var server := TCPServer.new()
	var client := WebSocketPeer.new()
	var peer := WebSocketPeer.new()
	if server.listen(0, "127.0.0.1") != OK or client.connect_to_url("ws://127.0.0.1:%d" % server.get_local_port()) != OK:
		_expect(false, "local socket setup")
		return
	var accepted := false
	for frame: int in 200:
		client.poll()
		if not accepted and server.is_connection_available():
			accepted = peer.accept_stream(server.take_connection()) == OK
		if accepted:
			peer.poll()
		if client.get_ready_state() == WebSocketPeer.STATE_OPEN and peer.get_ready_state() == WebSocketPeer.STATE_OPEN:
			break
		await get_tree().process_frame
	NetworkSession.set_process(false)
	NetworkSession.online = true
	NetworkSession.state = "playing"
	NetworkSession._socket = client
	await _button(_more)
	await _button(_back)
	await _tap(_back.get_global_rect().get_center())
	for frame: int in 100:
		client.poll()
		peer.poll()
		if peer.get_available_packet_count() > 0:
			break
		await get_tree().process_frame
	_expect(_requests == 1 and "Sent 3" in _back.text and peer.get_available_packet_count() == 1, "exactly one client request")
	var packet: Dictionary = {}
	if peer.get_available_packet_count() == 1:
		packet = JSON.parse_string(peer.get_packet().get_string_from_utf8())
		var goal: Vector2i = _map.world_to_tile(Vector2(packet.position[0], packet.position[1]))
		var town := Rect2i(_map.world_to_tile(_home.global_position), _home.footprint)
		_expect(packet.command == "move" and packet.ids == NetworkSession.selection_ids(troops).map(func(id: int) -> float: return float(id)), "ordinary move packet for these fighters")
		_expect(_map.is_tile_walkable(goal) and not town.has_point(goal) and town.grow(3).has_point(goal), "packet near home")
		print("FALL_BACK_LOOPBACK ", packet)
	NetworkSession._socket = null
	await _button(_more)
	await _button(_back)
	_expect("not sent" in _back.text, "no success receipt on a disconnected client")
	for fighter: UnitBase in troops:
		_expect(not fighter._force_move_active and fighter.current_state == UnitBase.State.IDLE, "no client simulation")
	NetworkSession.online = false
	NetworkSession.state = "idle"
	NetworkSession.set_process(true)
	client.close()
	peer.close()
	server.stop()
	_expect(authority.execute_command(0, packet).is_empty(), "authority accepts ordinary move")
	for fighter: UnitBase in troops:
		_check_move(fighter)
	authority.free()
