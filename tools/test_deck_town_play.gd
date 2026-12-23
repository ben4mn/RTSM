extends Node
## Running the town in a real match with real touches: villagers between jobs,
## a House, the second age, an upgrade, Idle, and what each Undo gives back.

class Memory extends Node2D:
	var tile: Vector2i
	var position_seen: Vector2
	var buildings: Dictionary = {}

	func nearest_remembered_resource(_kind: String, _from: Vector2, _viewer: int = 0) -> Dictionary:
		return {"tile": tile, "position": position_seen, "id": 7}


const MAIN := preload("res://scenes/main/main.tscn")

var _failures: Array[String] = []
var _main: Node2D
var _deck: ControlDeck
var _map: Node2D
var _town: TownOrders


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	AudioManager.set_all_enabled(false)
	get_window().size = Vector2i(844, 390)
	GameManager.guided_opening_enabled = false
	GameManager.selected_map_seed = 101
	_main = MAIN.instantiate()
	add_child(_main)
	for frame: int in 900:
		if _main.get("_building_placement") != null and GameManager.current_state == GameManager.GameState.PLAYING:
			break
		await get_tree().process_frame
	_deck = _main.hud.deck
	_map = _main.game_map
	_town = _main.deck_orders.handlers[&"town"]
	await _frames(10)
	await _test_stocks()
	await _test_drag()
	await _test_holds_and_pause()
	await _test_danger()
	_test_nobody_free()
	_test_seen_before()
	_test_falling()
	await _test_shelter()
	await _test_homes()
	await _test_age_and_upgrades()
	await _test_idle()
	_test_dry()
	_test_offline()
	_main.free()
	for failure: String in _failures:
		push_error("[FAIL] deck_town_play: " + failure)
	if _failures.is_empty():
		print("[PASS] deck_town_play")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _test_stocks() -> void:
	for worker: Villager in _workers():
		worker.command_stop()
	_main.deck_orders.refresh()
	var all: int = _workers().size()
	_expect(_deck.line_shown().contains("idle"), "the line tells about idle villagers, says %s" % _deck.line_shown())
	_tap(&"town:food")
	_expect(_jobs()["food"] == 1 and _jobs()["idle"] == all - 1, "a tap sends one idle villager: %s" % _jobs())
	_expect(_deck.line_shown() == "Food: 1 idle villager", "the line says %s" % _deck.line_shown())
	var first: Villager = _on("food")[0]
	_expect(first.gather_target is WildlifeNode, "sheep near home come before berries, he went to %s" % first.gather_target)
	# Holding sends more, one Undo takes the whole hold back.
	_touch(0, _center(&"town:wood"), true)
	await _wait(1.1)
	_touch(0, _center(&"town:wood"), false)
	_expect(_jobs()["wood"] == 3, "holding for 1.1 s sends three: %s" % _jobs())
	_expect(_deck.undo.newest_label() == "3 to Wood", "Undo names all three, says %s" % _deck.undo.newest_label())
	for worker: Villager in _on("wood"):
		_expect(_map.is_resource_target_visible_to_player(worker.gather_target, 0), "wood in sight")
	_deck.undo.pop()
	_expect(_jobs()["wood"] == 0 and _jobs()["idle"] == all - 1 and _jobs()["food"] == 1, "Undo sends the three back: %s" % _jobs())
	# Nobody idle: the largest job gives, a man who got another order stays.
	for worker: Villager in _workers():
		if WorkerMoves.STRATEGY._worker_source(worker) == "idle":
			worker.command_gather(first.gather_target)
	_tap(&"town:gold")
	_tap(&"town:gold")
	_expect(_jobs()["gold"] == 2 and _jobs()["food"] == all - 2 and _deck.line_shown() == "Gold: 2 from Food", "from the largest job: %s, %s" % [_jobs(), _deck.line_shown()])
	var kept: Villager = _on("gold")[0]
	kept.command_move(kept.global_position + Vector2(60, 0))
	_main._supersede_worker_orders(0, [kept])
	_deck.undo.pop()
	_expect(_jobs()["gold"] == 0 and _jobs()["food"] == all - 1 and _jobs()["moving"] == 1, "Undo leaves a newer order alone: %s" % _jobs())
	kept.command_gather(first.gather_target)


