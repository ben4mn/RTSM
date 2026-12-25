extends "res://tools/deck_fixture.gd"
## Buying: a tap that came too early, quick taps, refusals that say why, names
## and the order of the upgrades, and places that have just gone.

const U := UnitData.UnitType
const B := BuildingData.BuildingType

var _orders: DeckOrders


func run_cases() -> void:
	case_name = "deck_kept_tap"
	map.fog_of_war.reveal_all()
	_orders = main.deck_orders
	_rest()
	await _warrior_waits()
	await _each_tap_counts()
	await _one_more_while_one_comes()
	await _undo_keeps_its_place()
	await _several_wait_in_order()
	await _barracks_waits()
	await _raiders_are_there()
	await _a_hold_does_not_wait()
	await _forgotten()
	await _own_bar_of_a_building()
	await _houses_and_farms()
	await _full()
	_each_upgrade_has_its_line()
	await _upgrades_stand_still()
	await _undo_of_a_waiting_upgrade()
	await _tools_wait_without_their_bar()
	await _age_waits()
	await _age_holds_up_nobody()
	await _spending_delays_the_age()
	await _waits_for_its_own_price_only()
	await _waits_while_its_building_is_busy()
	await _its_building_falls()
	await _one_in_the_middle_goes()
	await _waiting_place_is_seen()
	await _cards_that_come_are_deaf()
	await _meet_while_they_run()
	await _place_of_undo()
	await _place_of_skip()
	await _a_save_leaves_them_out()


## Nobody brings anything: the stocks are what the test says.
func _rest() -> void:
	for worker: Villager in own_villagers():
		worker.command_stop()


func _bank(food: int, wood: int, gold: int) -> void:
	var have: Dictionary = ResourceManager.get_all_resources(0)
	var want: Dictionary = {"food": food, "wood": wood, "gold": gold}
	for kind: String in want:
		ResourceManager.add_resource(0, kind, want[kind] - int(have[kind]))
	_orders.refresh()


func _own(kind: int) -> Array:
	return main._player_buildings[0].filter(func(each: Variant) -> bool: return is_instance_valid(each) and each.building_type == kind and not each.is_queued_for_deletion())


func _stand(kind: int) -> BuildingBase:
	for y: int in range(-12, 13):
		for x: int in range(-12, 13):
			var building: BuildingBase = main._spawn_building(kind, 0, tc_tile() + Vector2i(x, y)) if maxi(absi(x), absi(y)) > 6 else null
			if building != null:
				building.complete_instantly()
				return building
	expect(false, "no room for building %d" % kind)
	return null


func _open(bar: StringName) -> void:
	deck.close_bar()
	deck.open_bar(bar)
	await wait(0.3)


func _queue(building: BuildingBase) -> int:
	return building.get_production_queue().get_queue_size()


func _warrior_waits() -> void:
	var barracks: BuildingBase = _stand(B.BARRACKS)
	_bank(30, 100, 0)
	await _open(&"train")
	tap(&"train:infantry")
	tap(&"train:infantry")
	expect(line().begins_with("Warrior after another: 70 more food"), "the line: %s" % line())
	expect(card(&"train:infantry").waits == 2 and card(&"train:infantry").shown_badge() == "2" and undo_label() == "Warrior, waiting", "no mark or no Undo: %s" % undo_label())
	expect(card(&"undo:last").kept and card(&"undo:last").note == "Warrior", "Undo shows %s" % card(&"undo:last").note)
	deck.close_bar()
	_bank(130, 100, 0)
	await wait(0.5)
	expect(_queue(barracks) == 2, "two early taps trained %d" % _queue(barracks))
	expect(undo_label() == "Warrior", "Undo names %s" % undo_label())
	_bank(500, 500, 0)
	await wait(0.5)
	expect(_queue(barracks) == 2, "a tap became an automatic purchase")
	main._on_cancel_queue_requested(barracks, 0)
	main._on_cancel_queue_requested(barracks, 0)
	deck.undo.clear()


## Each tap on a unit is one, however fast, up to the places there are. Undo
## takes them back one by one.
func _each_tap_counts() -> void:
	_bank(0, 0, 0)
	await _open(&"train")
	for turn: int in 4:
		tap(&"train:villager")
	expect(card(&"train:villager").waits == 3 and "Undo" in line(), "four taps: %d wait, %s" % [card(&"train:villager").waits, line()])
	for left: int in [2, 1, 0]:
		await wait(0.5)
		tap(&"undo:last")
		await wait(0.25)
		expect(card(&"train:villager").waits == left, "Undo leaves %d of %d" % [card(&"train:villager").waits, left])
	deck.close_bar()


## The money for the first one comes while a finger is down for the next.
func _one_more_while_one_comes() -> void:
	const VILLAGER := &"train:villager"
	var queued: int = _queue(tc)
	_bank(0, 0, 0)
	await _open(&"train")
	tap(VILLAGER)
	await wait(0.5)
	var spot: Vector2 = card(VILLAGER).get_global_rect().get_center()
	touch(0, spot, true)
	_bank(60, 0, 0)
	await wait(0.25)
	touch(0, spot, false)
	await wait(0.25)
	expect(_queue(tc) == queued + 1 and card(VILLAGER).waits == 1, "%d came and %d wait" % [_queue(tc) - queued, card(VILLAGER).waits])
	deck.undo.clear()
	await wait(0.25)
	deck.close_bar()


