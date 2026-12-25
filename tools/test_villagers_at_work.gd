extends "res://tools/deck_fixture.gd"
## Villagers whom nobody minds go on working, and stay where a player wants them.

const B := BuildingData.BuildingType

var _economy: TouchEconomy
var _finder: WorkFinder
var _hints: EconomyHints


func run_cases() -> void:
	case_name = "villagers_at_work"
	await step(1.0)
	_setup()
	await _next_of_the_same_kind()
	await _nobody_the_player_put_there()
	await _another_job()
	await _used_up()
	await _out_of_food()
	await _never_into_danger()
	await _after_a_scare()
	await _called_out_of_hiding()
	_not_the_computers()
	_what_the_line_says()
	_where_a_camp_goes()
	await _who_builds()
	await _over_a_save()


func _setup() -> void:
	_economy = TouchEconomy.of(main)
	_finder = _economy.finder
	_hints = EconomyHints.of(main)
	map.fog_of_war.reveal_all()
	map.fog_of_war.set_process(false)
	# What a Scout saw on his way round.
	for node: ResourceNode in map.resource_nodes.values():
		if not node.resource_type.is_empty():
			map.fog_of_war.remember_explored(node.tile_position)
			map._ensure_fog_memory().remember_resource(node.tile_position, node.resource_type, node.remaining, node.get_instance_id())
	map.selection_mgr.deselect_all()
	_all_stay()


func _all_stay() -> void:
	for worker: Villager in own_villagers():
		worker.command_stop()


func _sources(kind: String) -> Array:
	return map.resource_nodes.values().filter(func(node: Variant) -> bool: return is_instance_valid(node) and node.resource_type == kind and node.remaining > 0)


func _nearest(kind: String, tile: Vector2i, besides: Array = []) -> ResourceNode:
	var best: ResourceNode = null
	for node: ResourceNode in _sources(kind):
		if node not in besides and (best == null or (node.tile_position - tile).length_squared() < (best.tile_position - tile).length_squared()):
			best = node
	return best


## A villager whose work has just ended.
func _jobless(kind: String, tile: Vector2i) -> Villager:
	var worker := spawn_at(UnitData.UnitType.VILLAGER, 0, free_tile(tile)) as Villager
	if not kind.is_empty():
		_economy._jobs[worker.get_instance_id()] = {"resource": kind, "position": worker.global_position}
	return worker


## Sets what the sources of a kind hold, also as the player remembers them, and
## returns what they held before.
func _stock(kind: String, amount: int) -> Dictionary:
	var before: Dictionary = {}
	for node: ResourceNode in map.resource_nodes.values():
		if node.resource_type == kind:
			before[node] = node.remaining
			_hold(node, amount)
	_finder.forget()
	return before


func _hold(node: Node2D, amount: int) -> void:
	node.remaining = amount
	if not node is WildlifeNode and map.fog_memory.resources.has(node.tile_position):
		map.fog_memory.resources[node.tile_position].remaining = amount


func _give_back(before: Dictionary) -> void:
	for node: Variant in before:
		if is_instance_valid(node):
			_hold(node, before[node])
	_finder.forget()


func _next_of_the_same_kind() -> void:
	var tree: ResourceNode = _nearest("wood", tc_tile())
	var worker := _jobless("", tree.tile_position)
	worker.command_gather(tree)
	await step(1.5)
	# All trees he could see from there are gone.
	var gone: Dictionary = {}
	for node: ResourceNode in _sources("wood"):
		if node.tile_position.distance_to(tree.tile_position) <= Villager.NEXT_PATCH_TILES:
			gone[node] = node.remaining
			_hold(node, 0)
	_finder.forget()
	var left: bool = _finder.has_next(0, "wood")
	var works: bool = await step_until(func() -> bool: return worker.has_active_gather_order() and is_instance_valid(worker.gather_target) and worker.gather_target != tree, 12.0)
	expect(works, "he stands about when his trees are gone")
	expect(not left or worker.carried_resource_type == "wood", "with trees left near home he goes for %s" % worker.carried_resource_type)
	expect(deck.undo.size() == 0, "Undo offers what the player never ordered")
	remove([worker])
	_give_back(gone)


