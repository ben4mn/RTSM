extends "res://tools/deck_fixture.gd"
## Camps by one tap: beside the crew that walks farthest, along to the next
## trees in sight, and to trees that were seen earlier; also over a save.

const CODEC: GDScript = preload("res://scripts/main/solo_match_state.gd")
const B := BuildingData.BuildingType

var _orders: BuildOrders


func run_cases() -> void:
	case_name = "deck_build_camp"
	await _setup()
	await _beside_a_crew()
	await _to_the_next_trees()
	await _to_trees_out_of_sight()
	await _turned_on_the_way()
	await _keeps_the_last_walker()
	await _over_a_save()
	await _keeps_its_word()
	await _what_lacks_most()
	await _waits_for_its_wood()


func _setup() -> void:
	await resize(Vector2i(844, 390))
	await step(1.0)
	_orders = main.deck_orders.handlers[&"build"]
	GameManager.move_hints_left = 0
	# The crew stays together, though some would go on to other work.
	TouchEconomy.of(main).set_process(false)
	for worker: Villager in own_villagers():
		worker.work_finder = null


func _camps() -> Array:
	return main._player_buildings[0].filter(func(one: BuildingBase) -> bool: return one.building_type == B.RESOURCE_CAMP and not one.is_queued_for_deletion())


func _plan() -> Dictionary:
	_orders._plan_until = 0
	_orders._held = {}
	# The thumb has had the time to read it.
	_orders._offered.clear()
	deck.say("", 0.0)
	main.deck_orders.refresh()
	return _orders._plan


## All villagers cut the tree nearest to `tile`; nobody works elsewhere.
func _cut_at(tile: Vector2i, count: int) -> ResourceNode:
	var tree: ResourceNode = null
	for spot: Vector2i in map.resource_nodes:
		var source: ResourceNode = map.resource_nodes[spot] as ResourceNode
		if source != null and source.resource_type == "wood" and (tree == null or (spot - tile).length_squared() < (tree.tile_position - tile).length_squared()):
			tree = source
	var index: int = 0
	for worker: Villager in own_villagers():
		worker.command_stop()
		if index < count:
			worker.global_position = map.tile_to_world(tree.tile_position + Vector2i(0, 1))
		index += 1
	await step(1.0)
	index = 0
	for worker: Villager in own_villagers():
		if index < count:
			expect(worker.command_gather(tree), "a villager refused the tree")
		index += 1
	return tree


func _beside_a_crew() -> void:
	deck.open_bar(&"build")
	await wait(0.25)
	for worker: Villager in own_villagers():
		worker.command_stop()
	expect(card(&"build:camp").look == DeckCard.Look.NORMAL and deck.line_shown().is_empty(), "nobody works and the Camp is news: %s" % deck.line_shown())
	# Without any source the player knows, the Camp asks for a place.
	var finder: WorkFinder = TouchEconomy.of(main).finder
	for kind: String in WorkFinder.JOBS:
		finder.known(0, kind).clear()
	expect(_plan().is_empty(), "a Camp for nothing: %s" % _orders._plan)
	tap(&"build:camp")
	expect(card(&"build:camp").look == DeckCard.Look.LIT, "then the Camp waits for a place: %s" % deck.line_shown())
	tap(&"build:camp")
	await _cut_at(tc_tile() + Vector2i(2, -18), 1)
	var lone: Dictionary = _plan()
	expect((lone.get("crew", []) as Array).is_empty() and card(&"build:camp").look == DeckCard.Look.NORMAL and deck.line_shown().is_empty(), "one cutter alone far away gets a Camp: %s, %s" % [lone, deck.line_shown()])
	# A wood far from the Town Center.
	var tree: ResourceNode = await _cut_at(tc_tile() + Vector2i(2, -18), 4)
	var plan: Dictionary = _plan()
	print("[METRIC] a camp for the far wood: %.1f -> %.1f tiles" % [plan.get("old", 0.0), plan.get("new", 0.0)])
	expect(plan.get("kind") == "beside" and plan["glows"] and (plan["crew"] as Array).size() == 4, "no plan for the far crew: %s" % plan)
	expect(card(&"build:camp").look == DeckCard.Look.GOLD, "the Camp does not glow")
	expect("4 villagers" in deck.line_shown(), "the line says: %s" % deck.line_shown())
	tap(&"build:camp")
	await frames(2)
	expect(_camps().size() == 1 and deck.line_shown().begins_with("Wood camp placed"), "no Camp: %s" % deck.line_shown())
	if _camps().is_empty():
		return
	expect(map.world_to_tile(_camps()[0].global_position).distance_to(tree.tile_position) < 5.0, "the Camp stands %s from the tree" % (map.world_to_tile(_camps()[0].global_position) - tree.tile_position))
	var builder: Array = own_villagers().filter(func(worker: Villager) -> bool: return worker.build_target == _camps()[0])
	expect(builder.size() == 1 and builder[0]._saved_gather_target == tree, "one of the crew builds and goes back to cut")
	_camps()[0].complete_instantly()
	await step(1.0)
	expect(not _plan().get("glows", false), "a served crew needs no second Camp")


