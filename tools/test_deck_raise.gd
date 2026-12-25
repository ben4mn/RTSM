extends "res://tools/deck_fixture.gd"
## A type button pulled up trains one more of that kind, from anywhere, and
## nothing else changes: not the hand, not the view, not the row that is open.

const T := UnitData.UnitType
const B := BuildingData.BuildingType
const KINDS: Dictionary[StringName, int] = {&"army:archer": T.ARCHER, &"army:cavalry": T.CAVALRY, &"army:infantry": T.INFANTRY, &"army:siege": T.SIEGE}
const HOMES: Dictionary[int, int] = {T.ARCHER: B.ARCHERY_RANGE, T.CAVALRY: B.STABLE, T.INFANTRY: B.BARRACKS, T.SIEGE: B.SIEGE_WORKSHOP}
const PLATES: Dictionary[int, String] = {T.ARCHER: "+1 Archer", T.CAVALRY: "+1 Rider", T.INFANTRY: "+1 Warrior", T.SIEGE: "+1 Siege"}
const UP := Vector2(6, -52)

var _sel: SelectionManager
var _men: Dictionary[int, UnitBase] = {}
var _homes: Dictionary[int, BuildingBase] = {}


func _init() -> void:
	screen = Vector2i(867, 669)
	speed = 1.0


func run_cases() -> void:
	case_name = "deck_raise"
	GameManager.pull_hints_left = 0
	GameManager.players[0]["age"] = 3
	map.fog_of_war.reveal_all()
	_sel = map.selection_mgr
	for worker: Node2D in main._player_units[0]:
		worker.process_mode = Node.PROCESS_MODE_DISABLED
	await _missing_building()
	await _one_of_each()
	await _the_hand_stays()
	await _the_row_stays()
	await _what_is_no_raise()
	await _drags_stay_drags()
	await _taps_holds_and_chords_stay()
	await _money_is_short()
	await _no_homes()
	await _the_number()
	await _the_hint()
	await _online()


func _missing_building() -> void:
	for kind: int in KINDS.values():
		_men[kind] = place(kind, 0, tc.global_position + Vector2(150 + 40 * _men.size(), 170))
	await _ready_again()
	# It waits for its wood, and a second pull does not take it back.
	_bank(0)
	for turn: int in 2:
		await _raise(&"army:archer", UP, 0.12, "+ Range")
		expect(deck.snapshot["kept"] == [&"build:range"] and "more wood" in line(), "pull %d without wood: %s wait, the line says '%s'" % [turn + 1, deck.snapshot["kept"], line()])
		await wait(0.5)
	deck.undo.pop()
	_bank(5000)
	var before: Array = _own(B.ARCHERY_RANGE)
	await _raise(&"army:archer", UP, 0.12, "+ Range")
	expect(before.is_empty() and _own(B.ARCHERY_RANGE).size() == 1, "without a Range a pull up builds %d" % _own(B.ARCHERY_RANGE).size())
	expect(_sel.selected.is_empty(), "somebody is picked by it")
	await _raise(&"army:archer", UP, 0.12, "Range coming")
	expect(_own(B.ARCHERY_RANGE).size() == 1 and line() == "Range is on its way", "while it is built: %d, the line says '%s'" % [_own(B.ARCHERY_RANGE).size(), line()])
	_own(B.ARCHERY_RANGE)[0].complete_instantly()
	_homes[T.ARCHER] = _own(B.ARCHERY_RANGE)[0]
	# Soldiers in the hand stay there, and the next tap on the map is theirs: it does not
	# move the building.
	await _ready_again()
	_bank(5000)
	var warrior: Array[Node2D] = [_men[T.INFANTRY]]
	_sel.select_many(warrior)
	await _raise(&"army:cavalry", UP, 0.12, "+ Stable")
	expect(_own(B.STABLE).size() == 1 and _sel.selected == warrior, "with a Warrior in the hand: %d Stables, %d picked" % [_own(B.STABLE).size(), _sel.selected.size()])
	expect(not (main.deck_orders.handlers[&"build"] as BuildOrders).fresh.is_open() and line() == "Stable placed.", "the next tap still moves the building: '%s'" % line())
	_sel.deselect_all()
	_own(B.STABLE)[0].complete_instantly()
	_homes[T.CAVALRY] = _own(B.STABLE)[0]
	for kind: int in [T.INFANTRY, T.SIEGE]:
		_homes[kind] = _building(HOMES[kind], Vector2i(-9 + 4 * _homes.size(), 7))
	deck.undo.clear()


