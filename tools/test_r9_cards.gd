extends "res://tools/deck_fixture.gd"
## What places itself keeps away from a fight, the Camp card always finds or says
## something, nothing turns under the thumb, and a second tap sends one more.

const B := BuildingData.BuildingType
const T := UnitData.UnitType

var _orders: BuildOrders
var _sites: BuildSites
var _jobs: MapJobs


func run_cases() -> void:
	case_name = "r9_cards"
	await step(1.0)
	_orders = main.deck_orders.handlers[&"build"]
	_sites = _orders.sites
	_jobs = main.deck_orders.handlers[&"jobs"]
	GameManager.players[0]["max_population"] = 300
	GameManager.players[0]["age"] = 2
	GameManager.move_hints_left = 0
	TouchEconomy.of(main).set_process(false)
	map.fog_of_war.reveal_all()
	remove(main._player_units[0].filter(func(unit: UnitBase) -> bool: return not unit is Villager))
	remove(main._player_units[1].duplicate())
	for worker: Villager in own_villagers():
		worker.work_finder = null
	give(5000)
	await _one_more()
	await _another_order_between()
	await _camp_for_the_next_source()
	await _nothing_needs_one()
	await _not_placed()
	await _used_up()
	await _keeps_its_kind()
	await _under_the_thumb()
	await _gone_under_the_thumb()
	await _undo_says_which()
	await _a_builder_with_a_safe_way()
	await _away_from_the_fight()


func _sources(kind: String) -> Array:
	var all: Array = map.resource_nodes.values().filter(func(node: Variant) -> bool: return is_instance_valid(node) and node.resource_type == kind and node.remaining > 0)
	all.sort_custom(func(a: ResourceNode, b: ResourceNode) -> bool: return a.global_position.distance_squared_to(tc.global_position) < b.global_position.distance_squared_to(tc.global_position))
	return all


func _camps() -> Array:
	return main._player_buildings[0].filter(func(one: BuildingBase) -> bool: return one.building_type == B.RESOURCE_CAMP and not one.is_queued_for_deletion())


func _at(source: ResourceNode) -> int:
	return own_villagers().filter(func(worker: Villager) -> bool: return worker.gather_target == source).size()


func _open(bar: StringName = &"build") -> void:
	deck.open_bar(bar)
	await wait(0.4)
	TouchEconomy.of(main).finder.forget()
	_orders._offered.clear()
	_orders._plan_until = 0
	deck.say("", 0.0)
	main.deck_orders.refresh()


func _clear() -> void:
	while deck.undo.size() > 0:
		deck.undo.pop()
	for camp: BuildingBase in _camps():
		main._player_buildings[0].erase(camp)
		camp.free()
	deck.close_bar()
	_orders._plan_before = {}
	_orders._forget_wish()
	_orders._just_now = {}
	_orders.fresh.forget()
	map.selection_mgr.deselect_all()
	deck.say("", 0.0)
	await wait(0.8)


func _stop_all() -> void:
	for worker: Villager in own_villagers():
		worker.command_stop()


func _one_more() -> void:
	for kind: String in ["wood", "food"]:
		var source: ResourceNode = _sources(kind)[0]
		var other: ResourceNode = _sources("gold" if kind == "food" else "food")[0]
		for worker: Villager in own_villagers():
			worker.global_position = tc.global_position + Vector2(0, 160)
			worker.command_gather(other)
		await look_at_place(source.global_position)
		await wait(0.8)
		tap_at(screen_of(source.global_position))
		expect(_at(source) == 1, "the first tap sends %d to the %s: %s" % [_at(source), kind, line()])
		await wait(0.05)
		tap_at(screen_of(source.global_position))
		expect(_at(source) == 1, "a finger that bounced sends %d to the %s" % [_at(source), kind])
		await wait(0.2)
		tap_at(screen_of(source.global_position))
		expect(_at(source) == 2, "the second tap: %d at the %s: %s" % [_at(source), kind, line()])
		await wait(0.2)
		tap_at(screen_of(source.global_position))
		expect(_at(source) == 3, "the third tap: %d at the %s: %s" % [_at(source), kind, line()])
		for worker: Villager in own_villagers():
			worker.command_gather(source)
		deck.say("", 0.0)
		await wait(0.2)
		tap_at(screen_of(source.global_position))
		expect(line().ends_with(" already."), "nobody is left for the %s and the line says '%s'" % [kind, line()])
		deck.undo.clear()
		await wait(0.8)
	await _clear()