func _to_the_next_trees() -> void:
	# What is left around the crew is nearly nothing.
	var crew_tile: Vector2i = _orders.sites.crews_at_work()[0]["spot"]
	for spot: Vector2i in map.resource_nodes.keys():
		var source: ResourceNode = map.resource_nodes[spot] as ResourceNode
		if source != null and source.resource_type == "wood" and Vector2(spot - crew_tile).length() <= BuildSites.CREW_TILES:
			source.remaining = 8
	await _see(crew_tile + Vector2i(12, 2))
	var plan: Dictionary = _plan()
	expect(plan.get("kind") == "move", "no move planned: %s" % [plan.get("kind")])
	if plan.get("kind") != "move":
		return
	expect(deck.line_shown() == "Camp at the next trees", "the line says: %s" % deck.line_shown())
	var wood: int = ResourceManager.get_resource(0, "wood")
	var old_targets: Array = plan["crew"].map(func(worker: Villager) -> Variant: return worker.gather_target)
	tap(&"build:camp")
	await frames(2)
	expect(_camps().size() == 2, "no second Camp: %s" % deck.line_shown())
	expect(plan["crew"].all(func(worker: Villager) -> bool: return worker.gather_target == plan["source"] or worker._saved_gather_target == plan["source"]), "the crew did not move")
	await wait(0.45)
	tap(&"undo:last")
	await frames(2)
	expect(_camps().size() == 1 and ResourceManager.get_resource(0, "wood") >= wood, "Undo left the Camp or kept the wood")
	expect(plan["crew"].map(func(worker: Villager) -> Variant: return worker.gather_target) == old_targets, "Undo left the crew at the new trees")


## A scout shows the ground around `tile` for good.
func _see(tile: Vector2i) -> UnitBase:
	var scout: UnitBase = spawn_at(UnitData.UnitType.SCOUT, 0, free_tile(tile))
	await step(1.0)
	return scout


func _to_trees_out_of_sight() -> void:
	# A scout sees more trees and is gone: they are remembered but not seen.
	var from: Vector2i = _orders.sites.crews_at_work()[0]["spot"]
	for spot: Vector2i in map.resource_nodes.keys():
		if map.resource_nodes[spot].resource_type == "wood" and Vector2(spot - from).length() > 22.0 and Vector2(spot - from).length() < 30.0:
			await _see(spot)
			break
	for unit: Variant in main._player_units[0].duplicate():
		if is_instance_valid(unit) and unit is UnitBase and not unit is Villager:
			kill(unit)
	await step(3.0)
	# Those whose tree fell meanwhile come back to the others.
	var tree: Variant = map.get_nearest_resource_node("wood", map.tile_to_world(from), 0)
	for worker: Villager in own_villagers():
		if worker.get_economy_task() == "wood" and is_instance_valid(tree):
			tree.remaining = 22
			worker.command_gather(tree)
	var here: Vector2i = _orders.sites.crews_at_work()[0]["spot"]
	_thin_out()
	var plan: Dictionary = _plan()
	expect(plan.get("kind") == "walk", "no walk planned from %s: %s" % [here, plan.get("kind")])
	if plan.get("kind") != "walk":
		return
	var wood: int = ResourceManager.get_resource(0, "wood")
	var price: int = int(BuildingData.get_building_cost(B.RESOURCE_CAMP, 0)["wood"])
	tap(&"build:camp")
	expect(not _orders._walk.is_empty() and ResourceManager.get_resource(0, "wood") == wood - price, "the crew did not set out: %s" % deck.line_shown())
	expect(plan["crew"].all(func(worker: Villager) -> bool: return worker.get_economy_task() == "wood"), "the crew does not go for wood")
	await wait(0.45)
	tap(&"undo:last")
	expect(_orders._walk.is_empty() and ResourceManager.get_resource(0, "wood") >= wood, "Undo kept the wood")
	await step(0.5)