## Who spends what a waiting age lacks hears it, once in a while, and not when it
## makes no difference.
func _spending_delays_the_age() -> void:
	tc.clear_research()
	GameManager.players[0]["age"] = 1
	_bank(0, 0, 0)
	await _open(&"upgrades")
	tap(&"upgrades:age:raiders")
	_bank(120, 200, 0)
	_orders._delay_told = -DeckOrders.DELAY_MSEC
	deck.close_bar()
	deck.say("", 0.0)
	await wait(0.4)
	ResourceManager.try_spend(0, {"wood": 30})
	await wait(0.4)
	expect(not "delays" in line(), "wood is not what it lacks: %s" % line())
	await _open(&"train")
	tap(&"train:villager")
	for look: int in 10:  # The next refresh tells it, on a busy machine a little later.
		await wait(0.1)
		if "delays" in line():
			break
	expect(line() == "That delays Age II.", "nobody says what the Villager costs: %s" % line())
	deck.close_by_hand()
	expect(deck.bar_name == &"" and line() == "That delays Age II.", "closing the row wipes what it said: %s" % line())
	await _open(&"train")
	deck.say("", 0.0)
	tap(&"train:villager")
	await wait(0.3)
	expect(not "delays" in line(), "it is said twice")
	# Another order that was there first does not hush it, nor what was said a moment ago.
	deck.undo.clear()
	deck.close_bar()
	_bank(120, 0, 0)
	main.deck_orders.keep_tap(&"build:house", "House", {"wood": 50})
	await _open(&"upgrades")
	tap(&"upgrades:age:raiders")
	deck.close_bar()
	await wait(0.4)
	deck.say("", 0.0)
	_orders._delay_told = Time.get_ticks_msec()
	await _open(&"train")
	tap(&"train:villager")
	await wait(0.4)
	expect(line() == "That delays Age II.", "with a House waiting first it says: %s" % line())
	await wait(3.5)
	expect(line() == "That delays Age II.", "after 4 s it is gone: %s" % line())
	deck.close_bar()
	deck.undo.clear()
	while _queue(tc) > 0:
		main._on_cancel_queue_requested(tc, 0)


## A place chosen by hand is seen on the map until it is paid.
func _waiting_place_is_seen() -> void:
	var build: BuildOrders = _orders.handlers[&"build"]
	var tile: Vector2i = build.sites.near_home(B.BARRACKS)
	_orders.keep_tap(&"build:town_center", "Town Center", {"gold": 9000}, KeptTap.SECONDS, {"tile": tile, "crew": []})
	_orders.refresh()
	expect(build.waiting.get_child_count() == 1 and build.waiting.get_child(0).position.is_equal_approx(map.tile_to_world(tile)), "no ghost where it will stand")
	deck.undo.pop()
	_orders.refresh()
	await frames(2)
	expect(build.waiting.get_child_count() == 0, "the ghost stays")


## What was tapped before is bought behind what was done since: Undo goes on
## taking back what it says.
func _undo_keeps_its_place() -> void:
	var barracks: BuildingBase = _own(B.BARRACKS)[0]
	_bank(30, 100, 0)
	await _open(&"train")
	tap(&"train:infantry")
	deck.close_bar()
	deck.undo.push("House", 20.0, func() -> void: pass)
	_bank(130, 100, 0)
	await wait(0.5)
	expect(_queue(barracks) == 1 and undo_label() == "House", "a purchase takes the place of House on Undo: %s" % undo_label())
	await wait(0.3)
	tap(&"undo:last")
	await wait(0.3)
	expect(_queue(barracks) == 1 and undo_label() == "Warrior", "behind House waits %s" % undo_label())
	await wait(0.6)
	tap(&"undo:last")
	await wait(0.3)
	expect(_queue(barracks) == 0, "the Warrior bought late cannot be undone")
	deck.undo.clear()


