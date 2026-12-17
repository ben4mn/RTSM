extends "res://tools/test_field_rally.gd"
## Touch the real controls against a frozen match. The phone captures use
## the inherited AOEM_CAPTURE_UX_DIR helper. Only loopback receives requests.

func _run() -> void:
	AudioManager.set_all_enabled(false)
	Input.emulate_mouse_from_touch = true
	# The normal 844-wide content scale expands to 844×474 in a 667×375
	# window. Also exercise a 667-wide logical canvas and its raised tray.
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		for enlarged: bool in [false, true]:
			await _profile_case(phone, enlarged, false)
			if phone.x == 667:
				await _profile_case(phone, enlarged, true)
	_finish("rally_destination")


func _profile_case(phone: Vector2i, enlarged: bool, narrow: bool) -> void:
	_synthetic_notch = false
	await _set_up_match(phone)
	if narrow:
		get_window().content_scale_size = phone
		_profile += "-native"
	if enlarged:
		_synthetic_notch = not narrow
		get_window().content_scale_factor = 1.15
		GameManager.ui_scale = 1.15
		_profile += "-large"
	await _frames(4)
	if narrow:
		var expected_width := float(phone.x) / GameManager.ui_scale
		_expect(absf(get_viewport().get_visible_rect().size.x - expected_width) < 1, "narrow logical width")
	await _destinations(phone.x == 844 and not enlarged)
	await _tear_down_match()


func _check_marker(label: Label, expected: String, bounds: Rect2) -> void:
	_expect(label.is_visible_in_tree() and label.text == expected, "expected " + expected + ", got " + label.text)
	_expect(label.mouse_filter == Control.MOUSE_FILTER_IGNORE and bounds.encloses(label.get_global_rect()), "noninteractive marker inside existing bounds")
	var text_size := label.get_theme_font("font").get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size"))
	var available := label.size - label.get_theme_stylebox("normal").get_minimum_size()
	_expect(text_size.x <= available.x and text_size.y <= available.y, "unclipped marker " + expected)


func _open_full() -> void:
	_overview.surface_requested.emit("army")
	await _frames(5)
	await _button(_overview._recruit_tab)
	await _frames(5)