func _one_of_each() -> void:
	await _ready_again()
	_bank(5000)
	for id: StringName in KINDS:
		var kind: int = KINDS[id]
		var gold: Dictionary = ResourceManager.get_all_resources(0)
		var camera: Vector2 = map.camera.position
		await _raise(id, UP, 0.12, PLATES[kind])
		expect(_queue(kind) == [kind], "%s pulled up: the queue holds %s" % [id, _queue(kind)])
		expect(_sel.selected.is_empty() and map.camera.position == camera, "%s: %d picked, the view moved %s" % [id, _sel.selected.size(), map.camera.position - camera])
		expect(deck.bar_name == &"" and not _marks().card_plate_shown(), "%s: a row opened, or the plate stays" % id)
		expect(not " picked" in line(), "%s: the line still says '%s'" % [id, line()])
		expect(undo_label() == DeckWords.unit(kind), "%s: Undo says '%s'" % [id, undo_label()])
		await wait(0.4)
		tap(&"undo:last")
		expect(_queue(kind).is_empty() and ResourceManager.get_all_resources(0) == gold, "%s: Undo does not pay it back" % id)
	# Dead or gone: the button stands there and brings the first one back.
	remove([_men[T.ARCHER]])
	await _raise(&"army:archer")
	expect(_queue(T.ARCHER).size() == 1, "with no Archer left a pull up trains none")
	_men[T.ARCHER] = place(T.ARCHER, 0, tc.global_position + Vector2(150, 170))


func _the_hand_stays() -> void:
	await _ready_again()
	_bank(5000)
	var workers: Array[Villager] = own_villagers()
	for hand: Array in [[_men[T.INFANTRY], _men[T.CAVALRY]], [workers[0], workers[1]], [_men[T.ARCHER]], []]:
		_clear_queues()
		var nodes: Array[Node2D] = []
		nodes.assign(hand)
		_sel.select_many(nodes)
		await _raise(&"army:archer")
		expect(_sel.selected == nodes and _queue(T.ARCHER).size() == 1, "%d were in the hand, now %s, %d trained" % [nodes.size(), _sel.selected, _queue(T.ARCHER).size()])
	# They still take the next order.
	_sel.select_many([_men[T.INFANTRY]] as Array[Node2D])
	await _raise(&"army:siege")
	await wait(0.1)
	tap_at(open_ground())
	expect(_men[T.INFANTRY].attack_move and not _men[T.SIEGE].attack_move, "the next tap on the map is no order for those who were in the hand")
	_men[T.INFANTRY].command_stop()
	# Those who have just left it get their next stop all the same.
	await _ready_again()
	_sel.select_many([_men[T.CAVALRY]] as Array[Node2D])
	tap_at(open_ground())
	await wait(0.8)
	expect(_sel.selected.is_empty() and _sel.just_sent() == [_men[T.CAVALRY]], "fixture: he has not left the hand")
	await _raise(&"army:archer")
	expect(_sel.selected.is_empty() and _sel.just_sent() == [_men[T.CAVALRY]], "after a pull on the button a pull up on the map means %s" % [_sel.just_sent()])
	_men[T.CAVALRY].command_stop()


