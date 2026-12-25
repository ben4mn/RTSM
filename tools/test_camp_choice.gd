extends "res://tools/deck_fixture.gd"
## Three wrong Camps in two matches, and the finger on the gold that got the miner:
## what the Camp card says after a tap, for whom it offers one, what the next tap
## moves, and whom a tap on a source means when somebody stands before it.

const B := BuildingData.BuildingType
const T := UnitData.UnitType

var _orders: BuildOrders
var _jobs: MapJobs
var _selection: SelectionManager


func run_cases() -> void:
	case_name = "camp_choice"
	await step(1.0)
	_orders = main.deck_orders.handlers[&"build"]
	_jobs = main.deck_orders.handlers[&"jobs"]
	_selection = map.selection_mgr
	GameManager.players[0]["max_population"] = 300
	GameManager.move_hints_left = 0
	TouchEconomy.of(main).set_process(false)
	_see_all()
	for worker: Villager in own_villagers():
		worker.work_finder = null
	await _the_card_keeps_its_name()
	await _one_alone_far_away()
	await _a_crumb()
	await _the_next_tap_moves_it()
	await _under_the_small_map()
	await _the_gold_before_the_miner()
	await _a_builder_who_ran()
	await _hunters_have_a_next_stop()


func _sources(kind: String) -> Array:
	var all: Array = map.resource_nodes.values().filter(func(node: Variant) -> bool: return is_instance_valid(node) and node.resource_type == kind and node.remaining > 0)
	all.sort_custom(func(a: ResourceNode, b: ResourceNode) -> bool: return a.global_position.distance_squared_to(tc.global_position) < b.global_position.distance_squared_to(tc.global_position))
	return all


func _see_all() -> void:
	map.fog_of_war.reveal_all()
	TouchEconomy.of(main).finder.forget()


func _camps() -> Array:
	return main._player_buildings[0].filter(func(one: BuildingBase) -> bool: return one.building_type == B.RESOURCE_CAMP and not one.is_queued_for_deletion())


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
	# Also those that are ready by now.
	for camp: BuildingBase in _camps():
		main._player_buildings[0].erase(camp)
		camp.free()
	deck.close_bar()
	_orders._forget_wish()
	_orders._just_now = {}
	_orders.fresh.forget()
	_selection.deselect_all()
	deck.say("", 0.0)
	await wait(0.8)


func _work(count: int, source: ResourceNode, from: int = 0) -> void:
	for worker: Villager in own_villagers().slice(from, from + count):
		worker.command_stop()
		worker.global_position = map.tile_to_world(free_tile(source.tile_position))
		expect(worker.command_gather(source), "a villager refuses the %s at %s" % [source.resource_type, source.tile_position])


