extends "res://tools/deck_fixture.gd"
## Running the town in a real match with real touches: villagers between jobs,
## a House, the second age, an upgrade, those who stand idle, and what each Undo gives back.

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
	# The goal of the match has the line first.
	deck.say("", 0.0)
	await _test_stocks()
	await _test_sliding_finger()
	await _test_holds_and_pause()
	await _test_danger()
	_test_nobody_free()
	_test_seen_before()
	await _test_shelter()
	await _test_homes()
	await _test_age_and_upgrades()
	await _test_waiting()
	_test_dry()
	_test_offline()
	await _test_all_food()


func _test_stocks() -> void:
	for worker: Villager in _workers():
		worker.command_stop()
	main.deck_orders.refresh()
	var all: int = _workers().size()
	expect(not deck.line_shown().contains("idle"), "it tells of idle villagers before they had time to find work")
	_town._idle_since -= TownOrders.IDLE_SECONDS
	main.deck_orders.refresh()
	expect(deck.line_shown().contains("idle"), "the line tells about idle villagers, says %s" % deck.line_shown())
	tap(&"town:food")
	expect(_jobs()["food"] == all and _jobs()["idle"] == 0, "a tap sends all who are idle: %s" % _jobs())
	expect(deck.undo.newest_label() == "%d to Food" % all, "Undo names them all, says %s" % deck.undo.newest_label())
	deck.undo.pop()
	expect(_jobs()["food"] == 0 and _jobs()["idle"] == all, "one Undo brings them all back: %s" % _jobs())
	main.deck_orders.refresh()
	_town._send("food")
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


## A chip is tapped, never dragged.
func _test_sliding_finger() -> void:
	deck.undo.clear()
	var before: Dictionary = _jobs()
	var from: Vector2 = center(&"town:food")
	for to: Vector2 in [center(&"town:gold"), center(&"town:homes"), Vector2(400, 200)]:
		await drag(from, to)
		touch(0, to, false)
	expect(_jobs() == before, "a finger that leaves a chip moves nobody: %s to %s" % [before, _jobs()])
	var wood: Vector2 = center(&"town:wood")
	await drag(wood - Vector2(25, 0), wood + Vector2(25, 0))
	touch(0, wood + Vector2(25, 0), false)
	expect(_jobs()["wood"] == before["wood"] + 1, "a finger that slides on a chip is a tap: %s to %s" % [before, _jobs()])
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


func _is_dangerous(place: Node2D) -> bool:
	var finder: WorkFinder = TouchEconomy.of(main).finder
	finder.dangers(0, true)
	return finder.is_dangerous(0, Vector2(main.game_map.world_to_tile(place.global_position)))


func _test_danger() -> void:
	var goal: Node2D = _on("wood")[0].gather_target
	var enemy: UnitBase = main._spawn_unit(UnitData.UnitType.INFANTRY, 1, goal.global_position + Vector2(30, 0))
	enemy.set_process(false)
	await frames(3)
	expect(_is_dangerous(goal), "an enemy Warrior in sight makes a grove unsafe")
	var before: Dictionary = _jobs()
	tap(&"town:wood")
	var sent: Array[Villager] = _on("wood").filter(func(worker: Villager) -> bool: return is_instance_valid(worker.gather_target) and worker.gather_target != goal)
	for worker: Villager in sent:
		expect(not _is_dangerous(worker.gather_target), "he was sent beside the enemy")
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


