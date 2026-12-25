extends "res://tools/deck_fixture.gd"
## Train bar and building bar in a real match, played through real touches:
## buying, holding, undo, the missing building, a building's own bar, Meet.

const U := UnitData.UnitType
const B := BuildingData.BuildingType
const FAR := Vector2(1500, 500)


func _init() -> void:
	speed = 1.0
	rich = false


func run_cases() -> void:
	case_name = "deck_train_match"
	give(5000)
	_room(200)
	# Nobody works, so every change in the stores is an order.
	for worker: Node2D in main._player_units[0]:
		worker.process_mode = Node.PROCESS_MODE_DISABLED

	await _test_villagers()
	await _test_undo()
	await _test_hold()
	await _test_refusals()
	await _test_new_age()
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


func _test_villagers() -> void:
	await _open_train()
	var food: int = _food()
	for index: int in 5:
		tap(&"train:villager")
	expect(_queue(tc).size() == 5, "five quick taps must queue five, got %d" % _queue(tc).size())
	expect(food - _food() == 5 * int(UnitData.get_unit_cost(U.VILLAGER, 0)["food"]), "five villagers cost %d" % (food - _food()))
	expect(deck.card(&"train:villager").badge == "5", "the card says %s" % deck.card(&"train:villager").badge)
	expect(not deck.card(&"train:meet").visible, "Meet shows before the first soldier building")
	_clear_queues()


func _test_undo() -> void:
	deck.undo.clear()
	var food: int = _food()
	tap(&"train:villager")
	tap(&"train:villager")
	expect(deck.undo.size() == 2 and deck.undo.newest_label() == DeckWords.unit(U.VILLAGER), "Undo says %s" % deck.undo.newest_label())
	await wait(0.45)
	tap(&"undo:last")
	expect(_queue(tc).size() == 1, "one Undo takes back one")
	await wait(0.45)
	tap(&"undo:last")
	expect(_queue(tc).is_empty() and _food() == food, "everything is paid back, %d of %d" % [_food(), food])


func _test_hold() -> void:
	await wait(0.45)
	var spot: Vector2 = center(&"train:villager")
	touch(0, spot, true)
	await wait(1.4)
	touch(0, spot, false)
	var bought: int = _queue(tc).size()
	expect(bought >= 3 and bought <= 6, "1.4 s of holding bought %d" % bought)
	await wait(0.5)
	expect(_queue(tc).size() == bought, "it went on after the finger was lifted")
	_clear_queues()
	# It stops by itself when the food runs out.
	give(5000)
	_poor(2)
	await wait(0.1)
	touch(0, spot, true)
	await wait(1.6)
	expect(_queue(tc).size() == 2, "food for two bought %d" % _queue(tc).size())
	touch(0, spot, false)
	_clear_queues()
	give(5000)


func _test_refusals() -> void:
	_poor(0)
	await wait(0.3)
	expect(not deck.card(&"train:villager").missing.is_empty(), "the missing price must be marked")
	var said: String = deck.panel(&"train").line_text()
	expect(said.begins_with("Next: "), "nothing to buy: the line says %s" % said)
	tap(&"train:villager")
	expect(_queue(tc).is_empty() and " more " in deck.line_shown(), "too dear says %s" % deck.line_shown())
	give(5000)
	_room(0)
	await wait(0.3)
	expect(deck.card(&"train:villager").note == "No room", "no room shows %s" % deck.card(&"train:villager").note)
	tap(&"train:villager")
	expect(deck.line_shown() == "Build a House first" and deck.card(&"town:homes").pointed, "no room says %s" % deck.line_shown())
	_room(200)
	await wait(0.3)
	expect(TrainOrders.TYPES.keys().filter(func(id: StringName) -> bool: return deck.card(id).visible) == [&"train:villager", &"train:infantry"], "the first age has a Villager and the Barracks")
	expect(not deck.covers(center(&"train:archer")), "the empty place of the Archer takes touches")