## A job, then soldiers sent somewhere else: a second tap there is not one more for the job.
func _another_order_between() -> void:
	var tree: ResourceNode = _sources("wood")[0]
	for worker: Villager in own_villagers():
		worker.command_gather(_sources("food")[0])
	await look_at_place(tree.global_position)
	await wait(0.8)
	tap_at(screen_of(tree.global_position))
	expect(_at(tree) == 1, "the test needs one at the tree: %s" % line())
	await wait(0.8)
	var ground: Vector2 = open_ground()
	map.selection_mgr._send_off(ground)
	await wait(0.2)
	tap_at(ground)
	expect(_at(tree) == 1, "a second tap elsewhere sends %d to the tree" % _at(tree))
	await _clear()


## Nobody walks far and nothing is lacking: still the card has a Camp to offer.
func _camp_for_the_next_source() -> void:
	_stop_all()
	await _open()
	var plan: Dictionary = _orders._plan
	expect(plan.get("kind", "") in ["move", "beside"], "with nobody at work the card offers %s" % plan)
	if plan.is_empty():
		return
	var kind: String = plan["resource"]
	expect(card(&"build:camp").caption == BuildBar.camp_name(kind), "the card says %s" % card(&"build:camp").caption)
	expect(_sites.still_good(plan), "it looks for another one every time")
	tap(&"build:camp")
	await frames(2)
	expect(_camps().size() == 1 and line().begins_with("%s placed" % BuildBar.camp_name(kind)), "the tap says: %s" % line())
	# Each source near home gets one, and what is served already comes last.
	var kinds: Array[String] = [kind]
	for turn: int in 2:
		_camps().back().complete_instantly()
		_stop_all()
		deck.close_bar()
		_orders._forget_wish()
		await wait(0.8)
		await _open()
		var started: int = Time.get_ticks_usec()
		var next: Dictionary = _sites.camp_plan()
		print("[METRIC] camp_plan %d us: %s" % [Time.get_ticks_usec() - started, next])
		expect(next.get("resource", "") not in kinds and next.get("kind", "") in ["move", "beside"], "after Camps for %s the card offers %s" % [kinds, next])
		kinds.append(next.get("resource", ""))
		tap(&"build:camp")
		await frames(2)
	expect(_camps().size() == 3, "%d Camps stand: %s" % [_camps().size(), line()])
	await _clear()


func _nothing_needs_one() -> void:
	var left: Dictionary = {}
	for kind: String in WorkFinder.JOBS:
		for node: ResourceNode in _sources(kind):
			if node.global_position.distance_to(tc.global_position) > 0.0 and not _sites.has_drop_off(node.tile_position, kind, 2):
				left[node] = node.remaining
				node.remaining = 0
	await _open()
	expect(_orders._plan.is_empty(), "the test needs a map without a free source: %s" % _orders._plan)
	_orders._offered.clear()
	tap(&"build:camp")
	main.deck_orders.refresh()
	expect(line().ends_with(" Tap a place."), "without a source the line says: %s" % line())
	await _clear()
	for node: ResourceNode in left:
		node.remaining = left[node]
	TouchEconomy.of(main).finder.forget()


func _not_placed() -> void:
	for way: String in ["train", "close", "own"]:
		await _open()
		_orders._light(&"build:camp")
		main.deck_orders.refresh()
		await wait(0.8)
		match way:
			"train":
				tap(&"pad:train")
			"close":
				deck.close_bar()
			"own":
				tap(&"build:camp")
		await frames(2)
		expect((line() == "Camp not placed.") == (way != "own"), "ended by %s the line says: '%s'" % [way, line()])
		await _clear()


## The gold is gone: for a while the Camp is for gold, whatever else is lacking.
func _used_up() -> void:
	await _open()
	var usual: String = _orders._plan.get("resource", "")
	for kind: String in WorkFinder.JOBS:
		await _open()
		_orders.note_used_up(kind)
		if _sites._plan_new(kind).is_empty():
			continue
		main.deck_orders.refresh()
		expect(_orders._plan.get("resource", "") == usual, "%s ran out and in the open row the card turns to it" % kind)
		deck.close_bar()
		await wait(0.1)
		deck.open_bar(&"build")
		main.deck_orders.refresh()
		expect(_orders._plan.get("resource", "") == kind, "%s ran out and the Camp is for %s" % [kind, _orders._plan.get("resource", "")])
		_sites.used_up_at = GameManager.game_time - BuildSites.USED_UP_SECONDS - 1.0
		_orders._plan_until = 0
		main.deck_orders.refresh()
		expect(_orders._plan.get("resource", "") == usual, "later it is for %s, not %s" % [_orders._plan.get("resource", ""), usual])
	_sites.used_up = ""
	await _clear()


