extends "res://tools/deck_fixture.gd"
## One rule for a tap on a source with nobody picked: near home somebody goes,
## far from home nobody does and the Camp means that very source. And the boar:
## soldiers fell it, else four villagers.

const T := UnitData.UnitType
const B := BuildingData.BuildingType

var _build: BuildOrders
var _wild: WildlifeDirector
var _den: Vector2i


func _init() -> void:
	speed = 4.0


func run_cases() -> void:
	case_name = "tap_sources"
	GameManager.move_hints_left = 0
	_settle()
	map.camera.zoom = Vector2.ONE * 0.6
	remove(_soldiers())
	await _far_from_home()
	await _near_home()
	await _villagers_hunt()
	await _soldiers_hunt()
	await _soldiers_in_hand()
	await _over_a_save()
	await _she_digs_before_it()
	await _by_the_server()


func _settle() -> void:
	_build = main.deck_orders.handlers[&"build"]
	_wild = WildlifeDirector.of(map)


func _soldiers() -> Array:
	return main._player_units[0].filter(func(unit: UnitBase) -> bool: return main._is_live_owned_fighter(unit))


func _look(place_at: Vector2) -> void:
	await look_at_place(place_at)
	await wait(0.8)


func _far_from_home() -> void:
	var gold: ResourceNode = null
	for node: Variant in map.resource_nodes.values():
		if is_instance_valid(node) and node.resource_type == "gold" and node.remaining > 0 and FieldOrders.tiles_between(node.global_position, tc.global_position) > 18.0 \
				and _build.sites._finder().is_own_half(0, Vector2(node.tile_position)) and (gold == null or node.global_position.distance_to(tc.global_position) < gold.global_position.distance_to(tc.global_position)):
			gold = node
	var scout: UnitBase = spawn_at(T.SCOUT, 0, free_tile(gold.tile_position + Vector2i(5, 5)))
	var idler: Villager = spawn(T.VILLAGER, 0, Vector2i(3, 7))
	await step(1.0)
	await _look(gold.global_position)
	tap_at(screen_of(gold.global_position))
	await frames(2)
	expect(line() == "Too far from home. Build a Camp there first.", "far gold says: %s" % line())
	expect(not own_villagers().any(func(worker: Villager) -> bool: return worker.gather_target == gold), "somebody walks there all the same")
	deck.open_bar(&"build")
	await wait(0.4)
	main.deck_orders.refresh()
	expect(card(&"build:camp").wanted and card(&"build:camp").caption == "Gold camp", "the Camp does not mean the gold: %s" % _build._plan)
	tap(&"build:camp")
	await frames(2)
	var camp: BuildingBase = main._player_buildings[0].back()
	expect(camp.building_type == B.RESOURCE_CAMP and line().begins_with("Gold camp placed."), "no Camp: %s" % line())
	expect(BuildSites._gap(Rect2i(map.world_to_tile(camp.global_position), camp.footprint), Rect2i(gold.tile_position, Vector2i.ONE)) <= 6, "the Camp stands somewhere else")
	main.deck_orders.refresh()
	expect(not card(&"build:camp").wanted, "the wish is over and the card still asks")
	deck.close_bar()
	deck.undo.pop()
	deck.undo.clear()
	remove([scout, idler])


func _near_home() -> void:
	var tree: ResourceNode = null
	for node: Variant in map.resource_nodes.values():
		if is_instance_valid(node) and node.resource_type == "wood" and map.is_tile_visible_to_player(node.tile_position) \
				and (tree == null or node.global_position.distance_to(tc.global_position) < tree.global_position.distance_to(tc.global_position)):
			tree = node
	for worker: Villager in own_villagers():
		worker.command_gather(map.get_nearest_resource_node("food", worker.global_position, 0, worker))
	await _look(tree.global_position)
	tap_at(screen_of(tree.global_position))
	await frames(2)
	expect(own_villagers().filter(func(worker: Villager) -> bool: return worker.gather_target == tree).size() == 1, "nobody left his work for the trees: %s" % line())
	deck.undo.clear()


func _new_boar() -> WildlifeNode:
	for node: WildlifeNode in _wild.get_nodes():
		if node.kind == WildlifeData.BOAR:
			_wild._remove(node)
			node.free()
	for worker: Villager in own_villagers():
		worker.command_stop()
		worker.parked = true
		worker.global_position = tc.global_position + Vector2(-60, 160)
	_den = free_tile(tc_tile() + Vector2i(10, -3))
	var boar: WildlifeNode = _wild.spawn(900, WildlifeData.BOAR, map.tile_to_world(_den))
	_wild.think()
	return boar


