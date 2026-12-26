extends "res://tools/deck_fixture.gd"
## What four players stumbled over at the Camp: whom it sends where, what its card
## says, what the next tap on the map means, and who is still in the hand.

const B := BuildingData.BuildingType
const T := UnitData.UnitType

var _orders: BuildOrders


func run_cases() -> void:
	case_name = "camp_and_jobs"
	await step(2.0)
	_orders = main.deck_orders.handlers[&"build"]
	GameManager.players[0]["max_population"] = 300
	# Nobody brings or finds anything while the cases stage their stocks.
	TouchEconomy.of(main).set_process(false)
	for worker: Villager in own_villagers():
		worker.work_finder = null
	await _never_out_of_sight()
	await _nothing_fits()
	await _a_patch_far_out_is_empty()
	await _the_card_says_it()
	await _row_open_and_closed()
	await _the_hand_is_empty()
	await _a_fight_keeps_them()
	await _number_and_refusal_agree()


func _camps() -> Array:
	return main._player_buildings[0].filter(func(one: BuildingBase) -> bool: return one.building_type == B.RESOURCE_CAMP and not one.is_queued_for_deletion())


func _sources(kind: String) -> Array:
	return map.resource_nodes.values().filter(func(node: Variant) -> bool: return is_instance_valid(node) and node.resource_type == kind and node.remaining > 0)


func _nearest_source(kind: String, to: Vector2) -> ResourceNode:
	var all: Array = _sources(kind)
	all.sort_custom(func(a: ResourceNode, b: ResourceNode) -> bool: return a.global_position.distance_squared_to(to) < b.global_position.distance_squared_to(to))
	return all[0]


func _stop_all() -> void:
	for worker: Villager in own_villagers():
		worker.command_stop()


func _open() -> void:
	if deck.bar_name != &"build":
		deck.open_bar(&"build")
	await wait(0.4)
	TouchEconomy.of(main).finder.forget()
	_orders._plan_until = 0
	deck.say("", 0.0)
	main.deck_orders.refresh()


func _clear() -> void:
	while deck.undo.size() > 0:
		deck.undo.pop()
	deck.undo.clear()
	_orders._forget_wish()
	_orders._just_now = {}
	_orders.fresh.forget()
	deck.say("", 0.0)
	await frames(2)


## A free source of this kind away from every drop-off, seen by a Scout.
func _free_gold() -> ResourceNode:
	var gold: Array = _sources("gold").filter(func(node: ResourceNode) -> bool:
		return not _orders.sites.has_drop_off(node.tile_position, "gold", 9) and _orders.sites._finder().is_own_half(0, Vector2(node.tile_position)))
	gold.sort_custom(func(a: ResourceNode, b: ResourceNode) -> bool: return a.global_position.distance_to(tc.global_position) < b.global_position.distance_to(tc.global_position))
	return gold[0]


## Wood is the lowest, and far trees are only remembered. Nobody goes there.
func _never_out_of_sight() -> void:
	var far: Array = _sources("wood").filter(func(node: ResourceNode) -> bool:
		return Vector2(node.tile_position - tc_tile()).length() > 24.0 and _orders.sites._finder().is_own_half(0, Vector2(node.tile_position)))
	far.sort_custom(func(a: ResourceNode, b: ResourceNode) -> bool: return a.global_position.distance_to(tc.global_position) < b.global_position.distance_to(tc.global_position))
	var scout: UnitBase = spawn_at(T.SCOUT, 0, free_tile(far[0].tile_position))
	await step(1.0)
	kill(scout)
	await step(3.0)
	_stop_all()
	ResourceManager._player_resources[0] = {"food": 3000, "wood": 100, "gold": 3000}
	await _open()
	var finder: WorkFinder = TouchEconomy.of(main).finder
	expect(finder.known(0, "wood").any(func(place: Dictionary) -> bool: return place["node"] == null and int(place["seen"]) > 0), "the test needs trees that are only remembered")
	var plan: Dictionary = _orders._plan
	expect(plan.get("kind", "") in ["", "move", "beside"], "a tap would send somebody out of sight: %s" % plan)
	if plan.get("kind", "") == "move":
		expect(map.is_tile_visible_to_player(plan["source"].tile_position) and Vector2(plan["tile"] - tc_tile()).length() <= WorkFinder.HAUL_TILES + 6.0, "it goes to %s" % plan["tile"])
	tap(&"build:camp")
	expect(_orders._walk.is_empty(), "a villager walks into the wild: %s" % line())
	if deck.panel(&"build").alone != &"":
		tap(&"build:camp")
	await _clear()