func _the_row_stays() -> void:
	await _ready_again()
	_bank(5000)
	deck.open_bar(&"train")
	await wait(0.3)
	await _raise(&"army:cavalry")
	expect(deck.bar_name == &"train" and _queue(T.CAVALRY).size() == 1, "Train is '%s' after it" % deck.bar_name)
	expect(card(&"train:cavalry").badge == "1", "the card in Train says '%s'" % card(&"train:cavalry").badge)
	deck.close_bar()
	# A building in the hand has its own row.
	_sel.select_single(tc)
	expect(deck.bar_name == &"building", "a picked town opens no row")
	await _raise(&"army:cavalry")
	expect(_sel.selected == [tc] and deck.bar_name == &"building", "the town: %s picked, row '%s'" % [_sel.selected, deck.bar_name])
	_sel.deselect_all()


func _what_is_no_raise() -> void:
	for case: Array in [["a slip", Vector2(3, -20), 0.1], ["a slow stroke", UP, 0.8], ["a slanted one", Vector2(38, -50), 0.1], ["one to the side", Vector2(56, 0), 0.1]]:
		await _ready_again()
		await _raise(&"army:infantry", case[1], case[2])
		expect(_nothing_trained(), "%s trains somebody" % case[0])
		expect(_sel.selected == [_men[T.INFANTRY]], "%s: picked are %s" % [case[0], _sel.selected])
	# Too far, but still inside the pad: neither a raise nor a march.
	await _ready_again()
	await _raise(&"army:infantry", Vector2(2, -112), 0.15)
	expect(_nothing_trained() and not _men[T.INFANTRY].attack_move, "a stroke over the whole pad is an order")
	# He changes his mind, on the way or after a look at the plate.
	await _ready_again()
	var from: Vector2 = center(&"army:infantry")
	touch(0, from, true)
	move(0, from, from + UP)
	expect(_marks().card_plate_text() == "+1 Warrior", "the plate says '%s'" % _marks().card_plate_text())
	move(0, from + UP, from + Vector2(0, -8))
	expect(not _marks().card_plate_shown(), "the plate stays when he comes back")
	touch(0, from + Vector2(0, -8), false)
	expect(_nothing_trained(), "a stroke that was called off trains somebody")
	await _ready_again()
	touch(0, from, true)
	move(0, from, from + UP)
	await wait(0.65)
	expect(not _marks().card_plate_shown(), "the plate stays when it is too late")
	touch(0, from + UP, false)
	expect(_nothing_trained(), "a finger that rested on its way trains somebody")
	# Up, then down in one go: only what is true when it lifts.
	await _ready_again()
	touch(0, from, true)
	move(0, from, from + Vector2(0, -34))
	move(0, from + Vector2(0, -34), from + Vector2(0, 40))
	expect(_marks().card_plate_text() == "Fall back", "turned round the plate says '%s'" % _marks().card_plate_text())
	touch(0, from + Vector2(0, 40), false)
	expect(_nothing_trained() and _runs(_men[T.INFANTRY]), "turned round it is no pull down")
	# From below the button, where the phone has its own stroke.
	await _ready_again()
	var below := Vector2(from.x, card(&"army:infantry").get_global_rect().end.y + DeckCard.REACH + 1.0)
	if below.y < get_viewport().get_visible_rect().size.y and deck.covers(below):
		touch(0, below, true)
		move(0, below, below + UP)
		touch(0, below + UP, false)
		expect(_nothing_trained(), "a stroke from under the button trains somebody")
	# The pause.
	await _ready_again()
	touch(0, from, true)
	move(0, from, from + UP)
	main._on_pause_requested()
	touch(0, from + UP, false)
	main._on_resume_requested()
	expect(_nothing_trained() and not _marks().card_plate_shown(), "a pull went on under the pause")