## Cards that come with an age glow until they were on the screen for 4 s; till
## then the bar's button has a dot. A loaded match has nothing new.
func _test_new_age() -> void:
	deck.close_bar()
	await wait(0.4)
	expect(not card(&"pad:train").fresh and not card(&"pad:build").fresh, "a dot before anything came")
	GameManager.players[0].age = 2
	await wait(0.4)
	expect(card(&"pad:train").fresh and card(&"pad:build").fresh, "no dot for the new cards")
	await _open_train()
	expect(card(&"train:archer").visible and card(&"train:archer").fresh and not card(&"train:infantry").fresh and not card(&"train:villager").fresh and not card(&"train:siege").visible, "the Archer card is there and glows")
	await wait(0.4)
	expect(not card(&"pad:train").fresh and card(&"pad:build").fresh, "the dot goes when its bar opens, the other stays")
	await wait(1.5)
	deck.close_bar()
	await wait(3.0)
	await _open_train()
	expect(card(&"train:archer").fresh, "the glow ran out while the bar was closed")
	await wait(2.8)
	expect(not card(&"train:archer").fresh, "it still glows after 4 s")
	GameManager.players[0].age = 3
	GameManager.game_time += 60.0
	await wait(0.4)
	expect(not card(&"train:siege").fresh and card(&"train:siege").visible, "what a loaded match has is not new")
	GameManager.players[0].age = 1
	await wait(0.4)


func _test_missing_building() -> void:
	deck.undo.clear()
	var before: int = _own(B.BARRACKS).size()
	var card: DeckCard = deck.card(&"train:infantry")
	expect(card.plus and card.caption == "Barracks", "the Warrior card must offer the Barracks, says %s" % card.caption)
	for index: int in 3:
		tap(&"train:infantry")
	expect(_own(B.BARRACKS).size() == before + 1, "three quick taps built %d" % (_own(B.BARRACKS).size() - before))
	await wait(0.3)
	expect(card.note == "Coming" and not card.plus, "then it says %s" % card.note)
	var site: BuildingBase = _own(B.BARRACKS)[0]
	expect(site.global_position.distance_to(tc.global_position) < 1200.0, "it was built far from home")
	await wait(0.2)
	tap(&"undo:last")
	await frames(3)
	expect(_own(B.BARRACKS).is_empty(), "Undo leaves the Barracks standing")
	await wait(0.5)
	tap(&"train:infantry")
	site = _own(B.BARRACKS)[0]
	site.add_build_progress(100000.0)
	await wait(0.3)
	expect(site.state == BuildingBase.State.ACTIVE and not card.plus and card.caption != "Barracks", "a finished Barracks must turn into the Warrior")
	expect(deck.card(&"train:meet").visible and deck.card(&"train:meet").note == "At town", "Meet must show now")
	tap(&"train:infantry")
	expect(_queue(site) == [U.INFANTRY], "the Warrior was not queued")
	# The next one goes where the wait is shorter.
	var second: BuildingBase = _building(B.BARRACKS, Vector2i(-9, 6))
	main.deck_orders.refresh()
	tap(&"train:infantry")
	expect(_queue(second) == [U.INFANTRY], "the second Warrior must go to the free Barracks")
	_clear_queues()


func _test_keeps_selection() -> void:
	var fighters: Array[Node2D] = [_spawn(U.INFANTRY, Vector2(150, 160)), _spawn(U.INFANTRY, Vector2(190, 160))]
	map.selection_mgr.select_many(fighters)
	await frames(2)
	tap(&"train:infantry")
	tap(&"train:villager")
	expect(map.selection_mgr.selected.size() == 2, "buying let go of the soldiers")
	_clear_queues()
	map.selection_mgr.deselect_all()
	remove(fighters)


