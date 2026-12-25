extends "res://tools/deck_fixture.gd"
## With nobody picked a tap on a job sends the right people, at the zoom from
## which it is played: those with nothing to do, else one from the largest job.

const T := UnitData.UnitType
const B := BuildingData.BuildingType
const FAR := 0.42

var scout: UnitBase


func _init() -> void:
	speed = 4.0


func run_cases() -> void:
	case_name = "map_jobs"
	scout = main._player_units[0].filter(func(unit: UnitBase) -> bool: return unit.unit_type == T.SCOUT)[0]
	map.camera.zoom = Vector2.ONE * FAR
	await look_at_place(tc.global_position)
	await _test_hint()
	await _test_dark()
	await _test_sheep()
	await _test_trees()
	await _test_site_without_builder()
	await _test_farm()
	await _test_repair()
	await _test_after_a_raid()
	await _test_shrine()
	await _test_sacred_site()
	await _test_enemy_and_ground()
	await _test_picked_people_keep_their_orders()
	await _test_no_scout()


func _soldiers() -> Array:
	return main._player_units[0].filter(func(unit: UnitBase) -> bool: return main._is_live_owned_fighter(unit))


func _is_nobody_picked() -> bool:
	return map.selection_mgr.selected.is_empty()


## A point of the screen over ground nobody has seen, clear of the deck, or right `beside`
## a button.
func _dark_point(beside: bool = false) -> Vector2:
	var size: Vector2 = get_viewport().get_visible_rect().size
	for y: int in range(60 if beside else 90, int(size.y * (1.0 if beside else 0.8)), 5 if beside else 15):
		for x: int in range(0 if beside else int(size.x * 0.25), int(size.x * (1.0 if beside else 0.8)), 5 if beside else 15):
			var tile: Vector2i = map.world_to_tile(world_of(Vector2(x, y)))
			if tile == map.clamp_tile_to_map(tile) and not deck.owns_point(Vector2(x, y)) and map.is_tile_walkable(tile) and not map.fog_of_war.is_explored(tile) \
					and deck.is_beside_card(Vector2(x, y), MapJobs.SLIP) == beside:
				return Vector2(x, y)
	expect(false, "no dark ground on the screen")
	return Vector2.ZERO


func _test_hint() -> void:
	expect(not GameManager.scout_hint_done, "this case needs a player who never sent his Scout")
	expect(await step_until(func() -> bool: return line() == MapJobs.DARK_HINT, MapJobs.HINT_UNTIL), "nobody tells that the dark is a job: '%s'" % line())
	await step(MapJobs.HINT_SECONDS * speed + 4.0)
	expect(line() != MapJobs.DARK_HINT, "the hint stays")


func _test_dark() -> void:
	await look_at_place(tc.global_position + Vector2(500, 0))
	var point: Vector2 = _dark_point()
	var goal: Vector2i = map.world_to_tile(world_of(point))
	tap_at(point)
	expect(line() == "The Scout is on his way." and _is_nobody_picked(), "a tap in the dark: '%s', %d picked" % [line(), map.selection_mgr.selected.size()])
	expect(scout.current_state == UnitBase.State.MOVING and Vector2(map.world_to_tile(scout.move_target)).distance_to(goal) < 3.0, "he does not ride there")
	expect(main.deck_orders.handlers[&"jobs"].mark.visible, "no mark in the dark")
	expect(GameManager.scout_hint_done, "the hint would come again in the next match")
	var first: Vector2 = scout.move_target
	await step(0.5)
	await look_at_place(tc.global_position + Vector2(100, -700))
	tap_at(_dark_point())
	expect(scout.move_target.distance_to(first) > 100.0, "the second goal does not replace the first")
	await wait(0.4)
	tap(&"undo:last")
	await frames(2)
	expect(scout.move_target.distance_to(first) < 40.0, "Undo does not give him his first goal back")
	# A finger that slips off a button, or is too late for one, sends nobody.
	await wait(0.8)
	tap_at(_dark_point(true))
	expect(scout.move_target.distance_to(first) < 40.0 and line() == MapJobs.SLIP_WORDS, "a slip off a button sends the Scout: '%s'" % line())
	await wait(0.8)
	var spot: Vector2 = _dark_point()
	deck.deafen_spot(spot, 20.0)
	await wait(1.4)
	expect(not deck.owns_point(spot), "fixture: the place is still deaf")
	tap_at(spot)
	expect(scout.move_target.distance_to(first) < 40.0 and line() == ControlDeck.LEFT_WORDS, "a tap for a notice that has just gone sends the Scout: '%s'" % line())
	await wait(0.8)
	tap_at(spot)
	expect(scout.move_target.distance_to(first) > 100.0 and line() == "The Scout is on his way.", "the line says tap again, and he stays: '%s'" % line())
	# The same where a button is near: the line has asked for this tap.
	await wait(0.8)
	first = scout.move_target
	spot = _dark_point(true)
	deck.deafen_spot(spot, 12.0)
	await wait(1.4)
	tap_at(spot)
	expect(line() == ControlDeck.LEFT_WORDS, "fixture: it asks for no second tap: '%s'" % line())
	await wait(0.8)
	tap_at(spot)
	expect(line() == "The Scout is on his way.", "it asks for a second tap and refuses that: '%s'" % line())
	expect(not deck.is_beside_card(spot, MapJobs.SLIP), "the third tap there is a slip again at once")
	await wait(ControlDeck.AGAIN_MSEC / 1000.0)
	expect(deck.is_beside_card(spot, MapJobs.SLIP), "that place is never near a button again")
	# Behind the edge of the map it is as dark.
	map.selection_mgr.bare_tap.call({"under": TapRules.Under.GROUND, "node": null}, map.tile_to_world(Vector2i(40, -20)))
	expect(map.world_to_tile(scout.move_target).y < 4, "a tap behind the edge does not send him to the edge")
	scout.command_stop()
	await wait(0.6)
	expect(not main.deck_orders.handlers[&"jobs"].mark.visible, "the mark stays when he stands")