## Crew far from every drop-off on wood and gold; the Camp for one of them is
## placed, and the other one is what the card would offer next.
func _the_card_keeps_its_name() -> void:
	give(5000)
	_stop_all()
	var gold: ResourceNode = _sources("gold").filter(func(node: ResourceNode) -> bool: return not _orders.sites.has_drop_off(node.tile_position, "gold", 6))[0]
	var tree: ResourceNode = _sources("wood").filter(func(node: ResourceNode) -> bool: return not _orders.sites.has_drop_off(node.tile_position, "wood", 7) and _orders.sites.camp_place(node.tile_position) != BuildSites.NONE)[0]
	while own_villagers().size() < 8:
		spawn(T.VILLAGER, 0, Vector2i(3, 7)).work_finder = null
	_work(4, tree)
	_work(4, gold, 4)
	await step(0.5)
	await _open()
	var first: String = _orders._plan.get("resource", "")
	expect(card(&"build:camp").caption == BuildBar.camp_name(first) and first in ["wood", "gold"], "the test needs a Camp for one of the crews: %s" % _orders._plan)
	tap(&"build:camp")
	await frames(2)
	expect(_camps().size() == 1, "no Camp: %s" % line())
	await wait(1.2)
	main.deck_orders.refresh()
	var second: String = _orders._plan.get("resource", "")
	expect(second != first and _orders._plan.get("kind", "") in ["beside", "move"], "the test needs another one next: %s" % _orders._plan)
	expect(card(&"build:camp").caption == BuildBar.camp_name(first), "the %s camp stands and the card says %s" % [first, card(&"build:camp").caption])
	expect(card(&"build:camp").look != DeckCard.Look.GOLD, "the card of the Camp that stands glows")
	var wood: int = ResourceManager.get_resource(0, "wood")
	# The second tap shows the next one and pays nothing, the third buys it.
	tap(&"build:camp")
	await frames(2)
	main.deck_orders.refresh()
	expect(_camps().size() == 1 and ResourceManager.get_resource(0, "wood") >= wood, "the second tap buys what the card did not say: %s" % line())
	expect(card(&"build:camp").caption == BuildBar.camp_name(second) and line() == "Next: a %s. Tap again to build it." % BuildBar.camp_name(second), "after it the card says %s, the line: %s" % [card(&"build:camp").caption, line()])
	await wait(0.8)
	tap(&"build:camp")
	await frames(2)
	expect(_camps().size() == 2 and line() == "%s placed." % BuildBar.camp_name(second) or line().begins_with("%s placed " % BuildBar.camp_name(second)), "the third tap: %s" % line())
	expect(card(&"build:camp").caption == BuildBar.camp_name(second), "then the card says %s" % card(&"build:camp").caption)
	# Moved to open ground it is still the same Camp.
	await look_at_place(tc.global_position)
	await wait(0.8)
	tap_at(open_ground())
	await frames(2)
	main.deck_orders.refresh()
	expect(line() == "Camp moves there." and card(&"build:camp").caption == BuildBar.camp_name(second), "moved to open ground the card says %s: %s" % [card(&"build:camp").caption, line()])
	# Opened again it is about the next one.
	deck.close_bar()
	await _open()
	expect(_orders.held_kind() == "" and card(&"build:camp").caption == BuildBar.camp_name(_orders._plan.get("resource", "")), "opened again the card says %s" % card(&"build:camp").caption)
	await _clear()
	# And so it is when nobody touches anything for as long as it can be moved.
	await _open()
	first = _orders._plan["resource"]
	tap(&"build:camp")
	await wait(FreshSite.SECONDS + 0.3)
	main.deck_orders.refresh()
	expect(card(&"build:camp").caption == BuildBar.camp_name(_orders._plan.get("resource", "")) and _orders._plan.get("resource", "") != first, "after 6 s the card still says %s" % card(&"build:camp").caption)
	await _clear()
	_stop_all()


## One or two cut far trees while the forest at home stands: no Camp for them.
func _one_alone_far_away() -> void:
	_see_all()
	ResourceManager._player_resources[0] = {"food": 3000, "wood": 100, "gold": 3000}
	var far: ResourceNode = _sources("wood").filter(func(node: ResourceNode) -> bool:
		return Vector2(node.tile_position - tc_tile()).length() > 22.0 and _orders.sites.camp_place(node.tile_position) != BuildSites.NONE)[0]
	var scout: UnitBase = spawn_at(T.SCOUT, 0, free_tile(far.tile_position))
	for count: int in [1, 2, 3]:
		_stop_all()
		_work(count, far)
		await step(0.6)
		if count == 1:
			print("[METRIC] trees around the far crew: %s" % [_sources("wood").filter(func(node: ResourceNode) -> bool: return Vector2(node.tile_position - far.tile_position).length() <= BuildSites.GROVE_TILES).map(func(node: ResourceNode) -> int: return node.remaining)])
		for lacking: Array[String] in [[] as Array[String], ["wood"] as Array[String]]:
			TouchEconomy.of(main).finder.forget()
			var plan: Dictionary = _orders.sites.camp_plan(lacking)
			var is_there: bool = not plan.is_empty() and plan["tile"] != BuildSites.NONE and Vector2(plan["tile"] - far.tile_position).length() < 9.0
			expect(is_there == (count >= BuildSites.FAR_CREW), "%d far away, orders lack %s: %s" % [count, lacking, plan])
	remove([scout])
	_stop_all()