## Whatever happens meanwhile: another building, a line that asks for a kind, more on
## another job. Opened again in a moment it is the same Camp, unless the line has asked.
func _keeps_its_kind() -> void:
	await _open()
	var first: String = _orders._plan.get("resource", "")
	var other: String = WorkFinder.JOBS.filter(func(kind: String) -> bool: return kind != first and _sites.has_camp_for(kind))[0]
	var town: TownOrders = main.deck_orders.handlers[&"town"]
	expect(first != "", "the test needs a Camp")
	_orders._note_started(B.HOUSE, null)
	town._camp_for = other
	town._camp_asked_at = Time.get_ticks_msec()
	for turn: int in 7:
		await wait(0.2)
		expect(card(&"build:camp").caption == BuildBar.camp_name(first), "in the open row the %s camp became %s" % [first, card(&"build:camp").caption])
	town.forget_camp()
	deck.close_bar()
	_sites.used_up = other
	_sites.used_up_at = GameManager.game_time
	expect(_sites.camp_plan([] as Array[String]).get("resource", "") != first, "fixture: nothing else would be offered")
	await wait(0.3)
	deck.open_bar(&"build")
	main.deck_orders.refresh()
	expect(card(&"build:camp").caption == BuildBar.camp_name(first), "opened again in a moment it is a %s, not the %s camp" % [card(&"build:camp").caption, first])
	deck.close_bar()
	_sites.used_up = ""
	town._camp_for = other
	town._camp_asked_at = Time.get_ticks_msec()
	await wait(0.3)
	deck.open_bar(&"build")
	main.deck_orders.refresh()
	expect(card(&"build:camp").caption == BuildBar.camp_name(other), "the line asked for a %s camp and the card says %s" % [other, card(&"build:camp").caption])
	town.forget_camp()
	# So has the notice of what is used up: a tap on it.
	for kind: String in WorkFinder.JOBS:
		await _open()
		_sites.wish = kind
		var asked: String = _sites.camp_plan([] as Array[String]).get("resource", "")
		_sites.wish = ""
		_orders.offer_camp(kind)
		main.deck_orders.refresh()
		expect(_orders._plan.get("resource", "") == asked, "the notice about %s opens the row with a Camp for %s, not %s" % [kind, _orders._plan.get("resource", ""), asked])
	await _clear()


func _under_the_thumb() -> void:
	await _open()
	var first: Dictionary = _orders._plan
	var other: Dictionary = {}
	for kind: String in WorkFinder.JOBS:
		if kind != first.get("resource", "") and other.is_empty():
			other = _sites._plan_new(kind)
	expect(not first.is_empty() and not other.is_empty(), "the test needs two Camps: %s, %s" % [first, other])
	if first.is_empty() or other.is_empty():
		return
	# It turns 0.2 s before the finger is there.
	await wait(0.5)
	_orders._plan = other
	_orders._plan_until = 1 << 40
	main.deck_orders.refresh()
	await wait(0.2)
	tap(&"build:camp")
	await frames(2)
	expect(line().begins_with(BuildBar.camp_name(first["resource"])), "the thumb meant the %s camp: %s" % [first["resource"], line()])
	await _clear()
	# Long after it has turned the new one counts.
	await _open()
	await wait(0.2)
	_orders._plan = other
	_orders._plan_until = 1 << 40
	main.deck_orders.refresh()
	await wait(BuildOrders.THUMB_MSEC / 1000.0 + 0.1)
	tap(&"build:camp")
	await frames(2)
	expect(line().begins_with(BuildBar.camp_name(other["resource"])), "the card has said %s for long: %s" % [other["resource"], line()])
	await _clear()


## What the card shows runs out while the finger lies on it.
func _gone_under_the_thumb() -> void:
	await _open()
	var kind: String = _orders._plan.get("resource", "")
	var at: Vector2 = center(&"build:camp")
	touch(0, at, true)
	var left: Dictionary = {}
	for node: ResourceNode in _sources(kind):
		left[node] = node.remaining
		node.remaining = 0
	TouchEconomy.of(main).finder.forget()
	await wait(0.15)
	touch(0, at, false)
	main.deck_orders.refresh()
	expect(_camps().is_empty() and line() == "Next: a %s. Tap again to build it." % card(&"build:camp").caption and _orders._plan.get("resource", "") != kind,
		"the %s is gone, the card says %s and the line: %s" % [kind, card(&"build:camp").caption, line()])
	for node: ResourceNode in left:
		node.remaining = left[node]
	TouchEconomy.of(main).finder.forget()
	await _clear()


func _undo_says_which() -> void:
	await _open()
	var kind: String = _orders._plan.get("resource", "?")
	tap(&"build:camp")
	await frames(2)
	main.deck_orders.refresh()
	expect(undo_label() == BuildBar.camp_name(kind), "Undo takes back: %s" % undo_label())
	await _clear()


