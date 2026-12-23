extends Node
## Train bar and building bar in a real match, played through real touches:
## buying, holding, undo, the missing building, a building's own bar, Meet.

const MAIN := preload("res://scenes/main/main.tscn")
const SAVE := preload("res://scripts/main/solo_match_state.gd")
const U := UnitData.UnitType
const B := BuildingData.BuildingType
const FAR := Vector2(1500, 500)

var _failures: Array[String] = []
var _main: Node2D
var _deck: ControlDeck
var _map: Node2D
var _town: BuildingBase


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	AudioManager.set_all_enabled(false)
	get_window().size = Vector2i(844, 390)
	GameManager.guided_opening_enabled = false
	await _start()
	_main.ai_controller.process_mode = Node.PROCESS_MODE_DISABLED
	await _frames(10)
	_give(5000)
	_room(200)
	# Nobody works, so every change in the stores is an order.
	for worker: Node2D in _main._player_units[0]:
		worker.process_mode = Node.PROCESS_MODE_DISABLED

	await _test_villagers()
	await _test_undo()
	await _test_hold()
	await _test_refusals()
	await _test_missing_building()
	await _test_keeps_selection()
	await _test_two_thumbs()
	await _test_pause()
	await _test_holds_off()
	await _test_building_bar()
	await _test_meet()
	await _test_star()
	await _test_edges()
	await _test_online()
	_measure()
	await _test_reload()
	_main.free()
	if _failures.is_empty():
		print("[PASS] deck_train_match")
	for failure: String in _failures:
		push_error("[FAIL] deck_train_match: " + failure)
	get_tree().quit(0 if _failures.is_empty() else 1)


func _start() -> void:
	_main = MAIN.instantiate()
	add_child(_main)
	for frame: int in 900:
		if _main.get("_building_placement") != null and GameManager.current_state == GameManager.GameState.PLAYING:
			break
		await get_tree().process_frame
	_map = _main.game_map
	_deck = _main.hud.deck
	_town = _main._player_town_center


func _test_villagers() -> void:
	await _open_train()
	var food: int = _food()
	for index: int in 5:
		_tap(&"train:villager")
	_expect(_queue(_town).size() == 5, "five quick taps must queue five, got %d" % _queue(_town).size())
	_expect(food - _food() == 5 * int(UnitData.get_unit_cost(U.VILLAGER, 0)["food"]), "five villagers cost %d" % (food - _food()))
	_expect(_deck.card(&"train:villager").badge == "5", "the card says %s" % _deck.card(&"train:villager").badge)
	_expect(not _deck.card(&"train:meet").visible, "Meet shows before the first soldier building")
	_clear_queues()


func _test_undo() -> void:
	_deck.undo.clear()
	var food: int = _food()
	_tap(&"train:villager")
	_tap(&"train:villager")
	_expect(_deck.undo.size() == 2 and _deck.undo.newest_label() == TrainOrders.unit_name(U.VILLAGER), "Undo says %s" % _deck.undo.newest_label())
	await _wait(0.45)
	_tap(&"undo:last")
	_expect(_queue(_town).size() == 1, "one Undo takes back one")
	await _wait(0.45)
	_tap(&"undo:last")
	_expect(_queue(_town).is_empty() and _food() == food, "everything is paid back, %d of %d" % [_food(), food])


func _test_hold() -> void:
	await _wait(0.45)
	var spot: Vector2 = _center(&"train:villager")
	_touch(0, spot, true)
	await _wait(1.4)
	_touch(0, spot, false)
	var bought: int = _queue(_town).size()
	_expect(bought >= 3 and bought <= 6, "1.4 s of holding bought %d" % bought)
	await _wait(0.5)
	_expect(_queue(_town).size() == bought, "it went on after the finger was lifted")
	_clear_queues()
	# It stops by itself when the food runs out.
	_give(5000)
	_poor(2)
	await _wait(0.1)
	_touch(0, spot, true)
	await _wait(1.6)
	_expect(_queue(_town).size() == 2, "food for two bought %d" % _queue(_town).size())
	_touch(0, spot, false)
	_clear_queues()
	_give(5000)