## Five cut the last tree of a far patch and the trees at home are not enough for
## all of them: still nobody goes to those one only remembers, and no Camp is paid
## beside the last tree.
func _a_patch_far_out_is_empty() -> void:
	var finder: WorkFinder = TouchEconomy.of(main).finder
	var left: Dictionary = {}
	for node: ResourceNode in _sources("wood"):
		left[node] = node.remaining
	var far: Array = left.keys().filter(func(node: ResourceNode) -> bool: return Vector2(node.tile_position - tc_tile()).length() > 16.0 and finder.is_own_half(0, Vector2(node.tile_position)))
	far.sort_custom(func(a: ResourceNode, b: ResourceNode) -> bool: return a.global_position.distance_to(tc.global_position) < b.global_position.distance_to(tc.global_position))
	var last: ResourceNode = far[0]
	var other: Array = far.filter(func(node: ResourceNode) -> bool: return Vector2(node.tile_position - last.tile_position).length() > 14.0)
	var scout: UnitBase = spawn_at(T.SCOUT, 0, free_tile(other[0].tile_position))
	await step(1.0)
	kill(scout)
	await step(3.0)
	var here: UnitBase = spawn_at(T.SCOUT, 0, free_tile(last.tile_position))
	await step(1.0)
	var home: Array = left.keys().filter(func(node: ResourceNode) -> bool: return Vector2(node.tile_position - tc_tile()).length() <= 16.0)
	for node: ResourceNode in home:
		node.remaining = 240 / home.size()
	for node: ResourceNode in far:
		if Vector2(node.tile_position - last.tile_position).length() <= 10.0:
			node.remaining = 0
	last.remaining = 20
	_stop_all()
	for worker: Villager in own_villagers().slice(0, 5):
		worker.command_gather(last)
	finder.forget()
	expect(finder.known(0, "wood").any(func(place: Dictionary) -> bool: return place["node"] == null), "the test needs trees that are only remembered")
	expect(not _orders.sites._runs_out("wood"), "the test needs trees at home")
	var plan: Dictionary = _orders.sites.camp_plan()
	expect(plan.get("kind", "") != "walk", "with trees at home the crew walks out of sight")
	expect(plan.is_empty() or Vector2(plan["tile"] - last.tile_position).length() > 8.0, "a Camp beside the last tree: %s" % plan)
	for node: ResourceNode in left:
		node.remaining = left[node]
	remove([here])
	_stop_all()
	finder.forget()


## No source in sight wants a Camp: the plain card, and he chooses the place.
func _nothing_fits() -> void:
	await _open()
	var finder: WorkFinder = TouchEconomy.of(main).finder
	for kind: String in WorkFinder.JOBS:
		var places: Array = finder.known(0, kind)
		for index: int in range(places.size() - 1, -1, -1):
			if places[index]["node"] != null:
				places.remove_at(index)
	_orders._plan_until = 0
	_orders._offered.clear()
	main.deck_orders.refresh()
	expect(_orders._plan.is_empty(), "it still offers %s" % _orders._plan)
	expect(card(&"build:camp").caption == "Camp" and card(&"build:camp").icon == BuildBar.icon_of(B.RESOURCE_CAMP), "the card says %s" % card(&"build:camp").caption)
	var wood: int = ResourceManager.get_resource(0, "wood")
	tap(&"build:camp")
	main.deck_orders.refresh()
	expect(card(&"build:camp").look == DeckCard.Look.LIT and line().ends_with(" Tap a place."), "the tap says: %s" % line())
	expect(ResourceManager.get_resource(0, "wood") == wood and _orders._walk.is_empty(), "it was paid already")
	tap(&"build:camp")
	await _clear()