## The crew has just set out: the next tap on the map is where the Camp goes
## instead, on open ground and beside a source. It is paid once, and one Undo
## takes it all back.
func _turned_on_the_way() -> void:
	for at_source: bool in [false, true]:
		_thin_out()
		if deck.bar_name != &"build":
			deck.open_bar(&"build")
			await wait(0.4)
		if _plan().get("kind") != "walk":
			expect(false, "no walk to turn: %s" % _orders._plan)
			return
		Engine.time_scale = 0.0001
		var bank: Dictionary = ResourceManager.get_all_resources(0).duplicate()
		var camps: int = _camps().size()
		# Whoever still reads the hint hears where the Camp goes all the same.
		GameManager.move_hints_left = 2
		tap(&"build:camp")
		var crew: Array = _orders._walk["crew"].duplicate()
		var found: Array = map.resource_nodes.values().filter(func(node: Variant) -> bool:
			return is_instance_valid(node) and node.resource_type != "wood" and node.remaining > 0 and map.is_tile_visible_to_player(node.tile_position) \
				and _orders.fresh._gap_to(node.tile_position) > FreshSite.SERVED_TILES and not _orders.sites.has_drop_off(node.tile_position, node.resource_type, FreshSite.SERVED_TILES))
		expect(not found.is_empty(), "no source in sight for the Camp")
		if found.is_empty():
			return
		var source: ResourceNode = found[0]
		await look_at_place(source.global_position if at_source else tc.global_position)
		await wait(0.8)
		var point: Vector2 = screen_of(source.global_position) if at_source else open_ground()
		tap_at(point)
		await frames(2)
		expect(_orders._walk.is_empty() and _camps().size() == camps + 1, "the crew walks on: %s" % line())
		expect(line() == ("Camp moves to the %s." % FreshSite.SOURCE_WORDS[source.resource_type] if at_source else "Camp moves there."), "the line says: %s" % line())
		var camp: BuildingBase = _camps().back()
		# Beside a source an idle one may build it while the crew works there.
		expect((own_villagers() if at_source else crew).any(func(worker: Villager) -> bool: return worker.build_target == camp), "nobody builds it")
		expect(ResourceManager.get_resource(0, "wood") == int(bank["wood"]) - int(BuildingData.get_building_cost(B.RESOURCE_CAMP, 0)["wood"]), "paid %d wood" % (int(bank["wood"]) - ResourceManager.get_resource(0, "wood")))
		if at_source:
			expect(crew.all(func(worker: Villager) -> bool: return worker.build_target == camp or worker.gather_target == source), "the crew does not go to the %s" % source.resource_type)
		await wait(0.45)
		tap(&"undo:last")
		await frames(2)
		expect(_camps().size() == camps and _orders._walk.is_empty() and ResourceManager.get_all_resources(0) == bank, "Undo leaves %s of %s" % [ResourceManager.get_all_resources(0), bank])
		expect(crew.all(func(worker: Villager) -> bool: return worker.get_economy_task() == "wood"), "the crew does not go back to its trees")
		Engine.time_scale = speed
		await wait(0.8)


