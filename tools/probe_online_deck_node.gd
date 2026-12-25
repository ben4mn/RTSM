extends Node
## Plays the deck against the real server, with fingers on the glass: villagers
## from one job to another, hold, Undo, the missing Barracks, Meet, Cancel.

const U := UnitData.UnitType
const B := BuildingData.BuildingType
const WALL_SECONDS := 150.0

var _failures: Array[String] = []
var _main: Node2D
var _deck: ControlDeck
var _elapsed: float = 0.0
var _finished: bool = false
## The newest word of the server.
var _told: Dictionary = {}


func _ready() -> void:
	AudioManager.set_all_enabled(false)
	get_window().size = Vector2i(844, 390)
	NetworkSession.match_ended.connect(func(_winner: int, _reason: String) -> void: _finished = true)
	NetworkSession.command_rejected.connect(func(reason: String) -> void: print("REJECTED %s" % reason))
	NetworkSession.snapshot_received.connect(func(data: Dictionary) -> void: _told = data)
	NetworkSession.find_match()
	_play()


func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed > WALL_SECONDS or NetworkSession.state == "error":
		push_error("ONLINE_DECK_TIMEOUT state=%s failures=%s" % [NetworkSession.state, _failures])
		get_tree().quit(1)


func _play() -> void:
	await _until(func() -> bool: return NetworkSession.state == "playing" and is_instance_valid(NetworkSession.adapter) and not _own(B.TOWN_CENTER).is_empty(), 60.0, "no match")
	_main = NetworkSession.adapter.main
	_deck = _main.hud.deck
	await _wait(1.0)
	await _workers()
	await _payment()
	await _villagers()
	await _barracks()
	await _meet()
	print("ONLINE_DECK_VERIFIED slot=%d failures=%s" % [NetworkSession.player_slot, _failures])
	for failure: String in _failures:
		push_error("[FAIL] online deck: " + failure)
	print("BANK %s homes %d/%d" % [ResourceManager.get_all_resources(0), GameManager.get_committed_population(0), int(GameManager.players[0]["population_cap"])])
	# The other one may still be busy: slot 1 gives up last, when slot 0 has left its mark.
	var mark: String = OS.get_environment("AOEM_PROBE_DIR").path_join("deck-done")
	if NetworkSession.player_slot == 0:
		FileAccess.open(mark, FileAccess.WRITE).store_string("done")
	else:
		await _until(func() -> bool: return FileAccess.file_exists(mark), 90.0, "the other one never came to an end")
		NetworkSession.send_command("surrender")
	await _until(func() -> bool: return _finished, 100.0, "the match did not end")
	get_tree().quit(0 if _failures.is_empty() else 1)


## The server moves the villagers; the screen only asks.
func _workers() -> void:
	var worth: int = _worth()
	# The last one on wood or gold would stay, so wood gets two.
	for job: String in ["wood", "gold", "wood", "food"]:
		await _settled()
		var before: int = _working(job)
		_tap(StringName("town:" + job))
		_expect(_working(job) == before, "the screen sent a villager to %s before the server" % job)
		await _until(func() -> bool: return _working(job) > before, 6.0, "nobody was sent to %s" % job)
	await _settled()
	_main.game_map.selection_mgr.select_single(_own_villagers()[0])
	_main._stop_selected_units()
	await _until(func() -> bool: return _working("idle") > 0, 6.0, "the stopped villager works on")
	_main.game_map.selection_mgr.deselect_all()
	await _wait(0.4)
	_tap(&"town:food")
	await _until(func() -> bool: return _working("idle") == 0, 6.0, "the one without work was not taken first")
	_expect(_worth() == worth, "moving villagers cost %d" % (worth - _worth()))
	_deck.undo.clear()


## To the last piece of food: one Villager paid, one place taken, all of it back.
func _payment() -> void:
	var town: BuildingBase = _own(B.TOWN_CENTER)[0]
	var worth: int = _worth()
	var price: int = int(UnitData.get_unit_cost(U.VILLAGER, 0)["food"])
	_main.game_map.selection_mgr.select_single(town)
	await _wait(0.5)
	_tap(&"building:make_0")
	_expect(_queue(town).is_empty(), "the screen queued a Villager before the server")
	await _until(func() -> bool: return _queue(town).size() == 1, 5.0, "the Villager was not queued")
	_expect(worth - _worth() == price, "a Villager of %d cost %d" % [price, worth - _worth()])
	_expect(int(_told["player"]["population_reserved"]) == 1, "no place is kept for the Villager")
	await _wait(0.8)  # Cancel has just come up and is deaf for a moment.
	_tap(&"building:cancel")
	_expect(_queue(town).size() == 1, "the screen cancelled before the server")
	await _until(func() -> bool: return _queue(town).is_empty(), 5.0, "Cancel left the Villager")
	_expect(_worth() == worth, "Cancel paid back %d too little" % (worth - _worth()))
	_expect(int(_told["player"]["population_reserved"]) == 0, "his place stays taken")
	_deck.close_bar()
	_deck.undo.clear()
	await _wait(0.5)