func _the_card_says_it() -> void:
	give(5000)
	var gold: ResourceNode = _free_gold()
	spawn_at(T.SCOUT, 0, free_tile(gold.tile_position + Vector2i(5, 5)))
	await step(1.0)
	await look_at_place(gold.global_position)
	for hints: int in [2, 0]:
		GameManager.move_hints_left = hints
		_orders.ask_camp_at(gold)
		await _open()
		expect(card(&"build:camp").caption == "Gold camp" and card(&"build:camp").leads_to == CommandIcons.get_icon("gold"), "the card says %s" % card(&"build:camp").caption)
		tap(&"build:camp")
		await frames(2)
		expect(line() == ("Gold camp placed. Tap the map to move it." if hints > 0 else "Gold camp placed."), "the line says: %s" % line())
		await _clear()
	# One he cannot see says where it is.
	await look_at_place(map.tile_to_world(tc_tile()))
	if not main.deck_orders.is_in_view(gold.global_position):
		_orders.ask_camp_at(gold)
		await _open()
		tap(&"build:camp")
		await frames(2)
		expect(line() == "Gold camp placed at the gold.", "out of view the line says: %s" % line())
		await _clear()
	else:
		expect(false, "the gold is in view from home")


## A fresh Camp at the gold, then a tap on trees the Town Center serves.
func _row_open_and_closed() -> void:
	GameManager.move_hints_left = 0
	var gold: ResourceNode = _free_gold()
	for row_open: bool in [true, false]:
		_orders.ask_camp_at(gold)
		await _open()
		tap(&"build:camp")
		await frames(2)
		var first: BuildingBase = _camps().back()
		var served: ResourceNode = _tree_to_tap()
		if served == null:
			return
		await look_at_place(served.global_position)
		if not row_open:
			deck.close_bar(true)
		await wait(0.8)
		tap_at(screen_of(served.global_position))
		await frames(2)
		var now: BuildingBase = _camps().back()
		if row_open:
			expect(now != first and line() == "Camp moves to the trees.", "with the row open the Camp stays: %s" % line())
			var gap: int = BuildSites._gap(Rect2i(map.world_to_tile(now.global_position), now.footprint), Rect2i(served.tile_position, Vector2i.ONE))
			expect(gap <= 3, "the Camp stands %d tiles from the trees" % gap)
			# A second tap there finds nothing nearer: it stays and says so.
			await wait(0.8)
			tap_at(screen_of(served.global_position))
			await frames(2)
			expect(_camps().back() == now and line() == "The Camp stands beside it already.", "the second tap: %s" % line())
		else:
			expect(now == first and own_villagers().any(func(worker: Villager) -> bool: return worker.gather_target == served), "with the row closed it is no job: %s" % line())
		await _clear()


## A tree the Town Center serves, with room for a Camp nearer to it, that is what
## a finger there means.
func _tree_to_tap() -> ResourceNode:
	var all: Array = _sources("wood").filter(func(node: ResourceNode) -> bool:
		if not map.is_tile_visible_to_player(node.tile_position) or not _orders.sites.has_drop_off(node.tile_position, "wood", FreshSite.SERVED_TILES):
			return false
		var spot: Vector2i = _orders.sites.camp_place(node.tile_position)
		var away: int = BuildSites._gap(Rect2i(tc_tile(), tc.footprint), Rect2i(node.tile_position, Vector2i.ONE))
		return spot != BuildSites.NONE and BuildSites._gap(Rect2i(spot, BuildSites.footprint_of(B.RESOURCE_CAMP)), Rect2i(node.tile_position, Vector2i.ONE)) < away \
			and map.selection_mgr._find_under(node.global_position, true, TapRules.Picked.NOTHING, null)["node"] == node)
	expect(not all.is_empty(), "no trees beside the Town Center")
	return null if all.is_empty() else all[0]


func _men(place_near: Vector2i, count: int) -> Array[Node2D]:
	var men: Array[Node2D] = []
	for index: int in count:
		men.append(spawn_at(T.INFANTRY, 0, free_tile(place_near + Vector2i(index, 0))))
	map.selection_mgr.select_many(men)
	return men