func _test_two_thumbs() -> void:
	var fighters: Array[Node2D] = [_spawn(U.INFANTRY, Vector2(150, 160))]
	map.selection_mgr.select_many(fighters)
	await _open_train()
	var spot: Vector2 = center(&"train:villager")
	touch(0, spot, true)
	await wait(0.5)
	var field: Vector2 = open_ground()
	touch(1, field, true)
	await frames(2)
	touch(1, field, false)
	await wait(0.6)
	touch(0, spot, false)
	expect((fighters[0] as UnitBase).current_state == UnitBase.State.MOVING, "the map tap beside it gave no order")
	expect(_queue(tc).size() >= 2, "holding beside a map tap bought %d" % _queue(tc).size())
	_clear_queues()
	map.selection_mgr.deselect_all()
	remove(fighters)
	await _open_train()


func _test_pause() -> void:
	var spot: Vector2 = center(&"train:villager")
	touch(0, spot, true)
	main._on_pause_requested()
	await wait(0.8)
	touch(0, spot, false)
	expect(_queue(tc).is_empty(), "a pause bought %d" % _queue(tc).size())
	main._on_resume_requested()
	await wait(0.3)
	await _open_train()


func _test_holds_off() -> void:
	GameManager.hold_shortcuts_enabled = false
	var spot: Vector2 = center(&"train:villager")
	touch(0, spot, true)
	await wait(1.0)
	touch(0, spot, false)
	expect(_queue(tc).size() == 1, "with holds off a long press is one, got %d" % _queue(tc).size())
	GameManager.hold_shortcuts_enabled = true
	_clear_queues()


func _test_building_bar() -> void:
	deck.close_bar()
	var barracks: BuildingBase = _own(B.BARRACKS)[0]
	var other: BuildingBase = _own(B.BARRACKS)[1]
	map.selection_mgr.select_single(barracks)
	await wait(0.45)
	expect(deck.bar_name == &"building", "picking a building opens %s" % deck.bar_name)
	var food: int = _food()
	for index: int in 3:
		tap(&"building:make_0")
	expect(_queue(barracks).size() == 3 and _queue(other).is_empty(), "its bar must use this building: %s %s" % [_queue(barracks), _queue(other)])
	await wait(0.3)
	tap(&"building:cancel")
	expect(_queue(barracks).size() == 2, "Cancel last left %d" % _queue(barracks).size())
	var spot: Vector2 = center(&"building:cancel")
	touch(0, spot, true)
	await wait(1.2)
	touch(0, spot, false)
	expect(_queue(barracks).is_empty() and _food() == food, "holding Cancel must empty the queue and pay all back, %d of %d" % [_food(), food])
	# Demolish needs the full hold.
	tap(&"building:demolish")
	await wait(0.2)
	expect(is_instance_valid(barracks) and barracks.state == BuildingBase.State.ACTIVE, "a tap tore it down")
	tap(&"pad:back")
	await frames(2)
	expect(deck.bar_name == &"" and map.selection_mgr.selected.is_empty(), "X must let go of the building")
	map.selection_mgr.select_single(other)
	await wait(0.45)
	spot = center(&"building:demolish")
	touch(0, spot, true)
	await wait(0.9)
	touch(0, spot, false)
	await frames(3)
	expect(_own(B.BARRACKS).size() == 1, "the hold did not tear it down")
	# The Town Center: no Demolish, a bell, new villagers.
	map.selection_mgr.deselect_all()
	map.selection_mgr.select_single(tc)
	await wait(0.45)
	expect(not deck.card(&"building:demolish").visible, "the last Town Center must not offer Demolish")
	expect(deck.card(&"building:special").visible and deck.card(&"building:special").caption == "Bell", "no Bell")
	tap(&"building:special")
	expect(tc.bell_active, "the Bell did not ring")
	await wait(Garrison.BELL_REPEAT_MSEC / 1000.0 + 0.1)
	tap(&"building:special")
	expect(not tc.bell_active, "All clear did not end the Bell")
	map.selection_mgr.deselect_all()
	await frames(2)
	expect(deck.bar_name == &"", "letting go of the building must close its bar")