## Three wait, each with its mark, and are paid in the order of the taps.
func _several_wait_in_order() -> void:
	var barracks: BuildingBase = _own(B.BARRACKS)[0]
	_bank(0, 0, 0)
	await _open(&"train")
	tap(&"train:infantry")
	tap(&"train:villager")
	expect(card(&"train:villager").kept and card(&"train:infantry").kept, "the second tap put the first one out")
	_bank(50, 0, 0)
	await wait(0.5)
	expect(_queue(barracks) + _queue(tc) == 0, "the later one took the food the first one waits for")
	_bank(60, 20, 0)
	await wait(0.5)
	expect(_queue(barracks) == 1 and _queue(tc) == 0 and card(&"train:villager").kept, "the first one is not first")
	_bank(0, 0, 0)
	await wait(0.5)
	tap(&"undo:last")
	await wait(0.25)
	expect(not card(&"train:villager").kept, "Undo does not take it back: %s" % undo_label())
	_bank(500, 500, 0)
	await wait(0.5)
	expect(_queue(tc) == 0, "a tap taken back was carried out")
	_bank(0, 0, 0)
	deck.close_bar()
	await _open(&"build")
	for id: StringName in [&"build:house", &"build:farm", &"build:camp", &"build:barracks"]:
		tap(id)
	expect(card(&"build:camp").kept and not card(&"build:barracks").kept and "wait already" in line(), "the fourth: %s" % line())
	expect(card(&"town:homes").kept, "Homes does not show the House that waits")
	await wait(0.5)
	tap(&"undo:last")
	await wait(0.25)
	expect(not card(&"build:camp").kept and card(&"build:farm").kept, "Undo does not forget the last one alone")
	deck.undo.clear()
	main._on_cancel_queue_requested(barracks, 0)
	deck.close_bar()


func _barracks_waits() -> void:
	for old: BuildingBase in _own(B.BARRACKS):
		main._player_buildings[0].erase(old)
		old.free()
	_bank(0, 40, 0)
	await _open(&"train")
	tap(&"train:infantry")
	expect(card(&"train:infantry").kept and line().begins_with("Barracks: 60 more wood"), "a missing building does not wait: %s" % line())
	deck.close_bar()
	deck.undo.clear()
	await wait(0.3)
	touch(1, center(&"pad:train"), true)
	await wait(0.1)
	tap(&"train:infantry")
	touch(1, center(&"pad:train"), false)
	expect(deck.bar_name == &"" and line().begins_with("Barracks: 60 more wood"), "the answer goes with the bar: %s" % line())
	_bank(0, 200, 0)
	await wait(0.5)
	expect(_own(B.BARRACKS).size() == 1, "%d Barracks" % _own(B.BARRACKS).size())
	_own(B.BARRACKS)[0].complete_instantly()
	deck.undo.clear()


## The price comes while raiders leave no safe place: it is placed when they are gone.
func _raiders_are_there() -> void:
	await _open(&"build")
	_bank(0, 10, 0)
	var before: int = _own(B.HOUSE).size()
	tap(&"build:house")
	expect(card(&"build:house").kept, "a House without wood does not wait: %s" % line())
	var raiders: Array[Node2D] = []
	for beside: Vector2i in [Vector2i(9, 0), Vector2i(-7, 0), Vector2i(0, 9), Vector2i(0, -7)]:
		var raider: UnitBase = place(UnitData.UnitType.INFANTRY, 1, map.tile_to_world(tc_tile() + beside))
		raider.set_physics_process(false)
		raider.set_process(false)
		raiders.append(raider)
	await wait(0.3)
	_bank(0, 200, 0)
	await wait(0.5)
	expect(_own(B.HOUSE).size() == before and card(&"build:house").kept and line() == "House waits: enemies are near.", "beside raiders %d are built: '%s'" % [_own(B.HOUSE).size() - before, line()])
	remove(raiders)
	(main.deck_orders.handlers[&"field"] as FieldOrders)._raid = {}
	await wait(2.0)
	expect(_own(B.HOUSE).size() == before + 1 and not card(&"build:house").kept, "they are gone, and %d are built: '%s'" % [_own(B.HOUSE).size() - before, line()])
	_own(B.HOUSE).back().complete_instantly()
	deck.undo.clear()


func _a_hold_does_not_wait() -> void:
	_bank(0, 0, 0)
	await _open(&"train")
	await hold(&"train:infantry", 0.6)
	expect(not card(&"train:infantry").kept and "needs" in line(), "a hold is remembered: %s" % line())


func _forgotten() -> void:
	_bank(0, 0, 0)
	var kept := KeptTap.new(deck, &"train:villager", "Villager", {"food": 50})
	expect(kept.advance(KeptTap.SECONDS * 2.0, {"food": 60}) == &"" and kept.id != &"", "its time runs while it waits behind another")
	expect(kept.advance(KeptTap.SECONDS - 1.0) == &"" and kept.id != &"", "forgotten too soon")
	expect(kept.advance(2.0) == &"" and kept.id == &"" and deck.undo.size() == 0, "never forgotten")
	# A Town Center whose builder is still walking.
	var way: Array = [INF]
	var far := KeptTap.new(deck, &"build:town_center", "Town Center", {"wood": 400}, 120.0, {}, func() -> float: return way[0])
	var promised: Dictionary = {}
	expect(far.advance(119.0, promised) == &"" and far.id != &"" and promised.is_empty(), "on the way it holds back %s" % promised)
	way[0] = 0.0
	expect(far.advance(5.0, promised) == &"" and line() == "Town Center: 400 more wood" and promised == {"wood": 400}, "he is there: %s, %s" % [line(), promised])
	far.advance(KeptTap.SECONDS - 1.0)
	expect(far.id != &"", "it has not its full time for the price")
	far.advance(2.0)
	expect(far.id == &"", "it waits for its price without an end")
	far = KeptTap.new(deck, &"build:town_center", "Town Center", {"wood": 400}, 120.0, {}, func() -> float: return INF)
	far.advance(121.0)
	expect(far.id == &"" and deck.undo.size() == 0, "a builder who never arrives waits without an end")