## The last man of a job stays, and a hold that runs out keeps its line.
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
	expect(deck.line_shown().ends_with("more wood"), "and the line says how much, says %s" % deck.line_shown())
	var jobs: Dictionary = _jobs()
	await wait(1.3)
	expect(not card(&"town:wood").short, "for a second only")
	ResourceManager._player_resources[0]["wood"] = 500
	GameManager.players[0]["population_cap"] = GameManager.get_committed_population(0) + 3
	main.deck_orders.refresh()
	expect(card(&"town:homes").look == DeckCard.Look.GOLD, "three places left: gold")
	tap(&"town:homes")
	expect(_count(BuildingData.BuildingType.HOUSE) == houses + 1 and _jobs()["build"] == 1, "one tap, one House, one builder: %s" % _jobs())
	expect(card(&"town:homes").look == DeckCard.Look.NORMAL and card(&"town:homes").note == "+%d" % int(BuildingData.BUILDINGS[BuildingData.BuildingType.HOUSE].pop_provided) and card(&"town:homes").progress >= 0.0, "a House is on its way")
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
	var price: int = GameManager.get_age_up_cost(0, 2)["food"]
	ResourceManager._player_resources[0] = {"food": price / 2, "wood": 0, "gold": GameManager.get_age_up_cost(0, 2)["gold"] / 2}
	main.deck_orders.refresh()
	expect(is_equal_approx(card(&"town:age").ring, 0.5) and card(&"town:age").look == DeckCard.Look.NORMAL, "half the price, half the ring: %s" % card(&"town:age").ring)
	ResourceManager._player_resources[0] = {"food": 900, "wood": 900, "gold": 900}
	main.deck_orders.refresh()
	expect(card(&"town:age").look == DeckCard.Look.GOLD, "gold when it can be bought")
	tap(&"town:age")
	expect(deck.bar_name == &"upgrades" and not card(&"upgrades:tools").visible and not card(&"upgrades:attack").visible, "an upgrade is there in the first age")
	await wait(0.25)
	tap(&"upgrades:age:raiders")
	expect(not GameManager.get_age_up_state(0).is_empty() and ResourceManager.get_resource(0, "food") == 900 - price, "the second tap starts the second age")
	tap(&"upgrades:age:raiders")
	expect(not GameManager.get_age_up_state(0).is_empty(), "one more tap does not call it off")
	expect(deck.undo.newest_label() == "Age II", "Undo names the age")
	deck.undo.pop()
	expect(GameManager.get_age_up_state(0).is_empty() and ResourceManager.get_resource(0, "food") == 900, "Undo gives the price back")
	tap(&"town:age")
	expect(deck.bar_name == &"", "a second tap on Age up closes the bar")
	GameManager.advance_age(0)
	tap(&"town:age")
	await wait(0.25)
	var camp: BuildingBase = main._spawn_building(BuildingData.BuildingType.RESOURCE_CAMP, 0, free_tile(tc_tile() + Vector2i(-8, 5)))
	camp.complete_instantly()
	main.deck_orders.refresh()
	await wait(0.8)
	tap(&"upgrades:tools")
	expect(GameManager.find_researching_building(0, "tools") != null and card(&"upgrades:tools").progress >= 0.0, "Tools runs")
	expect(card(&"upgrades:tools").cost.is_empty() and card(&"upgrades:tools").need.ends_with(" s"), "and shows its time, not its price: %s" % card(&"upgrades:tools").need)
	deck.undo.pop()
	expect(GameManager.find_researching_building(0, "tools") == null and ResourceManager.get_resource(0, "food") == 900, "and can be undone")
	await _test_missing_smithy()
	expect(not card(&"upgrades:age:guardians").visible and card(&"town:age").look != DeckCard.Look.GOLD, "the third age can be chosen without its building")
	deck.close_bar()
	await wait(0.3)
	tap(&"town:age")
	await wait(0.25)
	expect("Age III needs" in deck.line_shown(), "nobody says what the third age needs: %s" % deck.line_shown())
	ResourceManager._player_resources[0] = {"food": 20, "wood": 900, "gold": 900}
	main.deck_orders.refresh()
	tap(&"upgrades:tools")
	expect(card(&"town:food").short and deck.line_shown() == "Tools +25%: 180 more food", "too dear: %s" % deck.line_shown())
	deck.close_bar()
	deck.undo.clear()


## A card whose Smithy is missing builds one, then says that it comes.
func _test_missing_smithy() -> void:
	const SMITHY := BuildingData.BuildingType.BLACKSMITH
	const ATTACK := &"upgrades:attack"
	expect(card(ATTACK).caption == "Attack" and card(ATTACK).note == "Smithy" and card(ATTACK).plus and not card(ATTACK).cost.is_empty(), "without a Smithy it says %s, %s" % [card(ATTACK).caption, card(ATTACK).note])
	var stores: Dictionary = ResourceManager._player_resources[0].duplicate()
	var before: int = _count(SMITHY)
	for index: int in 3:
		tap(ATTACK)
		await frames(2)
	expect(_count(SMITHY) == before + 1, "three taps built %d" % (_count(SMITHY) - before))
	main.deck_orders.refresh()
	expect(deck.bar_name == &"upgrades" and card(ATTACK).need == "Coming" and not card(ATTACK).plus and card(&"upgrades:armor").need == "Coming", "then it says %s" % card(ATTACK).need)
	expect(deck.undo.newest_label() == "Smithy", "Undo says %s" % deck.undo.newest_label())
	deck.undo.pop()
	await frames(2)
	main.deck_orders.refresh()
	expect(_count(SMITHY) == before and card(ATTACK).plus and ResourceManager._player_resources[0] == stores, "Undo takes the Smithy back")