func _test_meet() -> void:
	var meet: RallyMode = main.rally_mode
	var barracks: BuildingBase = _own(B.BARRACKS)[0]
	await _open_train()
	var army: Array[Node2D] = []
	for index: int in 4:
		army.append(_spawn(U.INFANTRY, _open_place(FAR) + Vector2(index * 30, 0)))
	await frames(3)
	tap(&"train:meet")
	expect(meet.mode == RallyMode.Mode.ARMY and deck.card(&"train:meet").note == "At army", "a tap must switch to the army")
	expect(line() == "New soldiers run to your largest group", "with an army it says '%s'" % line())
	# The first waits beside the Barracks; with the third all three go.
	var recruit: UnitBase = await _born(barracks, U.INFANTRY)
	await wait(0.6)
	expect(recruit != null and recruit.move_target.distance_to(barracks.global_position) < 400.0 and main.new_soldiers.is_waiting(recruit), "the first recruit walks alone to the army")
	var second: UnitBase = await _born(barracks, U.INFANTRY)
	await wait(0.6)
	expect(main.new_soldiers.is_waiting(recruit) and main.new_soldiers.is_waiting(second), "two do not go yet")
	var third: UnitBase = await _born(barracks, U.INFANTRY)
	await wait(0.6)
	for man: UnitBase in [recruit, second, third]:
		expect(man.move_target.distance_to(army[0].global_position) < 400.0 and not main.new_soldiers.is_waiting(man), "the three do not set out together")
	expect(recruit != null and recruit.move_target.distance_to(army[0].global_position) < 400.0, "the recruit does not run to the army")
	expect(not recruit in map.selection_mgr.selected, "a recruit must not be picked")
	var villager: UnitBase = await _born(tc, U.VILLAGER)
	expect(villager != null and villager.move_target.distance_to(army[0].global_position) > 600.0, "a villager ran to the army")
	# The army runs home: the mode turns back by itself, and the recruit with it.
	for unit: Node2D in army:
		(unit as UnitBase).command_move(tc.global_position + Vector2(200, 160))
	await wait(0.7)
	expect(meet.mode == RallyMode.Mode.TOWN, "an army that runs home must turn Meet back to the town")
	# He sent them home and taps Meet to say so: it stays, once.
	var trains: TrainOrders = main.deck_orders.handlers[&"train"]
	tap(&"train:meet")
	expect(meet.mode == RallyMode.Mode.TOWN and line() == "New soldiers meet in town", "a tap turns Meet back to the army that runs: %s" % line())
	tap(&"train:meet")
	expect(meet.mode == RallyMode.Mode.ARMY, "a second tap means the army")
	tap(&"train:meet")
	trains._turned_at = Time.get_ticks_msec() - TrainOrders.TURNED_MSEC
	tap(&"train:meet")
	expect(meet.mode == RallyMode.Mode.ARMY, "long after it has turned a tap changes nothing")
	tap(&"train:meet")
	expect(recruit.move_target.distance_to(tc.global_position) < RallyMode.HOME_REACH + 200.0, "the recruit still runs to the front")
	# A fixed place, dragged onto the map.
	var from: Vector2 = center(&"train:meet")
	var target := Vector2(420, 150)
	touch(0, from, true)
	move(0, target - (target - from), target)
	await frames(2)
	touch(0, target, false)
	await frames(2)
	var world: Vector2 = get_viewport().get_canvas_transform().affine_inverse() * target
	expect(meet.mode == RallyMode.Mode.HERE and meet.spot.distance_to(world) < 260.0, "the flag stands at %s, wanted %s" % [meet.spot, world])
	expect(is_instance_valid(meet._flag) and meet._flag.visible, "the flag does not show while the bar is open")
	expect(main.ext.save_handlers["meet"].capture.call(null).get("mode") == "here", "Meet is not in the save")
	var guard: UnitBase = await _born(barracks, U.INFANTRY)
	expect(guard != null and guard.move_target.distance_to(meet.spot) < 200.0, "the next soldier does not go to the flag")
	deck.close_bar()
	expect(not meet._flag.visible, "the flag stays when the bar is closed")
	await _open_train()
	tap(&"train:meet")
	expect(meet.mode == RallyMode.Mode.TOWN, "a tap must take the flag back")
	remove(main._player_units[0].filter(func(unit: Variant) -> bool: return main._is_live_owned_fighter(unit)))
	(main.deck_orders.handlers[&"train"] as TrainOrders)._turned_at = -TrainOrders.TURNED_MSEC
	tap(&"train:meet")
	expect(meet.mode == RallyMode.Mode.ARMY and line() == "No army yet. New soldiers wait in town.", "without a soldier it says '%s'" % line())
	tap(&"train:meet")