func _test_drag() -> void:
	_tap(&"town:wood")
	_deck.undo.clear()
	var before: Dictionary = _jobs()
	var from: Vector2 = _center(&"town:food")
	var to: Vector2 = _center(&"town:gold")
	_touch(0, from, true)
	_move(0, from.lerp(to, 0.5), to - from)
	_move(0, to, to - from)
	_expect(_card(&"town:gold").look == DeckCard.Look.PICKED, "the stock under the finger is marked")
	_touch(0, to, false)
	_expect(_jobs()["gold"] == before["gold"] + 1 and _jobs()["food"] == before["food"] - 1, "a drag moves one: %s to %s" % [before, _jobs()])
	_expect(_card(&"town:gold").look == DeckCard.Look.NORMAL, "and the mark goes")
	before = _jobs()
	_touch(0, from, true)
	_move(0, Vector2(400, 200), Vector2(200, 100))
	_touch(0, Vector2(400, 200), false)
	_touch(0, from, true)
	_move(0, _center(&"town:homes"), Vector2(200, 0))
	_touch(0, _center(&"town:homes"), false)
	_touch(0, from, true)
	_move(0, to, to - from)
	var lost := InputEventScreenTouch.new()
	lost.position = to
	lost.canceled = true
	get_viewport().push_input(lost, true)
	_expect(_jobs() == before, "a drop on the map, on Homes or a lost finger moves nobody: %s" % _jobs())
	_deck.undo.clear()


func _test_holds_and_pause() -> void:
	var before: Dictionary = _jobs()
	GameManager.hold_shortcuts_enabled = false
	_main.deck_orders.refresh()
	_touch(0, _center(&"town:gold"), true)
	await _wait(1.1)
	_touch(0, _center(&"town:gold"), false)
	GameManager.hold_shortcuts_enabled = true
	_main.deck_orders.refresh()
	_expect(_jobs()["gold"] == before["gold"] + 1, "without long presses a hold sends one: %s to %s" % [before, _jobs()])
	before = _jobs()
	_touch(0, _center(&"town:wood"), true)
	_main.call("_on_pause_requested")
	await _wait(1.0)
	_touch(0, _center(&"town:wood"), false)
	_touch(0, _center(&"town:homes"), true)
	_touch(0, _center(&"town:homes"), false)
	GameManager.set_paused(false)
	await _wait(0.5)
	_expect(_jobs() == before and _count(BuildingData.BuildingType.HOUSE) == 0, "nothing happens while paused: %s to %s" % [before, _jobs()])
	_deck.undo.clear()


func _test_danger() -> void:
	var goal: Node2D = _on("wood")[0].gather_target
	var enemy: UnitBase = _main._spawn_unit(UnitData.UnitType.INFANTRY, 1, goal.global_position + Vector2(30, 0))
	enemy.set_process(false)
	await _frames(3)
	_expect(_town.moves.is_dangerous(goal.global_position), "an enemy Warrior in sight makes a grove unsafe")
	var before: Dictionary = _jobs()
	_tap(&"town:wood")
	var sent: Array[Villager] = _on("wood").filter(func(worker: Villager) -> bool: return is_instance_valid(worker.gather_target) and worker.gather_target != goal)
	for worker: Villager in sent:
		_expect(not _town.moves.is_dangerous(worker.gather_target.global_position), "he was sent beside the enemy")
	_expect(_jobs()["wood"] > before["wood"] or _deck.line_shown().contains("No safe"), "either a safe grove or a word: %s" % _deck.line_shown())
	# He who stands beside the enemy would run first, so he goes last.
	var near: Villager = _workers()[0]
	var stood: Vector2 = near.global_position
	var load_before: int = near.carried_amount
	near.carried_amount = 0
	near.global_position = _map.tile_to_world(_map.world_to_tile(enemy.global_position) + Vector2i(ceili(WorkerMoves.DANGER_TILES) + 1, 0))
	_expect(not _town.moves._describe([near] as Array[Villager], goal.global_position)[0]["heavy"], "away from the enemy he may go at once")
	near.global_position = enemy.global_position
	_expect(_town.moves._describe([near] as Array[Villager], goal.global_position)[0]["heavy"], "beside the enemy he is chosen last")
	near.global_position = stood
	near.carried_amount = load_before
	enemy.global_position = _town.moves._home() + Vector2(60, 0)
	_expect(_town.moves._places("gold")["danger"], "enemies at the door count as danger for every job")
	_main._player_units[1].erase(enemy)
	enemy.free()
	_deck.undo.clear()