func _test_sheep() -> void:
	var sheep: WildlifeNode = WildlifeDirector.of(map).spawn(900, WildlifeData.SHEEP, map.tile_to_world(free_tile(tc_tile() + Vector2i(-7, -9))))
	scout.global_position = tc.global_position + Vector2(-150, 200)
	await look_at_place(sheep.global_position)
	await step(0.5)
	tap_at(screen_of(sheep.global_position))
	expect(scout.current_state == UnitBase.State.MOVING and scout.move_target.distance_to(sheep.global_position) < 100.0, "nobody fetches a stray sheep: '%s'" % line())
	expect(await step_until(func() -> bool: return sheep.pasture_owner == 0, 20.0), "it does not walk home")
	scout.command_stop()


func _nearest_tree() -> ResourceNode:
	var trees: Array = map.resource_nodes.values().filter(func(node: Variant) -> bool: return is_instance_valid(node) and node.resource_type == "wood" and map.is_resource_target_visible_to_player(node, 0))
	trees.sort_custom(func(a: Node2D, b: Node2D) -> bool: return a.global_position.distance_to(tc.global_position) < b.global_position.distance_to(tc.global_position))
	return trees[0]


func _test_trees() -> void:
	var tree: ResourceNode = _nearest_tree()
	var busy: Array[Villager] = own_villagers()
	for worker: Villager in busy:
		worker.command_gather(map.get_nearest_resource_node("food", worker.global_position, 0, worker))
	await look_at_place(tree.global_position)
	tap_at(screen_of(tree.global_position))
	expect(line() == "Wood: 1 from Food" and busy.filter(func(worker: Villager) -> bool: return worker.gather_target == tree).size() == 1, "with nobody idle a tap on a tree: '%s'" % line())
	await wait(0.8)
	tap(&"undo:last")
	await frames(2)
	expect(busy.all(func(worker: Villager) -> bool: return worker.get_economy_task() == "food"), "Undo leaves him at the tree")
	await wait(0.4)
	var idle: Array[UnitBase] = []
	for index: int in 8:
		idle.append(place(T.VILLAGER, 0, tc.global_position + Vector2(-120 + 30 * index, 260)))
	await frames(3)
	tap_at(screen_of(tree.global_position))
	var sent: Array = idle.filter(func(worker: Villager) -> bool: return worker.gather_target == tree)
	expect(sent.size() == WorkFinder.MOST_AT_ONE and line() == "%d idle villagers cut wood." % sent.size(), "%d go to the tree: '%s'" % [sent.size(), line()])
	expect(_is_nobody_picked() and busy.all(func(worker: Villager) -> bool: return worker.get_economy_task() == "food"), "somebody who worked was taken")
	tap_at(screen_of(tree.global_position) + Vector2(3, 2))
	expect(_is_nobody_picked() and line().ends_with("cut wood.") and undo_label() == "%d to Wood" % sent.size(), "a second quick tap means something else: '%s', Undo '%s'" % [line(), undo_label()])
	await wait(0.4)
	tap(&"undo:last")
	await frames(2)
	expect(idle.all(func(worker: Villager) -> bool: return worker.gather_target != tree or not worker.has_active_gather_order()), "Undo leaves them at the tree")
	remove(idle)


