extends "res://tools/deck_fixture.gd"
## Fighting online, from both seats: a tap sends one packet with exactly the
## soldiers that were picked, the server runs it, and nobody moves before that.

const T := UnitData.UnitType
const SERVER := preload("res://scripts/network/network_match.gd")

var _far: WebSocketPeer
var _server: Node
var _selection: SelectionManager
## Ours, and what the server knows them as when we sit in the second seat.
var _men: Array[Node2D] = []
var _twins: Array[Node2D] = []
var _spot: Vector2


func _init() -> void:
	speed = 1.0


func run_cases() -> void:
	case_name = "deck_army_online"
	_selection = map.selection_mgr
	for owner: int in 2:
		for index: int in 5:
			var unit: UnitBase = place(T.INFANTRY if index < 3 else T.ARCHER, owner, tc.global_position + Vector2(60 + index * 26, 110 if owner == 0 else 900))
			unit.set_process(false)
			(_men if owner == 0 else _twins).append(unit)
	await look_at_place(tc.global_position)
	await wait(0.4)
	_spot = open_ground()
	_server = SERVER.new()
	_server.main = main
	_server.game_map = map
	main.add_child(_server)
	_server.set_process(false)
	_server._register_server_entities()
	NetworkSession.set_process(false)
	await _connect()
	NetworkSession.online = true
	NetworkSession.state = "playing"
	var own_ids: Array = _men.map(func(unit: Node2D) -> int: return NetworkSession.entity_id(unit))
	for seat: int in 2:
		NetworkSession.player_slot = seat
		if seat == 1:
			for index: int in _men.size():
				_men[index].set_meta("network_id", NetworkSession.entity_id(_twins[index]))
		await _test_orders(seat)
		await _test_lost_one(seat)
	for index: int in _men.size():
		_men[index].set_meta("network_id", own_ids[index])
	NetworkSession.player_slot = 0
	await _test_healed_go_back()
	await _test_far_building()
	await _test_enemy_stays_theirs()
	await _test_not_sent()
	NetworkSession.online = false
	NetworkSession.state = "idle"
	NetworkSession._socket = null
	NetworkSession.set_process(true)


func _test_orders(seat: int) -> void:
	_selection.deselect_all()
	await wait(0.2)
	tap(&"army:all")
	tap_at(_spot)
	await _expect_packet(seat, "attack_move", [0, 1, 2, 3, 4], "Army and a map tap")
	await wait(0.2)
	touch(0, center(&"army:archer"), true)
	await wait(0.4)
	tap_at(_spot, 1)
	touch(0, center(&"army:archer"), false)
	await _expect_packet(seat, "attack_move", [3, 4], "held Archers and a map tap")
	await drag_card(&"army:infantry", _spot)
	await _expect_packet(seat, "attack_move", [0, 1, 2], "dragged Warriors")
	expect(_selection.selected.is_empty(), "seat %d: who was sent stays in the hand" % seat)
	tap(&"army:infantry")
	pull(_spot, Vector2(2, 70))
	await _expect_packet(seat, "move", [0, 1, 2], "a pull down")


## A soldier the server has already taken away is not in the packet, and the
## others go.
func _test_lost_one(seat: int) -> void:
	var id: int = NetworkSession.entity_id(_men[1])
	touch(0, center(&"army:infantry"), true)
	await wait(0.4)
	_men[1].remove_meta("network_id")
	tap_at(_spot, 1)
	touch(0, center(&"army:infantry"), false)
	await _expect_packet(seat, "attack_move", [0, 2], "a Warrior lost under a held button")
	_men[1].set_meta("network_id", id)


## Healed at home, three go to the army in one order from this device.
func _test_healed_go_back() -> void:
	var home: Array[Vector2] = []
	for index: int in _men.size():
		home.append(_men[index].global_position)
		if index >= 3:
			_men[index].global_position = map.tile_to_world(map.world_to_tile(tc.global_position) + Vector2i(26, -26 + index))
	main.rally_mode.mode = RallyMode.Mode.ARMY
	var resting: Resting = main.get_node("Resting")
	resting.rest(_men.slice(0, 3), tc)
	for unit: UnitBase in _men.slice(0, 3):
		unit.hp = unit.max_hp * 0.5
	resting.step(0.25)
	deck.say("", 0.0)
	for unit: UnitBase in _men.slice(0, 3):
		unit.hp = unit.max_hp
	resting.step(0.25)
	expect(await step_until(func() -> bool: return line() == "3 healed, back to the army.", 3.0), "it says '%s'" % line())
	await _expect_packet(0, "attack_move", [0, 1, 2], "the healed")
	main.rally_mode.mode = RallyMode.Mode.TOWN
	for index: int in _men.size():
		_men[index].global_position = home[index]


## The server lets both players arrive together at a building out of sight.
func _test_far_building() -> void:
	var at: Vector2i = map.world_to_tile(tc.global_position) + Vector2i(26, -26)
	var house: BuildingBase = main._spawn_building(BuildingData.BuildingType.HOUSE, 0, at)
	house.complete_instantly()
	var places: Array = _twins.map(func(unit: UnitBase) -> Vector2: return unit.global_position)
	for index: int in _twins.size():
		_twins[index].global_position = map.tile_to_world(at + (Vector2i(-8, 8) if index < 2 else Vector2i(-24, 24)) + Vector2i(index, 0))
	var eyes: UnitBase = place(T.SCOUT, 1, house.global_position + Vector2(40, 40))
	await frames(12)
	NetworkSession.server_mode = true
	_server._register_server_entities()
	var answer: String = _server.execute_command(1, {"command": "attack", "ids": _twins.map(func(unit: UnitBase) -> int: return NetworkSession.entity_id(unit)), "target": NetworkSession.entity_id(house), "position": [house.global_position.x, house.global_position.y]})
	expect(answer == "" and _twins.all(func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.MOVING and unit._ordered_id == house.get_instance_id()), "the server sends them one by one: '%s'" % answer)
	expect(_twins[0].get_attack_march() != null and _twins[0].get_attack_march().holds(_twins[0]), "on the server nobody waits")
	NetworkSession.server_mode = false
	for index: int in _twins.size():
		_twins[index].command_stop()
		_twins[index].global_position = places[index]
	remove([eyes])
	house.take_damage(house.max_hp * 10.0)