func _own_bar_of_a_building() -> void:
	_bank(0, 0, 0)
	map.selection_mgr.select_single(tc)
	await wait(0.4)
	var scout: StringName = &"building:make_1"
	tap(scout)
	expect(card(scout).kept, "the building's own card does not wait: %s" % line())
	map.selection_mgr.deselect_all()
	_bank(500, 0, 0)
	await wait(0.5)
	expect(tc.get_production_queue().queue == [U.SCOUT], "the Town Center trains %s" % [tc.get_production_queue().queue])
	main._on_cancel_queue_requested(tc, 0)
	deck.undo.clear()


func _houses_and_farms() -> void:
	while own_villagers().size() < 10:
		spawn(U.VILLAGER, 0, Vector2i(4, 4))
	GameManager.players[0]["max_population"] = 200
	GameManager.players[0]["population_cap"] = 30
	_bank(1000, 2000, 0)
	await _open(&"build")
	Engine.time_scale = 1.0  # None of them may be finished before its Undo.
	for kind: Array in [[&"build:farm", B.FARM], [&"build:house", B.HOUSE]]:
		var before: int = _own(kind[1]).size()
		for turn: int in 3:
			tap(kind[0])
			await wait(0.12)
		expect(_own(kind[1]).size() == before + 3, "three quick taps on %s built %d" % [kind[0], _own(kind[1]).size() - before])
		for turn: int in 3:
			await wait(0.5)
			tap(&"undo:last")
			await frames(2)
			expect(_own(kind[1]).size() == before + 2 - turn, "Undo %d of %s leaves %d" % [turn + 1, kind[0], _own(kind[1]).size() - before])
	Engine.time_scale = speed


func _full() -> void:
	var limit: int = GameManager.get_player_population_limit(0)
	GameManager.players[0]["population_cap"] = limit
	await _open(&"build")
	expect(card(&"build:house").look == DeckCard.Look.GREY and card(&"build:house").note == "Full", "a House looks useful at the limit")
	expect(not card(&"town:homes").plus, "Homes keeps its plus")
	var before: int = _own(B.HOUSE).size()
	tap(&"town:homes")
	expect(line() != "" and _own(B.HOUSE).size() == before, "at the limit: %s" % line())
	GameManager.players[0]["population_cap"] = 40


func _x_of(id: StringName) -> Vector2:
	return card(id).get_global_rect().position


## Every upgrade of the game has one place, and only one.
func _each_upgrade_has_its_line() -> void:
	var listed: Array = []
	for id: StringName in UpgradeOrders.LINES:
		listed.append_array(UpgradeOrders.LINES[id])
	var all: Array = TechData.RESEARCH_DEFS.map(func(each: Dictionary) -> String: return each["id"])
	listed.append("stone_keep")  # In the Tower's own bar.
	listed.sort()
	all.sort()
	expect(listed == all, "the lines have %s, the game %s" % [listed, all])


## The same places in every state a line can be in.
func _upgrades_stand_still() -> void:
	const MEN := &"upgrades:warriors"
	const ATTACK := &"upgrades:attack"
	var ids: Array = UpgradeOrders.LINES.keys()
	GameManager.players[0]["age"] = 2
	GameManager.researched_upgrades[0] = []
	for old: BuildingBase in _own(B.BLACKSMITH):
		main._player_buildings[0].erase(old)
		old.free()
	var men: Array = [spawn(U.INFANTRY, 0, Vector2i(5, 3)), spawn(U.INFANTRY, 0, Vector2i(5, 4))]
	_bank(5000, 5000, 5000)
	await _open(&"upgrades")
	var places: Array = ids.map(_x_of)
	expect(card(&"town:age").caption == "Upgrades", "the chip says %s in Age II" % card(&"town:age").caption)
	expect(card(MEN).star, "no star for the Warriors")
	expect(card(ATTACK).plus and card(ATTACK).cost == BuildingData.get_building_cost(B.BLACKSMITH, 0), "without a Smithy the card says %s, %s" % [card(ATTACK).note, card(ATTACK).cost])
	tap(ATTACK)
	expect(_own(B.BLACKSMITH).size() == 1, "a tap builds no Smithy: %s" % line())
	main.deck_orders.refresh()
	tap(&"upgrades:armor")
	expect(_own(B.BLACKSMITH).size() == 1, "a second Smithy")
	_own(B.BLACKSMITH)[0].complete_instantly()
	await wait(0.9)
	tap(ATTACK)
	expect(GameManager.find_researching_building(0, "forging") != null, "the upgrade did not start: %s" % line())
	main.deck_orders.refresh()
	await _second_upgrade_waits()
	_own(B.BLACKSMITH)[0].advance_research(200.0)
	main.deck_orders.refresh()
	expect(card(ATTACK).look == DeckCard.Look.GREY and card(ATTACK).cost.is_empty(), "a finished one is not dim")
	_bank(0, 0, 0)
	await wait(0.9)
	tap(ATTACK)
	expect(line().ends_with("with Age III"), "a tap on a finished one: %s" % line())
	expect(not card(&"upgrades:riders").visible, "a later one is there already")
	tap(&"upgrades:armor")
	expect(card(&"upgrades:armor").kept, "an upgrade does not wait: %s" % line())
	_bank(1000, 0, 1000)
	await wait(0.5)
	expect(GameManager.find_researching_building(0, "scale_mail") != null, "the waiting upgrade does not start")
	_own(B.BLACKSMITH)[0].advance_research(200.0)
	GameManager.players[0]["age"] = 3
	main.deck_orders.refresh()
	expect(_x_of(ATTACK) == places[ids.find(ATTACK)] and not card(ATTACK).cost.is_empty(), "the next step is not where the first one was")
	_bank(5000, 5000, 5000)
	tap(ATTACK)
	expect(GameManager.find_researching_building(0, "iron_casting") == null, "a tap meant for the finished one bought the next")
	expect(ids.map(_x_of) == places, "the cards moved")
	GameManager.players[0]["age"] = 2
	remove(men)
	deck.close_bar()
	deck.undo.clear()


