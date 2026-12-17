extends "res://tools/test_attack_drag.gd"
## Real GUI contacts and Main orders, with a frozen army to check each recipient.
## Test the ordinary Move packet through both online seats on a private socket.

const HORSE := UnitData.UnitType.CAVALRY
const BOW := UnitData.UnitType.ARCHER
const SCOUT := UnitData.UnitType.SCOUT
var _moves: Array[Array] = []
var _narrowed: Array[int] = []


func _run() -> void:
	AudioManager.set_all_enabled(false)
	SoloSave.set_process(false)
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		Input.emulate_mouse_from_touch = true
		await _set_up_match(phone)
		get_window().content_scale_size = phone
		GameManager.increase_population_cap(0, 40)
		_moves.clear()
		_narrowed.clear()
		_selection.type_move_command.connect(func(_tile: Vector2i, units: Array[UnitBase]) -> void: _moves.append(units.duplicate()))
		_selection.attack_move_command.connect(func(_tile: Vector2i) -> void: _orders += 1)
		_hud.selection_type_requested.connect(func(role: int) -> void: _narrowed.append(role))
		var worker: UnitBase = _main.get("_player_units")[0][0]
		_main._on_minimap_clicked(worker.global_position)
		await _frames(5)
		var field := get_viewport().get_canvas_transform() * worker.global_position
		await _check_flank(field, worker)
		await _check_interruptions(field)
		if phone.x == 667:
			await _check_online_move(field)
		await _tear_down_match()
	for failure: String in _failures:
		push_error("[FAIL] type_move: " + failure)
	if _failures.is_empty():
		print("[PASS] type_move: mixed army, Scouts, interruptions, tap recovery and both online seats")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _troop(role: int, owner: int = 0) -> UnitBase:
	var unit: UnitBase = _main._spawn_unit(role, owner, _barracks.global_position + Vector2(108, 20))
	unit.set_process(false)
	return unit


func _chip(role: int) -> Button:
	var row: Control = _hud.get("_selection_type_chips")
	return row.get_node("TypeChip%d" % role) as Button


func _aim_type(role: int, field: Vector2) -> void:
	var origin := _chip(role).get_global_rect().get_center()
	_aim = _hud.get("_selection_chip_drags")[role]
	_preview = _aim.get_node("MarchPreview")
	await _contact(origin, true)
	await _slide(origin, field)
	_expect(_preview.visible and _aim.get("_can_send") and _preview.position.is_equal_approx(field), "live role preview on field")


func _check_flank(field: Vector2, worker: UnitBase) -> void:
	var riders: Array[Node2D] = [_troop(HORSE), _troop(HORSE)]
	var archer := _troop(BOW)
	var reserve := _troop(HORSE)
	var scout := _troop(SCOUT)
	var army: Array[Node2D] = [archer, riders[0], scout, riders[1], worker]
	var destination := _barracks.global_position + Vector2(-64, 36)
	archer.command_attack_move(destination)
	archer.enqueue_order({"kind": "move", "position": destination + Vector2(100, 40)})
	var queue := archer.queued_orders.duplicate(true)
	_selection.select_many(army)
	await _frames(5)
	var camera: Vector2 = _map.camera.position
	var chip := _chip(HORSE)
	_expect(chip.text == "×2" and chip.get_node("MoveArrow").is_visible_in_tree() and "Drag" in chip.accessibility_name, "visible and spoken Move")
	_expect(_chip(UnitData.UnitType.VILLAGER).get_node_or_null("MoveArrow") == null, "worker stays tap-only")
	_expect(_selection.get_portrait_order() == SelectionManager.PortraitOrder.NONE, "whole mixed portrait stays inert")
	await _capture("flank-chips")
	await _aim_type(HORSE, field)
	_expect(_moves.is_empty() and not riders[0]._force_move_active, "aiming issues nothing")
	await _capture("flank-aim")
	await _contact(field, false)
	_expect(_moves == [riders] and _selection.selected == army and _chip(HORSE) == chip, "only the two selected riders leave the formation")
	for rider: UnitBase in riders:
		_expect(rider._force_move_active and not rider.attack_move, "ride through enemies")
	_expect(archer.attack_move and archer.move_target == destination and archer.queued_orders == queue, "archer march and queue untouched")
	var flank: Vector2 = riders[0].move_target
	Input.emulate_mouse_from_touch = false
	await _aim_type(BOW, field + Vector2(-72, 0))
	await _contact(field + Vector2(-72, 0), false)
	Input.emulate_mouse_from_touch = true
	await _aim_type(SCOUT, field)
	await _contact(field, false)
	_expect(_moves == [riders, [archer], [scout]] and scout._force_move_active and archer._force_move_active, "three independent drags with and without emulation")
	_expect(_selection.selected == army and riders[0].move_target == flank and _narrowed.is_empty(), "original flank and selection survive")
	_expect(not reserve._force_move_active and camera.is_equal_approx(_map.camera.position), "no reserve or camera change")
	var point := chip.get_global_rect().get_center()
	await _contact(point, true)
	await _slide(point, point + Vector2(5, 2))
	await _contact(point, false)
	_expect(_selection.selected == riders and _narrowed == [HORSE] and not chip.get_node("MoveArrow").visible, "tap jitter narrows, grace chip has no Move")
	await _tap(point)
	_expect(_narrowed == [HORSE, HORSE] and _selection.selected.size() == 3 and reserve in _selection.selected, "second tap includes reserves")
	_narrowed.clear()