func _test_refusals() -> void:
	_poor(0)
	await _wait(0.3)
	_expect(not _deck.card(&"train:villager").missing.is_empty(), "the missing price must be marked")
	var said: String = _deck.panel(&"train").line_text()
	_expect(said.begins_with("Next: "), "nothing to buy: the line says %s" % said)
	_tap(&"train:villager")
	_expect(_queue(_town).is_empty() and "more" in _deck.line_shown(), "too dear says %s" % _deck.line_shown())
	_give(5000)
	_room(0)
	await _wait(0.3)
	_expect(_deck.card(&"train:villager").note == "No room", "no room shows %s" % _deck.card(&"train:villager").note)
	_tap(&"train:villager")
	_expect(_deck.line_shown() == "Build a House first" and _deck.card(&"town:homes").pointed, "no room says %s" % _deck.line_shown())
	_room(200)
	await _wait(0.3)
	_expect(_deck.card(&"train:archer").note == "Age II", "the Archer card says %s" % _deck.card(&"train:archer").note)
	_tap(&"train:archer")
	_expect(_deck.line_shown() == "Reach the second age first", "Archer says %s" % _deck.line_shown())


func _test_missing_building() -> void:
	_deck.undo.clear()
	var before: int = _own(B.BARRACKS).size()
	var card: DeckCard = _deck.card(&"train:infantry")
	_expect(card.plus and card.caption == "Barracks", "the Warrior card must offer the Barracks, says %s" % card.caption)
	for index: int in 3:
		_tap(&"train:infantry")
	_expect(_own(B.BARRACKS).size() == before + 1, "three quick taps built %d" % (_own(B.BARRACKS).size() - before))
	await _wait(0.3)
	_expect(card.note == "Coming" and not card.plus, "then it says %s" % card.note)
	var site: BuildingBase = _own(B.BARRACKS)[0]
	_expect(site.global_position.distance_to(_town.global_position) < 1200.0, "it was built far from home")
	await _wait(0.2)
	_tap(&"undo:last")
	await _frames(3)
	_expect(_own(B.BARRACKS).is_empty(), "Undo leaves the Barracks standing")
	await _wait(0.5)
	_tap(&"train:infantry")
	site = _own(B.BARRACKS)[0]
	site.add_build_progress(100000.0)
	await _wait(0.3)
	_expect(site.state == BuildingBase.State.ACTIVE and not card.plus and card.caption != "Barracks", "a finished Barracks must turn into the Warrior")
	_expect(_deck.card(&"train:meet").visible and _deck.card(&"train:meet").note == "At town", "Meet must show now")
	_tap(&"train:infantry")
	_expect(_queue(site) == [U.INFANTRY], "the Warrior was not queued")
	# The next one goes where the wait is shorter.
	var second: BuildingBase = _building(B.BARRACKS, Vector2i(-9, 6))
	_main.deck_orders.refresh()
	_tap(&"train:infantry")
	_expect(_queue(second) == [U.INFANTRY], "the second Warrior must go to the free Barracks")
	_clear_queues()


func _test_keeps_selection() -> void:
	var fighters: Array[Node2D] = [_spawn(U.INFANTRY, Vector2(150, 160)), _spawn(U.INFANTRY, Vector2(190, 160))]
	_map.selection_mgr.select_many(fighters)
	await _frames(2)
	_tap(&"train:infantry")
	_tap(&"train:villager")
	_expect(_map.selection_mgr.selected.size() == 2, "buying let go of the soldiers")
	_clear_queues()
	_map.selection_mgr.deselect_all()
	_remove(fighters)


func _test_two_thumbs() -> void:
	var fighters: Array[Node2D] = [_spawn(U.INFANTRY, Vector2(150, 160))]
	_map.selection_mgr.select_many(fighters)
	await _open_train()
	var spot: Vector2 = _center(&"train:villager")
	_touch(0, spot, true)
	await _wait(0.5)
	var field: Vector2 = _open_ground()
	_touch(1, field, true)
	await _frames(2)
	_touch(1, field, false)
	await _wait(0.6)
	_touch(0, spot, false)
	_expect((fighters[0] as UnitBase).current_state == UnitBase.State.MOVING, "the map tap beside it gave no order")
	_expect(_queue(_town).size() >= 2, "holding beside a map tap bought %d" % _queue(_town).size())
	_clear_queues()
	_map.selection_mgr.deselect_all()
	_remove(fighters)
	await _open_train()