## The Smithy works on Attack: Armor waits its turn, paid only then, and a second
## tap takes it back.
func _second_upgrade_waits() -> void:
	const ARMOR := &"upgrades:armor"
	var before: Dictionary = ResourceManager.get_all_resources(0)
	tap(ARMOR)
	main.deck_orders.refresh()
	expect(card(ARMOR).kept and ResourceManager.get_all_resources(0) == before, "it does not wait: %s" % line())
	await wait(0.5)
	expect(card(ARMOR).kept, "it waited half a second only")
	tap(ARMOR)
	main.deck_orders.refresh()
	expect(not card(ARMOR).kept and not _orders.is_kept(ARMOR), "a second tap does not take it back")
	await wait(0.5)
	tap(ARMOR)
	_own(B.BLACKSMITH)[0].advance_research(200.0)
	await wait(0.5)
	expect(GameManager.has_research(0, "forging") and _own(B.BLACKSMITH)[0].research_id == "scale_mail", "its turn came and the Smithy works on '%s'" % _own(B.BLACKSMITH)[0].research_id)
	expect(not card(ARMOR).kept, "it still waits")
	main._on_building_action_requested(_own(B.BLACKSMITH)[0], BuildingBase.CANCEL_RESEARCH_ACTION)
	deck.undo.clear()


## In a fight Undo is an arrow only, and its first tap says what it takes back: the upgrade
## that waits, and its mark goes with it. Tapping the card again takes the entry off Undo.
func _undo_of_a_waiting_upgrade() -> void:
	const ARMOR := &"upgrades:armor"
	_bank(0, 0, 0)
	GameManager.players[0]["age"] = 2
	GameManager.researched_upgrades[0] = []
	await _open(&"upgrades")
	await wait(0.5)
	tap(ARMOR)
	expect(card(ARMOR).kept and undo_label().ends_with(", waiting") and deck.undo.size() == 1, "it waits as '%s'" % undo_label())
	await wait(0.6)
	deck._undo_words_left = 0.0
	deck._place_undo(true)
	tap(&"undo:last")
	expect(card(ARMOR).kept and line().begins_with("Tap again to undo: Armor"), "the bare arrow says: '%s'" % line())
	await wait(0.4)
	tap(&"undo:last")
	main.deck_orders.refresh()
	expect(not card(ARMOR).kept and deck.undo.size() == 0, "Undo leaves the mark on the card")
	await wait(0.5)
	tap(ARMOR)
	await wait(0.5)
	tap(ARMOR)
	expect(not card(ARMOR).kept and deck.undo.size() == 0, "taken back on the card, Undo still offers '%s'" % undo_label())
	deck.close_bar()


## An order on the map puts the bar away: the price comes later all the same.
func _tools_wait_without_their_bar() -> void:
	const TOOLS := &"upgrades:tools"
	GameManager.players[0]["age"] = 2
	GameManager.researched_upgrades[0] = []
	if _own(B.RESOURCE_CAMP).is_empty():
		_stand(B.RESOURCE_CAMP)
	_bank(0, 0, 0)
	await _open(&"upgrades")
	await wait(0.8)
	tap(TOOLS)
	expect(card(TOOLS).kept, "Tools do not wait: %s" % line())
	deck.close_bar()
	_bank(1000, 1000, 1000)
	await wait(0.5)
	expect(GameManager.find_researching_building(0, "tools") != null, "their price came and nobody works on them")
	for camp: BuildingBase in _own(B.RESOURCE_CAMP):
		camp.clear_research()
	deck.undo.clear()