## A lone rock nearly worked out, or gold that is served at home: no Camp.
func _a_crumb() -> void:
	_see_all()
	ResourceManager._player_resources[0] = {"food": 3000, "wood": 1000, "gold": 0}
	var finder: WorkFinder = TouchEconomy.of(main).finder
	var gold: Array = _sources("gold").filter(func(node: ResourceNode) -> bool: return map.is_tile_visible_to_player(node.tile_position))
	var rock: ResourceNode = gold[0]
	var left: Dictionary = {}
	for node: ResourceNode in gold:
		left[node] = node.remaining
	print("[METRIC] gold at home: %s, trees: %s" % [left.values(), _sources("wood").slice(0, 12).map(func(node: ResourceNode) -> int: return node.remaining)])
	_work(4, rock)
	await step(0.3)
	finder.forget()
	expect(_orders.sites.camp_plan().get("resource", "") == "gold", "the test needs a crew that wants a Camp: %s" % _orders.sites.camp_plan())
	for node: ResourceNode in gold:
		node.remaining = 60 if node == rock else 0
	finder.forget()
	var plan: Dictionary = _orders.sites.camp_plan(["gold"] as Array[String])
	expect(plan.get("resource", "") != "gold", "a Camp of 80 wood for 60 gold: %s" % plan)
	# Whoever asks for it by name still gets one.
	_orders.sites.wish = "gold"
	_orders.sites.wish_source = weakref(rock)
	expect(_orders.sites.camp_plan().get("resource", "") == "gold", "he tapped that rock himself")
	_orders._forget_wish()
	for node: ResourceNode in gold:
		node.remaining = left[node]
	# A Camp serves the mine, and one digs elsewhere.
	_stop_all()
	var camp: BuildingBase = main._spawn_building(B.RESOURCE_CAMP, 0, _orders.sites.camp_place(rock.tile_position))
	camp.complete_instantly()
	_work(3, rock)
	var other: ResourceNode = _sources("gold").filter(func(node: ResourceNode) -> bool: return Vector2(node.tile_position - rock.tile_position).length() > 9.0 and Vector2(node.tile_position - tc_tile()).length() <= 26.0)[0]
	var scout: UnitBase = spawn_at(T.SCOUT, 0, free_tile(other.tile_position))
	_see_all()
	_work(1, other, 3)
	await step(0.6)
	finder.forget()
	expect(_orders.sites._is_supplied("gold"), "the test needs a mine that is served")
	for lacking: Array[String] in [[] as Array[String], ["gold"] as Array[String]]:
		plan = _orders.sites.camp_plan(lacking)
		expect(plan.get("resource", "") != "gold", "the mine at home is served and full, and it offers %s" % plan)
	remove([scout])
	main._player_buildings[0].erase(camp)
	camp.free()
	_stop_all()


## While the row is open, for 6 s, whoever stands under the finger is no reason to pick him.
func _the_next_tap_moves_it() -> void:
	_see_all()
	give(5000)
	for row_open: bool in [true, false]:
		await look_at_place(tc.global_position)
		await _open()
		_orders.build_near_home(B.BARRACKS)
		await frames(2)
		var site: BuildingBase = main._player_buildings[0].back()
		if not row_open:
			deck.close_bar(true)
		await wait(0.8)
		var spot: Vector2 = open_ground()
		var man: Villager = place(T.VILLAGER, 0, world_of(spot))
		await frames(2)
		expect(_selection._find_under(world_of(spot), true, TapRules.Picked.NOTHING, null)["node"] == man, "the test needs him under the finger")
		tap_at(spot)
		await frames(2)
		var now: BuildingBase = main._player_buildings[0].back()
		if row_open:
			expect(_selection.selected.is_empty() and now != site and line() == "Barracks moves there.", "a villager under the finger: '%s', %s picked" % [line(), _selection.selected])
		else:
			expect(_selection.selected == [man] and now == site, "with the row closed: '%s', %s picked" % [line(), _selection.selected])
			_selection.deselect_all()
			remove([man])
			await _clear()
			continue
		# On the site itself the finger means nothing, also when somebody builds there.
		man.global_position = _orders.sites.center_of(B.BARRACKS, map.world_to_tile(now.global_position))
		await look_at_place(man.global_position)
		await wait(0.8)
		tap_at(screen_of(man.global_position))
		await frames(2)
		expect(_selection.selected.is_empty() and main._player_buildings[0].back() == now, "a tap on the builder: '%s', %s picked" % [line(), _selection.selected])
		remove([man])
		await _clear()


