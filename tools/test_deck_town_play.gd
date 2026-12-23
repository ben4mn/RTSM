extends "res://tools/deck_fixture.gd"
## Running the town in a real match with real touches: villagers between jobs,
## a House, the second age, an upgrade, Idle, and what each Undo gives back.

class Memory extends Node2D:
	var tile: Vector2i
	var position_seen: Vector2
	var buildings: Dictionary = {}

	func nearest_remembered_resource(_kind: String, _from: Vector2, _viewer: int = 0) -> Dictionary:
		return {"tile": tile, "position": position_seen, "id": 7}


var _town: TownOrders


func _init() -> void:
	speed = 1.0
	rich = false


func run_cases() -> void:
	case_name = "deck_town_play"
	_town = main.deck_orders.handlers[&"town"]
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


func _test_stocks() -> void:
	for worker: Villager in _workers():
		worker.command_stop()
	main.deck_orders.refresh()
	var all: int = _workers().size()
	expect(deck.line_shown().contains("idle"), "the line tells about idle villagers, says %s" % deck.line_shown())
	tap(&"town:food")
	expect(_jobs()["food"] == 1 and _jobs()["idle"] == all - 1, "a tap sends one idle villager: %s" % _jobs())
	expect(not deck.line_shown().begins_with("Food") and deck.undo.newest_label() == "1 to Food", "Undo names it, the line says %s" % deck.line_shown())
	var first: Villager = _on("food")[0]
	expect(first.gather_target is WildlifeNode, "sheep near home come before berries, he went to %s" % first.gather_target)
	# Holding sends more, one Undo takes the whole hold back.
	touch(0, center(&"town:wood"), true)
	await wait(1.1)
	touch(0, center(&"town:wood"), false)
	expect(_jobs()["wood"] == 3, "holding for 1.1 s sends three: %s" % _jobs())
	expect(deck.undo.newest_label() == "3 to Wood", "Undo names all three, says %s" % deck.undo.newest_label())
	for worker: Villager in _on("wood"):
		expect(map.is_resource_target_visible_to_player(worker.gather_target, 0), "wood in sight")
	deck.undo.pop()
	expect(_jobs()["wood"] == 0 and _jobs()["idle"] == all - 1 and _jobs()["food"] == 1, "Undo sends the three back: %s" % _jobs())
	# Nobody idle: the largest job gives, a man who got another order stays.
	for worker: Villager in _workers():
		if WorkerMoves.STRATEGY._worker_source(worker) == "idle":
			worker.command_gather(first.gather_target)
	tap(&"town:gold")
	tap(&"town:gold")
	expect(_jobs()["gold"] == 2 and _jobs()["food"] == all - 2 and deck.line_shown() == "" and deck.undo.newest_label() == "2 to Gold", "from the largest job, said once: %s, %s" % [_jobs(), deck.line_shown()])
	expect(card(&"undo:last").badge == "", "Undo has a number")
	var kept: Villager = _on("gold")[0]
	kept.command_move(kept.global_position + Vector2(60, 0))
	main._supersede_worker_orders(0, [kept])
	deck.undo.pop()
	expect(_jobs()["gold"] == 0 and _jobs()["food"] == all - 1 and _jobs()["moving"] == 1, "Undo leaves a newer order alone: %s" % _jobs())
	kept.command_gather(first.gather_target)


func _test_drag() -> void:
	tap(&"town:wood")
	deck.undo.clear()
	var before: Dictionary = _jobs()
	var from: Vector2 = center(&"town:food")
	var to: Vector2 = center(&"town:gold")
	touch(0, from, true)
	move(0, from.lerp(to, 0.5) - (to - from), from.lerp(to, 0.5))
	move(0, to - (to - from), to)
	expect(card(&"town:gold").look == DeckCard.Look.PICKED, "the stock under the finger is marked")
	touch(0, to, false)
	expect(_jobs()["gold"] == before["gold"] + 1 and _jobs()["food"] == before["food"] - 1, "a drag moves one: %s to %s" % [before, _jobs()])
	expect(card(&"town:gold").look == DeckCard.Look.NORMAL, "and the mark goes")
	before = _jobs()
	touch(0, from, true)
	move(0, Vector2(400, 200) - Vector2(200, 100), Vector2(400, 200))
	touch(0, Vector2(400, 200), false)
	touch(0, from, true)
	move(0, center(&"town:homes") - Vector2(200, 0), center(&"town:homes"))
	touch(0, center(&"town:homes"), false)
	touch(0, from, true)
	move(0, to - (to - from), to)
	var lost := InputEventScreenTouch.new()
	lost.position = to
	lost.canceled = true
	get_viewport().push_input(lost, true)
	expect(_jobs() == before, "a drop on the map, on Homes or a lost finger moves nobody: %s" % _jobs())
	deck.undo.clear()