func _drags_stay_drags() -> void:
	for id: StringName in [&"army:archer", &"army:infantry"]:
		var man: UnitBase = _men[KINDS[id]]
		# Straight up and quick, through the pad and out of it.
		await _ready_again()
		var goal := Vector2(center(id).x + 4, (deck.geometry["squad"] as Rect2).position.y - 60.0)
		var there: Vector2 = world_of(goal)
		await drag_card(id, goal)
		expect(_nothing_trained() and man.attack_move, "%s dragged up out of the pad: %d trained, he marches: %s" % [id, _all_queued(), man.attack_move])
		expect(man.move_target.distance_to(there) < 160.0, "%s: he goes %.0f away from there" % [id, man.move_target.distance_to(there)])
		expect(not _marks().card_plate_shown(), "%s: the plate stays over the drag" % id)
		man.command_stop()
	await _ready_again()
	await drag_card(&"army:cavalry", open_ground())
	expect(_nothing_trained() and _men[T.CAVALRY].attack_move, "a drag onto the map no longer sends them")
	_men[T.CAVALRY].command_stop()


func _taps_holds_and_chords_stay() -> void:
	await _ready_again()
	var other: UnitBase = place(T.INFANTRY, 0, tc.global_position + Vector2(-1500, 500))
	other.command_stop()
	await _ready_again()
	tap(&"army:infantry")
	expect(_sel.selected == [_men[T.INFANTRY]], "a tap picks %s" % [_sel.selected])
	await wait(0.8)
	_sel.deselect_all()
	await hold(&"army:infantry", 0.5)
	expect(_sel.selected.size() == 2, "a hold picks %d of 2" % _sel.selected.size())
	# A hold that slides up afterwards is still a hold.
	await _ready_again()
	var from: Vector2 = center(&"army:infantry")
	touch(0, from, true)
	await wait(0.45)
	move(0, from, from + UP)
	expect(not _marks().card_plate_shown(), "after a hold there is a plate")
	touch(0, from + UP, false)
	expect(_sel.selected.size() == 2 and _nothing_trained(), "a hold that slides up: %d picked, %d trained" % [_sel.selected.size(), _all_queued()])
	remove([other])
	# The other thumb gives the order: lifting this one means nothing, wherever it is.
	await _ready_again()
	touch(0, from, true)
	await frames(2)
	tap_at(open_ground(), 1)
	await frames(2)
	move(0, from, from + UP)
	touch(0, from + UP, false)
	expect(_men[T.INFANTRY].attack_move and _nothing_trained(), "a chord with the map: he marches %s, %d trained" % [_men[T.INFANTRY].attack_move, _all_queued()])
	_men[T.INFANTRY].command_stop()
	await _ready_again()
	pull(from, Vector2(4, 48))
	expect(_runs(_men[T.INFANTRY]) and _nothing_trained(), "a pull down no longer falls back")
	_men[T.INFANTRY].command_stop()


func _money_is_short() -> void:
	await _ready_again()
	_bank(0)
	for turn: int in 3:
		await _raise(&"army:archer")
		expect(card(&"army:archer").coming == turn + 1, "%d wait, the button says %d" % [turn + 1, card(&"army:archer").coming])
	expect(line().begins_with("Archer after 2 others: ") and undo_label().begins_with("Archer"), "it waits without a word: '%s', Undo '%s'" % [line(), undo_label()])
	await _raise(&"army:archer")
	expect(line().begins_with("3 wait already") and card(&"army:archer").coming == 3, "a fourth: '%s', %d" % [line(), card(&"army:archer").coming])
	await wait(0.4)
	tap(&"undo:last")
	snap()
	expect(card(&"army:archer").coming == 2, "Undo leaves %d" % card(&"army:archer").coming)
	_bank(5000)
	await wait(0.6)
	expect(_queue(T.ARCHER).size() == 2 and card(&"army:archer").coming == 2, "with the money there %d are trained, the button says %d" % [_queue(T.ARCHER).size(), card(&"army:archer").coming])