## Only one walks there: neither a job on the map nor a House takes him away.
func _keeps_the_last_walker() -> void:
	_thin_out()
	var plan: Dictionary = _plan()
	expect(plan.get("kind") == "walk", "no walk: %s" % plan.get("kind"))
	if plan.get("kind") != "walk":
		return
	tap(&"build:camp")
	var one: Villager = _orders._walk["crew"][0]
	_orders._walk["crew"] = [one]
	var facts: Array = _orders._moves()._describe([one] as Array[Villager], one.global_position)
	expect(facts[0]["job"] == "build", "a tap on another source takes him: %s" % facts[0]["job"])
	expect(not _orders._free_villagers().any(func(group: Array) -> bool: return one in group), "a House takes him")
	await wait(0.45)
	tap(&"undo:last")
	await step(0.5)


## Every tree in sight is nearly gone.
func _thin_out() -> void:
	for spot: Vector2i in map.resource_nodes.keys():
		var source: ResourceNode = map.resource_nodes[spot] as ResourceNode
		if source != null and source.resource_type == "wood" and map.is_tile_visible_to_player(spot):
			source.remaining = mini(source.remaining, 3)
	for worker: Villager in own_villagers():
		if worker.gather_target is ResourceNode:
			worker.gather_target.remaining = 22
			for record: Dictionary in map.fog_memory.resources.values():
				if Vector2(record.tile - worker.gather_target.tile_position).length() < 9.0:
					record.remaining = 3
	TouchEconomy.of(main).finder.forget()


func _over_a_save() -> void:
	_thin_out()
	var plan: Dictionary = _plan()
	if plan.get("kind") != "walk":
		expect(false, "no walk to save: %s" % plan.get("kind"))
		return
	tap(&"build:camp")
	await step(0.5)
	var crew: int = _orders._walk["crew"].size()
	var wood: int = ResourceManager.get_resource(0, "wood")
	var camps: int = _camps().size()
	var data: Dictionary = bytes_to_var(var_to_bytes(CODEC.new().capture(main)))
	expect(CODEC.validate(data) == "", "the save does not validate: %s" % CODEC.validate(data))
	main.free()
	await get_tree().process_frame
	SoloSave._pending_restore = data
	expect(await boot(), "the match did not come back")
	# boot() fills the bank; the price was paid before the save.
	ResourceManager._player_resources[0]["wood"] = wood
	await _setup()
	expect(not _orders._walk.is_empty() and (_orders._walk["crew"] as Array).size() == crew, "the waiting Camp was lost: %s" % _orders._walk)
	expect(deck.undo.size() == 1, "it cannot be undone any more")
	# What the player does meanwhile stays on Undo and in the line.
	deck.undo.push("House", 200.0, func() -> void: pass)
	map.selection_mgr.select_single(spawn(UnitData.UnitType.INFANTRY, 0, Vector2i(5, 3)))
	deck.say("12 march there.", 200.0)
	var built: bool = await step_until(func() -> bool: return _camps().size() == camps + 1, 100.0)
	expect(built and _orders._walk.is_empty(), "the crew arrived and built nothing: %s" % deck.line_shown())
	expect(deck.undo.newest_label() == "House" and deck.undo.size() == 2, "the Camp takes the place of House on Undo: %s of %d" % [deck.undo.newest_label(), deck.undo.size()])
	expect(deck.line_shown() == "12 march there.", "the crew speaks over an order: %s" % deck.line_shown())
	map.selection_mgr.deselect_all()
	if built:
		var finished: bool = await step_until(func() -> bool: return _camps().back().state == BuildingBase.State.ACTIVE, 60.0)
		expect(finished, "nobody finished the Camp")