func _test_holds_and_pause() -> void:
	var before: Dictionary = _jobs()
	GameManager.hold_shortcuts_enabled = false
	main.deck_orders.refresh()
	touch(0, center(&"town:gold"), true)
	await wait(1.1)
	touch(0, center(&"town:gold"), false)
	GameManager.hold_shortcuts_enabled = true
	main.deck_orders.refresh()
	expect(_jobs()["gold"] == before["gold"] + 1, "without long presses a hold sends one: %s to %s" % [before, _jobs()])
	before = _jobs()
	touch(0, center(&"town:wood"), true)
	main.call("_on_pause_requested")
	await wait(1.0)
	touch(0, center(&"town:wood"), false)
	touch(0, center(&"town:homes"), true)
	touch(0, center(&"town:homes"), false)
	GameManager.set_paused(false)
	await wait(0.5)
	expect(_jobs() == before and _count(BuildingData.BuildingType.HOUSE) == 0, "nothing happens while paused: %s to %s" % [before, _jobs()])
	deck.undo.clear()


func _test_danger() -> void:
	var goal: Node2D = _on("wood")[0].gather_target
	var enemy: UnitBase = main._spawn_unit(UnitData.UnitType.INFANTRY, 1, goal.global_position + Vector2(30, 0))
	enemy.set_process(false)
	await frames(3)
	expect(_town.moves.is_dangerous(goal.global_position), "an enemy Warrior in sight makes a grove unsafe")
	var before: Dictionary = _jobs()
	tap(&"town:wood")
	var sent: Array[Villager] = _on("wood").filter(func(worker: Villager) -> bool: return is_instance_valid(worker.gather_target) and worker.gather_target != goal)
	for worker: Villager in sent:
		expect(not _town.moves.is_dangerous(worker.gather_target.global_position), "he was sent beside the enemy")
	expect(_jobs()["wood"] > before["wood"] or deck.line_shown().contains("No safe"), "either a safe grove or a word: %s" % deck.line_shown())
	# He who stands beside the enemy would run first, so he goes last.
	var near: Villager = _workers()[0]
	var stood: Vector2 = near.global_position
	var load_before: int = near.carried_amount
	near.carried_amount = 0
	near.global_position = map.tile_to_world(map.world_to_tile(enemy.global_position) + Vector2i(ceili(WorkerMoves.DANGER_TILES) + 1, 0))
	expect(not _town.moves._describe([near] as Array[Villager], goal.global_position)[0]["heavy"], "away from the enemy he may go at once")
	near.global_position = enemy.global_position
	expect(_town.moves._describe([near] as Array[Villager], goal.global_position)[0]["heavy"], "beside the enemy he is chosen last")
	near.global_position = stood
	near.carried_amount = load_before
	enemy.global_position = _town.moves._home() + Vector2(60, 0)
	expect(_town.moves._places("gold")["danger"], "enemies at the door count as danger for every job")
	main._player_units[1].erase(enemy)
	enemy.free()
	deck.undo.clear()