func _a_builder_with_a_safe_way() -> void:
	_stop_all()
	var workers: Array[Villager] = own_villagers()
	var place := tc_tile() + Vector2i(9, 0)
	for worker: Villager in workers:
		worker.global_position = map.tile_to_world(tc_tile() + Vector2i(-9, 0))
	var near: Villager = workers[0]
	near.global_position = map.tile_to_world(tc_tile() + Vector2i(9, 13))
	_sites.threats.assign([Vector2(tc_tile() + Vector2i(9, 8))])
	var chosen: Array[Villager] = _orders._choose_builders(B.HOUSE, place)
	expect(chosen.size() == 1 and chosen[0] != near, "the builder walks through the fight")
	_sites.threats.clear()
	chosen = _orders._choose_builders(B.HOUSE, place)
	expect(chosen.size() == 1 and chosen[0] == near, "without one the nearest goes")


func _away_from_the_fight() -> void:
	var out: Vector2i = tc_tile() + Vector2i((Vector2(MapData.MAP_WIDTH, MapData.MAP_HEIGHT) * 0.5 - Vector2(tc_tile())).normalized() * 34.0)
	var scout: UnitBase = spawn_at(T.SCOUT, 0, free_tile(out))
	await step(1.0)
	var second: BuildingBase = null
	var ground: Vector2i = _sites.snap(B.TOWN_CENTER, map.world_to_tile(scout.global_position) + Vector2i(2, 2), 8)
	if ground != BuildSites.NONE:
		second = main._spawn_building(B.TOWN_CENTER, 0, ground)
		second.complete_instantly()
		await step(1.0)
	expect(second != null, "the test needs a second town")
	if second == null:
		return
	await look_at_place(tc.global_position)
	var there: Vector2i = map.world_to_tile(second.global_position)
	var enemy: UnitBase = spawn(T.INFANTRY, 1, Vector2i(5, 3))
	enemy.set_physics_process(false)
	enemy.set_process(false)
	await frames(3)
	_orders.tick()
	expect(_sites.threats.size() >= 1, "the soldier at home is no danger")
	for type: int in [B.ARCHERY_RANGE, B.HOUSE, B.FARM]:
		await _open()
		tap(BuildBar.id_of(type))
		await frames(1)
		var site: BuildingBase = main._player_buildings[0].back()
		expect(site.building_type == type, "no %s: %s" % [DeckWords.building(type), line()])
		var tile: Vector2i = map.world_to_tile(site.global_position)
		expect(Vector2(tile - there).length() < Vector2(tile - tc_tile()).length(), "the %s stands beside the enemy" % DeckWords.building(type))
		expect(line() == "%s placed at 2nd town." % DeckWords.building(type), "it stands out of sight and the line says: %s" % line())
		await _clear()
	await _open()
	expect(_orders._plan.is_empty() or not _sites.is_threatened(_orders._plan["tile"]), "a Camp beside the enemy: %s" % _orders._plan)
	# It waited for its price: the line says where all the same.
	_orders._just_now = {}
	_orders.handle(BuildBar.id_of(B.ARCHERY_RANGE), {"kind": &"tap", "kept": true})
	expect(line() == "Range placed at 2nd town.", "one that waited stands out of sight: %s" % line())
	await _clear()
	# Enemies far from every town are no reason.
	var threats: Array[Vector2] = _sites.threats.duplicate()
	var full: Array[Rect2i] = [Rect2i(0, 0, MapData.MAP_WIDTH, MapData.MAP_HEIGHT)]
	_sites.near_home(B.HOUSE, full)
	expect(_sites.left_out, "the soldier at home leaves no ground out")
	_sites.threats.assign([Vector2(-100, -100)])
	_sites.near_home(B.HOUSE, full)
	expect(not _sites.left_out, "a far one does")
	_sites.threats = threats
	# No town is safe: he is asked.
	var others: Array = [spawn(T.INFANTRY, 1, Vector2i(-6, -4)), spawn_at(T.INFANTRY, 1, free_tile(there + Vector2i(5, 3))), spawn_at(T.INFANTRY, 1, free_tile(there + Vector2i(-6, -4)))]
	for other: UnitBase in others:
		other.set_physics_process(false)
		other.set_process(false)
	await frames(3)
	var count: int = main._player_buildings[0].size()
	_orders.build_near_home(B.HOUSE)
	expect(main._player_buildings[0].size() == count and line() == "No safe place near home. Drag it onto the map.", "with enemies everywhere: %s" % line())
	# A Scout is no danger.
	remove(others + [enemy])
	enemy = spawn(T.SCOUT, 1, Vector2i(5, 3))
	await frames(2)
	(main.deck_orders.handlers[&"field"] as FieldOrders)._raid = {}
	_orders._look_for_threats()
	expect(_sites.threats.is_empty(), "a Scout drives the builders away: %s" % [_sites.threats])
	# A raid that is told counts without an enemy in sight.
	remove([enemy])
	(main.deck_orders.handlers[&"field"] as FieldOrders)._raid = {"place": tc.global_position}
	_orders._look_for_threats()
	expect(_sites.is_threatened(tc_tile()), "the raid is not looked at")