func _age_waits() -> void:
	GameManager.players[0]["age"] = 1
	_bank(0, 0, 0)
	await _open(&"upgrades")
	tap(&"upgrades:age:raiders")
	expect(card(&"upgrades:age:raiders").kept and not card(&"upgrades:age:settlers").kept, "the next age does not wait: %s" % line())
	_bank(5000, 5000, 5000)
	await wait(0.5)
	expect(GameManager.get_age_up_state(0).get("building", tc).research_id == "age_2_raiders", "the kept tap started %s" % tc.research_id)
	deck.close_bar()


## The next age waits without an end: what is tapped after it does not wait for it.
func _age_holds_up_nobody() -> void:
	tc.clear_research()
	GameManager.players[0]["age"] = 1
	_bank(0, 0, 0)
	await _open(&"upgrades")
	tap(&"upgrades:age:raiders")
	await _open(&"train")
	_bank(0, 0, 0)
	tap(&"train:villager")
	expect(card(&"train:villager").kept, "the Villager does not wait: %s" % line())
	var before: int = _queue(tc)
	_bank(300, 0, 0)
	await wait(0.5)
	expect(_queue(tc) == before + 1 and not card(&"train:villager").kept, "a waiting age holds up the Villager")
	expect(_orders.is_kept(&"upgrades:age:raiders"), "and waits no longer itself")
	deck.undo.clear()
	# An older tap still comes first, but whoever taps again with the money there buys.
	_bank(0, 0, 0)
	await wait(0.3)
	_rest()
	_bank(0, 0, 0)
	tap(&"train:infantry")
	tap(&"train:villager")
	_bank(55, 0, 0)
	await wait(0.5)
	expect(card(&"train:villager").kept, "the later one was paid first: %s, %s, queue %d, Warrior waits %s" % [line(), ResourceManager.get_all_resources(0), _queue(tc), _orders.is_kept(&"train:infantry")])
	before = _queue(tc)
	tap(&"train:villager")
	expect(_queue(tc) == before + 1 and card(&"train:villager").kept, "a second tap with the money there: %s" % line())
	deck.undo.clear()
	deck.close_bar()


## Age II, a Barracks and a Smithy that has done nothing yet.
func _ready_smithy() -> BuildingBase:
	GameManager.players[0]["age"] = 2
	GameManager.players[0]["population_cap"] = 60
	GameManager.researched_upgrades[0] = []
	for kind: int in [B.BARRACKS, B.BLACKSMITH]:
		if _own(kind).is_empty():
			_stand(kind)
	for building: BuildingBase in _own(B.BLACKSMITH) + [tc]:
		building.clear_research()
	while _queue(tc) > 0:
		main._on_cancel_queue_requested(tc, 0)
	deck.undo.clear()
	_rest()
	_bank(0, 0, 0)
	return _own(B.BLACKSMITH)[0]


## Attack lacks gold. Whoever costs none waits for the food and wood alone.
func _waits_for_its_own_price_only() -> void:
	_ready_smithy()
	_bank(40, 0, 0)
	await _open(&"upgrades")
	tap(&"upgrades:attack")
	await _open(&"train")
	tap(&"train:infantry")
	tap(&"train:villager")
	expect(line() == "Villager after 2 others: 160 more food", "behind Attack and a Warrior: %s" % line())
	var before: int = _queue(tc)
	_bank(210, 0, 0)
	await wait(0.5)
	expect(_queue(tc) == before + 1 and _orders.is_kept(&"upgrades:forging") and _orders.is_kept(&"train:infantry"), "the food is there and the Villager waits for gold or wood: %s, queue %d, %s wait" % [ResourceManager.get_all_resources(0), _queue(tc) - before, _orders._waiting().map(func(each: KeptTap) -> StringName: return each.id)])
	_bank(0, 0, 0)
	await _open(&"build")
	tap(&"build:house")
	expect(card(&"build:house").kept and not "gold" in line() and not "food" in line(), "a House behind them: %s" % line())
	deck.undo.clear()
	# Hire is bought now or not at all, whatever else waits.
	await _open(&"train")
	tap(&"train:infantry")
	tap(&"train:hire")
	expect(not _orders.is_kept(&"train:hire") and _orders.is_kept(&"train:infantry") and line().begins_with("Hire costs "), "Hire waits: %s" % line())
	_bank(0, 0, main.hire.price(0))
	tap(&"train:hire")
	expect(main.hire.state()["coming"].size() == 1, "Hire waits for a Warrior's food: %s" % line())
	deck.undo.clear()
	deck.close_bar()