func _test_star() -> void:
	var enemies: Array[Node2D] = []
	for index: int in 4:
		enemies.append(main._spawn_unit(U.CAVALRY, 1, tc.global_position + Vector2(260 + index * 30, 200)))
	await wait(1.6)
	expect(deck.card(&"train:infantry").star, "Warriors beat riders: no star, the line says %s" % deck.line_shown())
	for enemy: Node2D in enemies:
		main._player_units[1].erase(enemy)
		enemy.free()
	main.deck_orders.handlers[&"train"].sightings._seen.clear()
	main.deck_orders.refresh()


## Sixty fast taps around the bar: the map beside it, the gaps, the empty place.
func _test_edges() -> void:
	await _open_train()
	_clear_queues()
	var food: int = _food()
	var area: Rect2 = DeckGeometry.bar(deck.geometry, [7])["area"]
	var gap: float = deck.card(&"train:villager").get_global_rect().end.x + 1.0
	var free: Rect2 = DeckGeometry.bar(deck.geometry, [7])["slots"][6]
	for index: int in 60:
		var spot: Vector2 = [Vector2(area.position.x + 7.0 * index, area.position.y - 4.0), Vector2(gap, area.get_center().y), free.get_center()][index % 3]
		touch(0, spot, true)
		touch(0, spot, false)
		await get_tree().process_frame
	expect(_food() == food and _queue(tc).is_empty(), "taps around the bar spent %d food" % (food - _food()))
	# A nervous double tap on the button buys nothing.
	deck.close_bar()
	tap(&"pad:train")
	tap(&"pad:train")
	expect(_queue(tc).is_empty(), "a double tap on Train bought a Villager")


## Real packets to a loopback socket: one order each, the next one waits.
func _test_online() -> void:
	await _open_train()
	_clear_queues()
	var server := TCPServer.new()
	var client := WebSocketPeer.new()
	var peer := WebSocketPeer.new()
	if server.listen(0, "127.0.0.1") != OK or client.connect_to_url("ws://127.0.0.1:%d" % server.get_local_port()) != OK:
		return expect(false, "loopback setup")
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
	tc.set_meta("network_id", 7)
	var orders: TrainOrders = main.deck_orders.handlers[&"train"]
	var spot: Vector2 = center(&"train:villager")
	touch(0, spot, true)
	await wait(1.0)
	expect(await _sent(client, peer, "train") == 1 and not orders.is_answered(), "a held card must wait for the server")
	deck.undo.clear()
	# The snapshot brings the answer.
	var queue := tc.get_production_queue() as ProductionQueue
	queue.queue.append(U.VILLAGER)
	queue.paid_costs.append({"food": 50})
	await wait(0.6)
	expect(deck.undo.size() == 1, "Undo comes with the answer, has %d" % deck.undo.size())
	expect(await _sent(client, peer, "train") == 1, "after the answer the next one goes out")
	touch(0, spot, false)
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
	main.free()
	await get_tree().process_frame
	await boot()
	var spot: Vector2 = tc.global_position + _open_place(Vector2(400, 300))
	main.rally_mode.set_spot(spot)
	spot = main.rally_mode.spot
	await _open_train()
	tap(&"train:villager")
	await save_and_reload()
	await _open_train()
	expect(main.rally_mode.mode == RallyMode.Mode.HERE and main.rally_mode.spot.is_equal_approx(spot), "the flag was lost with the reload")
	expect(is_instance_valid(main.rally_mode._flag) and main.rally_mode._flag.visible, "the flag does not show after a reload")
	var before: int = _queue(main._player_town_center).size()
	tap(&"train:villager")
	expect(before == 1 and _queue(main._player_town_center).size() == 2, "training is dead after a reload")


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
			map.selection_mgr.select_single(tc)
		else:
			deck.open_bar(bar)
		# The best of five rounds: other work on the machine is not the deck's.
		var each: float = INF
		for round_index: int in 5:
			var started: int = Time.get_ticks_usec()
			for turn: int in 10:
				main.deck_orders.refresh()
			each = minf(each, float(Time.get_ticks_usec() - started) / 10000.0)
		print("[METRIC] refresh with the %s bar open: %.3f ms" % [bar, each])
		expect(each < 3.0, "%s costs %.2f ms a refresh" % [bar, each])


