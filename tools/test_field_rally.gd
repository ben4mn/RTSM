extends "res://tools/test_field_recruit.gd"
## Funded midgame, frozen simulation, real touch dispatch, ordinary paid births.
## The online check sends the real commands to a receiving loopback socket only.

var _home: Button
var _army_spot: Button
var _sacred: Button
var _receipt: Label


func _run() -> void:
	AudioManager.set_all_enabled(false)
	Input.emulate_mouse_from_touch = true
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		_synthetic_notch = false
		await _set_up_match(phone)
		await _check_rallies(phone)
		await _tear_down_match()
	_finish("field_rally")


func _producer(kind: int, owner: int = 0) -> BuildingBase:
	var point := _barracks_position()
	_expect(point != Vector2.ZERO, "legal fixture footprint")
	var building: BuildingBase = _main.call("_spawn_building", kind, owner, _map.world_to_tile(point))
	building.complete_instantly()
	return building


func _check_rallies(phone: Vector2i) -> void:
	GameManager.increase_population_cap(0, 40)
	GameManager.players[0].age = 3
	for resource: String in ["food", "wood", "gold"]:
		ResourceManager.add_resource(0, resource, 1000)
	var tc: BuildingBase = _main.get("_player_buildings")[0][0]
	var worker: Villager = _main.get("_player_units")[0][0]
	var scout: UnitBase = _main.get("_player_units")[0].back()
	var buildings: Array[BuildingBase] = [_barracks, _producer(BuildingData.BuildingType.ARCHERY_RANGE), _producer(BuildingData.BuildingType.STABLE), _producer(BuildingData.BuildingType.SIEGE_WORKSHOP)]
	var trade := _producer(BuildingData.BuildingType.TRADE_POST)
	var spare := _producer(BuildingData.BuildingType.BARRACKS)
	spare.start_construction()
	var enemy := _producer(BuildingData.BuildingType.BARRACKS, 1)
	var fighter: UnitBase = _main.call("_spawn_unit", WARRIOR, 0, _barracks_position())
	fighter.set_process(false)
	fighter.command_move(fighter.global_position + Vector2(104, 0))
	var destination := fighter.move_target
	var army_tile: Vector2i = _map.world_to_tile(fighter.global_position)
	_selection.attack_move_command.connect(func(_tile: Vector2i) -> void: _orders += 1)
	_selection.select_many([fighter, worker, scout])
	_controller.call("_refresh", true)
	var launcher: Button = _hud.get("_unit_recruit_button")
	await _button(launcher)
	var row := _overview._field_rally
	_home = row.find_child("FieldRallyHome", true, false)
	_army_spot = row.find_child("FieldRallyArmyspot", true, false)
	_sacred = row.find_child("FieldRallySacred", true, false)
	_receipt = row.find_child("RallyReceipt", true, false)
	await _frames(4)
	_check_rally_geometry()
	var targets := _field_targets(_overview._field_tiles)
	for role: int in _overview._field_tiles:
		await _button(_overview._field_tiles[role])
	for producer: BuildingBase in buildings:
		_expect(producer.get_production_queue().queue == producer.trainable_units, "one paid unit per producer")
	var paid := _paid_state(buildings)
	var camera: Vector2 = _map.camera.position
	var site: Node2D = _map.sacred_site
	var sacred_tile: Vector2i = _map.world_to_tile(site.global_position)
	_expect(not _map.is_tile_visible_to_player(sacred_tile, 0), "Sacred fixture in fog")
	# Deliberately stale mixed-owner registries. Only the own fighter counts.
	var enemy_fighter: UnitBase = _main.call("_spawn_unit", WARRIOR, 1, tc.global_position)
	enemy_fighter.set_process(false)
	_main.get("_player_buildings")[0].append(enemy)
	_selection.selected.append(enemy_fighter)
	await _button(_army_spot)
	_expect(enemy_fighter in _selection.selected, "visible foreign soldier survives in mixed fixture")
	_selection.selected.erase(enemy_fighter)
	_main.get("_player_buildings")[0].erase(enemy)
	_expect(_receipt.text == "Army spot\n4 set", "one receipt for all four producers")
	_expect_rallies(buildings, army_tile)
	fighter.global_position = _map.tile_to_world(army_tile + Vector2i(2, 2))
	_controller.call("_refresh", true)
	_expect_rallies(buildings, army_tile)
	# A visible walkable resource would become a gather target online.
	var resource_tile: Vector2i = _map.world_to_tile(tc.global_position)
	for tile: Vector2i in _map.resource_nodes:
		if _map.is_tile_visible_to_player(tile, 0) and _map.is_tile_walkable(tile):
			resource_tile = tile
			break
	_expect(_map.get_resource_node_at(resource_tile) != null, "visible walkable resource fixture")
	fighter.global_position = _map.tile_to_world(resource_tile)
	await _button(_army_spot)
	var clear_tile: Vector2i = _map.world_to_tile(_barracks.rally_point)
	_expect(Rect2i(resource_tile, Vector2i.ONE).grow(2).has_point(clear_tile) and _map.get_resource_node_at(clear_tile) == null and _map.is_tile_walkable(clear_tile), "army rallies to ground beside visible resource")
	_expect_rallies(buildings, clear_tile)
	# The hidden obstacle must neither veto nor displace the public marker.
	_map.pathfinding.set_solid(sacred_tile)
	await _button(_sacred)
	_expect_rallies(buildings, sacred_tile)
	_map.pathfinding.set_solid(sacred_tile, false)
	await _button(_home)
	var home_tile: Vector2i = _map.world_to_tile(_barracks.rally_point)
	var footprint := Rect2i(_map.world_to_tile(tc.global_position), tc.footprint)
	_expect(footprint.grow(2).has_point(home_tile) and not footprint.has_point(home_tile) and _map.is_tile_walkable(home_tile) and _map.is_tile_visible_to_player(home_tile, 0), "safe ground beside capital")
	_expect_rallies(buildings, home_tile)
	await _button(_sacred)
	_expect_rallies(buildings, sacred_tile)
	for excluded: BuildingBase in [tc, trade, spare, enemy]:
		_expect(not excluded.has_custom_rally_point(), "excluded " + excluded.building_name)
	_expect(_paid_state(buildings) == paid, "queues, prices, bank and population intact")
	_expect(_selection.selected == [fighter, worker, scout], "current selection intact")
	_expect(fighter.move_target == destination and _map.camera.position == camera, "marching order and camera intact")
	_expect(_field_targets(_overview._field_tiles) == targets, "rally contacts leave paid targets fixed")
	await _cancel_during_refresh(buildings, sacred_tile)
	var born: Array[UnitBase] = []
	for producer: BuildingBase in buildings:
		var queue := producer.get_production_queue() as ProductionQueue
		queue.advance(queue.current_train_time)
		var recruit: UnitBase = _main.get("_player_units")[0].back()
		recruit.set_process(false)
		born.append(recruit)
		_expect(recruit.unit_type in producer.trainable_units and recruit.attack_move and recruit.move_target.distance_to(site.global_position) <= 96.0, "paid " + producer.building_name + " birth heads to Sacred")
	# A very wide roster still leaves a distinct rally row.
	_selection.select_many([worker, scout, born[0], born[1], born[2], born[3]])
	await _button(launcher)
	await _frames(4)
	_check_rally_geometry()
	await _button(_hud.get("_unit_more_button"))
	_expect(not row.is_visible_in_tree() and _hud.call("get_secondary_surface_name") == "more", "More replaces both rows")
	_synthetic_notch = true
	get_window().content_scale_factor = 1.15
	GameManager.ui_scale = 1.15
	_profile += " large, notched"
	_selection.select_many([fighter, worker])
	await _button(launcher)
	await _frames(4)
	_check_rally_geometry()
	targets = _field_targets(_overview._field_tiles)
	var already_moving := born[0].move_target
	spare.complete_instantly()
	buildings.append(spare)
	await _button(_home)
	_expect_rallies(buildings, home_tile)
	await _cancel_during_refresh(buildings, home_tile)
	_expect(born[0].move_target == already_moving and born[0].attack_move, "new rally leaves prior births on the road")
	if phone.x == 844:
		await _check_requests(buildings, sacred_tile)
	_expect_rallies(buildings, home_tile)
	_map.sacred_site = null
	await _button(_sacred)
	_expect(_receipt.text == "No Sacred\nSite", "missing site explained")
	_map.sacred_site = site
	await _button(_sacred)
	_map.pathfinding.set_area_solid(footprint.grow(2).position, footprint.grow(2).size)
	await _button(_home)
	_expect(_receipt.text == "Home\nblocked", "blocked home explained")
	_expect_rallies(buildings, sacred_tile)
	await _touch_during_loss(_army_spot.get_global_rect().get_center(), fighter)
	_expect(_receipt.text == "Select\nfighters" and _selection.selected == [worker], "no surviving fighter on release")
	_expect_rallies(buildings, sacred_tile)
	_expect(_field_targets(_overview._field_tiles) == targets, "last fighter loss keeps paid targets")
	for producer: BuildingBase in buildings:
		producer.take_damage(10000)
	await _button(_sacred)
	_expect(_receipt.text == "Build a\nBarracks" and not tc.has_custom_rally_point(), "all lost, no civilian fallback")
	await _button(_overview._field_recruit.find_child("CloseFieldRecruit", true, false))
	_expect(not row.is_visible_in_tree(), "close owns both rows")