## Three stand idle and one holds a stock: those three go and nobody who works.
func _test_waiting() -> void:
	map.selection_mgr.deselect_all()
	var berries: Node2D = map.get_nearest_reachable_resource_node("food", _workers()[0].global_position, 0, {}, _workers()[0])
	for worker: Villager in _workers():
		worker.command_gather(berries)
	while _workers().size() < 6:
		var more: Villager = main._spawn_unit(UnitData.UnitType.VILLAGER, 0, _workers()[0].global_position + Vector2(20, 10))
		more.command_gather(berries)
	for index: int in 3:
		_workers()[index].command_stop()
	main.deck_orders.refresh()
	var badges: Array = [&"town:food", &"town:wood", &"town:gold"].map(func(stock: StringName) -> String: return card(stock).badge)
	expect(badges.count("+3") == 1 and badges.count("") == 2, "three wait and the stocks say %s" % [badges])
	var before: Dictionary = _jobs()
	touch(0, center(&"town:wood"), true)
	await wait(2.2)
	touch(0, center(&"town:wood"), false)
	expect(_jobs()["wood"] == before["wood"] + 3 and _jobs()["food"] == before["food"], "a hold sends those who wait and stops: %s to %s" % [before, _jobs()])
	main.deck_orders.refresh()
	expect(card(&"town:wood").badge == "", "nobody waits and it says '%s'" % card(&"town:wood").badge)
	# Nobody waits: the next hold takes from the largest job.
	touch(0, center(&"town:gold"), true)
	await wait(0.9)
	touch(0, center(&"town:gold"), false)
	expect(_jobs()["gold"] >= before["gold"] + 2, "with nobody idle a hold moves nobody: %s" % _jobs())
	deck.undo.clear()