func _no_homes() -> void:
	await _ready_again()
	_bank(5000)
	var cap: int = GameManager.players[0]["population_cap"]
	GameManager.players[0]["population_cap"] = 1
	await _raise(&"army:archer", UP, 0.12, "No room")
	var said: String = line()
	expect(_nothing_trained() and deck.highlighted() == &"town:homes", "without homes: %d trained, it points at '%s'" % [_all_queued(), deck.highlighted()])
	deck.open_bar(&"train")
	await wait(0.3)
	tap(&"train:archer")
	expect(line() == said and said != "", "the card says '%s', the pull '%s'" % [line(), said])
	deck.close_bar()
	GameManager.players[0]["population_cap"] = cap


func _the_number() -> void:
	await _ready_again()
	_bank(5000)
	snap()
	expect(KINDS.keys().all(func(id: StringName) -> bool: return card(id).coming == 0), "a number with nobody in training")
	var soldiers: String = card(&"army:cavalry").badge
	# From wherever they were ordered.
	main._on_train_unit_requested(_homes[T.CAVALRY], T.CAVALRY)
	await _raise(&"army:cavalry")
	expect(card(&"army:cavalry").coming == 2 and card(&"army:archer").coming == 0, "2 Riders come, the buttons say %d and %d" % [card(&"army:cavalry").coming, card(&"army:archer").coming])
	expect(card(&"army:cavalry").badge == soldiers and SpokenCard.describe(card(&"army:cavalry")).contains("2 in training"), "read aloud: '%s'" % SpokenCard.describe(card(&"army:cavalry")))
	_clear_queues()
	snap()
	expect(card(&"army:cavalry").coming == 0, "the number stays at zero")
	expect("Pull up" in card(&"army:cavalry").tooltip_text and "pull up" in card(&"army:cavalry").accessibility_name, "nobody tells of the pull")


func _the_hint() -> void:
	await _ready_again()
	_bank(5000)
	var orders: TrainOrders = main.deck_orders.handlers[&"train"]
	orders._opened = 0
	GameManager.pull_hints_left = 3
	(deck.get("_hold") as BarHold).set("_closed", -1)
	for turn: int in 2:
		expect(not line().begins_with("Without Train"), "the hint comes after %d" % turn)
		tap(&"pad:train")
		await wait(0.3)
		if turn == 1:
			tap(&"train:villager")
			expect(not line().begins_with("Without Train"), "a Villager has no button")
		tap(&"train:archer")
		if turn < 1:
			tap(&"pad:train")
			await wait(0.3)
	expect(line() == "Without Train: a quick pull up on Archers.", "the second time the line says '%s'" % line())
	expect(GameManager.pull_hints_left == 2, "%d hints are left" % GameManager.pull_hints_left)
	# Once in a match.
	deck.say("", 0.0)
	tap(&"train:archer")
	expect(not line().begins_with("Without Train"), "it is said twice in one match")
	# Not in a lesson, and not when he has none of them.
	for case: String in ["lesson", "none"]:
		orders._opened = 3
		deck.say("", 0.0)
		var lesson: DeckPanel = deck.panel(ControlDeck.LESSON_AREA)
		if case == "lesson":
			lesson.show()
		else:
			deck.snapshot["army"]["types"][T.ARCHER]["have"] = 0
		orders._tell_pull(T.ARCHER)
		expect(GameManager.pull_hints_left == 2, "it is told all the same: %s" % case)
		lesson.hide()
		snap()
	deck.close_bar()
	GameManager._load_preferences()
	expect(GameManager.pull_hints_left == 2, "it is not remembered: %d" % GameManager.pull_hints_left)
	# Who has done it needs no hint.
	await _raise(&"army:archer")
	expect(GameManager.pull_hints_left == 0, "whoever has done it is still told how")