## What the stores would hold if nothing had been gathered since the start.
func _worth() -> int:
	var total: int = -int(_told["stats"]["resources_gathered"])
	for amount: Variant in _told["bank"].values():
		total += int(amount)
	return total


func _own_villagers() -> Array[Node2D]:
	var found: Array[Node2D] = []
	for entry: Variant in NetworkSession.adapter.entities.values():
		if is_instance_valid(entry) and entry is Villager and entry.player_owner == 0 and entry.current_state != UnitBase.State.DEAD:
			found.append(entry)
	return found


## What a villager works on comes a little after his order, one by one.
func _settled() -> void:
	var last: Array[int] = []
	for turn: int in 20:
		var now: Array[int] = [_working("food"), _working("wood"), _working("gold"), _working("idle")]
		if now == last:
			return
		last = now
		await _wait(1.5)


func _working(job: String) -> int:
	return _own_villagers().filter(func(worker: Villager) -> bool:
		var task: String = worker.get_economy_task()
		return task == job or (job == "idle" and task.is_empty() and worker.current_state == UnitBase.State.IDLE)).size()


func _villagers() -> void:
	var town: BuildingBase = _own(B.TOWN_CENTER)[0]
	_tap(&"pad:train")
	await _wait(0.4)
	_touch(_center(&"train:villager"), true)
	var held: int = Time.get_ticks_msec()
	await _wait(1.3)
	_touch(_center(&"train:villager"), false)
	held = Time.get_ticks_msec() - held
	# The last ones may still be on their way.
	var bought: int = -1
	while bought != _queue(town).size():
		bought = _queue(town).size()
		await _wait(1.0)
	_expect(bought >= 2 and bought <= 4 + maxi(0, held - 1300) / 200, "%d ms of holding queued %d Villagers" % [held, bought])
	_expect(_deck.undo.size() == bought, "%d queued, %d to undo" % [bought, _deck.undo.size()])
	_tap(&"undo:last")
	await _wait(0.8)
	_expect(_queue(town).size() == bought - 1 and _deck.undo.size() == bought - 1, "after Undo %d are queued and %d can be undone" % [_queue(town).size(), _deck.undo.size()])
	# Room for two Warriors has to stay.
	while _deck.undo.size() > 1:
		_tap(&"undo:last")
		await _wait(0.8)


## The town starts with one. Without it the card of the Warrior builds another.
func _barracks() -> void:
	await _demolish(_own(B.BARRACKS)[0])
	_tap(&"pad:train")
	await _wait(0.4)
	for turn: int in 3:
		_tap(&"train:infantry")
	await _until(func() -> bool: return not _own(B.BARRACKS).is_empty(), 5.0, "no Barracks was started")
	await _wait(1.0)
	_expect(_own(B.BARRACKS).size() == 1, "three quick taps started %d Barracks" % _own(B.BARRACKS).size())
	_expect(_deck.card(&"train:infantry").note == "Coming", "the card says %s" % _deck.card(&"train:infantry").note)
	await _until(func() -> bool: return _own(B.BARRACKS)[0].state == BuildingBase.State.ACTIVE, 60.0, "the Barracks was never finished")
	await _wait(1.0)  # The new cards are deaf for a moment.