func _under_the_small_map() -> void:
	_see_all()
	give(5000)
	_stop_all()
	var gold: ResourceNode = _sources("gold").filter(func(node: ResourceNode) -> bool: return map.is_tile_visible_to_player(node.tile_position) and not _orders.sites.has_drop_off(node.tile_position, "gold", 3))[0]
	expect(map.is_tile_visible_to_player(gold.tile_position), "the test needs gold in sight")
	for hints: int in [2, 0]:
		GameManager.move_hints_left = hints
		_orders.ask_camp_at(gold)
		await _open()
		var place_of: Vector2 = _orders.sites.center_of(B.RESOURCE_CAMP, _orders._plan["tile"])
		await look_at_place(place_of)
		# So far that the place lies in the middle of the small map.
		var aside: Vector2 = (deck.geometry["minimap"] as Rect2).get_center() - screen_of(place_of)
		map.camera.position -= aside / map.camera.zoom.x
		map.camera.reset_smoothing()
		map.camera.force_update_scroll()
		await frames(1)
		if not (deck.geometry["minimap"] as Rect2).has_point(screen_of(place_of)):
			expect(false, "the place is not under the small map: %s" % screen_of(place_of))
			return
		tap(&"build:camp")
		await frames(2)
		expect(line() == "Gold camp placed under the small map.", "under the small map the line says: %s" % line())
		expect(GameManager.move_hints_left == hints, "a hint nobody saw counts")
		await _clear()
	GameManager.move_hints_left = 0


func _hands(source: ResourceNode) -> int:
	return own_villagers().filter(func(worker: Villager) -> bool: return worker.gather_target == source and worker.has_active_gather_order()).size()


## A crowded tile hands one on to the next.
func _diggers() -> int:
	return own_villagers().filter(func(worker: Villager) -> bool: return worker.get_economy_task() == "gold").size()


func _jobs_now() -> Array:
	return own_villagers().map(func(worker: Villager) -> String: return worker.get_economy_task())


## A point of the screen on the man where the finger would find him, on or off
## the picture of any source.
func _point_on(man: UnitBase, source: ResourceNode) -> Vector2:
	var feet: Vector2 = screen_of(man.get_visual_position())
	for y: int in range(4, -40, -2):
		for x: int in range(-14, 15, 2):
			var point: Vector2 = feet + Vector2(x, y)
			if deck.owns_point(point) or _selection._find_under(world_of(point), true, TapRules.Picked.NOTHING, null)["node"] != man:
				continue
			var under: ResourceNode = _jobs._source_at(world_of(point), _selection)
			if under == source:
				return point
	return Vector2.INF