func _nobody_the_player_put_there() -> void:
	var stopped := _jobless("wood", tc_tile() + Vector2i(-3, 4))
	stopped.command_stop()
	var sent := _jobless("wood", tc_tile() + Vector2i(-4, 4))
	sent.command_move(sent.global_position + Vector2(40, 0))
	var picked := _jobless("wood", tc_tile() + Vector2i(-5, 4))
	map.selection_mgr.select_single(picked)
	var free := _jobless("wood", tc_tile() + Vector2i(-6, 4))
	expect(await step_until(func() -> bool: return free.has_active_gather_order(), 8.0), "the one nobody holds finds no work")
	await step(3.0)
	for worker: Villager in [stopped, sent, picked]:
		expect(worker.current_state == UnitBase.State.IDLE, "one the player put there walks off: %d" % [stopped, sent, picked].find(worker))
	map.selection_mgr.deselect_all()
	expect(await step_until(func() -> bool: return picked.has_active_gather_order(), 8.0), "let go, he finds no work")
	# A new order ends the stay.
	stopped.command_gather(_nearest("wood", tc_tile()))
	expect(not stopped.parked, "he still counts as put there after a new order")
	remove([stopped, sent, picked, free])


func _another_job() -> void:
	var gold: Dictionary = _stock("gold", 0)
	var worker := _jobless("gold", tc_tile() + Vector2i(-3, 4))
	expect(await step_until(func() -> bool: return worker.has_active_gather_order(), 8.0), "without gold he stands about")
	expect(worker.carried_resource_type in ["food", "wood"], "he looks for %s" % worker.carried_resource_type)
	_give_back(gold)
	remove([worker])
	# Newborn, and nobody told him anything.
	var newborn := _jobless("", tc_tile() + Vector2i(-3, 4))
	expect(await step_until(func() -> bool: return newborn.has_active_gather_order(), 8.0), "a newborn without work stands about")
	remove([newborn])


## The mine is empty and there is no other: two go to what the town has least
## of, a third whom the player has just sent stays, and it is told once with a
## Camp for more. Raiders near the Town Center do not keep them at the mine.
func _used_up() -> void:
	ResourceManager._player_resources[0] = {"food": 900, "wood": 0, "gold": 100}
	var mine: ResourceNode = _nearest("gold", tc_tile())
	var men: Array[Villager] = [_jobless("", mine.tile_position), _jobless("", mine.tile_position)]
	for man: Villager in men:
		man.command_gather(mine)
	var raider := spawn_at(UnitData.UnitType.INFANTRY, 1, free_tile(tc_tile() + Vector2i(-9, -9))) as UnitBase
	raider.set_process(false)
	await step(8.0)
	var gold: Dictionary = _stock("gold", 0)
	expect(await step_until(func() -> bool: return men.all(func(man: Villager) -> bool: return man.get_economy_task() == "food"), 14.0), "they do %s, %s" % [men[0].get_economy_task(), men[1].get_economy_task()])
	remove([raider])
	expect(await step_until(func() -> bool: return "Gold is used up here / 2 gather food" in notices(), 30.0), "the notices: %s" % [notices()])
	(main.deck_orders.handlers[&"build"] as BuildOrders).offer_camp("gold")
	expect(deck.bar_name == &"build" and card(&"build:camp").wanted, "the notice does not lead to a Camp")
	deck.close_bar()
	# The player's own word counts for a while.
	var told := _jobless("gold", tc_tile() + Vector2i(-3, 4))
	main._supersede_worker_orders(0, [told])
	_economy._remember_jobs()
	await step(4.0)
	expect(told.current_state == UnitBase.State.IDLE, "one who was sent 4 s ago is taken away")
	expect(await step_until(func() -> bool: return told.has_active_gather_order(), 6.0), "and later he stands about")
	remove(men + ([told] as Array[Villager]))
	_give_back(gold)
	give(3000)