## The last man of a job stays, a hold that runs out keeps its line, and a
## slow drag is no hold.
func _test_nobody_free() -> void:
	var trees: Node2D = _map.get_nearest_reachable_resource_node("wood", _workers()[0].global_position, 0, {}, _workers()[0])
	for worker: Villager in _workers():
		worker.command_gather(trees)
	_tap(&"town:food")
	_main.deck_orders.refresh()
	_tap(&"town:wood")
	_expect(_jobs()["food"] == 1 and _deck.line_shown().begins_with("The last one on food stays"), "the last one stays, and the line says so: %s, %s" % [_jobs(), _deck.line_shown()])
	_deck.say("kept")
	_card(&"town:wood").acted.emit(&"town:wood", {"kind": &"repeat", "position": Vector2.ZERO, "count": 2})
	_expect(_deck.line_shown() == "kept", "a hold that runs out says nothing new: %s" % _deck.line_shown())
	var card: DeckCard = _card(&"town:food")
	var before: Dictionary = _jobs()
	_touch(0, _center(&"town:food"), true)
	_move(0, _center(&"town:food") + Vector2(20, 0), Vector2(20, 0))
	card._next_repeat = 0
	card._process(0.0)
	_expect(_jobs() == before, "a slow drag sent somebody first: %s to %s" % [before, _jobs()])
	card.cancel_press()
	_deck.undo.clear()


## Gold near home that is out of sight now is better than gold far away in sight.
func _test_seen_before() -> void:
	var memory: Node2D = _map.fog_memory
	var known := Memory.new()
	known.tile = _map.world_to_tile(_town.moves._home()) + Vector2i(4, 0)
	known.position_seen = _map.tile_to_world(known.tile)
	_map.fog_memory = known
	_expect(_town.moves._places("gold")["places"][0].get("seen") == 7, "the near gold he remembers comes first")
	_map.fog_memory = memory
	known.free()
	var worker: Villager = _on("wood")[0]
	var far: Vector2 = _map.tile_to_world(Vector2i(70, 10))
	var places: Array[Dictionary] = [{"score": 0.0, "at": far, "seen": 7}]
	_expect(_town.moves._go(worker, "gold", places) and worker.get("_gather_last_known_position") == far and worker.get_economy_task() == "gold", "he walks to a place out of sight")
	worker.command_stop()


## The small arrow is for a stock that keeps sinking, not for one purchase.
func _test_falling() -> void:
	var stock: Dictionary = ResourceManager._player_resources[0].duplicate()
	ResourceManager._player_resources[0]["food"] = 50
	var once: Array[Dictionary] = []
	var steadily: Array[Dictionary] = []
	for second: int in TownOrders.PACE_SECONDS + 1:
		once.append({"food": 550 if second < 5 else 50, "wood": 200, "gold": 100})
		steadily.append({"food": 150 - 10 * second, "wood": 200, "gold": 100})
	_town._pace = once
	_expect(_town._falling().is_empty(), "one purchase is called a falling stock")
	_town._pace = steadily
	_expect(_town._falling() == {"food": true}, "a sinking stock is not marked: %s" % _town._falling())
	_town._pace = []
	ResourceManager._player_resources[0] = stock


## Villagers inside after the bell are not on the map and take no orders.
func _test_shelter() -> void:
	var town: BuildingBase = _main._player_town_center
	var inside: Villager = _workers()[0]
	var all: int = _workers().size()
	Garrison.enter(town, inside)
	await _frames(2)
	_expect(_workers().size() == all - 1 and inside not in _workers(), "he is inside: %d of %d" % [_workers().size(), all])
	for turn: int in all + 1:
		_tap(&"town:gold")
	_expect(inside.current_state == UnitBase.State.GARRISONED, "nobody calls him out by accident")
	Garrison.ungarrison(town)
	await _frames(2)
	_deck.undo.clear()