## Soldiers in hand, a House by itself: they are let go, and the tap moves it.
func _the_hand_is_empty() -> void:
	give(5000)
	GameManager.move_hints_left = 2
	await look_at_place(tc.global_position)
	var men: Array[Node2D] = _men(tc_tile() + Vector2i(6, 6), 4)
	await step(0.5)
	map.selection_mgr.select_many(men)
	await _open()
	tap(&"build:house")
	await frames(2)
	var site: BuildingBase = main._player_buildings[0].back()
	expect(map.selection_mgr.selected.is_empty(), "%d are still in the hand" % map.selection_mgr.selected.size())
	expect(line() == "House placed. Tap the map to move it.", "the line says: %s" % line())
	await wait(0.8)
	var places: Array = men.map(func(man: UnitBase) -> int: return man.orders_given)
	tap_at(open_ground())
	await frames(2)
	expect(line() == "House moves there." and main._player_buildings[0].back() != site, "the tap did not move the House: %s" % line())
	expect(men.map(func(man: UnitBase) -> int: return man.orders_given) == places, "the tap marched the soldiers")
	await _clear()
	# The card that waits for a place on the map.
	GameManager.players[0].age = 3
	map.selection_mgr.select_many(men)
	await _open()
	tap(&"build:watch_tower")
	await wait(0.8)
	tap_at(open_ground())
	await frames(2)
	expect(main._player_buildings[0].back().building_type == B.WATCH_TOWER and map.selection_mgr.selected.is_empty(), "after the Tower %d are in the hand: %s" % [map.selection_mgr.selected.size(), line()])
	await _clear()
	remove(men)


func _a_fight_keeps_them() -> void:
	GameManager.move_hints_left = 2
	await look_at_place(tc.global_position)
	var men: Array[Node2D] = _men(tc_tile() + Vector2i(7, 7), 3)
	var foe: UnitBase = spawn_at(T.INFANTRY, 1, free_tile(tc_tile() + Vector2i(8, 9)))
	foe.max_hp = 100000
	foe.hp = 100000
	for man: UnitBase in men:
		man.command_attack(foe)
	expect(await step_until(func() -> bool: return SelectionManager.is_in_fight(men), 10.0), "nobody fights")
	await look_at_place(foe.global_position)
	map.selection_mgr.select_many(men)
	await _open()
	expect(SelectionManager.is_in_fight(map.selection_mgr.selected) and map.selection_mgr.is_picked_in_view(), "the test needs a fight in view: %s" % [men.map(func(man: UnitBase) -> int: return man.current_state)])
	tap(&"build:house")
	await frames(2)
	expect(map.selection_mgr.selected.size() == 3, "a fight in view and the hand is empty")
	expect("Tap the map" not in line(), "it offers what the tap does not do: %s" % line())
	expect(GameManager.move_hints_left == 2, "a hint nobody saw counts")
	await _clear()
	map.selection_mgr.deselect_all()
	remove(men)
	remove([foe])
	await step(1.0)


## One on wood, one on gold, the others on food: nobody goes, and it says so. The
## moment a second one cuts wood the line is gone, and the same tap sends him.
func _number_and_refusal_agree() -> void:
	deck.close_bar()
	var jobs: MapJobs = main.deck_orders.handlers[&"jobs"]
	var workers: Array[Villager] = own_villagers()
	var berries: ResourceNode = _nearest_source("food", tc.global_position)
	var tree: ResourceNode = _nearest_source("wood", tc.global_position)
	for index: int in workers.size():
		workers[index].command_gather(tree if index == 0 else berries)
	var gold: Array = _sources("gold").filter(func(node: ResourceNode) -> bool: return map.is_tile_visible_to_player(node.tile_position))
	expect(gold.any(func(node: ResourceNode) -> bool: return workers[1].command_gather(node)), "nobody can go for gold")
	var meat: ResourceNode = null
	for node: ResourceNode in _sources("food"):
		if node != berries and jobs._count_at(node) == 0 and jobs.is_near_home(node.global_position):
			meat = node
	expect(meat != null, "no second place for food")
	if meat == null:
		return
	await frames(2)
	main.deck_orders.refresh()
	expect(snap()["workers"]["wood"] == 1 and snap()["workers"]["idle"] == 0, "the test needs one on wood: %s" % snap()["workers"])
	expect(not jobs._work_at(meat) and jobs._tell_why(meat) and line().begins_with("The last one on each job stays"), "one on each: %s" % line())
	workers[2].command_gather(tree)
	await wait(0.6)
	main.deck_orders.refresh()
	expect(snap()["workers"]["wood"] == 2 and not line().begins_with("The last one"), "the card says %d and the line: %s" % [snap()["workers"]["wood"], line()])
	expect(not jobs._tell_why(meat), "with two on wood it still refuses: %s" % line())
	expect(jobs._work_at(meat) and line() == "Food: 1 from Wood", "with two on wood nobody goes: %s" % line())