## Attack and Armor tapped without money: while the Smithy works on Attack, the
## time of Armor stands still and its price is anyone's. Then it waits like others.
func _waits_while_its_building_is_busy() -> void:
	const ARMOR := &"upgrades:scale_mail"
	var smithy: BuildingBase = _ready_smithy()
	await _open(&"upgrades")
	tap(&"upgrades:attack")
	tap(&"upgrades:armor")
	Engine.time_scale = 1.0  # Attack must not be done before the test says so.
	_bank(100, 0, 50)
	await wait(0.5)
	expect(smithy.research_id == "forging" and _orders.is_kept(ARMOR), "the Smithy works on '%s'" % smithy.research_id)
	_orders._tap_kept(KeptTap.SECONDS + 5.0)
	expect(_orders.is_kept(ARMOR), "Armor gives up while the Smithy is busy: %s" % line())
	await _open(&"train")
	_bank(40, 0, 0)
	var before: int = _queue(tc)
	tap(&"train:villager")
	expect(line() == "Villager: 10 more food", "Armor cannot use the food yet: %s" % line())
	_bank(60, 0, 0)
	await wait(0.5)
	expect(_queue(tc) == before + 1, "the Villager waits behind a busy Smithy")
	_bank(0, 0, 0)
	smithy.advance_research(200.0)
	await wait(0.5)
	expect(line().ends_with(": 100 more food and 50 more gold") and _orders.is_kept(ARMOR), "the Smithy is free, the money gone: %s" % line())
	_orders._tap_kept(KeptTap.SECONDS - 2.0)
	expect(_orders.is_kept(ARMOR), "Armor has not its full time")
	# Now it is the older one again.
	tap(&"train:villager")
	_bank(90, 0, 50)
	await wait(0.5)
	expect(_orders.is_kept(&"train:villager"), "the later one took the food of Armor")
	_bank(110, 0, 50)
	await wait(0.5)
	expect(smithy.research_id == "scale_mail", "its price came and the Smithy works on '%s'" % smithy.research_id)
	Engine.time_scale = speed
	deck.undo.clear()
	deck.close_bar()


## Nothing is paid for a building that is gone, and the tap ends after its time.
func _its_building_falls() -> void:
	const ARMOR := &"upgrades:scale_mail"
	var smithy: BuildingBase = _ready_smithy()
	_bank(100, 0, 50)
	await _open(&"upgrades")
	tap(&"upgrades:attack")
	await wait(0.3)
	tap(&"upgrades:armor")
	expect(smithy.research_id == "forging" and _orders.is_kept(ARMOR), "Armor does not wait: %s" % line())
	main._player_buildings[0].erase(smithy)
	smithy.free()
	_bank(500, 0, 500)
	await wait(0.5)
	expect(_orders.is_kept(ARMOR) and ResourceManager.get_resource(0, "gold") == 500, "paid without a Smithy")
	_orders._tap_kept(KeptTap.SECONDS)
	expect(not _orders.is_kept(ARMOR) and line().ends_with(" no longer waits"), "it waits for a Smithy that is gone: %s" % line())
	deck.undo.clear()
	deck.close_bar()


## Three wait. The second is taken back on its card: the third moves up, and a
## fourth has room.
func _one_in_the_middle_goes() -> void:
	const ARMOR := &"upgrades:scale_mail"
	var smithy: BuildingBase = _ready_smithy()
	_bank(100, 0, 50)
	await _open(&"upgrades")
	tap(&"upgrades:attack")
	await wait(0.3)
	tap(&"upgrades:armor")
	tap(&"upgrades:warriors")
	await _open(&"train")
	tap(&"train:villager")
	tap(&"train:villager")
	expect(card(&"train:villager").waits == 1 and "wait already" in line(), "a busy Smithy leaves room for a fourth: %s" % line())
	await _open(&"upgrades")
	await wait(0.6)
	tap(&"upgrades:warriors")
	expect(not card(&"upgrades:warriors").kept and card(&"upgrades:armor").kept, "the second tap takes back the wrong one")
	await _open(&"train")
	var before: int = _queue(tc)
	_bank(60, 0, 0)
	await wait(0.5)
	expect(_queue(tc) == before + 1 and _orders.is_kept(ARMOR), "the third does not move up: %s" % line())
	await wait(0.5)
	tap(&"undo:last")  # The Villager.
	await wait(0.5)
	tap(&"undo:last")
	await wait(0.3)
	expect(not _orders.is_kept(ARMOR), "Undo leaves Armor: %s" % undo_label())
	smithy.clear_research()
	deck.undo.clear()
	deck.close_bar()


## A save knows nothing of them: no price is gone and no shadow left.
func _a_save_leaves_them_out() -> void:
	var smithy: BuildingBase = _ready_smithy()
	_bank(100, 0, 50)
	await _open(&"upgrades")
	tap(&"upgrades:attack")
	await wait(0.3)
	tap(&"upgrades:armor")
	await _open(&"train")
	tap(&"train:villager")
	expect(smithy.research_id == "forging" and _orders._waiting().size() == 2, "%d wait" % _orders._waiting().size())
	_bank(30, 40, 20)
	await save_and_reload()
	_orders = main.deck_orders
	_rest()
	_orders.refresh()
	expect(_orders._waiting().is_empty() and undo_label() == "", "after a load wait %d, Undo %s" % [_orders._waiting().size(), undo_label()])
	expect(ResourceManager.get_resource(0, "food") >= 30 and GameManager.find_researching_building(0, "forging") != null, "the load lost something: %s" % ResourceManager.get_all_resources(0))
	_bank(1000, 1000, 1000)
	var before: int = _queue(tc)
	await wait(0.5)
	expect(_queue(tc) == before, "a tap from before the save was carried out")