func _test_pause() -> void:
	var spot: Vector2 = _center(&"train:villager")
	_touch(0, spot, true)
	_main._on_pause_requested()
	await _wait(0.8)
	_touch(0, spot, false)
	_expect(_queue(_town).is_empty(), "a pause bought %d" % _queue(_town).size())
	_main._on_resume_requested()
	await _wait(0.3)
	await _open_train()


func _test_holds_off() -> void:
	GameManager.hold_shortcuts_enabled = false
	var spot: Vector2 = _center(&"train:villager")
	_touch(0, spot, true)
	await _wait(1.0)
	_touch(0, spot, false)
	_expect(_queue(_town).size() == 1, "with holds off a long press is one, got %d" % _queue(_town).size())
	GameManager.hold_shortcuts_enabled = true
	_clear_queues()


func _test_building_bar() -> void:
	_deck.close_bar()
	var barracks: BuildingBase = _own(B.BARRACKS)[0]
	var other: BuildingBase = _own(B.BARRACKS)[1]
	_map.selection_mgr.select_single(barracks)
	await _wait(0.45)
	_expect(_deck.bar_name == &"building", "picking a building opens %s" % _deck.bar_name)
	var food: int = _food()
	for index: int in 3:
		_tap(&"building:make_0")
	_expect(_queue(barracks).size() == 3 and _queue(other).is_empty(), "its bar must use this building: %s %s" % [_queue(barracks), _queue(other)])
	await _wait(0.3)
	_tap(&"building:cancel")
	_expect(_queue(barracks).size() == 2, "Cancel last left %d" % _queue(barracks).size())
	var spot: Vector2 = _center(&"building:cancel")
	_touch(0, spot, true)
	await _wait(1.2)
	_touch(0, spot, false)
	_expect(_queue(barracks).is_empty() and _food() == food, "holding Cancel must empty the queue and pay all back, %d of %d" % [_food(), food])
	# Demolish needs the full hold.
	_tap(&"building:demolish")
	await _wait(0.2)
	_expect(is_instance_valid(barracks) and barracks.state == BuildingBase.State.ACTIVE, "a tap tore it down")
	_tap(&"pad:back")
	await _frames(2)
	_expect(_deck.bar_name == &"" and _map.selection_mgr.selected.is_empty(), "X must let go of the building")
	_map.selection_mgr.select_single(other)
	await _wait(0.45)
	spot = _center(&"building:demolish")
	_touch(0, spot, true)
	await _wait(0.9)
	_touch(0, spot, false)
	await _frames(3)
	_expect(_own(B.BARRACKS).size() == 1, "the hold did not tear it down")
	# The Town Center: no Demolish, a bell, new villagers.
	_map.selection_mgr.deselect_all()
	_map.selection_mgr.select_single(_town)
	await _wait(0.45)
	_expect(not _deck.card(&"building:demolish").visible, "the last Town Center must not offer Demolish")
	_expect(_deck.card(&"building:special").visible and _deck.card(&"building:special").caption == "Bell", "no Bell")
	_tap(&"building:special")
	_expect(_town.bell_active, "the Bell did not ring")
	await _wait(0.3)
	_tap(&"building:special")
	_expect(not _town.bell_active, "All clear did not end the Bell")
	_map.selection_mgr.deselect_all()
	await _frames(2)
	_expect(_deck.bar_name == &"", "letting go of the building must close its bar")