func _test_homes() -> void:
	var houses: int = _count(BuildingData.BuildingType.HOUSE)
	ResourceManager._player_resources[0]["wood"] = 0
	_tap(&"town:homes")
	_expect(_count(BuildingData.BuildingType.HOUSE) == houses and _card(&"town:wood").short and not _card(&"town:food").short, "too little wood: the wood turns red")
	_expect(_deck.line_shown().contains("more wood"), "and the line says how much, says %s" % _deck.line_shown())
	var jobs: Dictionary = _jobs()
	await _wait(1.3)
	_expect(not _card(&"town:wood").short, "for a second only")
	ResourceManager._player_resources[0]["wood"] = 500
	GameManager.players[0]["population_cap"] = GameManager.get_committed_population(0) + 3
	_main.deck_orders.refresh()
	_expect(_card(&"town:homes").look == DeckCard.Look.GOLD, "three places left: gold")
	_tap(&"town:homes")
	_expect(_count(BuildingData.BuildingType.HOUSE) == houses + 1 and _jobs()["build"] == 1, "one tap, one House, one builder: %s" % _jobs())
	_expect(_card(&"town:homes").look == DeckCard.Look.NORMAL and _card(&"town:homes").note == "+15" and _card(&"town:homes").progress >= 0.0, "a House is on its way")
	_deck.undo.pop()
	await _frames(2)
	_expect(_count(BuildingData.BuildingType.HOUSE) == houses and ResourceManager.get_resource(0, "wood") == 500, "Undo gives the House back")
	_expect(_jobs() == jobs, "and the builder goes back to his job: %s to %s" % [jobs, _jobs()])
	# One lone woodcutter beside the site, all others on food: he stays.
	var trees: Node2D = _map.get_nearest_reachable_resource_node("wood", _workers()[0].global_position, 0, {}, _workers()[0])
	var sheep: Node2D = _map.get_nearest_reachable_resource_node("food", _workers()[0].global_position, 0, {}, _workers()[0])
	for worker: Villager in _workers():
		worker.command_gather(sheep)
	_workers()[0].command_gather(trees)
	_tap(&"town:homes")
	_expect(_jobs()["wood"] == 1 and _jobs()["build"] == 1, "the only one on wood is not the builder: %s" % _jobs())
	_deck.undo.pop()
	_map.selection_mgr.select_single(_on("wood")[0])
	_main.deck_orders.refresh()
	_tap(&"town:homes")
	_expect(_jobs()["wood"] == 0 and _jobs()["build"] == 1, "unless he is picked: %s" % _jobs())
	_deck.undo.pop()
	_map.selection_mgr.deselect_all()
	# A villager sent, then made builder: the two Undos take him home step by step.
	for worker: Villager in _workers():
		worker.command_stop()
	_tap(&"town:wood")
	jobs = _jobs()
	_tap(&"town:homes")
	_deck.undo.pop()
	_expect(_jobs() == jobs, "Undo House keeps the villager on wood: %s to %s" % [jobs, _jobs()])
	_deck.undo.pop()
	_expect(_jobs()["idle"] == _workers().size(), "and Undo of the move sends him back: %s" % _jobs())
	_tap(&"town:homes")
	_main._player_buildings[0].back().complete_instantly()
	_expect(_deck.undo.newest_label() != "House", "a finished House cannot be undone any more")
	_deck.undo.clear()
	houses += 1
	GameManager.players[0]["population_cap"] = GameManager.get_player_population_limit(0)
	_tap(&"town:homes")
	_expect(_count(BuildingData.BuildingType.HOUSE) == houses and _card(&"town:homes").look == DeckCard.Look.NORMAL and not _card(&"town:homes").plus, "at the limit it is quiet")