func _damage(building: BuildingBase, share: float) -> void:
	building.hp = int(building.max_hp * share)


func _workers_at(building: BuildingBase) -> int:
	return own_villagers().filter(func(worker: Villager) -> bool: return worker.has_active_build_order() and worker.build_target == building).size()


## Ground for a House with a way around it.
func _room(near: Vector2i) -> Vector2i:
	for tile: Vector2i in map.pathfinding.get_walkable_tiles_near(near, 8, 200):
		var free: bool = true
		for y: int in range(-1, 4):
			for x: int in range(-1, 4):
				free = free and map.is_tile_walkable(tile + Vector2i(x, y))
		if free:
			return tile
	expect(false, "no room for a House")
	return near


func _test_site_without_builder() -> void:
	var site: BuildingBase = main._spawn_building(B.HOUSE, 0, _room(tc_tile() + Vector2i(-3, 6)))
	site.state = BuildingBase.State.CONSTRUCTING
	site.build_progress = 0.1
	site.hp = 60
	await look_at_place(site.global_position)
	expect(FoundationRescue.needs_builder(site), "this case needs a site without a builder")
	tap_at(screen_of(Garrison.footprint_center(site)))
	await frames(2)
	expect(_workers_at(site) == 1, "%d villagers go to the site: '%s'" % [_workers_at(site), line()])
	expect(_is_nobody_picked() and line().begins_with("1 villager builds the House"), "the line says: '%s'" % line())
	await wait(0.8)
	tap_at(screen_of(Garrison.footprint_center(site)))
	await frames(2)
	expect(_workers_at(site) == 1, "a second tap sends one more")
	expect(deck.bar_name == &"building", "its bar with Cancel does not open")
	var builder: Villager = own_villagers().filter(func(worker: Villager) -> bool: return worker.build_target == site)[0]
	builder.global_position = site.global_position + Vector2(0, 400)
	main.deck_orders.refresh()
	expect(line().ends_with("% built. A villager is on the way."), "it does not say that somebody comes: '%s'" % line())
	builder.global_position = site.global_position + Vector2(0, 40)
	main.deck_orders.refresh()
	expect(line().ends_with("% built"), "he works on it, and it says: '%s'" % line())
	map.selection_mgr.deselect_all()
	site.complete_instantly()
	# A Town Center is wide: who builds at its far corner is there.
	var town: BuildingBase = main._spawn_building(B.TOWN_CENTER, 0, tc_tile() + Vector2i(-14, 2))
	town.state = BuildingBase.State.CONSTRUCTING
	town.build_progress = 0.1
	town.hp = 60
	builder.command_build(town)
	map.selection_mgr.select_single(town)
	for far: Array in [[Vector2(0, 400), true], [Vector2(0, 32), false]]:
		builder.global_position = 2.0 * Garrison.footprint_center(town) - town.global_position + far[0]
		main.deck_orders.refresh()
		expect(line().ends_with("A villager is on the way.") == far[1] and "% built" in line(), "at its far corner%s: '%s'" % [", still far" if far[1] else "", line()])
	map.selection_mgr.deselect_all()
	town.complete_instantly()
	town._destroy()
	await frames(3)


func _test_farm() -> void:
	var farm: BuildingBase = main._spawn_building(B.FARM, 0, _room(tc_tile() + Vector2i(6, 6)))
	farm.complete_instantly()
	await frames(3)
	var man: UnitBase = place(T.VILLAGER, 0, tc.global_position + Vector2(0, 280))
	await look_at_place(farm.global_position)
	tap_at(screen_of(Garrison.footprint_center(farm)))
	await frames(2)
	expect(man.gather_target == farm and "Farm" in line(), "an empty Farm gets nobody: '%s', %s, %s, %s" % [line(), man.gather_target, map.selection_mgr.selected, farm.get_assigned_worker()])
	map.selection_mgr.deselect_all()
	remove([man])