func _test_meet() -> void:
	var meet: RallyMode = _main.rally_mode
	var barracks: BuildingBase = _own(B.BARRACKS)[0]
	await _open_train()
	var army: Array[Node2D] = []
	for index: int in 4:
		army.append(_spawn(U.INFANTRY, _open_place(FAR) + Vector2(index * 30, 0)))
	await _frames(3)
	_tap(&"train:meet")
	_expect(meet.mode == RallyMode.Mode.ARMY and _deck.card(&"train:meet").note == "At army", "a tap must switch to the army")
	var recruit: UnitBase = await _born(barracks, U.INFANTRY)
	_expect(recruit != null and recruit.move_target.distance_to(army[0].global_position) < 400.0, "the recruit does not run to the army")
	_expect(not recruit in _map.selection_mgr.selected, "a recruit must not be picked")
	var villager: UnitBase = await _born(_town, U.VILLAGER)
	_expect(villager != null and villager.move_target.distance_to(army[0].global_position) > 600.0, "a villager ran to the army")
	# The army runs home: the mode turns back by itself, and the recruit with it.
	for unit: Node2D in army:
		(unit as UnitBase).command_move(_town.global_position + Vector2(200, 160))
	await _wait(0.7)
	_expect(meet.mode == RallyMode.Mode.TOWN, "an army that runs home must turn Meet back to the town")
	_expect(recruit.move_target.distance_to(_town.global_position) < RallyMode.HOME_REACH + 200.0, "the recruit still runs to the front")
	# A fixed place, dragged onto the map.
	var from: Vector2 = _center(&"train:meet")
	var target := Vector2(420, 150)
	_touch(0, from, true)
	_drag(0, target, target - from)
	await _frames(2)
	_touch(0, target, false)
	await _frames(2)
	var world: Vector2 = get_viewport().get_canvas_transform().affine_inverse() * target
	_expect(meet.mode == RallyMode.Mode.HERE and meet.spot.distance_to(world) < 260.0, "the flag stands at %s, wanted %s" % [meet.spot, world])
	_expect(is_instance_valid(meet._flag) and meet._flag.visible, "the flag does not show while the bar is open")
	_expect(_main.ext.save_handlers["meet"].capture.call(null).get("mode") == "here", "Meet is not in the save")
	var guard: UnitBase = await _born(barracks, U.INFANTRY)
	_expect(guard != null and guard.move_target.distance_to(meet.spot) < 200.0, "the next soldier does not go to the flag")
	_deck.close_bar()
	_expect(not meet._flag.visible, "the flag stays when the bar is closed")
	await _open_train()
	_tap(&"train:meet")
	_expect(meet.mode == RallyMode.Mode.TOWN, "a tap must take the flag back")
	_remove(army)


func _test_star() -> void:
	var enemies: Array[Node2D] = []
	for index: int in 4:
		enemies.append(_main._spawn_unit(U.CAVALRY, 1, _town.global_position + Vector2(260 + index * 30, 200)))
	await _wait(1.6)
	_expect(_deck.card(&"train:infantry").star, "Warriors beat riders: no star, the line says %s" % _deck.line_shown())
	for enemy: Node2D in enemies:
		_main._player_units[1].erase(enemy)
		enemy.free()
	_main.deck_orders.handlers[&"train"].sightings._seen.clear()
	_main.deck_orders.refresh()


## Sixty fast taps around the bar: the map beside it, the gaps, the empty place.
func _test_edges() -> void:
	await _open_train()
	_clear_queues()
	var food: int = _food()
	var area: Rect2 = DeckGeometry.bar(_deck.geometry, [7])["area"]
	var gap: float = _deck.card(&"train:villager").get_global_rect().end.x + 1.0
	var free: Rect2 = DeckGeometry.bar(_deck.geometry, [7])["slots"][6]
	for index: int in 60:
		var spot: Vector2 = [Vector2(area.position.x + 7.0 * index, area.position.y - 4.0), Vector2(gap, area.get_center().y), free.get_center()][index % 3]
		_touch(0, spot, true)
		_touch(0, spot, false)
		await get_tree().process_frame
	_expect(_food() == food and _queue(_town).is_empty(), "taps around the bar spent %d food" % (food - _food()))
	# The tap that opens the bar must not run on into a card.
	_deck.close_bar()
	_tap(&"pad:train")
	_tap(&"train:villager")
	_expect(_queue(_town).is_empty(), "a double tap on Train bought a Villager")