func _test_age_and_upgrades() -> void:
	ResourceManager._player_resources[0] = {"food": 250, "wood": 0, "gold": 0}
	_main.deck_orders.refresh()
	_expect(is_equal_approx(_card(&"town:age").ring, 0.5) and _card(&"town:age").look == DeckCard.Look.NORMAL, "half the price, half the ring: %s" % _card(&"town:age").ring)
	ResourceManager._player_resources[0] = {"food": 900, "wood": 900, "gold": 900}
	_main.deck_orders.refresh()
	_expect(_card(&"town:age").look == DeckCard.Look.GOLD, "gold when it can be bought")
	_tap(&"town:age")
	_expect(_deck.bar_name == &"upgrades" and _card(&"upgrades:loom").is_visible_in_tree() and _card(&"upgrades:loom").need == "", "Loom can be had at once")
	_expect(not _card(&"upgrades:forging").visible, "what a later age brings is not shown")
	_expect(_card(&"upgrades:age").note.ends_with("upgrades"), "the next age counts it: %s" % _card(&"upgrades:age").note)
	await _wait(0.25)
	_tap(&"upgrades:age")
	_expect(not GameManager.get_age_up_state(0).is_empty() and ResourceManager.get_resource(0, "food") == 400, "the second tap starts the second age")
	_tap(&"upgrades:age")
	_expect(not GameManager.get_age_up_state(0).is_empty(), "one more tap does not call it off")
	_tap(&"upgrades:loom")
	_expect(GameManager.find_researching_building(0, "loom") == null and _deck.line_shown().contains("busy"), "the Town Center is busy: %s" % _deck.line_shown())
	_expect(_deck.undo.newest_label() == "Age II", "Undo names the age")
	_deck.undo.pop()
	_expect(GameManager.get_age_up_state(0).is_empty() and ResourceManager.get_resource(0, "food") == 900, "Undo gives the price back")
	_tap(&"upgrades:loom")
	_expect(GameManager.find_researching_building(0, "loom") != null and _card(&"upgrades:loom").progress >= 0.0, "Loom runs")
	_expect(_card(&"upgrades:loom").cost.is_empty() and _card(&"upgrades:loom").need.ends_with(" s"), "and shows its time, not its price: %s" % _card(&"upgrades:loom").need)
	_deck.undo.pop()
	_expect(GameManager.find_researching_building(0, "loom") == null and ResourceManager.get_resource(0, "gold") == 900, "and can be undone")
	_tap(&"town:age")
	_expect(_deck.bar_name == &"", "a second tap on Age up closes the bar")
	GameManager.complete_research(0, "loom")
	GameManager.advance_age(0)
	_tap(&"town:age")
	await _wait(0.25)
	_expect(not _card(&"upgrades:loom").visible, "what is finished is not shown")
	_expect(_card(&"upgrades:forging").need == "Needs Smithy" and _card(&"upgrades:forging").look == DeckCard.Look.GREY, "Attack waits for a Smithy: %s" % _card(&"upgrades:forging").need)
	_expect(_card(&"upgrades:age").need.begins_with("Needs a Range") and _card(&"town:age").look != DeckCard.Look.GOLD, "the third age needs a building: %s" % _card(&"upgrades:age").need)
	_tap(&"upgrades:age")
	_expect(_deck.bar_name == &"build" and _deck.line_shown() == "Build one of these for Age III", "a tap leads to Build: %s" % _deck.line_shown())
	_tap(&"town:age")
	await _wait(0.25)
	ResourceManager._player_resources[0] = {"food": 20, "wood": 900, "gold": 900}
	_main.deck_orders.refresh()
	_tap(&"upgrades:wheelbarrow")
	_expect(_card(&"town:food").short and _deck.line_shown() == "Carry +35% needs 155 more food", "too dear: %s" % _deck.line_shown())
	_deck.close_bar()
	_deck.undo.clear()