## What the card shows stays under the finger, is what the line asked for, and
## leads nobody to where an enemy was a moment ago.
func _keeps_its_word() -> void:
	map.fog_of_war.reveal_all()
	map.selection_mgr.deselect_all()
	await step(1.0)
	TouchEconomy.of(main).finder.forget()
	deck.open_bar(&"build")
	await _cut_at(tc_tile() + Vector2i(2, -18), 4)
	var shown: Dictionary = _plan().duplicate()
	expect(card(&"build:camp").caption == BuildBar.camp_name(shown.get("resource", "")), "the card shows '%s' for %s" % [card(&"build:camp").caption, shown.get("resource", "")])
	for kind: String in ["food", "gold"]:
		ResourceManager._player_resources[0][kind] = 0
	await wait(1.4)
	expect(_orders._plan.get("tile") == shown.get("tile") and _orders._plan.get("resource") == shown.get("resource"), "the Camp changes under the finger: %s, then %s" % [shown, _orders._plan])
	# The line asks for a Camp for gold, so that is what Build offers.
	var town: TownOrders = main.deck_orders.handlers[&"town"]
	deck.close_bar()
	town._ending["gold"] = "Gold is nearly gone. Tap Build, then Camp."
	town._warn("gold", "Gold is gone. Tap Build, then Camp.")
	deck.open_bar(&"build")
	main.deck_orders.refresh()
	var gold: Dictionary = _orders._plan.duplicate()
	expect(gold.get("resource") == "gold" and gold["kind"] != "drag", "asked for gold it offers %s" % gold)
	# As long as it is missing, also a minute later, and at once in a row that is open.
	deck.close_bar()
	town._camp_asked_at -= TownOrders.CAMP_ASKED_MSEC * 2
	var hints: EconomyHints = EconomyHints.of(main)
	hints.set_process(false)
	hints.lines["gold"] = "Gold is nearly gone. Tap Build, then Camp."
	town.tick()
	deck.open_bar(&"build")
	main.deck_orders.refresh()
	expect(card(&"build:camp").caption == "Gold camp", "a minute after the line asked for gold the card says %s" % card(&"build:camp").caption)
	town.forget_camp()
	_orders.sites.wish = ""
	# In the open row the card stays what it is; the next opening answers the line.
	deck.close_bar()
	hints.lines.erase("gold")
	town.forget_camp()
	deck.open_bar(&"build")
	main.deck_orders.refresh()
	var open_kind: String = card(&"build:camp").caption
	town._warn("gold", "Gold is gone. Tap Build, then Camp.")
	main.deck_orders.refresh()
	expect(card(&"build:camp").caption == open_kind, "asked while the row is open the card turns from %s to %s" % [open_kind, card(&"build:camp").caption])
	deck.close_bar()
	deck.open_bar(&"build")
	main.deck_orders.refresh()
	expect(card(&"build:camp").caption == "Gold camp", "opened after the line the card says %s" % card(&"build:camp").caption)
	expect(_orders.sites.has_camp_for("gold") and hints._remedy("gold", _orders.sites._finder(), []) == "Tap Build, then Camp.", "with safe gold the line says %s" % hints._remedy("gold", _orders.sites._finder(), []))
	if gold.get("kind") != "move":
		expect(false, "no gold in sight: %s" % gold.get("kind"))
		return
	var enemy: UnitBase = spawn_at(UnitData.UnitType.INFANTRY, 1, free_tile(gold["tile"]))
	_orders.sites.note_enemies([enemy] as Array[UnitBase])
	kill(enemy)
	main.deck_orders.refresh()
	await wait(1.2)
	main.deck_orders.refresh()
	expect(_orders._plan.get("resource") == "gold" and _orders._plan.get("tile") != gold["tile"], "it still sends them where an enemy was: %s" % _orders._plan)
	# Enemies at all of it: the player is told, and chooses the place.
	for place_of: Dictionary in _orders.sites._finder().known(0, "gold"):
		_orders.sites._enemies_at[Vector2i(place_of["tile"]) / BuildSites.RISK_GRID] = GameManager.game_time
	deck.say("", 0.0)
	await wait(1.2)
	main.deck_orders.refresh()
	expect(_orders._plan.get("kind") == "drag" and deck.line_shown() == "No safe gold near. Place the Camp yourself.", "without safe gold: %s, %s" % [_orders._plan, deck.line_shown()])
	expect(hints._remedy("gold", _orders.sites._finder(), []) == "The next gold is not safe.", "without safe gold the line asks for a Camp: %s" % hints._remedy("gold", _orders.sites._finder(), []))
	hints.lines["gold"] = ""
	hints.set_process(true)
	deck.close_bar()