## The server asks who owns a unit, whatever the packet says.
func _test_enemy_stays_theirs() -> void:
	NetworkSession.server_mode = true
	var before: Vector2 = _twins[0].move_target
	var answer: String = _server.execute_command(0, {"type": "command", "command": "move", "ids": [NetworkSession.entity_id(_twins[0])], "position": [0.0, 0.0]})
	NetworkSession.server_mode = false
	expect(answer != "" and _twins[0].move_target == before, "the server moved a soldier of the other seat: '%s'" % answer)
	_selection.select_many(_twins)
	expect(NetworkSession.selection_ids(_selection.selected).is_empty(), "enemies can be put into an order")
	expect(not card(&"army:infantry").is_visible_in_tree() or deck.snapshot["selection"]["fighters"] == 0, "picked enemies bring up the soldiers' pad")
	_selection.deselect_all()
	for unit: UnitBase in _twins:
		unit.global_position = world_of(_spot) + Vector2(_twins.find(unit) * 20, 0)
	await frames(2)
	tap(&"army:all")
	expect(_selection.selected.all(func(unit: Node2D) -> bool: return unit in _men) and not _selection.selected.is_empty(), "Army took soldiers of the enemy")
	tap_at(screen_of(_twins[0].get_visual_position()))
	await _expect_packet(0, "attack", [0, 1, 2, 3, 4], "a tap on an enemy")
	# They stand in a fight now: a tap behind it is one plain move for everybody.
	var men: Vector2 = PullBack.middle(_men)
	for index: int in _twins.size():
		_twins[index].global_position = men + Vector2(100 + index * 20, 0)
	await frames(2)
	var back: Vector2 = men + (men - PullBack.middle(_twins)).normalized() * 200.0
	await look_at_place(back)
	tap_at(screen_of(back))
	await _expect_packet(0, "move", [0, 1, 2, 3, 4], "a tap behind the fight")


## Without a connection there is no order.
func _test_not_sent() -> void:
	NetworkSession._socket = null
	var sequence: int = NetworkSession._sequence
	var before: Array = _men.map(func(unit: UnitBase) -> Vector2: return unit.move_target)
	_selection.select_many(_men)
	tap_at(_spot)
	expect(NetworkSession._sequence == sequence, "an order went out without a connection")
	expect(_men.map(func(unit: UnitBase) -> Vector2: return unit.move_target) == before, "soldiers moved without the server")
	_selection.deselect_all()
	var jobs: MapJobs = main.deck_orders.handlers[&"jobs"]
	jobs._ride_into_dark(map.tile_to_world(Vector2i(40, 2)))
	expect(line() == DeckWords.NOT_SENT and not jobs.mark.visible, "the Scout rides without a connection: '%s'" % line())


# --- The wire ---

## One packet, those soldiers, nobody moves before, and the server accepts it.
func _expect_packet(seat: int, command: String, who: Array, what: String) -> void:
	for turn: int in 40:
		NetworkSession._socket.poll()
		_far.poll()
		if _far.get_available_packet_count() > 0:
			break
		await get_tree().process_frame
	expect(_far.get_available_packet_count() == 1, "seat %d, %s: %d packets" % [seat, what, _far.get_available_packet_count()])
	expect(_men.all(func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.IDLE), "seat %d, %s: soldiers moved before the server" % [seat, what])
	while _far.get_available_packet_count() > 0:
		var packet: Dictionary = JSON.parse_string(_far.get_packet().get_string_from_utf8())
		var ids: Array = packet.get("ids", []).map(func(id: float) -> int: return int(id))
		var wanted: Array = who.filter(func(index: int) -> bool: return _men[index].has_meta("network_id")).map(func(index: int) -> int: return NetworkSession.entity_id(_men[index]))
		ids.sort()
		wanted.sort()
		expect(packet.get("command") == command and ids == wanted, "seat %d, %s: %s %s instead of %s %s" % [seat, what, packet.get("command"), ids, command, wanted])
		NetworkSession.server_mode = true
		var answer: String = _server.execute_command(seat, packet)
		NetworkSession.server_mode = false
		expect(answer == "", "seat %d, %s: the server says '%s'" % [seat, what, answer])
	for unit: UnitBase in _men + _twins:
		unit.command_stop()


func _connect() -> void:
	var listener := TCPServer.new()
	expect(listener.listen(0, "127.0.0.1") == OK, "no local server")
	var near := WebSocketPeer.new()
	near.connect_to_url("ws://127.0.0.1:%d" % listener.get_local_port())
	for turn: int in 300:
		near.poll()
		if _far == null and listener.is_connection_available():
			_far = WebSocketPeer.new()
			_far.accept_stream(listener.take_connection())
		if _far != null:
			_far.poll()
		if near.get_ready_state() == WebSocketPeer.STATE_OPEN:
			break
		await get_tree().process_frame
	listener.stop()
	NetworkSession._socket = near
