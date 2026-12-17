extends "res://tools/test_recruit_stability.gd"
## Real touch dispatch and ordinary movement code in Main. Stage the troops,
## public clock and camera. Never grant vision or select through the fog.

var _clock: Button
var _march: Button
var _site: Node2D
var _requests := 0
var _views := 0


func _run() -> void:
	AudioManager.set_all_enabled(false)
	Input.emulate_mouse_from_touch = true
	SoloSave.set_process(false)
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		_synthetic_notch = false
		GameManager.selected_match_mode = SkirmishData.MatchMode.STANDARD
		await _set_up_match(phone)
		get_window().content_scale_size = phone
		GameManager.increase_population_cap(0, 40)
		_clock = _hud.get("_sacred_site_button")
		_march = _hud.get("_sacred_march")
		_site = _map.get("sacred_site")
		_site.set_process(false)
		_hud.sacred_march_requested.connect(func() -> void: _requests += 1)
		_hud.sacred_site_pressed.connect(func() -> void: _views += 1)
		_selection.attack_move_command.connect(func(_target: Vector2i) -> void: _orders += 1)
		await _frames(5)
		await _check_journey()
		_site.owning_player = 1
		_site.state = 2
		_main._refresh_sacred_site_status()
		await _check_clock_anchor()
		await _check_invalidations()
		if phone.x == 667:
			await _check_network()
		await _check_notch()
		await _tear_down_match()
	for failure: String in _failures:
		push_error("[FAIL] sacred_march: " + failure)
	if _failures.is_empty():
		print("[PASS] sacred_march: clock, touch, fog, casualties, loopback attack-move, order isolation and notched geometry on both phone sizes")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _stage(count: int) -> Array[Node2D]:
	var army: Array[Node2D] = []
	for index: int in count:
		var type := UnitData.UnitType.ARCHER if index % 2 else UnitData.UnitType.INFANTRY
		var unit: UnitBase = _main._spawn_unit(type, 0, _barracks.global_position + Vector2(100 + index * 4, 0))
		unit.set_process(false)
		army.append(unit)
	_selection.select_many(army)
	_controller._refresh(true)
	await _frames(5)
	_requests = 0
	_views = 0
	return army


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


func _check_journey() -> void:
	_expect(not _clock.is_visible_in_tree(), "quiet opening stays quiet until fighters are selected")
	var army := await _stage(21)
	var tile: Vector2i = _map.world_to_tile(_site.global_position)
	@warning_ignore("integer_division")
	_expect(tile == Vector2i(MapData.MAP_WIDTH / 2, MapData.MAP_HEIGHT / 2) and _site.victory_enabled, "public minimap center, never a flank shrine")
	var fog: FogManager = _map.fog_of_war
	var initial: int = fog.fog_grid[tile.y][tile.x]
	_expect(initial == MapData.FogState.UNEXPLORED, "unseen destination setup")
	_expect(_clock.is_visible_in_tree() and not _march.visible, "quiet neutral clock appears with fighters")
	var corner := _clock.get_global_rect().end - Vector2(3, 6)
	await _tap(corner)
	_expect(_map.camera.position.distance_to(_site.global_position) < 1.0 and _march.is_visible_in_tree(), "view centers public ring and exposes March")
	await _tap(corner)
	_expect(_views == 2 and _requests == 0 and _orders == 0 and _selection.selected == army and not army[0].attack_move, "repeating the edge of the locator only views")
	_expect(_march.text.contains("21") and "Sacred" in _march.accessibility_name and "Attack-move" in _march.accessibility_name, "explicit target and fighter count")
	var bounds := _march.get_global_rect()
	await _contact(bounds.get_center(), true)
	_expect(_march.button_pressed, "March owns contact")
	for loss: int in 2:
		army.pop_front().take_damage(10000)
		await _frames(5)
		_expect(_march.button_pressed and _march.get_global_rect() == bounds and _march.text.contains(str(army.size())), "survivors keep their target and update count")
	await _contact(bounds.get_center(), false)
	_expect(_requests == 1 and _selection.selected == army and not _selection.unit_command_armed, "one order for 19 survivors")
	var inside := 0
	for unit: UnitBase in army:
		_expect(unit.attack_move and not unit._force_move_active, "ordinary attack-move on every fighter")
		if unit.move_target.distance_to(_site.global_position) <= _site.get_capture_radius_world():
			inside += 1
	_expect(inside == army.size() and _march.disabled and "Sent" in _march.text and "19" in _march.text, "formation at Sacred, inert sent receipt")
	await _tap(bounds.get_center())
	_expect(_requests == 1 and _orders == 0 and _selection.selected == army, "repeat cannot restart or leak to world")
	_expect(fog.fog_grid[tile.y][tile.x] == initial and not _barracks.has_custom_rally_point(), "unchanged fog and future rally")
	print("MARCH_TOUCH ", _profile, " camera=", _map.camera.position, " ring=", inside, " requests=", _requests, " rect=", bounds)