## Two crews walk equally far: the Camp goes to what there is least of, and first
## to what an order waits for.
func _what_lacks_most() -> void:
	_orders.sites._enemies_at.clear()
	_orders._forget_wish()
	map.fog_of_war.reveal_all()
	var spots: Dictionary = {}
	for kind: String in ["wood", "gold"]:
		for node: Variant in map.resource_nodes.values():
			if is_instance_valid(node) and node.resource_type == kind and node.remaining > 50 and not _orders.sites.has_drop_off(node.tile_position, kind, 8) and _orders.sites.camp_place(node.tile_position) != BuildSites.NONE:
				if not spots.has(kind) or node.tile_position.distance_to(tc_tile()) < spots[kind].tile_position.distance_to(tc_tile()):
					spots[kind] = node
	expect(spots.size() == 2, "no far trees or gold: %s" % [spots])
	# Hardly more than a Camp costs would be no reason for one either.
	spots["gold"].remaining = 300
	# One or two far from the town would be no reason for a Camp.
	while own_villagers().size() < 6:
		spawn(UnitData.UnitType.VILLAGER, 0, Vector2i(3, 7)).work_finder = null
	var workers: Array[Villager] = own_villagers()
	for index: int in workers.size():
		var source: ResourceNode = spots["wood" if index % 2 == 0 else "gold"]
		workers[index].command_stop()
		workers[index].global_position = map.tile_to_world(free_tile(source.tile_position))
		workers[index].command_gather(source)
	await step(0.3)
	map.fog_of_war.reveal_all()
	TouchEconomy.of(main).finder.forget()
	deck.open_bar(&"build")
	for case: Array in [[{"food": 3000, "wood": 60, "gold": 3000}, "wood"], [{"food": 3000, "wood": 3000, "gold": 0}, "gold"]]:
		ResourceManager._player_resources[0] = case[0].duplicate()
		expect(_plan().get("resource") == case[1] and _orders._plan["kind"] == "beside", "with %s the Camp is for %s" % [case[0], _orders._plan.get("resource")])
	ResourceManager._player_resources[0] = {"food": 3000, "wood": 100, "gold": 1000}
	main.deck_orders.keep_tap(&"town:age", "Age II", {"gold": 1500})
	expect(_plan().get("resource") == "gold", "an order waits for gold and the Camp is for %s" % _orders._plan.get("resource"))
	deck.undo.pop()
	expect(_plan().get("resource") == "wood", "nothing waits and the Camp is for %s" % _orders._plan.get("resource"))
	deck.close_bar()


## Too little wood: the tap waits, and then it is the Camp the card named, also when another
## would be the better one by then.
func _waits_for_its_wood() -> void:
	for camp: BuildingBase in _camps():
		main._player_buildings[0].erase(camp)
		camp.queue_free()
	var tree: ResourceNode = await _cut_at(tc_tile() + Vector2i(2, -18), 4)
	if deck.bar_name != &"build":
		deck.open_bar(&"build")
		await wait(0.4)
	deck.undo.clear()
	var bank: int = ResourceManager.get_resource(0, "wood")
	ResourceManager.add_resource(0, "wood", -bank)
	var plan: Dictionary = _plan()
	expect(plan.get("kind") in ["beside", "move"] and plan["resource"] == "wood", "fixture: the card names no Wood camp: %s" % [plan.get("kind")])
	tap(&"build:camp")
	expect(_camps().is_empty() and card(&"build:camp").kept and line().begins_with("Wood camp: ") and line().ends_with(" more wood"), "a Camp without wood says '%s'" % line())
	for worker: Villager in own_villagers():
		worker.command_stop()
	_orders._plan_until = 0
	main.deck_orders.refresh()
	expect(_orders._plan.get("tile") != plan["tile"], "fixture: the card still means the same place")
	ResourceManager.add_resource(0, "wood", bank)
	await wait(0.6)
	expect(_camps().size() == 1 and map.world_to_tile(_camps()[0].global_position) == plan["tile"] and line().begins_with("Wood camp placed"), "%d Camps, not the one the card named beside %s: '%s'" % [_camps().size(), tree.tile_position, line()])