## The number sends to whatever a tap on the source itself would: a deer farther
## than usual, a stray sheep. With nothing left a second tap puts up a Farm.
func _test_all_food() -> void:
	const B := BuildingData.BuildingType
	deck.close_bar()
	deck.undo.clear()
	give(1000)
	var stock: Dictionary = {}
	for node: Node2D in map.resource_nodes.values().filter(func(one: Variant) -> bool: return is_instance_valid(one)) + map.get_wildlife_nodes():
		if node.resource_type == "food":
			stock[node] = node.remaining
			node.remaining = 0
	for farm: BuildingBase in main._player_buildings[0].filter(func(one: BuildingBase) -> bool: return one.building_type == B.FARM):
		main._player_buildings[0].erase(farm)
		farm.free()
	for worker: Villager in _workers():
		worker.command_gather(map.get_nearest_reachable_resource_node("wood", worker.global_position, 0, {}, worker))
	var director: WildlifeDirector = WildlifeDirector.of(map)
	var far := Vector2i.ZERO
	for step_to: Vector2i in BuildSites.rings(14):
		var tile: Vector2i = tc_tile() + step_to
		var away: float = FieldOrders.tiles_between(map.tile_to_world(tile), tc.global_position)
		if away > 12.0 and away < 13.5 and map.is_tile_walkable(tile) and map.is_tile_visible_to_player(tile) and map.pathfinding.get_tile_path(map.world_to_tile(_workers()[0].global_position), tile).size() > 1 \
				and main._player_buildings[0].all(func(one: BuildingBase) -> bool: return FieldOrders.tiles_between(one.global_position, map.tile_to_world(tile)) > WorkerMoves.ANIMAL_TILES):
			far = tile
			break
	expect(far != Vector2i.ZERO, "no ground for a far deer")
	var deer: WildlifeNode = director.spawn(9001, WildlifeData.DEER, map.tile_to_world(far))
	await frames(2)
	main.deck_orders.refresh()
	tap(&"town:food")
	expect(_workers().any(func(worker: Villager) -> bool: return worker.gather_target == deer), "a deer near home is no food for the number: %s" % line())
	deer.remaining = 0
	for worker: Villager in _workers():
		worker.command_gather(map.get_nearest_reachable_resource_node("wood", worker.global_position, 0, {}, worker))
	await wait(0.6)
	var farms: Callable = func() -> int: return main._player_buildings[0].filter(func(one: BuildingBase) -> bool: return one.building_type == B.FARM).size()
	main.deck_orders.refresh()
	tap(&"town:food")
	expect(line() == "No food left nearby. Tap again for a Farm." and farms.call() == 0, "without food the line says: %s" % line())
	await wait(0.6)
	tap(&"town:food")
	await frames(2)
	expect(farms.call() == 1, "the second tap builds %d Farms: %s" % [farms.call(), line()])
	await wait(0.6)
	tap(&"undo:last")
	await frames(2)
	expect(farms.call() == 0, "Undo leaves the Farm")
	await wait(0.6)
	# Without the wood it waits for it, as its card does.
	ResourceManager._player_resources[0]["wood"] = 0
	tap(&"town:food")
	await wait(0.6)
	tap(&"town:food")
	await frames(2)
	expect(main.deck_orders.is_kept(&"build:farm"), "without wood the Farm does not wait: %s" % line())
	var price: String = line()
	for turn: int in 2:
		await wait(0.6)
		deck.say("")
		tap(&"town:food")
		await frames(2)
		expect(line() == price and main.deck_orders._waiting().size() == 1, "tap %d while a Farm waits: %s" % [turn, line()])
	deck.undo.clear()
	main.deck_orders._forget(&"build:farm")
	# Too late it is a tap like the first.
	await wait(0.6)
	tap(&"town:food")
	_town._farm_until = 0
	await wait(0.6)
	give(1000)
	tap(&"town:food")
	await frames(2)
	expect(farms.call() == 0, "a late tap builds a Farm")
	_town._farm_until = 0
	for node: Node in stock:
		if is_instance_valid(node):
			node.remaining = stock[node]
	director.nodes.erase(deer)
	deer.queue_free()
	await wait(0.6)


func _test_dry() -> void:
	var strategy: Node = main.get_node("StrategyController")
	strategy.set_process(false)
	var hints: EconomyHints = EconomyHints.of(main)
	hints.set_process(false)
	strategy.economy_status = {"attention": "", "no_food": false}
	hints.lines = {"food": "Food is nearly gone. Tap Build, then Farm.", "wood": "", "gold": ""}
	_town.tick()
	main.deck_orders.refresh()
	expect(card(&"town:food").badge == "!" and deck.line_shown().ends_with("nearly gone. Tap Build, then Farm."), "food runs dry: %s" % deck.line_shown())
	deck.say("")
	_town.tick()
	expect(deck.line_shown() == "", "it says so once: %s" % deck.line_shown())
	# A tap on a marked stock says it again and moves nobody, but for food there is always something to do.
	hints.lines["gold"] = "Gold is nearly gone. Tap Build, then Camp."
	_town.tick()
	deck.say("")
	var before: Dictionary = _jobs()
	tap(&"town:gold")
	expect(deck.line_shown() == hints.lines["gold"] and deck.bar_name == &"" and _jobs() == before, "a tap on it says: %s" % deck.line_shown())
	tap(&"town:food")
	expect(_jobs()["food"] == before["food"] + 1, "some food is left and nobody goes: %s" % deck.line_shown())
	hints.lines["gold"] = ""
	deck.close_bar()
	deck.say("")
	hints.lines["food"] = ""
	strategy.economy_status = {"attention": "Lost economy", "no_food": false}
	_town.tick()
	main.deck_orders.refresh()
	expect(card(&"town:food").badge == "!", "an economy that cannot restart is marked")
	strategy.economy_status = {}
	_town.tick()
	main.deck_orders.refresh()
	expect(card(&"town:food").badge == "", "and the mark goes")


## Online the server moves the villager; nothing may change here.
func _test_offline() -> void:
	_workers()[0].command_stop()
	NetworkSession.online = true
	var before: Dictionary = _jobs()
	var result: Dictionary = _town.moves.send("wood")
	# The server cannot take the order back: no pill that does nothing.
	deck.undo.clear()
	for turn: int in 2:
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