func _test_idle() -> void:
	for worker: Villager in _workers():
		worker.command_stop()
	_main.deck_orders.refresh()
	var seen: Dictionary = {}
	for turn: int in _workers().size():
		_tap(&"town:idle")
		_expect(_map.selection_mgr.selected.size() == 1, "one at a time")
		seen[_map.selection_mgr.selected[0]] = true
	_expect(seen.size() == _workers().size(), "each tap shows the next, saw %d" % seen.size())
	_map.selection_mgr.deselect_all()
	var berries: Node2D = _map.get_nearest_reachable_resource_node("food", _workers()[0].global_position, 0, {}, _workers()[0])
	for worker: Villager in _workers():
		worker.command_gather(berries)
	var scouts: Array = _main._player_units[0].filter(func(unit: UnitBase) -> bool: return unit.unit_type == UnitData.UnitType.SCOUT)
	_main.deck_orders.refresh()
	_expect(not scouts.is_empty() and _card(&"town:idle").visible, "then a Scout that stands still")
	_tap(&"town:idle")
	_expect(_map.selection_mgr.selected == [scouts[0]], "the Scout is picked")
	_map.selection_mgr.deselect_all()
	_main.deck_orders.refresh()
	_expect(not _card(&"town:idle").visible, "a Scout left standing on purpose is not named again")


func _test_dry() -> void:
	var strategy: Node = _main.get_node("StrategyController")
	strategy.set_process(false)
	strategy.economy_status = {"attention": "Food low!", "no_food": false, "food_low": true}
	_town.tick()
	_main.deck_orders.refresh()
	_expect(_card(&"town:food").badge == "!" and _deck.line_shown().ends_with("nearly gone. Tap Build, then Farm."), "food runs dry: %s" % _deck.line_shown())
	_deck.say("")
	_town.tick()
	_expect(_deck.line_shown() == "", "it says so once: %s" % _deck.line_shown())
	strategy.economy_status = {"attention": "Lost economy", "no_food": false, "food_low": false}
	_town.tick()
	_main.deck_orders.refresh()
	_expect(_card(&"town:food").badge == "!", "an economy that cannot restart is marked")
	strategy.economy_status = {}
	_town.tick()
	_main.deck_orders.refresh()
	_expect(_card(&"town:food").badge == "", "and the mark goes")


## Online the server moves the villager; nothing may change here.
func _test_offline() -> void:
	NetworkSession.online = true
	var before: Dictionary = _jobs()
	var result: Dictionary = _town.moves.send("wood")
	# The server cannot take the order back: no pill that does nothing.
	_deck.undo.clear()
	_town.moves._remember("wood", "idle", [])
	_expect(_deck.undo.size() == 0, "online there is no Undo for an idle one")
	_town.moves._remember("wood", "food", [])
	_expect(_deck.undo.size() == 0 and _town.moves.summary("wood", "food") == "Wood: 2 idle, 1 from Food", "nor for one with a job, but the line adds them up: %s" % _town.moves.summary("wood", "food"))
	NetworkSession.online = false
	var same: bool = _jobs() == before
	# The server takes the pairs of jobs the deck sends.
	_workers()[0].command_stop()
	for source: String in ["idle", "food"]:
		var answer: Dictionary = _main.get_node("StrategyController").try_allocate_worker(0, source, "wood")
		_expect(answer.has("worker"), "the server refuses %s to wood: %s" % [source, answer])
	_expect(result == {"why": "offline"} and same, "without a connection nobody moves: %s" % result)


func _workers() -> Array[Villager]:
	return _town.moves.villagers()


func _on(job: String) -> Array[Villager]:
	return _workers().filter(func(worker: Villager) -> bool: return WorkerMoves.STRATEGY._worker_source(worker) == job)


func _jobs() -> Dictionary:
	var jobs: Dictionary = {}
	for job: String in ["food", "wood", "gold", "idle", "build", "moving"]:
		jobs[job] = _on(job).size()
	return jobs


func _count(type: int) -> int:
	return _main._player_buildings[0].filter(func(building: Variant) -> bool: return is_instance_valid(building) and not building.is_queued_for_deletion() and building.building_type == type).size()


func _card(id: StringName) -> DeckCard:
	return _deck.card(id)


func _center(id: StringName) -> Vector2:
	return _card(id).get_global_rect().get_center()


func _tap(id: StringName) -> void:
	_expect(_card(id).is_visible_in_tree(), "%s is not there to tap" % id)
	_touch(0, _center(id), true)
	_touch(0, _center(id), false)


func _touch(index: int, at: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = at
	event.pressed = pressed
	get_viewport().push_input(event, true)


func _move(index: int, at: Vector2, relative: Vector2) -> void:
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