func _destinations(check_client: bool) -> void:
	var fighter: UnitBase = _main.call("_spawn_unit", WARRIOR, 0, _map.tile_to_world(Vector2i(39, 37)))
	fighter.set_process(false)
	_selection.select_single(fighter)
	_controller.call("_refresh", true)
	var launcher: Button = _hud.get("_unit_recruit_button")
	await _button(launcher)
	var row := _overview._field_rally
	_home = row.find_child("FieldRallyHome", true, false)
	_army_spot = row.find_child("FieldRallyArmyspot", true, false)
	_sacred = row.find_child("FieldRallySacred", true, false)
	_receipt = row.find_child("RallyReceipt", true, false)
	var marker: Label = row.find_child("RallyDestination", true, false)
	await _frames(4)
	var bounds := row.get_global_rect()
	var paid := _field_targets(_overview._field_tiles)
	var targets := [_home.get_global_rect(), _army_spot.get_global_rect(), _sacred.get_global_rect()]
	_check_rally_geometry()
	_expect(bounds.size.y == 54, "existing 48px row plus panel margins")
	_check_marker(marker, "Local", bounds)
	await _button(_army_spot)
	fighter.global_position = _map.tile_to_world(Vector2i(42, 38))
	_overview._field_rally_until_msec = 1
	_controller.call("_refresh", true)
	await _frames(3)
	_check_marker(marker, "Fixed", bounds)
	_expect(marker.accessibility_name.contains("39,37"), "fixed location survives army movement")
	await _button(_home)
	_check_marker(marker, "Home", bounds)
	await _button(_sacred)
	_overview._field_rally_until_msec = 1
	_controller.call("_refresh", true)
	await _frames(3)
	_check_marker(marker, "Sacred", bounds)
	await _button(launcher)
	await _button(launcher)
	await _frames(4)
	_check_marker(marker, "Sacred", bounds)
	await _capture("rally-field-sacred")
	var spare := _producer(BuildingData.BuildingType.ARCHERY_RANGE)
	spare.start_construction()
	_controller.call("_refresh", true)
	await _frames(3)
	_check_marker(marker, "Sacred", bounds)
	spare.complete_instantly()
	_controller.call("_refresh", true)
	await _frames(3)
	_check_marker(marker, "Mixed", bounds)
	await _capture("rally-field-mixed")
	_expect(bounds == row.get_global_rect() and targets == [_home.get_global_rect(), _army_spot.get_global_rect(), _sacred.get_global_rect()] and paid == _field_targets(_overview._field_tiles), "no tap target moved")
	await _inspect_mixed(marker, spare)
	var first: Dictionary = _overview._producer_rows[_barracks.get_instance_id()]
	var other: Dictionary = _overview._producer_rows[spare.get_instance_id()]
	_check_marker(first.rally_status, "Rally · Sacred · 1 of 2 buildings", first.training.get_global_rect())
	await _capture("rally-full-split")
	await _button(_overview._next_producer)
	_check_marker(other.rally_status, "Rally · Local · 1 of 2 buildings", other.training.get_global_rect())
	await _button(other.sacred)
	_check_marker(other.rally_status, "Rally · Sacred", other.training.get_global_rect())
	_expect(other.paid.visible and not other.rally_status.get_global_rect().intersects(other.paid.get_global_rect()), "destination remains distinct from receipt")
	_overview._feedback_until_msec = 1
	_controller.call("_refresh", true)
	await _frames(4)
	_check_marker(other.rally_status, "Rally · Sacred", other.training.get_global_rect())
	_expect(other.training.size.y == 64 and not _overview._scroll.get_v_scroll_bar().visible, "portrait row retains its height")
	await _capture("rally-full-sacred")
	var rally_target: Rect2 = other.rally.get_global_rect()
	var strip: Rect2 = other.rally_status.get_global_rect()
	_overview.show_feedback("Not enough food. Gather food, wait for another delivery and try again.", false)
	_controller.call("_refresh", true)
	await _frames(4)
	_expect(rally_target == other.rally.get_global_rect() and strip == other.rally_status.get_global_rect(), "long feedback leaves actions and destination fixed")
	await _button(other.rally)
	_check_marker(other.rally_status, "Rally · Fixed 42,38 · 1 of 2 buildings", other.training.get_global_rect())
	_hud.call("close_secondary_surface")
	await _button(launcher)
	_barracks.set_rally_point(_map.tile_to_world(Vector2i(41, 38)))
	_controller.call("_refresh", true)
	await _frames(4)
	_check_marker(marker, "Mixed", bounds)
	await _tap(_receipt.get_global_rect().get_center())
	await _frames(4)
	_check_list(["Barracks", "Fixed 41,38", "Archery Range", "Fixed 42,38"])
	spare.take_damage(10000)
	_controller.call("_refresh", true)
	await _frames(4)
	_check_list(["Barracks", "Fixed 41,38"])
	_hud.call("close_secondary_surface")
	await _button(launcher)
	_check_marker(marker, "Fixed", bounds)
	_expect(_overview._inspect_rallies.disabled, "no stale inspection target after loss")
	_barracks.enqueue_rally_order({"kind": "move", "position": _map.sacred_site.global_position})
	_controller.call("_refresh", true)
	await _frames(3)
	_check_marker(marker, "Route", bounds)
	_expect(marker.accessibility_name.contains("Sacred"), "route names final waypoint")
	await _button(_home)
	if check_client:
		await _check_authority(marker, first)
		_hud.call("close_secondary_surface")
		await _button(launcher)
	_barracks.take_damage(10000)
	_controller.call("_refresh", true)
	await _frames(4)
	_expect(not marker.visible, "no stale rally after last producer loss")