## Real packets to a loopback socket: one order each, the next one waits.
func _test_online() -> void:
	await _open_train()
	_clear_queues()
	var server := TCPServer.new()
	var client := WebSocketPeer.new()
	var peer := WebSocketPeer.new()
	if server.listen(0, "127.0.0.1") != OK or client.connect_to_url("ws://127.0.0.1:%d" % server.get_local_port()) != OK:
		return _expect(false, "loopback setup")
	var accepted: bool = false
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
	_town.set_meta("network_id", 7)
	var orders: TrainOrders = _main.deck_orders.handlers[&"train"]
	var spot: Vector2 = _center(&"train:villager")
	_touch(0, spot, true)
	await _wait(1.0)
	_expect(await _sent(client, peer, "train") == 1 and not orders.is_answered(), "a held card must wait for the server")
	_deck.undo.clear()
	# The snapshot brings the answer.
	var queue := _town.get_production_queue() as ProductionQueue
	queue.queue.append(U.VILLAGER)
	queue.paid_costs.append({"food": 50})
	await _wait(0.6)
	_expect(_deck.undo.size() == 1, "Undo comes with the answer, has %d" % _deck.undo.size())
	_expect(await _sent(client, peer, "train") == 1, "after the answer the next one goes out")
	_touch(0, spot, false)
	NetworkSession._socket = null
	NetworkSession.online = false
	NetworkSession.state = "idle"
	NetworkSession.set_process(true)
	queue.queue.clear()
	queue.paid_costs.clear()
	client.close()
	peer.close()
	server.stop()


## A fixed place and a queue, through a real save into a fresh match.
func _test_reload() -> void:
	_main.free()
	await get_tree().process_frame
	await _start()
	var spot: Vector2 = _town.global_position + _open_place(Vector2(400, 300))
	_main.rally_mode.set_spot(spot)
	spot = _main.rally_mode.spot
	await _open_train()
	_tap(&"train:villager")
	var codec := SAVE.new()
	var data: Dictionary = bytes_to_var(var_to_bytes(codec.capture(_main)))
	_expect(SAVE.validate(data) == "", "the save is refused: %s" % SAVE.validate(data))
	_main.free()
	await get_tree().process_frame
	SoloSave._pending_restore = data
	await _start()
	await _open_train()
	_expect(_main.rally_mode.mode == RallyMode.Mode.HERE and _main.rally_mode.spot.is_equal_approx(spot), "the flag was lost with the reload")
	_expect(is_instance_valid(_main.rally_mode._flag) and _main.rally_mode._flag.visible, "the flag does not show after a reload")
	var before: int = _queue(_main._player_town_center).size()
	_tap(&"train:villager")
	_expect(before == 1 and _queue(_main._player_town_center).size() == 2, "training is dead after a reload")


func _sent(client: WebSocketPeer, peer: WebSocketPeer, operation: String) -> int:
	for frame: int in 20:
		client.poll()
		peer.poll()
		await get_tree().process_frame
	var count: int = 0
	while peer.get_available_packet_count() > 0:
		var packet: Dictionary = JSON.parse_string(peer.get_packet().get_string_from_utf8())
		if packet["command"] == operation:
			count += 1
	return count


func _measure() -> void:
	for index: int in 80:
		_spawn(U.INFANTRY, Vector2(200 + index * 4, 200))
	for bar: StringName in [&"train", &"building"]:
		if bar == &"building":
			_map.selection_mgr.select_single(_town)
		else:
			_deck.open_bar(bar)
		var started: int = Time.get_ticks_usec()
		for turn: int in 50:
			_main.deck_orders.refresh()
		var each: float = float(Time.get_ticks_usec() - started) / 50000.0
		print("[METRIC] refresh with the %s bar open: %.3f ms" % [bar, each])
		_expect(each < 3.0, "%s costs %.2f ms a refresh" % [bar, each])


# --- Helpers ---

func _open_train() -> void:
	if _deck.bar_name != &"train":
		_deck.open_bar(&"train")
	await _wait(0.45)


func _queue(building: BuildingBase) -> Array:
	return (building.get_production_queue() as ProductionQueue).queue


func _clear_queues() -> void:
	for entry: BuildingBase in _main._player_buildings[0]:
		var queue := entry.get_production_queue() as ProductionQueue
		while queue != null and not queue.queue.is_empty():
			queue.cancel_unit(queue.queue.size() - 1)
	_main.deck_orders.refresh()