func _cancel_during_refresh(buildings: Array[BuildingBase], unchanged: Vector2i) -> void:
	var targets := _field_targets(_overview._field_tiles)
	var rects := [_home.get_global_rect(), _army_spot.get_global_rect(), _sacred.get_global_rect()]
	var paid := _paid_state(buildings)
	_contact_id += 1
	var touch := InputEventScreenTouch.new()
	touch.index = _contact_id
	touch.position = get_viewport().get_final_transform() * _army_spot.get_global_rect().get_center()
	touch.pressed = true
	Input.parse_input_event(touch)
	await _frames(2)
	_expect(_army_spot.is_pressed(), "hold rally until release")
	var food := ResourceManager.get_resource(0, "food")
	ResourceManager.try_spend(0, {"food": food})
	_controller.call("_refresh", true)
	for message: String in ["No Sacred\nSite", "Army spot\n4 set", "Not sent\nTry again"]:
		_overview.show_field_rally_result(message)
		await _frames(3)
		var text_size := _receipt.get_theme_font("font").get_multiline_string_size(message, HORIZONTAL_ALIGNMENT_LEFT, -1, _receipt.get_theme_font_size("font_size"))
		_expect(_receipt.get_line_count() == 2 and text_size.x <= _receipt.size.x and text_size.y <= _receipt.size.y, "two-line receipt fits " + message)
		_expect(rects == [_home.get_global_rect(), _army_spot.get_global_rect(), _sacred.get_global_rect()] and targets == _field_targets(_overview._field_tiles), "receipts and shortages leave held and paid contacts fixed")
	ResourceManager.add_resource(0, "food", food)
	_overview._field_rally_until_msec = 1
	_controller.call("_refresh", true)
	touch.pressed = false
	touch.canceled = true
	Input.parse_input_event(touch)
	await _frames(3)
	_expect(_receipt.text == "Rally\nrecruits" and _paid_state(buildings) == paid, "OS-canceled contact cannot rally or buy")
	_expect_rallies(buildings, unchanged)