## Players aim for the visible clock before selecting their army. Its old
## center must still be a view contact, never a march or a world destination.
func _check_clock_anchor() -> void:
	var original := _selection.selected.duplicate()
	_selection.deselect_all()
	_controller._refresh(true)
	await _frames(4)
	var before := _clock.get_global_rect()
	var views := _views
	var requests := _requests
	var sequence: int = NetworkSession._sequence
	_expect(_clock.is_visible_in_tree() and not _march.visible, "public clock without an army")
	if NetworkSession.is_client():
		_selection.select_many(original)
	else:
		await _button(_overview.rail.get_node("ArmyButton"))
	await _frames(3)
	var selected := _selection.selected.duplicate()
	_expect(not selected.is_empty() and not _march.visible and _clock.get_global_rect().is_equal_approx(before), "Army keeps the clock in place")
	await _tap(before.get_center())
	_expect(_views == views + 1 and _march.visible and not _march.disabled and _selection.selected == selected, "old clock center views and preserves fighters")
	_expect(_orders == 0 and _requests == requests and NetworkSession._sequence == sequence, "old clock center sends no command")
	_expect(_clock.get_global_rect().is_equal_approx(before) and not _march.get_global_rect().intersects(before), "March opens beside the unchanged locator")
	print("CLOCK_ANCHOR ", _profile, " safe=", _hud.get_world_safe_rect(), " online=", NetworkSession.is_client(), " before=", before, " after=", _clock.get_global_rect())
	_selection.select_many(original)
	await _frames(3)


func _check_invalidations() -> void:
	var troops := await _stage(2)
	await _button(_clock)
	var point := _march.get_global_rect().get_center()
	# The ordinary next ground tap after View remains a map command.
	await _tap(get_viewport().get_visible_rect().get_center() + Vector2(-108, 0))
	_expect(_orders == 1 and _requests == 0 and not _march.visible and _selection.selected == troops, "quick view then map gesture still routes to the map")
	_orders = 0
	_main._stop_selected_units()
	await _button(_clock)
	await _contact(point, true)
	await _contact(point, false, true)
	_expect(_requests == 0 and not troops.front().attack_move, "OS cancellation")
	await _button(_clock)
	await _contact(point, true)
	await _contact(point + Vector2(0, 64), false)
	_expect(_requests == 0 and not troops.front().attack_move, "dragging off the button cancels the order")
	await _button(_clock)
	await _contact(point, true)
	_selection.select_many(troops)
	await _contact(point, false)
	_expect(_requests == 0 and not _march.visible, "same-roster replacement retires held order")
	await _button(_clock)
	await _contact(point, true)
	_hud.set_placement_mode(true, "House")
	_hud.set_placement_mode(false)
	await _contact(point, false)
	_expect(_requests == 0 and not _march.visible, "placement transition cancels")
	await _button(_hud.get("_unit_recruit_button"))
	await _button(_clock)
	_expect(not _march.visible and _hud.get_secondary_surface_name() == "recruit", "Recruit keeps its own rally controls")
	await _button(_hud.get("_unit_recruit_button"))
	await _button(_hud.get("_unit_more_button"))
	await _button(_clock)
	_expect(not _march.visible and _hud.get_secondary_surface_name() == "more", "view does not usurp More")
	await _button(_hud.get("_unit_attack_move_button"))
	await _button(_clock)
	_expect(not _march.visible and _selection.unit_command_armed, "an armed destination keeps priority")
	_main._clear_armed_unit_commands()
	await _button(_clock)
	await _contact(point, true)
	_hud.set_ui_modal_state(_hud.UIModalState.PAUSE_MENU)
	_hud.set_ui_modal_state(_hud.UIModalState.NONE)
	await _contact(point, false)
	_expect(_requests == 0 and not _march.visible, "pause transition cannot revive the old contact")
	await _button(_clock)
	await _contact(point, true)
	for unit: UnitBase in troops:
		unit.take_damage(10000)
	await _frames(4)
	await _contact(point, false)
	_expect(_requests == 0 and not _march.visible and _selection.selected.is_empty(), "last fighter gone")
	_site.configure_match_mode(SkirmishData.MatchMode.QUICK_CONTROL)
	_site.owning_player = 1
	_site.state = 2
	_site.clock_ticking = true
	_main._refresh_sacred_site_status()
	var soldier: UnitBase = (await _stage(1)).front()
	var scout: UnitBase = _main._spawn_unit(UnitData.UnitType.SCOUT, 0, _site.global_position)
	scout.set_process(false)
	var worker: UnitBase = _main.get("_player_units")[0][0]
	for group: Array in [[worker], [scout], [soldier, worker], [scout, soldier], [_barracks]]:
		var chosen: Array[Node2D] = []
		chosen.assign(group)
		_selection.select_many(chosen)
		await _button(_clock)
		_expect(_selection.selected == chosen and not _march.visible and _requests == 0, "no worker, Scout, mixed or producer order")
	_selection.select_single(soldier)
	await _button(_clock)
	await _button(_march)
	_expect(_requests == 1 and soldier.attack_move and not scout.attack_move and _selection.selected == [soldier], "crowded rival ring does not select the Scout")