## The last man of a job stays, a hold that runs out keeps its line, and a
## slow drag is no hold.
func _test_nobody_free() -> void:
	var trees: Node2D = map.get_nearest_reachable_resource_node("wood", _workers()[0].global_position, 0, {}, _workers()[0])
	for worker: Villager in _workers():
		worker.command_gather(trees)
	tap(&"town:food")
	main.deck_orders.refresh()
	tap(&"town:wood")
	expect(_jobs()["food"] == 1 and deck.line_shown().begins_with("The last one on food stays"), "the last one stays, and the line says so: %s, %s" % [_jobs(), deck.line_shown()])
	deck.say("kept")
	card(&"town:wood").acted.emit(&"town:wood", {"kind": &"repeat", "position": Vector2.ZERO, "count": 2})
	expect(deck.line_shown() == "kept", "a hold that runs out says nothing new: %s" % deck.line_shown())
	var card: DeckCard = card(&"town:food")
	var before: Dictionary = _jobs()
	touch(0, center(&"town:food"), true)
	move(0, center(&"town:food") + Vector2(20, 0) - Vector2(20, 0), center(&"town:food") + Vector2(20, 0))
	card._next_repeat = 0
	card._process(0.0)
	expect(_jobs() == before, "a slow drag sent somebody first: %s to %s" % [before, _jobs()])
	card.cancel_press()
	deck.undo.clear()


## Gold near home that is out of sight now is better than gold far away in sight.
func _test_seen_before() -> void:
	var memory: Node2D = map.fog_memory
	var known := Memory.new()
	known.tile = map.world_to_tile(_town.moves._home()) + Vector2i(4, 0)
	known.position_seen = map.tile_to_world(known.tile)
	map.fog_memory = known
	expect(_town.moves._places("gold")["places"][0].get("seen") == 7, "the near gold he remembers comes first")
	map.fog_memory = memory
	known.free()
	var worker: Villager = _on("wood")[0]
	var far: Vector2 = map.tile_to_world(Vector2i(70, 10))
	var places: Array[Dictionary] = [{"score": 0.0, "at": far, "seen": 7}]
	expect(_town.moves._go(worker, "gold", places) and worker.get("_gather_last_known_position") == far and worker.get_economy_task() == "gold", "he walks to a place out of sight")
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
	expect(_town._falling().is_empty(), "one purchase is called a falling stock")
	_town._pace = steadily
	expect(_town._falling() == {"food": true}, "a sinking stock is not marked: %s" % _town._falling())
	_town._pace = []
	ResourceManager._player_resources[0] = stock


## Villagers inside after the bell are not on the map and take no orders.
func _test_shelter() -> void:
	var town: BuildingBase = main._player_town_center
	var inside: Villager = _workers()[0]
	var all: int = _workers().size()
	Garrison.enter(town, inside)
	await frames(2)
	expect(_workers().size() == all - 1 and inside not in _workers(), "he is inside: %d of %d" % [_workers().size(), all])
	for turn: int in all + 1:
		tap(&"town:gold")
	expect(inside.current_state == UnitBase.State.GARRISONED, "nobody calls him out by accident")
	Garrison.ungarrison(town)
	await frames(2)
	deck.undo.clear()