func _the_gold_before_the_miner() -> void:
	_see_all()
	for worker: Villager in own_villagers().slice(6):
		remove([worker])
	var tested: int = 0
	var camp: BuildingBase = main._spawn_building(B.RESOURCE_CAMP, 0, _orders.sites.camp_place(_sources("gold")[0].tile_position))
	camp.complete_instantly()
	await frames(2)
	for size: Vector2i in [Vector2i(844, 651), Vector2i(844, 390)]:
		await resize(size)
		for zoom: float in [0.42, 0.94]:
			map.camera.zoom = Vector2.ONE * zoom
			for kind: String in ["gold", "wood", "food"]:
				var source: ResourceNode = _sources(kind)[0]
				source.remaining = 300
				_stop_all()
				var workers: Array[Villager] = own_villagers()
				var idle_job: ResourceNode = _sources("wood")[0] if kind == "food" else _sources("food")[0]
				for worker: Villager in workers.slice(1):
					worker.command_gather(idle_job)
				workers[0].command_gather(source)
				await step_until(func() -> bool: return workers[0].current_state == UnitBase.State.GATHERING and FieldOrders.tiles_between(workers[0].global_position, source.global_position) < 1.8, 30.0)
				await look_at_place(source.global_position)
				await wait(0.8)
				var point: Vector2 = _point_on(workers[0], source)
				if not point.is_finite():
					print("[METRIC] %s zoom %s %s: he never lies over it" % [size, zoom, kind])
					continue
				tested += 1
				var before: int = _hands(source)
				var jobs: Array = _jobs_now()
				var undos: int = deck.undo.size()
				tap_at(point)
				await frames(2)
				expect(_selection.selected.is_empty() and _hands(source) == before + 1, "%s, zoom %s, %s: %d picked, %d work there instead of %d: %s" % [size, zoom, kind, _selection.selected.size(), _hands(source), before + 1, line()])
				# At once again: him.
				tap_at(point)
				await frames(2)
				expect(_selection.selected == [workers[0]], "%s, zoom %s, %s: a double tap picks %s" % [size, zoom, kind, _selection.selected])
				expect(_jobs_now() == jobs and deck.undo.size() == undos, "%s, zoom %s, %s: a double tap on him moves others: %s, then %s, Undo %s" % [size, zoom, kind, jobs, _jobs_now(), deck.undo.newest_label()])
				await _clear()
				# Another tap later is one more.
				if zoom == 0.94 and kind == "gold":
					point = _point_on(workers[0], source)
					before = _diggers()
					if point.is_finite():
						tap_at(point)
						await wait(0.9)
						# He may have carried his load away by now: the gold itself.
						var again: Vector2 = _point_on(workers[0], source)
						tap_at(again if again.is_finite() else screen_of(source.global_position))
						await frames(2)
						expect(_selection.selected.is_empty() and _diggers() == before + 2, "two slow taps send %d: %s" % [_diggers() - before, line()])
						# Of three only the one of the double tap goes back.
						await wait(0.8)
						point = _point_on(workers[0], source)
						if point.is_finite():
							tap_at(point)
							tap_at(point)
							await frames(2)
							expect(_selection.selected.size() == 1 and _diggers() == before + 2 and deck.undo.newest_label() == "2 to Gold", "a double tap after two: %d more, Undo %s" % [_diggers() - before, deck.undo.newest_label()])
							deck.undo.pop()
							expect(_diggers() == before, "Undo after it leaves %d more" % (_diggers() - before))
					await _clear()
	expect(tested >= 6, "only %d places tested" % tested)
	# He walks past the gold, a soldier too; who stands idle there is meant himself.
	map.camera.zoom = Vector2.ONE * 0.94
	var gold: ResourceNode = _sources("gold")[0]
	await look_at_place(gold.global_position)
	for type: int in [T.VILLAGER, T.INFANTRY]:
		var man: UnitBase = place(type, 0, gold.global_position + Vector2(0, 6))
		man.process_mode = Node.PROCESS_MODE_DISABLED
		for walking: bool in [true, false]:
			man.current_state = UnitBase.State.MOVING if walking else UnitBase.State.IDLE
			var point: Vector2 = _point_on(man, gold)
			expect(point.is_finite(), "the test needs him before the gold")
			var on_him: Vector2 = Vector2.INF
			var beside: Vector2 = Vector2.INF
			for step: int in 20 * 20:
				var at: Vector2 = screen_of(man.global_position) + Vector2(step % 20 * 2 - 20, step / 20 * 2 - 30)
				if _jobs._source_at(world_of(at), _selection) == gold and _selection._find_under(world_of(at), true, TapRules.Picked.NOTHING, null)["node"] == man:
					if _selection._is_touch_on_unit_body(man, world_of(at)):
						on_him = at
					else:
						beside = at
			expect(on_him.is_finite() and beside.is_finite(), "the test needs a place on him and one beside him: %s, %s" % [on_him, beside])
			expect((_jobs._source_behind(man, world_of(on_him), _selection) == gold) == walking, "type %d, walking %s: a finger on him means %s" % [type, walking, _jobs._source_behind(man, world_of(on_him), _selection)])
			expect(_jobs._source_behind(man, world_of(beside), _selection) == gold, "type %d, walking %s: a finger beside him is not the gold's" % [type, walking])
		remove([man])
	# The edge of the picture is the gold, also with nobody there.
	_stop_all()
	await wait(0.8)
	var edge: Vector2 = Vector2.INF
	for step: int in 40 * 40:
		var at: Vector2 = screen_of(gold.global_position) + Vector2(step % 40 * 3 - 60, step / 40 * 3 - 80)
		if _jobs._source_at(world_of(at), _selection) == gold and _selection._find_under(world_of(at), true, TapRules.Picked.NOTHING, null)["under"] == TapRules.Under.GROUND and not deck.owns_point(at):
			edge = at
	if edge.is_finite():
		var hands_there: int = _hands(gold)
		tap_at(edge)
		await frames(2)
		expect(_hands(gold) > hands_there, "the edge of the gold is ground: %s" % line())
		_stop_all()
	else:
		print("[METRIC] the gold has no edge that counts as ground")
	await wait(0.8)
	# Off the gold the finger means the miner.
	var miner: Villager = place(T.VILLAGER, 0, gold.global_position + Vector2(0, 90))
	miner.process_mode = Node.PROCESS_MODE_DISABLED
	await wait(0.8)
	tap_at(screen_of(miner.global_position + Vector2(0, -8)))
	await frames(2)
	expect(_selection.selected == [miner], "beside the gold he is not picked: %s" % line())
	remove([miner])
	map.reset_zoom()
	await _clear()