func _out_of_food() -> void:
	var berries: Dictionary = _stock("food", 0)
	var animals: Dictionary = {}
	for animal: WildlifeNode in map.get_wildlife_nodes():
		animals[animal] = animal.remaining
		animal.remaining = 0
	_finder.forget()
	ResourceManager._player_resources[0]["food"] = 100
	ResourceManager._player_resources[0]["wood"] = 0
	var worker := _jobless("food", tc_tile() + Vector2i(-3, 4))
	expect(await step_until(func() -> bool: return worker.has_active_gather_order(), 8.0), "without wood for a Farm he stands about")
	ResourceManager._player_resources[0]["wood"] = 400
	expect(await step_until(func() -> bool: return worker.has_active_build_order() and worker.build_target.building_type == B.FARM, 10.0), "with wood he does not come back to food: %s" % worker.get_work_status())
	var farm: BuildingBase = worker.build_target as BuildingBase
	if farm != null:
		expect(await step_until(func() -> bool: return worker.gather_target == farm, 60.0), "he does not work on his Farm")
		remove([worker])
		main._player_buildings[0].erase(farm)
		map.unregister_harvestable(farm)
		map.remove_building_obstacle(map.world_to_tile(farm.global_position), farm.footprint)
		farm.free()
	_give_back(berries)
	_give_back(animals)
	give(3000)


func _never_into_danger() -> void:
	var tree: ResourceNode = _nearest("wood", tc_tile())
	var raider := spawn_at(UnitData.UnitType.INFANTRY, 1, free_tile(tree.tile_position)) as UnitBase
	raider.set_process(false)
	_finder.forget()
	expect(not _finder.places(0, "wood").any(func(place: Dictionary) -> bool: return place["tile"].distance_to(Vector2(tree.tile_position)) <= WorkFinder.ENEMY_TILES - 2.0), "trees beside a raider are offered")
	var worker := _jobless("wood", tc_tile() + Vector2i(-3, 4))
	_economy.put_to_work(worker)
	expect(not is_instance_valid(worker.gather_target) or map.world_to_tile(worker.gather_target.global_position).distance_to(map.world_to_tile(raider.global_position)) > WorkFinder.ENEMY_TILES, "he walks to the raider")
	remove([raider, worker])
	_finder.forget()
	var starts: Array[Vector2i] = map.map_generator.spawn_positions
	for kind: String in WorkFinder.JOBS:
		for place: Dictionary in _finder.places(0, kind).filter(func(each: Dictionary) -> bool: return each["near"]):
			expect(place["tile"].distance_to(Vector2(starts[0])) < place["tile"].distance_to(Vector2(starts[1])), "%s past the middle of the map is offered" % kind)
	# A boar is no work to go to by oneself.
	for place: Dictionary in _finder.places(0, "food"):
		expect(not place["node"] is WildlifeNode or not place["node"].is_fighting() and place["node"].discovery_distance(1.0, 0) < INF, "a live boar is offered")


func _after_a_scare() -> void:
	var tree: ResourceNode = _nearest("wood", tc_tile())
	var worker := _jobless("", tree.tile_position)
	worker.command_gather(tree)
	await step(2.0)
	var raider := spawn_at(UnitData.UnitType.INFANTRY, 1, free_tile(map.world_to_tile(worker.global_position))) as UnitBase
	raider.set_process(false)
	worker.take_damage(1.0)
	expect(worker.is_auto_recovering(), "a blow does not make him run")
	await step(9.0)
	expect(worker.is_auto_recovering(), "he goes back while the raider is there: %s, tree %.0f tiles from home" % [worker.get_work_status(), tree.tile_position.distance_to(tc_tile())])
	kill(raider)
	main._battlefield_feedback.fronts.clear()
	expect(await step_until(func() -> bool: return worker.has_active_gather_order() and worker.gather_target == tree, 30.0), "after the raid he does not go back to his tree: %s" % worker.get_work_status())
	remove([worker])