# --- Helpers ---

func _open_train() -> void:
	if deck.bar_name != &"train":
		deck.open_bar(&"train")
	await wait(0.45)


func _queue(building: BuildingBase) -> Array:
	return (building.get_production_queue() as ProductionQueue).queue


func _clear_queues() -> void:
	for entry: BuildingBase in main._player_buildings[0]:
		var queue := entry.get_production_queue() as ProductionQueue
		while queue != null and not queue.queue.is_empty():
			queue.cancel_unit(queue.queue.size() - 1)
	main.deck_orders.refresh()


func _own(kind: int) -> Array[BuildingBase]:
	var found: Array[BuildingBase] = []
	for entry: Variant in main._player_buildings[0]:
		if is_instance_valid(entry) and not entry.is_queued_for_deletion() and entry.building_type == kind and entry.state != BuildingBase.State.DESTROYED:
			found.append(entry)
	return found


func _building(kind: int, offset: Vector2i) -> BuildingBase:
	var home: Vector2i = map.world_to_tile(tc.global_position)
	for y: int in 8:
		for x: int in 8:
			var building: BuildingBase = main._spawn_building(kind, 0, home + offset + Vector2i(x, y))
			if building != null:
				building.complete_instantly()
				return building
	failures.append("no room for a building")
	return null


func _born(building: BuildingBase, type: int) -> UnitBase:
	var before: Array = main._player_units[0].duplicate()
	main._on_train_unit_requested(building, type)
	var queue := building.get_production_queue() as ProductionQueue
	queue.current_progress = queue.current_train_time - 0.01
	await wait(0.15)
	for unit: Variant in main._player_units[0]:
		if not unit in before:
			return unit
	failures.append("nobody was born")
	return null


func _spawn(type: int, offset: Vector2) -> Node2D:
	return main._spawn_unit(type, 0, tc.global_position + offset)


## Open ground near that place, as an offset from the town.
func _open_place(offset: Vector2) -> Vector2:
	for ring: int in 12:
		for turn: int in 8:
			var place: Vector2 = offset + Vector2.from_angle(turn * TAU / 8.0) * ring * 50.0
			if map.is_tile_walkable(map.world_to_tile(tc.global_position + place)):
				return place
	return offset


func _food() -> int:
	return int(ResourceManager.get_all_resources(0)["food"])


## Leaves food for so many villagers and nothing else.
func _poor(villagers: int) -> void:
	ResourceManager._player_resources[0] = {"food": int(UnitData.get_unit_cost(U.VILLAGER, 0)["food"]) * villagers, "wood": 0, "gold": 0}


func _room(amount: int) -> void:
	GameManager.players[0]["max_population"] = 200
	GameManager.players[0]["population_cap"] = amount