func _check_short_rail() -> void:
	var logical := get_viewport().get_visible_rect().size
	var narrow := Rect2((logical.x - 460.0) * 0.5, 0, 460.0, logical.y)
	await _button(_clock)
	_expect(_march.visible and "March" in _clock.accessibility_name and "March" in _clock.tooltip_text, "normal rail advertises March")
	# A theme minimum can leave a full-size rectangle on a hidden button.
	_march.custom_minimum_size = Vector2(48, 48)
	_hud.apply_mobile_layout(logical, narrow)
	await _frames(3)
	_hud.apply_mobile_layout(logical, narrow)
	await _button(_clock)
	_expect(_clock.is_visible_in_tree() and "Tap to view" in _clock.accessibility_name and "March" not in _clock.accessibility_name and "March" not in _clock.tooltip_text, "short rail describes only the available locator")
	_expect(_march.size.x >= 48 and not _march.visible and _requests == 0, "stale button size cannot offer a command")
	_march.custom_minimum_size = Vector2.ZERO
	_hud._apply_mobile_layout_for_current_viewport()
	await _frames(3)
	_expect(not _march.visible and "March" in _clock.accessibility_name and "March" in _clock.tooltip_text, "restored space updates cues without opening an order")
	await _button(_clock)
	_expect(_march.visible and not _march.disabled and _requests == 0, "fresh view offers March after layout recovery")