func _villagers_hunt() -> void:
	var boar: WildlifeNode = _new_boar()
	while own_villagers().size() < 6:
		spawn(T.VILLAGER, 0, Vector2i(3, 7))
	await step(0.5)
	await _look(boar.global_position)
	var men: int = own_villagers().size()
	tap_at(screen_of(boar.global_position))
	await frames(2)
	expect(line() == "4 villagers hunt the boar." and own_villagers().filter(func(worker: Villager) -> bool: return worker.gather_target == boar).size() == 4, "a tap on the boar: %s" % line())
	expect(await step_until(func() -> bool: return not boar.is_fighting(), 60.0), "four do not fell it")
	expect(own_villagers().size() == men, "%d villagers were lost" % (men - own_villagers().size()))
	for worker: Villager in own_villagers():
		worker.command_stop()
		worker.parked = true
		# Whoever stands on it catches the tap.
		worker.global_position = tc.global_position + Vector2(-60, 160)
	await wait(0.8)
	tap_at(screen_of(boar.global_position))
	await frames(2)
	expect(own_villagers().any(func(worker: Villager) -> bool: return worker.gather_target == boar), "nobody carves it: %s" % line())
	deck.undo.clear()


func _soldiers_hunt() -> void:
	var boar: WildlifeNode = _new_boar()
	var men: Array = []
	for index: int in 5:
		men.append(spawn(T.INFANTRY, 0, Vector2i(6, 4), index))
	await step(1.0)
	await _look(boar.global_position)
	var alerts: Array[int] = [0]
	main.home_attacked.connect(func(_place: Vector2) -> void: alerts[0] += 1)
	main.rally_mode.set_mode(RallyMode.Mode.ARMY)
	tap_at(screen_of(boar.global_position))
	await frames(2)
	expect(line() == "3 Warriors hunt the boar." and undo_label() == "3 to boar", "a tap on the boar: '%s', Undo '%s'" % [line(), undo_label()])
	expect(_wild.hunt.after(boar, 0) == 3, "%d hunt it" % _wild.hunt.after(boar, 0))
	expect(map.selection_mgr.selected.is_empty(), "the tap picked them")
	expect(await step_until(func() -> bool: return not boar.is_fighting(), 40.0), "three soldiers do not fell it: %.0f HP" % boar.hp)
	var least: float = men.reduce(func(so_far: float, man: UnitBase) -> float: return minf(so_far, man.hp / man.max_hp), 1.0)
	print("[METRIC] three warriors fell the boar, the worst has %.0f%% left" % (least * 100.0))
	expect(men.all(func(man: UnitBase) -> bool: return is_instance_valid(man) and man.current_state != UnitBase.State.DEAD) and least > 0.4, "the boar costs a soldier")
	expect(boar.remaining == 400 and boar.last_striker_owner == 0 and alerts[0] == 0, "the carcass has %d food, %d alarms" % [boar.remaining, alerts[0]])
	expect(await step_until(func() -> bool: return men.all(func(man: UnitBase) -> bool: return man.current_state == UnitBase.State.IDLE), 20.0) and _wild.hunt.after(boar, 0) == 0, "they do not stop: %s" % [men.map(func(man: UnitBase) -> Array: return [man.current_state, man.attack_move, man.global_position, man.move_target, man.orders_given])])
	expect(main.rally_mode.mode == RallyMode.Mode.ARMY, "hunters who walk back count as an army that runs home")
	expect(_wild._boar_warned_at.is_empty(), "the boar one hunts is told as an attack")
	main.rally_mode.set_mode(RallyMode.Mode.TOWN)
	expect(men.all(func(man: UnitBase) -> bool: return man.global_position.distance_to(boar.global_position) > 100.0), "they stand on the carcass and catch the tap meant for it: %s" % [men.map(func(man: UnitBase) -> Array: return [roundi(man.global_position.distance_to(boar.global_position)), man.current_state, man.orders_given])])
	await _the_next_boar(men)
	remove(men)
	deck.undo.clear()
	# Two Archers from afar; another order ends it.
	boar = _new_boar()
	men = [spawn(T.ARCHER, 0, Vector2i(6, 4)), spawn(T.ARCHER, 0, Vector2i(6, 5))]
	await step(0.5)
	_wild.hunt.send(men, boar)
	men[0].command_move(tc.global_position + Vector2(0, 200))
	await step(0.5)
	expect(_wild.hunt.after(boar, 0) == 1, "who has another order still hunts")
	expect(await step_until(func() -> bool: return boar.hp < boar.max_hp, 20.0), "the Archer does not shoot")
	expect(men[1].global_position.distance_to(boar.global_position) > 60.0 or boar.mood == WildlifeNode.Mood.ENRAGED, "the boar does not mind")
	remove(men)