func _own(kind: int) -> Array[BuildingBase]:
	var found: Array[BuildingBase] = []
	for entry: Variant in _main._player_buildings[0]:
		if is_instance_valid(entry) and not entry.is_queued_for_deletion() and entry.building_type == kind and entry.state != BuildingBase.State.DESTROYED:
			found.append(entry)
	return found


func _building(kind: int, offset: Vector2i) -> BuildingBase:
	var home: Vector2i = _map.world_to_tile(_town.global_position)
	for y: int in 8:
		for x: int in 8:
			var building: BuildingBase = _main._spawn_building(kind, 0, home + offset + Vector2i(x, y))
			if building != null:
				building.add_build_progress(100000.0)
				building.state = BuildingBase.State.ACTIVE
				return building
	_failures.append("no room for a building")
	return null


func _born(building: BuildingBase, type: int) -> UnitBase:
	var before: Array = _main._player_units[0].duplicate()
	_main._on_train_unit_requested(building, type)
	var queue := building.get_production_queue() as ProductionQueue
	queue.current_progress = queue.current_train_time - 0.01
	await _wait(0.15)
	for unit: Variant in _main._player_units[0]:
		if not unit in before:
			return unit
	_failures.append("nobody was born")
	return null


func _spawn(type: int, offset: Vector2) -> Node2D:
	return _main._spawn_unit(type, 0, _town.global_position + offset)


func _remove(units: Array[Node2D]) -> void:
	for unit: Node2D in units:
		_main._player_units[0].erase(unit)
		unit.free()


## A place on the screen with free ground and nothing to pick around it.
func _open_ground() -> Vector2:
	for y: int in range(110, 260, 15):
		for x: int in range(200, 640, 20):
			var spot := Vector2(x, y)
			var world: Vector2 = get_viewport().get_canvas_transform().affine_inverse() * spot
			if not _deck.owns_point(spot) and _map.is_tile_walkable(_map.world_to_tile(world)) \
					and [Vector2.ZERO, Vector2(40, 0), Vector2(-40, 0), Vector2(0, 40), Vector2(0, -40)].all(
						func(offset: Vector2) -> bool: return _map.selection_mgr._get_node_at(world + offset, true) == null):
				return spot
	_failures.append("no open ground on the screen")
	return Vector2.ZERO


## Open ground near that place, as an offset from the town.
func _open_place(offset: Vector2) -> Vector2:
	for ring: int in 12:
		for turn: int in 8:
			var place: Vector2 = offset + Vector2.from_angle(turn * TAU / 8.0) * ring * 50.0
			if _map.is_tile_walkable(_map.world_to_tile(_town.global_position + place)):
				return place
	return offset


func _food() -> int:
	return int(ResourceManager.get_all_resources(0)["food"])


func _give(amount: int) -> void:
	for kind: String in ["food", "wood", "gold"]:
		ResourceManager.add_resource(0, kind, amount)


## Leaves food for so many villagers and nothing else.
func _poor(villagers: int) -> void:
	ResourceManager._player_resources[0] = {"food": int(UnitData.get_unit_cost(U.VILLAGER, 0)["food"]) * villagers, "wood": 0, "gold": 0}


func _room(amount: int) -> void:
	GameManager.players[0]["max_population"] = 200
	GameManager.players[0]["population_cap"] = amount


func _center(id: StringName) -> Vector2:
	return _deck.card(id).get_global_rect().get_center()


func _tap(id: StringName, index: int = 0) -> void:
	_expect(_deck.card(id).is_visible_in_tree(), "%s is not there to tap" % id)
	_touch(index, _center(id), true)
	_touch(index, _center(id), false)


func _touch(index: int, at: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = at
	event.pressed = pressed
	get_viewport().push_input(event, true)


func _drag(index: int, at: Vector2, relative: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = at
	event.relative = relative
	get_viewport().push_input(event, true)


func _wait(seconds: float) -> void:
	var until: int = Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame


func _frames(count: int) -> void:
	for frame: int in count:
		await get_tree().process_frame


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