func _meet() -> void:
	var barracks: BuildingBase = _own(B.BARRACKS)[0]
	_expect(_deck.card(&"train:meet").visible, "Meet does not show")
	await _until(func() -> bool: return barracks.rally_point_is_custom, 5.0, "the Barracks was not told where the town meets")
	var town_spot: Vector2 = barracks.rally_point
	# The flag, dragged onto the map.
	var from: Vector2 = _center(&"train:meet")
	var target := Vector2(330, 130)
	_touch(from, true)
	for step: int in 8:
		var drag := InputEventScreenDrag.new()
		drag.position = from.lerp(target, (step + 1) / 8.0)
		drag.relative = (target - from) / 8.0
		get_viewport().push_input(drag, true)
		await get_tree().process_frame
	_touch(target, false)
	await get_tree().process_frame
	var spot: Vector2 = _main.rally_mode.spot
	_expect(_main.rally_mode.mode == RallyMode.Mode.HERE, "the flag was not set")
	await _until(func() -> bool: return barracks.rally_point.distance_to(spot) < 60.0, 5.0, "the server does not know the flag: %s, wanted %s" % [barracks.rally_point, spot])
	await _until(func() -> bool: return _deck.card(&"train:infantry").missing.is_empty(), 40.0, "never enough for a Warrior")
	var before: int = _fighters().size()
	_tap(&"train:infantry")
	await _until(func() -> bool: return _fighters().size() > before, 30.0, "no Warrior was born")
	if not _fighters().is_empty():
		var recruit: UnitBase = _fighters()[-1]
		await _until(func() -> bool: return recruit.global_position.distance_to(spot) < 160.0, 20.0, "the Warrior does not come to the flag")
	_tap(&"train:meet")
	await _until(func() -> bool: return barracks.rally_point.distance_to(town_spot) < 60.0, 5.0, "a tap does not bring the meeting place back to town")
	# Its own bar.
	await _until(func() -> bool: return _deck.card(&"train:infantry").missing.is_empty(), 40.0, "never enough for a second Warrior")
	_main.game_map.selection_mgr.select_single(barracks)
	await _wait(0.4)
	_tap(&"building:make_0")
	await _until(func() -> bool: return _queue(barracks).size() == 1, 3.0, "its own bar trained nobody")
	await _wait(0.8)
	_tap(&"building:cancel")
	await _until(func() -> bool: return _queue(barracks).is_empty(), 3.0, "Cancel last left it in the queue")
	# What is still inside is paid back before the building goes.
	_tap(&"building:make_0")
	await _until(func() -> bool: return _queue(barracks).size() == 1, 3.0, "its own bar trained nobody after Cancel")
	var food: int = int(ResourceManager.get_all_resources(0)["food"])
	await _demolish(barracks)
	_expect(int(ResourceManager.get_all_resources(0)["food"]) >= food + 50, "the Warrior inside was not paid back")


## One of a kind.
func _demolish(building: BuildingBase) -> void:
	var kind: int = building.building_type
	_main.game_map.selection_mgr.select_single(building)
	await _wait(0.4)
	_touch(_center(&"building:demolish"), true)
	await _wait(0.9)
	_touch(Vector2(300, 5), false)
	await _until(func() -> bool: return _own(kind).is_empty(), 4.0, "Demolish left it standing")
	await _wait(0.5)
	_expect(_deck.bar_name == &"", "the bar of the lost building stays open")


func _own(kind: int) -> Array[BuildingBase]:
	var found: Array[BuildingBase] = []
	for entry: Variant in NetworkSession.adapter.entities.values():
		if is_instance_valid(entry) and entry is BuildingBase and entry.player_owner == 0 and entry.building_type == kind \
				and not entry.is_queued_for_deletion() and entry.state != BuildingBase.State.DESTROYED:
			found.append(entry)
	return found


func _fighters() -> Array[UnitBase]:
	var found: Array[UnitBase] = []
	for entry: Variant in NetworkSession.adapter.entities.values():
		if is_instance_valid(entry) and entry is UnitBase and entry.player_owner == 0 and entry.unit_type == U.INFANTRY:
			found.append(entry)
	return found


func _queue(building: BuildingBase) -> Array:
	return (building.get_production_queue() as ProductionQueue).queue


func _center(id: StringName) -> Vector2:
	return _deck.card(id).get_global_rect().get_center()


func _tap(id: StringName) -> void:
	_expect(_deck.card(id).is_visible_in_tree(), "%s is not there to tap" % id)
	_touch(_center(id), true)
	_touch(_center(id), false)


func _touch(at: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.position = at
	event.pressed = pressed
	get_viewport().push_input(event, true)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _until(done: Callable, seconds: float, otherwise: String) -> void:
	var end: int = Time.get_ticks_msec() + int(seconds * 1000.0)
	while not done.call():
		if Time.get_ticks_msec() > end:
			_failures.append("%s (the line says: %s)" % [otherwise, _deck.line_shown() if _deck != null else ""])
			return
		await get_tree().process_frame


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