## Back to work counts only who really found something.
func _called_out_of_hiding() -> void:
	main._battlefield_feedback.fronts.clear()
	var tree: ResourceNode = _nearest("wood", tc_tile())
	var worker := _jobless("", tc_tile() + Vector2i(-3, 4))
	worker.command_gather(tree)
	await step(1.5)
	worker.command_garrison(tc)
	expect(await step_until(func() -> bool: return worker.current_state == UnitBase.State.GARRISONED, 20.0), "he does not hide")
	var held: int = tree.remaining
	tree.remaining = 0
	_finder.forget()
	_economy._count_waiting()
	expect(_economy._waiting_count == 1, "%d wait inside" % _economy._waiting_count)
	expect(_economy.request_back_to_work() == 1 and worker.has_active_gather_order() and worker.gather_target != tree, "his tree is gone and he takes no other one")
	tree.remaining = held
	worker.command_garrison(tc)
	expect(await step_until(func() -> bool: return worker.current_state == UnitBase.State.GARRISONED, 20.0), "he does not hide again")
	var stocks: Array[Dictionary] = [_stock("wood", 0), _stock("gold", 0), _stock("food", 0)]
	var animals: Dictionary = {}
	for animal: WildlifeNode in map.get_wildlife_nodes():
		animals[animal] = animal.remaining
		animal.remaining = 0
	_finder.forget()
	ResourceManager._player_resources[0]["wood"] = 0
	var sent: int = _economy.request_back_to_work()
	_economy._count_waiting()
	expect(sent == 0 and _economy._waiting_count == 0, "nobody can work: %d sent, %d still offered" % [sent, _economy._waiting_count])
	for stock: Dictionary in stocks + [animals]:
		_give_back(stock)
	give(2000)
	remove([worker])


func _not_the_computers() -> void:
	_economy._remember_jobs()
	for unit: Variant in main._player_units[1]:
		if unit is Villager:
			expect(unit.work_finder == null, "the computer's villagers look for work by the player's rules")
	expect(own_villagers().all(func(worker: Villager) -> bool: return worker.work_finder != null), "one of mine has nobody to ask")


func _what_the_line_says() -> void:
	_finder._chased[0].clear()
	_all_stay()
	var tree: ResourceNode = _nearest("wood", tc_tile())
	var crew: Array[Villager] = own_villagers()
	for worker: Villager in crew:
		worker.command_gather(tree)
	_finder.forget()
	expect(_hints.assess("wood") == "", "a warning with trees all around: %s" % _hints.assess("wood"))
	# Only the tree they cut is left near home, and little in it.
	var held: Dictionary = {}
	for node: ResourceNode in _sources("wood"):
		if node.tile_position.distance_to(tc_tile()) <= WorkFinder.HAUL_TILES + 4.0:
			held[node] = node.remaining
			_hold(node, 0)
	_hold(tree, 10)
	_finder.forget()
	# Where enemies were a moment ago the card offers no Camp, so the line asks for none.
	var sites: BuildSites = (main.deck_orders.handlers[&"build"] as BuildOrders).sites
	for place: Dictionary in _finder.places(0, "wood"):
		sites._enemies_at[Vector2i(place["tile"]) / BuildSites.RISK_GRID] = GameManager.game_time
	expect(_hints.assess("wood") == "Wood is nearly gone. The next wood is not safe.", "beside enemies it says: %s" % _hints.assess("wood"))
	sites._enemies_at.clear()
	expect(_hints.assess("wood") == "Wood is nearly gone. Tap Build, then Camp.", "it says: %s" % _hints.assess("wood"))
	# Too little everywhere for a Camp, and no enemy anywhere: nothing is unsafe.
	var poor: Dictionary = {}
	for node: ResourceNode in _sources("wood"):
		if node != tree and node not in held:
			poor[node] = node.remaining
			_hold(node, 1)
	_finder.forget()
	expect(_hints.assess("wood") == "Wood is nearly gone. Send a Scout to find more.", "without enemies it says: %s" % _hints.assess("wood"))
	_give_back(poor)
	_finder.forget()
	_hold(tree, 5000)
	_finder.forget()
	expect(_hints.assess("wood") == "", "a warning though it lasts for minutes")
	# They cut far from home, no Camp yet. A guest's screen does not know where
	# those work who are on their way.
	_hold(tree, 0)
	_finder.forget()
	NetworkSession.online = true
	for worker: Villager in crew:
		worker.command_stop()
		worker.set_meta("network_work", "wood")
		worker.global_position = tc.global_position
	expect(_hints.assess("wood") == "", "a guest whose cutters walk home hears: %s" % _hints.assess("wood"))
	NetworkSession.online = false
	_hold(tree, 10)
	_finder.forget()
	for worker: Villager in crew:
		worker.remove_meta("network_work")
		worker.command_gather(tree)
	_hints.refresh()
	# With plenty in store it is no news.
	for stock: Array in [[1000, ""], [50, "!"]]:
		ResourceManager.add_resource(0, "wood", stock[0] - ResourceManager.get_resource(0, "wood"))
		main.deck_orders.refresh()
		main.deck_orders.handlers[&"town"].tick()
		main.deck_orders.refresh()
		expect((card(&"town:wood").badge == "!") == (stock[1] == "!"), "%d wood in store, the mark on Wood is '%s'" % [stock[0], card(&"town:wood").badge])
	var plan: Dictionary = (main.deck_orders.handlers[&"build"] as BuildOrders).sites.camp_plan()
	expect(plan.get("resource") == "wood" and plan["kind"] in ["move", "walk"], "a tap on Camp does not serve those without trees: %s" % plan)
	_give_back(held)
	_hints.refresh()
	main.deck_orders.handlers[&"town"].tick()
	main.deck_orders.refresh()
	expect(card(&"town:wood").badge != "!", "the mark stays with trees all around")
	_all_stay()