func _inspect_mixed(marker: Label, spare: BuildingBase) -> void:
	var inspect := _overview._inspect_rallies
	var target := inspect.get_global_rect()
	_expect(not inspect.disabled and target.size.x >= 48 and target.size.y >= 48 and target.encloses(marker.get_global_rect()) and target.encloses(_receipt.get_global_rect()), "complete Mixed readout is a single 48px target")
	_expect(_receipt.text == "View\nrallies" and not target.intersects(_home.get_global_rect()), "inspect and Home are distinct")
	var buildings: Array[BuildingBase] = [_barracks, spare]
	var paid := _paid_state(buildings)
	var selected := _selection.selected.duplicate()
	var camera: Vector2 = _map.camera.position
	var sacred := _barracks.rally_point
	await _tap(marker.get_global_rect().get_center())
	await _frames(4)
	_check_list(["Barracks", "Sacred", "Archery Range", "Beside building"])
	await _capture("rally-breakdown")
	_expect(_paid_state(buildings) == paid and selected == _selection.selected and camera == _map.camera.position, "inspection preserves orders, bank, selection and camera")
	_expect(_barracks.rally_point == sacred and not spare.has_custom_rally_point(), "inspection cannot reroute either producer")
	await _button(_overview._recruit_tab)
	await _frames(4)
	_expect(is_instance_valid(_overview._rally_list) and not _overview._rally_list.is_visible_in_tree() and _overview._next_producer.is_visible_in_tree(), "Recruit restores producer controls")


func _check_list(expected: Array[String]) -> void:
	var list := _overview._rally_list
	_expect(is_instance_valid(list) and list.is_visible_in_tree() and not _overview._producer_list.is_visible_in_tree() and not _overview._next_producer.is_visible_in_tree(), "read-only rally list")
	if not is_instance_valid(list):
		return
	var actual: Array[String] = []
	for cell: Label in list.get_children():
		if cell.is_visible_in_tree():
			actual.append(cell.text)
			_expect(_overview._scroll.get_global_rect().encloses(cell.get_global_rect()), "visible rally cell " + cell.text)
	_expect(actual == ["Building", "Rally point"] + expected, "live building destinations " + str(actual))


func _check_authority(marker: Label, first: Dictionary) -> void:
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
	# Capture an authoritative Sacred snapshot before restoring Home on the
	# local replica. Delay its delivery through both unconfirmed contacts.
	var adapter := preload("res://scripts/network/network_match.gd").new()
	_main.add_child(adapter)
	adapter.main = _main
	adapter.game_map = _map
	adapter.set_process(false)
	_barracks.set_meta("network_id", 1)
	adapter.entities[1] = _barracks
	var prior := _barracks.rally_point
	_barracks.set_rally_point(_map.sacred_site.global_position)
	var packet: Dictionary = adapter._snapshot_for(0)
	_barracks.set_rally_point(prior)
	NetworkSession.set_process(false)
	NetworkSession.online = true
	NetworkSession.state = "playing"
	NetworkSession._socket = client
	await _button(_sacred)
	_expect(_receipt.text == "Sacred\n1 sent" and marker.text == "Home", "field request leaves confirmed Home visible")
	await _open_full()
	await _button(first.sacred)
	_expect(first.paid.text.contains("sent") and not first.paid.text.contains("set"), "full request pending")
	_check_marker(first.rally_status, "Rally · Home", first.training.get_global_rect())
	adapter.apply_snapshot(packet)
	_controller.call("_refresh", true)
	await _frames(4)
	_check_marker(first.rally_status, "Rally · Sacred", first.training.get_global_rect())
	NetworkSession._socket = null
	NetworkSession.online = false
	NetworkSession.state = "idle"
	NetworkSession.set_process(true)
	client.close()
	peer.close()
	server.stop()