func _test_homes() -> void:
	var houses: int = _count(BuildingData.BuildingType.HOUSE)
	ResourceManager._player_resources[0]["wood"] = 0
	tap(&"town:homes")
	expect(_count(BuildingData.BuildingType.HOUSE) == houses and card(&"town:wood").short and not card(&"town:food").short, "too little wood: the wood turns red")
	expect(deck.line_shown().contains("more wood"), "and the line says how much, says %s" % deck.line_shown())
	var jobs: Dictionary = _jobs()
	await wait(1.3)
	expect(not card(&"town:wood").short, "for a second only")
	ResourceManager._player_resources[0]["wood"] = 500
	GameManager.players[0]["population_cap"] = GameManager.get_committed_population(0) + 3
	main.deck_orders.refresh()
	expect(card(&"town:homes").look == DeckCard.Look.GOLD, "three places left: gold")
	tap(&"town:homes")
	expect(_count(BuildingData.BuildingType.HOUSE) == houses + 1 and _jobs()["build"] == 1, "one tap, one House, one builder: %s" % _jobs())
	expect(card(&"town:homes").look == DeckCard.Look.NORMAL and card(&"town:homes").note == "+15" and card(&"town:homes").progress >= 0.0, "a House is on its way")
	deck.undo.pop()
	await frames(2)
	expect(_count(BuildingData.BuildingType.HOUSE) == houses and ResourceManager.get_resource(0, "wood") == 500, "Undo gives the House back")
	expect(_jobs() == jobs, "and the builder goes back to his job: %s to %s" % [jobs, _jobs()])
	# One lone woodcutter beside the site, all others on food: he stays.
	var trees: Node2D = map.get_nearest_reachable_resource_node("wood", _workers()[0].global_position, 0, {}, _workers()[0])
	var sheep: Node2D = map.get_nearest_reachable_resource_node("food", _workers()[0].global_position, 0, {}, _workers()[0])
	for worker: Villager in _workers():
		worker.command_gather(sheep)
	_workers()[0].command_gather(trees)
	tap(&"town:homes")
	expect(_jobs()["wood"] == 1 and _jobs()["build"] == 1, "the only one on wood is not the builder: %s" % _jobs())
	deck.undo.pop()
	map.selection_mgr.select_single(_on("wood")[0])
	main.deck_orders.refresh()
	tap(&"town:homes")
	expect(_jobs()["wood"] == 0 and _jobs()["build"] == 1, "unless he is picked: %s" % _jobs())
	deck.undo.pop()
	map.selection_mgr.deselect_all()
	# A villager sent, then made builder: the two Undos take him home step by step.
	for worker: Villager in _workers():
		worker.command_stop()
	tap(&"town:wood")
	jobs = _jobs()
	tap(&"town:homes")
	deck.undo.pop()
	expect(_jobs() == jobs, "Undo House keeps the villager on wood: %s to %s" % [jobs, _jobs()])
	deck.undo.pop()
	expect(_jobs()["idle"] == _workers().size(), "and Undo of the move sends him back: %s" % _jobs())
	tap(&"town:homes")
	main._player_buildings[0].back().complete_instantly()
	expect(deck.undo.newest_label() != "House", "a finished House cannot be undone any more")
	deck.undo.clear()
	houses += 1
	GameManager.players[0]["population_cap"] = GameManager.get_player_population_limit(0)
	tap(&"town:homes")
	expect(_count(BuildingData.BuildingType.HOUSE) == houses and card(&"town:homes").look == DeckCard.Look.NORMAL and not card(&"town:homes").plus, "at the limit it is quiet")


func _test_age_and_upgrades() -> void:
	ResourceManager._player_resources[0] = {"food": 250, "wood": 0, "gold": 0}
	main.deck_orders.refresh()
	expect(is_equal_approx(card(&"town:age").ring, 0.5) and card(&"town:age").look == DeckCard.Look.NORMAL, "half the price, half the ring: %s" % card(&"town:age").ring)
	ResourceManager._player_resources[0] = {"food": 900, "wood": 900, "gold": 900}
	main.deck_orders.refresh()
	expect(card(&"town:age").look == DeckCard.Look.GOLD, "gold when it can be bought")
	tap(&"town:age")
	expect(deck.bar_name == &"upgrades" and card(&"upgrades:loom").is_visible_in_tree() and card(&"upgrades:loom").need == "", "Loom can be had at once")
	expect(not card(&"upgrades:forging").visible, "what a later age brings is not shown")
	expect(card(&"upgrades:age").note.ends_with("upgrades"), "the next age counts it: %s" % card(&"upgrades:age").note)
	await wait(0.25)
	tap(&"upgrades:age")
	expect(not GameManager.get_age_up_state(0).is_empty() and ResourceManager.get_resource(0, "food") == 400, "the second tap starts the second age")
	tap(&"upgrades:age")
	expect(not GameManager.get_age_up_state(0).is_empty(), "one more tap does not call it off")
	tap(&"upgrades:loom")
	expect(GameManager.find_researching_building(0, "loom") == null and deck.line_shown().contains("busy"), "the Town Center is busy: %s" % deck.line_shown())
	expect(deck.undo.newest_label() == "Age II", "Undo names the age")
	deck.undo.pop()
	expect(GameManager.get_age_up_state(0).is_empty() and ResourceManager.get_resource(0, "food") == 900, "Undo gives the price back")
	tap(&"upgrades:loom")
	expect(GameManager.find_researching_building(0, "loom") != null and card(&"upgrades:loom").progress >= 0.0, "Loom runs")
	expect(card(&"upgrades:loom").cost.is_empty() and card(&"upgrades:loom").need.ends_with(" s"), "and shows its time, not its price: %s" % card(&"upgrades:loom").need)
	deck.undo.pop()
	expect(GameManager.find_researching_building(0, "loom") == null and ResourceManager.get_resource(0, "gold") == 900, "and can be undone")
	tap(&"town:age")
	expect(deck.bar_name == &"", "a second tap on Age up closes the bar")
	GameManager.complete_research(0, "loom")
	GameManager.advance_age(0)
	tap(&"town:age")
	await wait(0.25)
	expect(not card(&"upgrades:loom").visible, "what is finished is not shown")
	await _test_missing_smithy()
	expect(card(&"upgrades:age").need.begins_with("Needs a Range") and card(&"town:age").look != DeckCard.Look.GOLD, "the third age needs a building: %s" % card(&"upgrades:age").need)
	tap(&"upgrades:age")
	expect(deck.bar_name == &"build" and deck.line_shown() == "Build one of these for Age III", "a tap leads to Build: %s" % deck.line_shown())
	tap(&"town:age")
	await wait(0.25)
	ResourceManager._player_resources[0] = {"food": 20, "wood": 900, "gold": 900}
	main.deck_orders.refresh()
	tap(&"upgrades:wheelbarrow")
	expect(card(&"town:food").short and deck.line_shown() == "Carry +35% needs 155 more food", "too dear: %s" % deck.line_shown())
	deck.close_bar()
	deck.undo.clear()