## The same packet as from the card.
func _online() -> void:
	await _ready_again()
	_bank(5000)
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
	_homes[T.ARCHER].set_meta("network_id", 7)
	await _raise(&"army:archer")
	var pulled: Array = await _packets(client, peer)
	deck.open_bar(&"train")
	await wait(0.3)
	tap(&"train:archer")
	var tapped: Array = await _packets(client, peer)
	expect(pulled.size() == 1 and tapped.size() == 1, "%d and %d packets" % [pulled.size(), tapped.size()])
	if pulled.size() == 1 and tapped.size() == 1:
		for packet: Dictionary in [pulled[0], tapped[0]]:
			packet.erase("sequence")
			packet.erase("seq")
		expect(pulled[0] == tapped[0] and pulled[0]["command"] == "train", "the pull sends %s, the card %s" % [pulled[0], tapped[0]])
	NetworkSession._socket = null
	NetworkSession.online = false
	NetworkSession.state = "idle"
	NetworkSession.set_process(true)
	client.close()
	peer.close()
	server.stop()


# --- Helpers ---

func _packets(client: WebSocketPeer, peer: WebSocketPeer) -> Array:
	for frame: int in 20:
		client.poll()
		peer.poll()
		await get_tree().process_frame
	var found: Array = []
	while peer.get_available_packet_count() > 0:
		found.append(JSON.parse_string(peer.get_packet().get_string_from_utf8()))
	# Meet tells the server its flags in its own time.
	return found.filter(func(packet: Dictionary) -> bool: return packet["command"] == "train")


## Everybody stands still in view, nobody is picked, nothing is in training.
func _ready_again() -> void:
	_clear_queues()
	_sel.deselect_all()
	for man: UnitBase in _men.values():
		man.command_stop()
	await look_at_place(tc.global_position + Vector2(200, 120))
	await wait(0.75)
	deck.undo.clear()
	snap()


func _raise(id: StringName, way: Vector2 = UP, seconds: float = 0.12, plate: String = "") -> void:
	await wait(0.1)
	var from: Vector2 = center(id)
	touch(0, from, true)
	for part: int in 4:
		await wait(seconds / 4.0)
		move(0, from + way * (part / 4.0), from + way * ((part + 1) / 4.0))
	if plate != "":
		expect(_marks().card_plate_text() == plate, "%s: the plate says '%s'" % [id, _marks().card_plate_text()])
	touch(0, from + way, false)
	await frames(2)


func _marks() -> OrderMarks:
	return (main.deck_orders.handlers[&"army"] as ArmyOrders).marks


func _runs(unit: UnitBase) -> bool:
	return unit.current_state == UnitBase.State.MOVING and not unit.attack_move


func _bank(amount: int) -> void:
	for kind: String in ["food", "wood", "gold"]:
		ResourceManager.add_resource(0, kind, amount - ResourceManager.get_resource(0, kind))
	snap()


func _queue(kind: int) -> Array:
	return (_homes[kind].get_production_queue() as ProductionQueue).queue


func _all_queued() -> int:
	return _homes.keys().reduce(func(sum: int, kind: int) -> int: return sum + _queue(kind).size(), 0)


func _nothing_trained() -> bool:
	return _all_queued() == 0


func _clear_queues() -> void:
	for building: BuildingBase in _homes.values():
		var queue := building.get_production_queue() as ProductionQueue
		while not queue.queue.is_empty():
			queue.cancel_unit(queue.queue.size() - 1)


func _own(kind: int) -> Array:
	return main._player_buildings[0].filter(func(entry: Variant) -> bool: return is_instance_valid(entry) and entry.building_type == kind)


func _building(kind: int, offset: Vector2i) -> BuildingBase:
	for y: int in 8:
		for x: int in 8:
			var building: BuildingBase = main._spawn_building(kind, 0, tc_tile() + offset + Vector2i(x, y))
			if building != null:
				building.complete_instantly()
				return building
	expect(false, "no room for a building")
	return null