func _paid_state(buildings: Array[BuildingBase]) -> Array:
	var result := [ResourceManager.get_all_resources(0).duplicate(), GameManager.get_committed_population(0)]
	for producer: BuildingBase in buildings:
		var queue := producer.get_production_queue() as ProductionQueue
		result.append([queue.queue.duplicate(), queue.paid_costs.duplicate(true), queue.current_progress])
	return result


func _expect_rallies(buildings: Array[BuildingBase], tile: Vector2i) -> void:
	for producer: BuildingBase in buildings:
		_expect(producer.has_custom_rally_point() and producer.rally_point == _map.tile_to_world(tile) and producer.rally_resource_instance_id == 0 and producer.rally_orders.is_empty(), "ground rally on " + producer.building_name)


func _check_rally_geometry() -> void:
	var row := _overview._field_rally.get_global_rect()
	var safe: Rect2 = _hud.call("get_world_safe_rect")
	_expect(safe.encloses(row) and _overview.get_visible_bounds().has(row), "safe rally bounds and input ownership")
	for control: Control in [_overview._field_recruit, _overview.rail, _overview.idle_chip, _overview.work_chip, _overview.group_chips, _hud.get("_selection_type_chips"), _hud.get("selection_panel"), _hud.get("minimap_bg")]:
		if control != null and control.is_visible_in_tree():
			_expect(not row.intersects(control.get_global_rect()), "rally clear of " + str(control.name))
	var previous := _receipt.get_global_rect()
	for button: Button in [_home, _army_spot, _sacred]:
		var target := button.get_global_rect()
		_expect(row.encloses(target) and not target.intersects(previous) and target.size.x >= 48 and target.size.y >= 48, "distinct 48px target " + button.text)
		var text_width := button.get_theme_font("font").get_string_size(button.text, HORIZONTAL_ALIGNMENT_LEFT, -1, button.get_theme_font_size("font_size")).x
		_expect(text_width <= target.size.x - button.get_theme_stylebox("normal").get_minimum_size().x, "caption fits " + button.text)
		previous = target
	print("FIELD_RALLY ", _profile, " safe=", safe, " rally=", row, " tray=", _overview._field_recruit.get_global_rect())


func _check_requests(buildings: Array[BuildingBase], tile: Vector2i) -> void:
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
	var expected: Array[int] = []
	for producer: BuildingBase in buildings:
		expected.append(expected.size() + 1)
		producer.set_meta("network_id", expected.back())
	await _button(_sacred)
	for frame: int in 100:
		client.poll()
		peer.poll()
		if peer.get_available_packet_count() >= buildings.size():
			break
		await get_tree().process_frame
	var world: Vector2 = _map.tile_to_world(tile)
	while peer.get_available_packet_count() > 0:
		var packet: Dictionary = JSON.parse_string(peer.get_packet().get_string_from_utf8())
		_expect(packet.command == "rally" and int(packet.target) in expected and packet.position == [world.x, world.y], "one ordinary online rally request per building")
		expected.erase(int(packet.target))
	_expect(expected.is_empty() and _receipt.text == "Sacred\n5 sent", "sent receipt only, no local confirmation")
	NetworkSession._socket = null
	await _button(_sacred)
	_expect(_receipt.text == "Not sent\nTry again", "disconnected requests never claim success")
	NetworkSession.online = false
	NetworkSession.state = "idle"
	NetworkSession.set_process(true)
	client.close()
	peer.close()
	server.stop()