func _test_repair() -> void:
	for worker: Villager in own_villagers():
		worker.command_stop()
	_damage(tc, 0.5)
	await look_at_place(tc.global_position)
	await wait(0.8)
	tap_at(screen_of(Garrison.footprint_center(tc)))
	await wait(0.4)
	expect(card(&"building:repair").is_visible_in_tree(), "a damaged Town Center offers no repair")
	expect(_workers_at(tc) == 0, "looking at it sends somebody")
	tap(&"building:repair")
	await frames(2)
	expect(_workers_at(tc) == 2, "%d repair the Town Center: '%s'" % [_workers_at(tc), line()])
	tap(&"building:repair")
	expect(_workers_at(tc) == 2, "a second tap sends more")
	var before: int = tc.hp
	expect(await step_until(func() -> bool: return tc.hp > before + 20, 30.0), "nobody repairs")
	await wait(0.4)
	tap(&"undo:last")
	await frames(2)
	expect(_workers_at(tc) == 0, "Undo leaves them at the wall")
	# Not while somebody strikes it.
	var enemy: UnitBase = place(T.INFANTRY, 1, tc.global_position + Vector2(200, 100))
	enemy.process_mode = Node.PROCESS_MODE_DISABLED
	await wait(0.5)
	expect(not card(&"building:repair").is_visible_in_tree(), "repairs are offered beside an enemy")
	remove([enemy])
	map.selection_mgr.deselect_all()
	tc.hp = tc.max_hp
	await step(FieldOrders.RAID_SECONDS * 2.0)


func _test_after_a_raid() -> void:
	var houses: Array[BuildingBase] = []
	for offset: Vector2i in [Vector2i(-6, 2), Vector2i(-6, 6)]:
		houses.append(main._spawn_building(B.HOUSE, 0, _room(tc_tile() + offset)))
		houses.back().complete_instantly()
	await frames(3)
	for worker: Villager in own_villagers():
		worker.command_stop()
	_damage(houses[0], 0.8)
	_damage(houses[1], 0.5)
	main.home_attacked.emit(houses[0].global_position)
	await wait(0.5)
	expect(not notices().any(func(text: String) -> bool: return "damaged" in text), "repairs are offered while it is raided")
	expect(await step_until(func() -> bool: return notices().any(func(text: String) -> bool: return text.begins_with("2 buildings are damaged")), 30.0), "nobody offers a repair after the raid: %s" % [notices()])
	await wait(0.6)
	tap(&"news:first")
	await frames(2)
	expect(_workers_at(houses[0]) == 1 and _workers_at(houses[1]) == 1, "one tap sends %d and %d: '%s'" % [_workers_at(houses[0]), _workers_at(houses[1]), line()])
	await wait(0.9)
	expect(not notices().any(func(text: String) -> bool: return "damaged" in text), "they repair, and the notice still asks for it")
	await step(30.0)
	expect(not notices().any(func(text: String) -> bool: return "damaged" in text), "it is offered again for the same raid")


func _test_shrine() -> void:
	remove(_soldiers())
	var shrine: Node2D = map.shrines[0]
	map.fog_of_war.reveal_area(shrine.tile_position, 6) if map.fog_of_war.has_method("reveal_area") else null
	await look_at_place(shrine.global_position)
	expect(map.fog_of_war.is_explored(map.world_to_tile(shrine.global_position)), "this case needs a shrine one knows")
	shrine.fill = minf(shrine.fill, 0.5)
	tap_at(screen_of(shrine.global_position))
	expect(line() == "Send 3 soldiers to take it.", "a shrine without soldiers: '%s'" % line())
	# The sign above a full one is the shrine as well.
	var was: Array = [shrine.fill, shrine.owning_player, shrine.state]
	shrine.set_process(false)
	shrine.fill = 1.0
	await wait(0.8)
	deck.say("", 0.0)
	tap_at(main._battlefield_feedback._gift_place(shrine))
	expect(line() == "100 %s, nobody free." % ShrineBonus.prize_of(shrine, 0), "a tap on the sign: '%s'" % line())
	shrine.fill = 0.5
	shrine.owning_player = 0
	await wait(0.8)
	tap_at(screen_of(shrine.global_position))
	expect(line() == "100 %s here in %d s." % [ShrineBonus.prize_of(shrine, 0), ceili(ShrineBonus.seconds_until_full(shrine))], "his own half full shrine: '%s'" % line())
	shrine.fill = was[0]
	shrine.owning_player = was[1]
	shrine.state = was[2]
	shrine.set_process(true)
	await wait(0.8)
	var men: Array[UnitBase] = []
	for index: int in 5:
		men.append(place(T.INFANTRY, 0, tc.global_position + Vector2(-100 + 40 * index, 300)))
	main._dispatch_unit_movement([men[0]], tc_tile() + Vector2i(-8, 8), false, false, true)
	await wait(0.8)
	tap_at(screen_of(shrine.global_position))
	var sent: Array = men.filter(func(man: UnitBase) -> bool: return man.current_state == UnitBase.State.MOVING and man.move_target.distance_to(shrine.global_position) < 200.0)
	expect(sent.size() == 3 and men[0] not in sent and line() == "3 Warriors take the shrine.", "%d go to the shrine: '%s'" % [sent.size(), line()])
	expect(_is_nobody_picked(), "who was sent is picked")
	tap_at(screen_of(shrine.global_position))
	expect(men.filter(func(man: UnitBase) -> bool: return man.current_state == UnitBase.State.MOVING).size() <= 4, "a second tap sends the others too")
	await wait(0.4)
	tap(&"undo:last")
	await frames(2)
	expect(sent.all(func(man: UnitBase) -> bool: return man.move_target.distance_to(shrine.global_position) > 300.0), "Undo does not call them back")
	remove(men)