## The builder ran from raiders who are gone: the tap calls him back at once.
func _a_builder_who_ran() -> void:
	_see_all()
	give(5000)
	_stop_all()
	await look_at_place(tc.global_position)
	expect(_orders.build_near_home(B.BARRACKS), "no Barracks: %s" % line())
	await frames(2)
	_orders.fresh.forget()
	var site: BuildingBase = main._player_buildings[0].back()
	var builder: Villager = own_villagers().filter(func(worker: Villager) -> bool: return worker.build_target == site)[0]
	await look_at_place(site.global_position)
	await wait(0.8)
	builder._recovery_work_state = UnitBase.State.BUILDING
	builder._auto_recovering = true
	expect(builder.is_auto_recovering() and not FoundationRescue.needs_builder(site), "the test needs a builder who ran")
	tap_at(screen_of(Garrison.footprint_center(site)))
	await frames(2)
	expect(not builder.is_auto_recovering() and builder.build_target == site and builder.has_active_build_order() and line() == "The builder goes back to it.", "nobody goes: %s, %s" % [line(), [builder.is_auto_recovering(), builder.build_target, builder.has_active_build_order(), _selection.selected]])
	expect(_selection.selected.is_empty(), "the site is picked")
	await wait(0.8)
	tap_at(screen_of(Garrison.footprint_center(site)))
	await frames(2)
	expect(deck.bar_name == &"building", "its bar with Cancel does not open with the second tap")
	_selection.deselect_all()
	await _clear()


## Soldiers in the hand were sent at a boar: a pull up is their next stop.
func _hunters_have_a_next_stop() -> void:
	var wild: WildlifeDirector = WildlifeDirector.of(map)
	for node: WildlifeNode in wild.get_nodes():
		if node.kind == WildlifeData.BOAR:
			wild._remove(node)
			node.free()
	var boar: WildlifeNode = wild.spawn(900, WildlifeData.BOAR, map.tile_to_world(free_tile(tc_tile() + Vector2i(10, -3))))
	wild.think()
	var men: Array[Node2D] = []
	for index: int in 3:
		men.append(spawn(T.INFANTRY, 0, Vector2i(6, 4), index))
	await step(1.0)
	await look_at_place(boar.global_position)
	await wait(0.8)
	_selection.select_many(men)
	tap_at(screen_of(boar.global_position))
	await frames(2)
	expect(wild.hunt.after(boar, 0) == 3 and _selection.selected.is_empty(), "nobody hunts: %s" % line())
	expect(_selection.just_sent().size() == 3, "the hunters do not count as just sent")
	await wait(0.8)
	var from: Vector2 = open_ground()
	var goal: Vector2 = world_of(from)
	pull(from, Vector2(0, -70))
	await frames(2)
	expect(men.all(func(man: UnitBase) -> bool: return man.queued_orders.size() == 1), "no next stop: %s, %s" % [line(), men.map(func(man: UnitBase) -> Array: return man.queued_orders)])
	expect(await step_until(func() -> bool: return not boar.is_fighting(), 40.0), "the next stop calls them off the boar")
	expect(await step_until(func() -> bool: return men.all(func(man: UnitBase) -> bool: return is_instance_valid(man) and man.global_position.distance_to(goal) < 220.0 and man.current_state == UnitBase.State.IDLE), 30.0), \
		"they do not go on: %s" % [men.map(func(man: UnitBase) -> Array: return [man.global_position.distance_to(goal), man.global_position.distance_to(boar.global_position), man.current_state, man.queued_orders.size()])])
	remove(men)