## Age II came while the bar was open: its cards stand where the map was.
func _cards_that_come_are_deaf() -> void:
	const FARMS := &"upgrades:farms"
	GameManager.players[0]["age"] = 1
	_bank(5000, 5000, 5000)
	await _open(&"upgrades")
	await wait(0.3)
	expect(not card(FARMS).is_visible_in_tree(), "Farms is there in Age I")
	GameManager.players[0]["age"] = 2
	main.deck_orders.refresh()
	await frames(2)
	var before: Dictionary = ResourceManager.get_all_resources(0)
	expect(card(FARMS).is_visible_in_tree() and not deck.covers(card(FARMS).get_global_rect().get_center()), "a card that has only just come takes touches")
	tap_at(card(FARMS).get_global_rect().get_center())
	expect(ResourceManager.get_all_resources(0) == before, "a tap meant for the map bought something: %s" % line())
	await wait(0.4)
	expect(deck.covers(card(FARMS).get_global_rect().get_center()), "it takes no touches after 0.4 s")
	tap(FARMS)
	expect(ResourceManager.get_all_resources(0) != before, "Farms stays deaf: %s" % line())
	deck.close_bar()
	# Whoever opens the bar after the age came does not wait.
	GameManager.players[0]["age"] = 1
	await _open(&"upgrades")
	deck.close_bar()
	GameManager.players[0]["age"] = 2
	await _open(&"upgrades")
	before = ResourceManager.get_all_resources(0)
	tap(&"upgrades:archers")
	expect(ResourceManager.get_all_resources(0) != before, "a bar that has just opened is deaf: %s" % line())
	deck.close_bar()
	deck.undo.clear()


func _meet_while_they_run() -> void:
	var men: Array = []
	var far: Vector2 = tc.global_position + Vector2(1400, 0)
	for index: int in 4:
		men.append(place(U.INFANTRY, 0, far + Vector2(index * 30, 0)))
	for man: UnitBase in men:
		man.command_move(tc.global_position + Vector2(200, 60))
	await frames(3)
	expect(main.rally_mode.is_army_running_home(), "they do not run home")
	await _open(&"train")
	tap(&"train:meet")
	await wait(0.9)
	expect(main.rally_mode.mode == RallyMode.Mode.ARMY, "Meet does not do what it says while the army runs")
	main.rally_mode.set_mode(RallyMode.Mode.TOWN)
	main.rally_mode.mode = RallyMode.Mode.ARMY
	main.rally_mode._next_tick = 0
	main.rally_mode.tick()
	expect(main.rally_mode.mode == RallyMode.Mode.TOWN, "a run home no longer brings the new ones home")
	remove(men)
	deck.close_bar()


## The place of a card that has just gone is not yet the map's.
func _place_of_undo() -> void:
	deck.undo.clear()
	await wait(0.8)
	var soldier: UnitBase = spawn(U.INFANTRY, 0, Vector2i(5, 3))
	map.selection_mgr.select_single(soldier)
	soldier.command_stop()
	deck.undo.push("House", 5.0, func() -> void: pass)
	await wait(0.5)
	var at: Vector2 = center(&"undo:last")
	var order: int = soldier.get_command_generation()
	tap_at(at)
	tap_at(at)
	expect(not card(&"undo:last").is_visible_in_tree() and soldier.get_command_generation() == order, "the second tap on Undo marched the army")
	expect(deck.owns_point(at), "the place is the map's at once")
	await wait(0.8)
	expect(not deck.owns_point(at), "the place never comes back to the map")
	tap_at(at)
	expect(soldier.get_command_generation() != order, "the map takes no tap there later")
	remove([soldier])


## Skip moves with the bar and goes when it is pressed: neither lets a tap through.
func _place_of_skip() -> void:
	var soldier: UnitBase = spawn(U.INFANTRY, 0, Vector2i(5, 3))
	map.selection_mgr.select_single(soldier)
	soldier.command_stop()
	main._guided_opening_active = true
	main._guided_stage = GuidedStart.Stage.VILLAGERS
	main.deck_orders.handlers[&"start"]._villagers_goal = own_villagers().size() + 3
	deck.open_bar(&"train")
	await wait(0.8)
	expect(card(LessonPlate.BUTTON).is_visible_in_tree(), "no lesson")
	var order: int = soldier.get_command_generation()
	var above: Vector2 = center(LessonPlate.BUTTON)
	deck.close_bar()
	expect(not card(LessonPlate.BUTTON).get_global_rect().has_point(above), "Skip does not move with the bar")
	tap_at(above)
	expect(soldier.get_command_generation() == order, "a tap where Skip has just been marched the army")
	await wait(0.8)
	var at: Vector2 = center(LessonPlate.BUTTON)
	for turn: int in 4:
		tap_at(at)
		await wait(0.1)
	expect(not card(LessonPlate.BUTTON).is_visible_in_tree() and soldier.get_command_generation() == order, "taps on Skip marched the army")
	remove([soldier])