func _check_notch() -> void:
	await _stage(3)
	_hud._update_resource_display({"food": 99999, "wood": 99999, "gold": 99999})
	_hud.update_population(120, 120)
	await _check_short_rail()
	for scale: float in [1.0, 1.15]:
		GameManager.ui_scale = scale
		get_window().content_scale_factor = scale
		_synthetic_notch = true
		await _frames(6)
		await _check_clock_anchor()
		await _button(_clock)
		var safe: Rect2 = _hud.get_world_safe_rect()
		var target := _march.get_global_rect()
		_expect(_march.is_visible_in_tree() and safe.encloses(target) and target.size.x >= 48 and target.size.y >= 48, "notched target " + str(target))
		for control: Control in [_hud.get("top_bar"), _hud.get("_pause_button"), _clock]:
			_expect(safe.encloses(control.get_global_rect()) and not target.intersects(control.get_global_rect()), "clear of " + str(control.name))
		_expect(not _clock.get_global_rect().intersects(_hud.top_bar.get_global_rect()), "clock stays clear of full resource counters")
		for line: String in _march.text.split("\n"):
			var available := target.size.x - _march.get_theme_stylebox("normal").get_minimum_size().x
			_expect(_march.get_theme_font("font").get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, _march.get_theme_font_size("font_size")).x <= available, "March caption fits " + line)
		var label: Label = _hud.get("_sacred_site_label")
		for phase: String in ["neutralizing", "holding", "contested", "unguarded", "capturing"]:
			_hud.update_sacred_site_status({"phase": phase, "owner": 1, "capture_progress": 0.99, "clock_ticking": phase == "holding", "draining": phase != "capturing", "remaining": 299.8})
			await _frames(2)
			_expect(_march.get_global_rect() == target and _march.is_visible_in_tree(), "changing clock keeps March fixed")
			for line: String in label.text.split("\n"):
				_expect(label.get_theme_font("font").get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size")).x <= label.size.x + 0.1, "clock fits " + line)
			_expect(_clock.get_global_rect().encloses(label.get_global_rect()), "no clock overflow " + label.text)
		print("MARCH_FIT ", _profile, " scale=", scale, " safe=", safe, " clock=", _clock.get_global_rect(), " action=", target)
		await _contact(target.get_center(), true)
		_synthetic_notch = false
		_hud._apply_mobile_layout_for_current_viewport()
		await _contact(target.get_center(), false)
		_expect(_requests == 0 and not _march.visible, "a changed safe area cancels the held target")
		_synthetic_notch = true
		await _button(_clock)
		await _button(_march)
		_expect(_requests == 1 and _selection.selected.size() == 3 and _selection.selected[0].attack_move, "fresh notched tap reaches the fighters")
		_expect(_march.is_visible_in_tree() and _march.disabled and _march.get_global_rect() == target and "Sent" in _march.text, "notched receipt remains at the tap location")
		await _tap(target.get_center())
		_expect(_requests == 1 and _orders == 0, "repeat on notched receipt never reaches the map")
		_requests = 0
		_synthetic_notch = false


## Inspect the real client packet on a private loopback socket, then feed it
## through the existing authority. No remote service or client-side movement.
func _check_network() -> void:
	var troops := await _stage(3)
	var authority := preload("res://scripts/network/network_match.gd").new()
	_main.add_child(authority)
	authority.main = _main
	authority.game_map = _map
	authority._register_server_entities()
	var server := TCPServer.new()
	var client := WebSocketPeer.new()
	var peer := WebSocketPeer.new()
	if server.listen(0, "127.0.0.1") != OK or client.connect_to_url("ws://127.0.0.1:%d" % server.get_local_port()) != OK:
		_expect(false, "loopback setup")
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
	await _check_clock_anchor()
	await _button(_clock)
	await _button(_march)
	await _tap(_march.get_global_rect().get_center())
	for frame: int in 100:
		client.poll()
		peer.poll()
		if peer.get_available_packet_count() > 0:
			break
		await get_tree().process_frame
	_expect(_requests == 1 and "Sent" in _march.text and peer.get_available_packet_count() == 1, "one request across repeated contact")
	var packet: Dictionary = {}
	if peer.get_available_packet_count() == 1:
		packet = JSON.parse_string(peer.get_packet().get_string_from_utf8())
		var world := _site.global_position
		_expect(packet.command == "attack_move" and packet.position == [world.x, world.y] and packet.ids == NetworkSession.selection_ids(troops).map(func(id: int) -> float: return float(id)), "standard attack_move packet for this selection only")
		print("MARCH_LOOPBACK ", packet)
	NetworkSession._socket = null
	await _button(_clock)
	await _button(_march)
	_expect("Not" in _march.text and _selection.selected == troops, "disconnection does not claim success")
	for unit: UnitBase in troops:
		_expect(not unit.attack_move, "no client-side simulation")
	NetworkSession.online = false
	NetworkSession.state = "idle"
	NetworkSession.set_process(true)
	client.close()
	peer.close()
	server.stop()
	_expect(authority.execute_command(0, packet).is_empty(), "authority accepts ordinary packet")
	for unit: UnitBase in troops:
		_expect(unit.attack_move and unit.move_target.distance_to(_site.global_position) < _site.get_capture_radius_world(), "authority marches to the ring")
	authority.free()