func _check_interruptions(field: Vector2) -> void:
	var rider := _troop(HORSE)
	var partner := _troop(HORSE)
	var archer := _troop(BOW)
	var army: Array[Node2D] = [rider, partner, archer]
	var before := _moves.size()
	for reason: String in ["return", "neighbor", "OS", "second", "replace", "ownership", "garrison", "armed", "death"]:
		_selection.select_many(army)
		await _frames(4)
		await _aim_type(HORSE, field)
		var drop := field
		match reason:
			"return":
				await _slide(field, _chip(HORSE).get_global_rect().get_center())
				await _slide(_chip(HORSE).get_global_rect().get_center(), field)
			"neighbor": drop = _chip(BOW).get_global_rect().get_center()
			"second":
				var first := _contact_id
				var other := _chip(BOW).get_global_rect().get_center()
				await _contact(other, true)
				await _contact(other, false)
				_contact_id = first
			"replace": _selection.select_many(army)
			"ownership": rider.player_owner = 1
			"garrison": rider.current_state = UnitBase.State.GARRISONED
			"armed": _main._arm_move_command()
			"death": partner.take_damage(10000)
		await _contact(drop, false, reason == "OS")
		rider.player_owner = 0
		rider.current_state = UnitBase.State.IDLE
		if reason == "armed":
			_expect(_selection.unit_command_armed, "existing armed Move remains armed")
			_main._clear_armed_unit_commands()
		_expect(_moves.size() == before and _narrowed.is_empty() and not rider._force_move_active, reason + " sends no order or tap")
		_expect(not is_instance_valid(_aim) or not _aim.is_gesture_active(), reason + " drained contact")
	await _frames(4)
	await _aim_type(HORSE, field)
	await _contact(field, false)
	_expect(_moves.size() == before + 1 and _moves.back() == [rider] and _selection.selected == [rider, archer], "new gesture works after losing a rider")


func _check_online_move(field: Vector2) -> void:
	GameManager.increase_population_cap(1, 8)
	var selected: Array[Node2D] = [_troop(HORSE), _troop(BOW), _troop(HORSE)]
	var guest: Array[Node2D] = [_troop(HORSE, 1), _troop(BOW, 1), _troop(HORSE, 1)]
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
	_selection.select_many(selected)
	await _frames(4)
	var host_ids := NetworkSession.selection_ids(selected)
	var packets: Array[Dictionary] = []
	NetworkSession.set_process(false)
	NetworkSession.online = true
	NetworkSession.state = "playing"
	NetworkSession._socket = client
	for slot: int in [0, 1]:
		NetworkSession.player_slot = slot
		# A guest's local player 0 replicas carry server player 1 IDs.
		if slot == 1:
			for i: int in selected.size():
				selected[i].set_meta("network_id", NetworkSession.entity_id(guest[i]))
		var ids := NetworkSession.selection_ids([selected[0], selected[2]])
		var sequence := NetworkSession._sequence
		await _aim_type(HORSE, field)
		selected[2].remove_meta("network_id")
		await _contact(field, false)
		_expect(NetworkSession._sequence == sequence, "lost replica cancels the entire packet")
		selected[2].set_meta("network_id", ids[1])
		await _aim_type(HORSE, field)
		await _contact(field, false)
		for frame: int in 100:
			client.poll()
			peer.poll()
			if peer.get_available_packet_count() > 0:
				break
			await get_tree().process_frame
		_expect(NetworkSession._sequence == sequence + 1 and peer.get_available_packet_count() == 1, "single Move for seat %d" % slot)
		if peer.get_available_packet_count() == 1:
			var packet: Dictionary = JSON.parse_string(peer.get_packet().get_string_from_utf8())
			var tile: Vector2i = _map.world_to_tile(get_viewport().get_canvas_transform().affine_inverse() * field)
			var world: Vector2 = _map.tile_to_world(tile)
			_expect(packet.command == "move" and packet.position == [world.x, world.y] and packet.ids == [float(ids[0]), float(ids[1])], "ordinary Move with exactly two IDs")
			packets.append(packet)
		_expect(_selection.selected == selected and not selected[0]._force_move_active and not selected[2]._force_move_active, "replicas wait for authority")
	NetworkSession.online = false
	NetworkSession.player_slot = 0
	NetworkSession.state = "idle"
	NetworkSession._socket = null
	NetworkSession.set_process(true)
	client.close()
	peer.close()
	server.stop()
	for i: int in selected.size():
		selected[i].set_meta("network_id", host_ids[i])
	for slot: int in packets.size():
		var troops := selected if slot == 0 else guest
		_expect(authority.execute_command(slot, packets[slot]).is_empty(), "ordinary authority accepts Move")
		_expect(troops[0]._force_move_active and troops[2]._force_move_active and not troops[1]._force_move_active, "only riders move on authority")
	authority.free()