## What waits for a Smithy is one card: it builds one, then says that it comes.
func _test_missing_smithy() -> void:
	var smithy := StringName(UpgradesBar.SITE + str(BuildingData.BuildingType.BLACKSMITH))
	var waiting: int = TechData.RESEARCH_DEFS.filter(func(each: Dictionary) -> bool: return each["building_type"] == BuildingData.BuildingType.BLACKSMITH and int(each["age_required"]) <= 2).size()
	expect(not card(&"upgrades:forging").visible and not card(&"upgrades:scale_mail").visible, "an upgrade without its building is a card of its own")
	expect(card(smithy).visible and card(smithy).caption == "Smithy" and card(smithy).plus and card(smithy).need == "%d upgrades" % waiting and not card(smithy).cost.is_empty(), "the Smithy card says %s, %s" % [card(smithy).caption, card(smithy).need])
	var stores: Dictionary = ResourceManager._player_resources[0].duplicate()
	var before: int = _count(BuildingData.BuildingType.BLACKSMITH)
	for index: int in 3:
		tap(smithy)
		await frames(2)
	expect(_count(BuildingData.BuildingType.BLACKSMITH) == before + 1, "three taps built %d" % (_count(BuildingData.BuildingType.BLACKSMITH) - before))
	main.deck_orders.refresh()
	expect(deck.bar_name == &"upgrades" and card(smithy).note == "Coming" and not card(smithy).plus and card(smithy).progress >= 0.0, "then it says %s" % card(smithy).note)
	expect(deck.undo.newest_label() == "Smithy", "Undo says %s" % deck.undo.newest_label())
	deck.undo.pop()
	await frames(2)
	main.deck_orders.refresh()
	expect(_count(BuildingData.BuildingType.BLACKSMITH) == before and card(smithy).plus and ResourceManager._player_resources[0] == stores, "Undo takes the Smithy back")
	# A Camp has no place of its own near home, yet its card finds one.
	var camp := StringName(UpgradesBar.SITE + str(BuildingData.BuildingType.RESOURCE_CAMP))
	if card(camp).visible:
		before = _count(BuildingData.BuildingType.RESOURCE_CAMP)
		await reach(camp)
		tap(camp)
		await frames(2)
		expect(_count(BuildingData.BuildingType.RESOURCE_CAMP) == before + 1 or not deck.undo.newest_label().is_empty(), "the Camp card did nothing: %s" % deck.line_shown())
		deck.undo.pop()
		await frames(2)
		main.deck_orders.refresh()


## Slides the bar until a card can be touched.
func reach(id: StringName) -> void:
	var window: Rect2 = (deck.panel(&"upgrades").get_node("Window") as Control).get_global_rect()
	for slide: int in 6:
		if window.encloses(card(id).get_global_rect()):
			return
		await drag(window.get_center(), window.get_center() - Vector2(90, 0))
		touch(0, window.get_center() - Vector2(90, 0), false)
		await wait(0.25)