func _test_sacred_site() -> void:
	var site: Node2D = map.sacred_site
	var men: Array[UnitBase] = []
	for index: int in 4:
		men.append(place(T.INFANTRY, 0, tc.global_position + Vector2(-100 + 40 * index, 300)))
	var far: UnitBase = place(T.ARCHER, 0, map.tile_to_world(free_tile(tc_tile() + Vector2i(-10, 0))))
	await look_at_place(site.global_position)
	if site.victory_wake_remaining() > 0.0:
		tap_at(screen_of(site.global_position))
		expect("opens in" in line() and men.all(func(man: UnitBase) -> bool: return man.current_state == UnitBase.State.IDLE), "a closed site: '%s'" % line())
		GameManager.game_time += site.victory_wake_remaining() + 1.0
		await wait(0.8)
	tap_at(screen_of(site.global_position))
	expect(men.all(func(man: UnitBase) -> bool: return man.current_state == UnitBase.State.MOVING) and far.current_state == UnitBase.State.IDLE, "the open site does not call the largest group: '%s'" % line())
	remove(men)
	remove([far])


func _test_enemy_and_ground() -> void:
	await look_at_place(tc.global_position)
	var man: UnitBase = place(T.INFANTRY, 0, tc.global_position + Vector2(-200, 260))
	var enemy: UnitBase = place(T.INFANTRY, 1, tc.global_position + Vector2(260, 260))
	enemy.process_mode = Node.PROCESS_MODE_DISABLED
	man.process_mode = Node.PROCESS_MODE_DISABLED
	await frames(12)
	tap_at(screen_of(enemy.global_position + Vector2(0, -10)))
	expect(man.attack_target == enemy, "a man of yours is near him: '%s'" % line())
	map.selection_mgr.deselect_all()
	man.command_stop()
	man.global_position = tc.global_position + Vector2(-900, 260)
	await wait(0.8)
	tap_at(screen_of(enemy.global_position + Vector2(0, -10)))
	expect("Tap Army, then him." in line() and _is_nobody_picked() and man.current_state == UnitBase.State.IDLE, "a tap on an enemy, nobody near: '%s'" % line())
	remove([enemy, man])
	deck.say("", 0.0)
	await step(FieldOrders.RAID_SECONDS + 1.0)
	var orders_before: Array = main._player_units[0].map(func(unit: UnitBase) -> int: return unit.orders_given)
	tap_at(open_ground())
	expect(_is_nobody_picked() and orders_before == main._player_units[0].map(func(unit: UnitBase) -> int: return unit.orders_given), "a tap on known ground sends somebody")


func _test_picked_people_keep_their_orders() -> void:
	var man: UnitBase = place(T.INFANTRY, 0, tc.global_position + Vector2(-200, 260))
	scout.command_stop()
	await look_at_place(tc.global_position + Vector2(500, 0))
	map.selection_mgr.select_single(man)
	var point: Vector2 = _dark_point()
	tap_at(point)
	expect(man.current_state == UnitBase.State.MOVING and scout.current_state == UnitBase.State.IDLE, "with a soldier picked the Scout rides")
	map.selection_mgr.deselect_all()
	remove([man])


func _test_no_scout() -> void:
	remove([scout])
	await look_at_place(tc.global_position + Vector2(500, 0))
	await wait(0.8)
	tap_at(_dark_point())
	await wait(0.3)
	expect(line().begins_with("No Scout."), "without a Scout: '%s'" % line())
	expect(deck.bar_name == &"building" and card(&"building:make_1").is_visible_in_tree(), "the card that trains one is not in view")