## Those who walk back from the first one take the second, and villagers go on working.
func _the_next_boar(men: Array) -> void:
	for man: UnitBase in men:
		man.hp = man.max_hp
	var first: WildlifeNode = _new_boar()
	_wild.hunt.send(men.slice(0, 3), first)
	var homes: Array = men.slice(0, 3).map(func(man: UnitBase) -> Vector2: return man.global_position)
	expect(await step_until(func() -> bool: return not first.is_fighting(), 40.0), "the first boar lives")
	expect(await step_until(func() -> bool: return men.slice(0, 3).all(func(man: UnitBase) -> bool: return _wild.hunt.is_walking_back(man)), 5.0), "the test needs them on their way back")
	remove(men.slice(3))
	men.resize(3)
	var next: WildlifeNode = _new_boar()
	_jobs_hunt(next)
	expect(_wild.hunt.after(next, 0) == 3 and line() == "3 Warriors hunt the boar.", "%d soldiers take the next boar: %s" % [_wild.hunt.after(next, 0), line()])
	expect(await step_until(func() -> bool: return not next.is_fighting(), 40.0), "the next boar lives")
	expect(await step_until(func() -> bool: return men.all(func(man: UnitBase) -> bool: return man.current_state == UnitBase.State.IDLE), 25.0), "they do not come home")
	for index: int in 3:
		expect(men[index].global_position.distance_to(homes[index]) < 80.0, "he ends %d away from where he stood" % men[index].global_position.distance_to(homes[index]))


func _jobs_hunt(boar: WildlifeNode) -> void:
	(main.deck_orders.handlers[&"jobs"] as MapJobs)._work_at(boar)


func _soldiers_in_hand() -> void:
	var boar: WildlifeNode = _new_boar()
	var men: Array = []
	for index: int in 3:
		men.append(spawn(T.INFANTRY, 0, Vector2i(6, 4), index))
	await step(1.0)
	await _look(boar.global_position)
	tap(&"army:all")
	await wait(0.4)
	expect(map.selection_mgr.selected.size() == 3, "Army picks %d" % map.selection_mgr.selected.size())
	await _look(boar.global_position)
	tap_at(screen_of(boar.global_position))
	await frames(2)
	expect(line() == "3 Warriors hunt the boar." and _wild.hunt.after(boar, 0) == 3, "with soldiers in hand: %s" % line())
	expect(map.selection_mgr.selected.is_empty(), "they stay in the hand")


## Gold with a villager before it is a job, whoever is picked: she is not meant.
func _she_digs_before_it() -> void:
	var gold: ResourceNode = map.get_nearest_resource_node("gold", tc.global_position, 0, own_villagers()[0])
	var digger: Villager = own_villagers()[0]
	digger.command_gather(gold)
	await step_until(func() -> bool: return digger._presentation_working, 30.0)
	digger.process_mode = Node.PROCESS_MODE_DISABLED
	await _look(gold.global_position)
	var others: Array[Node2D] = [spawn(T.INFANTRY, 0, Vector2i(-6, 4)), spawn(T.INFANTRY, 0, Vector2i(-6, 4), 1)]
	map.selection_mgr.select_many(others)
	await frames(2)
	var on_her: Vector2 = Vector2.INF
	for step: int in 20 * 20:
		var at: Vector2 = screen_of(digger.get_visual_position()) + Vector2(step % 20 * 2 - 20, step / 20 * 2 - 36)
		if map.selection_mgr._is_touch_on_unit_body(digger, world_of(at)) and _jobs()._source_at(world_of(at), map.selection_mgr) == gold:
			on_her = at
	expect(on_her.is_finite(), "fixture: she does not stand before the gold")
	var before: int = own_villagers().filter(func(worker: Villager) -> bool: return worker.get_economy_task() == "gold").size()
	tap_at(on_her)
	await frames(2)
	expect(own_villagers().filter(func(worker: Villager) -> bool: return worker.get_economy_task() == "gold").size() > before and map.selection_mgr.selected.size() == 2,
		"a tap on her with soldiers in the hand: %s, '%s'" % [map.selection_mgr.selected, line()])
	digger.process_mode = Node.PROCESS_MODE_INHERIT
	remove(others)


func _jobs() -> MapJobs:
	return main.deck_orders.handlers[&"jobs"]


## They are on their way, the match is saved, and they go on.
func _over_a_save() -> void:
	expect(_wild.hunt._hunters.size() == 3, "nobody hunts before the save")
	await save_and_reload()
	_settle()
	await step(0.5)
	expect(_wild.hunt._hunters.size() == 3, "%d hunt after the load" % _wild.hunt._hunters.size())
	var boar: WildlifeNode = _wild.by_id.get(900)
	expect(boar != null and await step_until(func() -> bool: return not boar.is_fighting(), 40.0), "after the load they do not fell it")
	remove(_soldiers())


func _by_the_server() -> void:
	var boar: WildlifeNode = _new_boar()
	var men: Array = [spawn(T.INFANTRY, 0, Vector2i(6, 4)), spawn(T.CAVALRY, 0, Vector2i(6, 5)), spawn(T.INFANTRY, 0, Vector2i(6, 6))]
	await step(0.5)
	expect(main.ext.run_command("hunt", 0, {"wid": 900, "ids": []}, men, null, Vector2.ZERO) == "", "the server refuses soldiers")
	expect(await step_until(func() -> bool: return not boar.is_fighting(), 40.0), "sent by the server they do not fell it")