func _test_idle() -> void:
	for worker: Villager in _workers():
		worker.command_stop()
	main.deck_orders.refresh()
	var seen: Dictionary = {}
	for turn: int in _workers().size():
		tap(&"town:idle")
		expect(map.selection_mgr.selected.size() == 1, "one at a time")
		seen[map.selection_mgr.selected[0]] = true
	expect(seen.size() == _workers().size(), "each tap shows the next, saw %d" % seen.size())
	map.selection_mgr.deselect_all()
	var berries: Node2D = map.get_nearest_reachable_resource_node("food", _workers()[0].global_position, 0, {}, _workers()[0])
	for worker: Villager in _workers():
		worker.command_gather(berries)
	var scouts: Array = main._player_units[0].filter(func(unit: UnitBase) -> bool: return unit.unit_type == UnitData.UnitType.SCOUT)
	main.deck_orders.refresh()
	expect(not scouts.is_empty() and card(&"town:idle").visible, "then a Scout that stands still")
	tap(&"town:idle")
	expect(map.selection_mgr.selected == [scouts[0]], "the Scout is picked")
	expect(deck.line_shown().begins_with("Scout picked"), "the line says %s" % deck.line_shown())
	tap_at(open_ground())
	await frames(2)
	expect(scouts[0].current_state == UnitBase.State.MOVING and not "picked" in deck.line_shown(), "he has his order and the line still says %s" % deck.line_shown())
	scouts[0].command_stop()
	map.selection_mgr.select_many([scouts[0]] as Array[Node2D])
	await wait(4.0)
	expect(not "picked" in deck.line_shown(), "after 4 s the line still says %s" % deck.line_shown())
	map.selection_mgr.deselect_all()
	main.deck_orders.refresh()
	expect(not card(&"town:idle").visible, "a Scout left standing on purpose is not named again")


func _test_dry() -> void:
	var strategy: Node = main.get_node("StrategyController")
	strategy.set_process(false)
	strategy.economy_status = {"attention": "Food low!", "no_food": false, "food_low": true}
	_town.tick()
	main.deck_orders.refresh()
	expect(card(&"town:food").badge == "!" and deck.line_shown().ends_with("nearly gone. Tap Build, then Farm."), "food runs dry: %s" % deck.line_shown())
	deck.say("")
	_town.tick()
	expect(deck.line_shown() == "", "it says so once: %s" % deck.line_shown())
	strategy.economy_status = {"attention": "Lost economy", "no_food": false, "food_low": false}
	_town.tick()
	main.deck_orders.refresh()
	expect(card(&"town:food").badge == "!", "an economy that cannot restart is marked")
	strategy.economy_status = {}
	_town.tick()
	main.deck_orders.refresh()
	expect(card(&"town:food").badge == "", "and the mark goes")


## Online the server moves the villager; nothing may change here.
func _test_offline() -> void:
	NetworkSession.online = true
	var before: Dictionary = _jobs()
	var result: Dictionary = _town.moves.send("wood")
	# The server cannot take the order back: no pill that does nothing.
	deck.undo.clear()
	_town.moves._remember("wood", "idle", [])
	expect(deck.undo.size() == 0, "online there is no Undo for an idle one")
	_town.moves._remember("wood", "food", [])
	expect(deck.undo.size() == 0 and _town.moves.summary("wood", "food") == "Wood: 2 idle, 1 from Food", "nor for one with a job, but the line adds them up: %s" % _town.moves.summary("wood", "food"))
	NetworkSession.online = false
	var same: bool = _jobs() == before
	# The server takes the pairs of jobs the deck sends.
	_workers()[0].command_stop()
	for source: String in ["idle", "food"]:
		var answer: Dictionary = main.get_node("StrategyController").try_allocate_worker(0, source, "wood")
		expect(answer.has("worker"), "the server refuses %s to wood: %s" % [source, answer])
	expect(result == {"why": "offline"} and same, "without a connection nobody moves: %s" % result)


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
	return main._player_buildings[0].filter(func(building: Variant) -> bool: return is_instance_valid(building) and not building.is_queued_for_deletion() and building.building_type == type).size()