func _where_a_camp_goes() -> void:
	var sites: BuildSites = (main.deck_orders.handlers[&"build"] as BuildOrders).sites
	# The raid of a moment ago is over.
	sites.threats.clear()
	_all_stay()
	# Three walk some way, one walks a longer way.
	var near: ResourceNode = null
	var far: ResourceNode = null
	for node: ResourceNode in _sources("wood"):
		var away: float = node.tile_position.distance_to(tc_tile())
		if away > 9.0 and away < 13.0 and near == null and sites.camp_place(node.tile_position) != BuildSites.NONE:
			near = node
	for node: ResourceNode in _sources("gold"):
		var away: float = node.tile_position.distance_to(tc_tile())
		if away > 14.0 and away < 24.0 and far == null and sites.camp_place(node.tile_position) != BuildSites.NONE:
			far = node
	if near != null and far != null:
		var crew: Array[Villager] = own_villagers()
		for index: int in 4:
			crew[index].command_gather(near if index < 3 else far)
		var plan: Dictionary = sites.camp_plan()
		# Gold near home may come first, his far away does not.
		expect(not plan.is_empty() and (plan["resource"] != "gold" or Vector2(plan["tile"] - far.tile_position).length() > 9.0), "one miner beats three cutters: %s" % plan)
	else:
		expect(false, "this map has no such pair: %s, %s" % [near, far])
	# Nobody works, and the player looks elsewhere.
	_all_stay()
	map.camera.position = map.tile_to_world(tc_tile() + Vector2i(30, 30))
	var plan: Dictionary = sites.camp_plan()
	expect(plan.get("kind") in ["move", "walk"], "with nobody at work no place is known: %s" % plan)


func _who_builds() -> void:
	give(2000)
	_all_stay()
	var orders: BuildOrders = main.deck_orders.handlers[&"build"]
	var spot: Vector2i = orders.sites.near_home(B.HOUSE)
	var beside: Villager = _jobless("", spot + Vector2i(-1, 2))
	beside.command_gather(_nearest("wood", spot))
	var far: Vector2i = free_tile(tc_tile() + Vector2i(-14, 14))
	for worker: Villager in own_villagers():
		if worker != beside:
			worker.global_position = map.tile_to_world(far)
	var chosen: Array[Villager] = orders._choose_builders(B.HOUSE, spot)
	expect(chosen == [beside], "an idle one far away is called although somebody works beside the place")
	remove([beside])
	await frames(2)


func _over_a_save() -> void:
	_all_stay()
	own_villagers()[0].command_gather(_nearest("wood", tc_tile()))
	var parked: int = own_villagers().filter(func(worker: Villager) -> bool: return worker.parked).size()
	await save_and_reload()
	_economy = TouchEconomy.of(main)
	expect(own_villagers().filter(func(worker: Villager) -> bool: return worker.parked).size() == parked, "a save forgets who shall stay")
	await step(6.0)
	expect(own_villagers().filter(func(worker: Villager) -> bool: return worker.current_state == UnitBase.State.IDLE).size() == parked, "after a load they walk off")
