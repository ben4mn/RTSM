extends "res://tools/deck_fixture.gd"
## What the player sees and touches of the plans, of Hire and of loot.

const B := BuildingData.BuildingType
const RAIDERS := &"upgrades:age:raiders"
const SETTLERS := &"upgrades:age:settlers"
const HIRE := &"train:hire"
## The opened Duo, iPhone 17 and 15 inside the notch, and an old small one.
const SCREENS: Array[Vector2] = [Vector2(844, 651), Vector2(750, 393), Vector2(727, 371), Vector2(727, 318), Vector2(633, 357)]


func run_cases() -> void:
	case_name = "deck_choices"
	_places()
	await _one_slide()
	await _the_other_goes_quiet()
	await _held_card()
	await _the_card_changes_under_the_slide()
	await _plan_waits()
	await _hire_not_yet()
	await _reached()
	await _hire()
	await _hire_refused()
	_hire_spoken()
	await _hire_waits_for_gold()
	await _kept_hire_under_the_finger()
	await _hired_where_the_fight_is()
	await _rival_plan()
	_easy_rival()
	_words()
	_one_number()
	await _bargain()
	await _town_waits()
	await _pause_card()


func _places() -> void:
	ResourceManager._player_resources[0]["food"] = 10
	deck.open_bar(&"upgrades")
	for screen_size: Vector2 in SCREENS:
		deck.apply_layout(Rect2(Vector2.ZERO, screen_size))
		main.deck_orders.refresh()
		var heading: Control = (deck.panel(&"upgrades") as UpgradesBar)._heading
		var one: Rect2 = card(RAIDERS).get_global_rect()
		var other: Rect2 = card(SETTLERS).get_global_rect()
		expect(minf(one.size.x, other.size.x) >= 47.9 and minf(one.size.y, other.size.y) >= 47.9, "%s: too small, %s" % [screen_size, one])
		expect(other.position.x - one.end.x >= 5.9 and heading.get_global_rect().end.y <= one.position.y + 0.1, "%s: %s, %s, %s" % [screen_size, heading.get_global_rect(), one, other])
		for id: StringName in [RAIDERS, SETTLERS]:
			for text: String in [card(id).caption] + DeckCard.break_text(card(id).note, one.size.x - 6.0, DeckCard.TEXT_MIN) + DeckCard.break_text("Ready in 40 s", one.size.x - 6.0, DeckCard.TEXT_MIN):
				expect(DeckCard._text_width(text, DeckCard.TEXT_MIN) * 0.8 <= one.size.x - 6.0, "%s: %s is cut" % [screen_size, text])
		expect(card(RAIDERS).cost == GameManager.get_age_up_cost(0, 2) and not card(RAIDERS).missing.is_empty(), "the price of Raiders: %s" % card(RAIDERS).cost)
	expect(card(RAIDERS).accessibility_name == "Raiders, 2 Riders, triple loot" and SpokenCard.describe(card(RAIDERS)).begins_with("%d food" % GameManager.get_age_up_cost(0, 2)["food"]), "a reader hears %s, %s" % [card(RAIDERS).accessibility_name, SpokenCard.describe(card(RAIDERS))])
	deck.apply_layout(Rect2(Vector2.ZERO, Vector2(get_viewport().get_visible_rect().size)))
	deck.close_bar()


## The thumb lands on Age up, slides onto a card and lifts: that plan runs and
## the map is back.
func _one_slide() -> void:
	give(2000)
	await wait(0.45)
	var from: Vector2 = center(&"town:age")
	touch(0, from, true)
	await frames(2)
	var heading: Vector2 = (deck.panel(&"upgrades") as UpgradesBar)._heading.get_global_rect().get_center()
	move(0, from, heading)
	touch(0, heading, false)
	expect(GameManager.get_age_up_state(0).is_empty(), "the heading bought an age")
	await wait(0.45)
	deck.close_bar()
	await wait(0.45)
	touch(0, from, true)
	await frames(2)
	var to: Vector2 = center(RAIDERS)
	move(0, from, to)
	expect(card(RAIDERS).is_lent() and not card(SETTLERS).is_lent(), "the card under the finger does not light up")
	touch(0, to, false)
	expect(tc.research_id == "age_2_raiders" and deck.bar_name == &"", "one slide started %s, the bar is %s" % [tc.research_id, deck.bar_name])
	expect(Plans.describe("raiders")["line"] in line(), "it says %s" % line())


func _the_other_goes_quiet() -> void:
	var place: Rect2
	deck.open_bar(&"upgrades")
	await wait(0.25)
	place = card(RAIDERS).get_global_rect()
	expect(card(RAIDERS).ring >= 0.0 and card(RAIDERS).need.begins_with("Ready in ") and card(RAIDERS).cost.is_empty(), "the chosen one says %s" % card(RAIDERS).need)
	expect(card(SETTLERS).look == DeckCard.Look.GREY and card(SETTLERS).cost.is_empty() and card(SETTLERS).ring < 0.0, "the other one is not quiet")
	tap(SETTLERS)
	expect(tc.research_id == "age_2_raiders", "a tap on the other one changed the plan")
	expect(card(SETTLERS).accessibility_name.ends_with("not chosen") and card(RAIDERS).accessibility_name == "Raiders, 2 Riders, triple loot", "a reader hears %s" % card(SETTLERS).accessibility_name)
	await wait(0.45)
	tap(&"undo:last")
	main.deck_orders.refresh()
	expect(tc.research_id == "" and card(SETTLERS).look == DeckCard.Look.GOLD and card(RAIDERS).get_global_rect() == place, "Undo does not bring both back")


func _held_card() -> void:
	await hold(SETTLERS, 0.5)
	expect(line() == Plans.describe("settlers")["line"] and tc.research_id == "", "a held card says %s" % line())


func _hire_not_yet() -> void:
	deck.open_bar(&"train")
	await wait(0.25)
	expect(not card(HIRE).visible and not deck.covers(center(HIRE)), "the empty place of Hire takes touches in the first age")
	deck.close_bar()


func _reached() -> void:
	deck.open_bar(&"upgrades")
	await wait(0.25)
	tap(RAIDERS)
	tc.advance_research(100.0)
	main.deck_orders.refresh()
	expect(not card(RAIDERS).visible and card(&"upgrades:warriors").visible, "after the age the bar still asks for the old one")
	deck.close_bar()


func _hire() -> void:
	if main._player_buildings[0].filter(func(one: BuildingBase) -> bool: return one.building_type == B.BARRACKS).is_empty():
		main._spawn_building(B.BARRACKS, 0, free_tile(tc_tile() + Vector2i(7, 5))).complete_instantly()
	give(1000)
	deck.undo.clear()
	deck.open_bar(&"train")
	await wait(0.25)
	var gold: int = ResourceManager.get_resource(0, "gold")
	expect(card(HIRE).visible and card(HIRE).fresh and card(HIRE).cost == {"gold": Hire.BASE_PRICE}, "the new card costs %s" % card(HIRE).cost)
	tap(HIRE)
	tap(HIRE)
	expect(card(HIRE).badge == "2" and card(HIRE).cost["gold"] == Hire.BASE_PRICE + 2 * Hire.PRICE_STEP and deck.undo.size() == 2, "two taps: %s on their way, %s, %d to undo" % [card(HIRE).badge, card(HIRE).cost, deck.undo.size()])
	expect(line().begins_with("Hire: %d gold again in " % (Hire.BASE_PRICE + Hire.PRICE_STEP)), "after a hire it says %s" % line())
	await wait(0.45)
	expect(undo_label() == "Hire", "Undo says %s" % undo_label())
	tap(&"undo:last")
	main.deck_orders.refresh()
	expect(card(HIRE).badge == "1" and ResourceManager.get_resource(0, "gold") == gold - Hire.BASE_PRICE, "Undo: %s on their way" % card(HIRE).badge)
	await hold(HIRE, 1.2)
	expect(main.hire.hired[0] + main.hire.state()["coming"].size() == 1 and "%d gold again in" % Hire.BASE_PRICE in line(), "a held card hired or said %s" % line())
	await step(Hire.ARRIVAL_SECONDS + 0.5)
	main.deck_orders.refresh()
	expect(card(HIRE).badge == "" and main.hire.hired[0] == 1 and undo_label() == "", "he did not come, or can still be undone")
	expect(HireOrders.line(main.deck_orders.handlers[&"train"]._hire.describe(), 1000, 0) == "", "the line goes on about a price that is up")


func _hire_refused() -> void:
	var room: int = GameManager.players[0]["population_cap"]
	var most: int = GameManager.players[0]["max_population"]
	GameManager.players[0]["population_cap"] = 1
	var gold: int = ResourceManager.get_resource(0, "gold")
	main.deck_orders.refresh()
	expect(card(HIRE).look == DeckCard.Look.GREY and card(HIRE).note == "No room", "without a House: %s" % card(HIRE).note)
	tap(HIRE)
	expect(line() == "Build a House first" and ResourceManager.get_resource(0, "gold") == gold, "refused with %s" % line())
	GameManager.players[0]["population_cap"] = room
	GameManager.players[0]["max_population"] = most


## The kept tap is carried out at the price there is then.
func _hire_waits_for_gold() -> void:
	main.hire._steps[0] = 1
	main.hire._fall_left[0] = 2.0
	ResourceManager._player_resources[0]["gold"] = Hire.BASE_PRICE - 10
	main.deck_orders.refresh()
	tap(HIRE)
	expect(card(HIRE).kept and main.hire.state()["coming"].is_empty(), "the tap is not kept: %s" % line())
	main.deck_orders.refresh()
	expect(card(HIRE).cost == {"gold": Hire.BASE_PRICE + 2 * Hire.PRICE_STEP}, "one waits and the next costs %s" % card(HIRE).cost)
	ResourceManager._player_resources[0]["gold"] = Hire.BASE_PRICE
	main.deck_orders.refresh()
	await step(1.0)
	expect(main.hire.state()["coming"].is_empty(), "he came for less than his price")
	expect(await step_until(func() -> bool: return not main.hire.state()["coming"].is_empty(), 4.0), "the price fell and he did not come")
	deck.close_bar()


func _rival_plan() -> void:
	var field: FieldOrders = main.deck_orders.handlers[&"field"]
	field.notices._news.clear()
	GameManager.advance_age(1, "raiders")
	var told: Array = field.notices._news.filter(func(news: Dictionary) -> bool: return news["text"].ends_with("chose Raiders"))
	expect(told.size() == 1 and field.notices._news.size() == 1 and told[0]["rank"] == NoticeRules.PLAN, "his age is told as %s" % [field.notices._news.map(func(news: Dictionary) -> String: return news["text"])])
	var rules := NoticeRules.new()
	rules.offer("He chose", "attack", NoticeRules.PLAN)
	for second: int in 60:
		expect(rules.advance(1000, true, 2).is_empty(), "it comes over a fight")
	expect(rules.advance(200, false, 2).size() == 1, "after the fight nobody tells it")


func _words() -> void:
	expect(load("res://scripts/ui/hud.gd").plans_line("Wolf") == "You: Raiders · Wolf: Raiders", "the pause sheet says %s" % load("res://scripts/ui/hud.gd").plans_line("Wolf"))
	expect(RaidLoot.summary({"buildings": 5, "villagers": 1, "food": 10, "wood": 200, "gold": 100}) == "5 buildings, 1 villager, +310" and RaidLoot.summary({"food": 0}) == "", "the raids on the result")


## The plans make the pause card taller. On a low browser it still keeps clear
## of both edges.
func _pause_card() -> void:
	var hud: Node = main.get_node("HUD")
	hud._toggle_pause_overlay(true)
	await wait(0.1)
	expect((hud._pause_overlay.get_node("PauseMenu/PausePlans") as Label).visible, "the pause sheet leaves the plans out")
	for low: Vector2 in [Vector2(874, 338), Vector2(874, 402)]:
		hud._layout_pause_menu(low, Rect2(Vector2(59, 0), low - Vector2(118, 20)))
		var frame: Rect2 = (hud._pause_overlay.get_node("PauseFrame") as Control).get_rect()
		expect(frame.position.y >= 4.0 and frame.end.y <= low.y - 4.0, "%s: the pause card touches the edge, %s" % [low, frame])
	hud._toggle_pause_overlay(false)


## The age ends while a finger that slid to its plan rests there: the card that
## comes in its place is not his until he moves.
func _the_card_changes_under_the_slide() -> void:
	give(5000)
	if main._player_buildings[0].filter(func(one: BuildingBase) -> bool: return one.building_type == B.STABLE).is_empty():
		main._spawn_building(B.STABLE, 0, free_tile(tc_tile() + Vector2i(-9, 4))).complete_instantly()
	deck.open_bar(&"upgrades")
	await wait(0.25)
	tap(SETTLERS)
	deck.close_bar()
	await wait(0.45)
	var from: Vector2 = center(&"town:age")
	touch(0, from, true)
	await frames(2)
	var to: Vector2 = center(SETTLERS)
	move(0, from, to)
	expect(card(SETTLERS).is_lent(), "the finger is not on the plan")
	tc.advance_research(100.0)
	main.deck_orders.refresh()
	await wait(0.35)
	touch(0, to, false)
	expect(GameManager.get_player_age(0) == 2 and tc.research_id == "", "lifting there started %s" % tc.research_id)
	# Back to the first age for the cases that follow.
	GameManager.players[0]["age"] = 1
	GameManager.researched_upgrades[0] = []
	deck.close_bar()
	deck.undo.clear()
	main.deck_orders.refresh()
	await wait(0.3)


## It outlives other taps and the time after which those are forgotten.
func _plan_waits() -> void:
	var orders: DeckOrders = main.deck_orders
	ResourceManager._player_resources[0] = {"food": 0, "wood": 0, "gold": 0}
	deck.open_bar(&"upgrades")
	await wait(0.25)
	tap(RAIDERS)
	expect(line() == "Raiders: %d more food" % GameManager.get_age_up_cost(0, 2)["food"], "it says %s" % line())
	deck.close_bar()
	deck.open_bar(&"train")
	await wait(0.25)
	tap(&"train:villager")
	for other: int in 6:
		deck.undo.push("other", 1.0, func() -> void: pass)
	orders._tap_kept(KeptTap.SECONDS + 1.0)
	expect(not orders.is_kept(&"train:villager") and line() == "Villager no longer waits", "a tap that lapses says %s" % line())
	expect(orders.is_kept(RAIDERS), "the plan was forgotten")
	deck.undo.tick(2.0)
	expect(undo_label() == "Raiders, waiting", "Undo says %s" % undo_label())
	deck.undo.pop()
	expect(not orders.is_kept(RAIDERS), "Undo does not forget the plan")
	deck.close_bar()
	give(5000)


## The gold comes while a finger is down on the kept card: one man, one price.
func _kept_hire_under_the_finger() -> void:
	while main.hire.take_back() == "":
		pass
	main.hire._steps[0] = 0
	ResourceManager._player_resources[0]["gold"] = 0
	deck.open_bar(&"train")
	await wait(0.25)
	tap(HIRE)
	touch(0, center(HIRE), true)
	ResourceManager._player_resources[0]["gold"] = 1000
	main.deck_orders._tap_kept(0.2)
	touch(0, center(HIRE), false)
	expect(main.hire.state()["coming"].size() == 1 and ResourceManager.get_resource(0, "gold") == 1000 - Hire.BASE_PRICE, "one more press hired %d" % main.hire.state()["coming"].size())
	deck.close_bar()
	while main.hire.take_back() == "":
		pass


func _hire_spoken() -> void:
	var before: int = GameManager.players[0]["civilization"]
	GameManager.players[0]["civilization"] = CivilizationData.Civilization.VERDANT_LEAGUE
	main.deck_orders.refresh()
	expect(card(HIRE).accessibility_name == "Hire an Archer", "a reader hears %s" % card(HIRE).accessibility_name)
	GameManager.players[0]["civilization"] = before
	GameManager.current_state = GameManager.GameState.PAUSED
	main.deck_orders.refresh()
	expect(card(HIRE).note == "" and card(HIRE).look != DeckCard.Look.GREY, "in a pause Hire says %s" % card(HIRE).note)
	GameManager.current_state = GameManager.GameState.PLAYING
	# Neither a building nor room: card and answer name the same thing.
	var makers: Array = main._player_buildings[0].filter(func(one: BuildingBase) -> bool: return one.building_type in [B.BARRACKS, B.STABLE])
	var room: int = GameManager.players[0]["population_cap"]
	GameManager.players[0]["population_cap"] = 1
	for one: BuildingBase in makers:
		main._player_buildings[0].erase(one)
	var state: Dictionary = main.deck_orders.handlers[&"train"]._hire.describe()
	expect(state["note"] == "No Barracks" and state["refusal"] == Hire.NO_PLACE, "the card says %s, the answer %s" % [state["note"], state["refusal"]])
	main._player_buildings[0].append_array(makers)
	GameManager.players[0]["population_cap"] = room
	main.deck_orders.refresh()


## Enemies at a town: he comes out of its Town Center and stays there.
func _hired_where_the_fight_is() -> void:
	give(1000)
	var enemy: UnitBase = spawn(UnitData.UnitType.INFANTRY, 1, Vector2i(5, 5))
	enemy.process_mode = Node.PROCESS_MODE_DISABLED
	await step(0.5)
	var before: Array = main._player_units[0].duplicate()
	expect(main.hire.order() == "", "no hire: %s" % main.hire.state()["reason"])
	await step(Hire.ARRIVAL_SECONDS + 0.3)
	var man: Array = main._player_units[0].filter(func(unit: UnitBase) -> bool: return unit not in before and not unit is Villager)
	expect(man.size() == 1 and FieldOrders.tiles_between(man[0].global_position, tc.global_position) < 8.0, "he is not at the attacked town: %s" % [man])
	remove([enemy] + man)
	await step(0.5)


## A rival that never builds a second town is not said to.
func _easy_rival() -> void:
	var field: FieldOrders = main.deck_orders.handlers[&"field"]
	var before: int = main.ai_controller.difficulty
	for entry: Array in [[AIController.Difficulty.EASY, ""], [AIController.Difficulty.MEDIUM, "They may build a second town"]]:
		main.ai_controller.difficulty = entry[0]
		field.notices = NoticeRules.new()
		field.tell_plan(1, "settlers")
		expect(field.notices._news.size() == 1 and field.notices._news[0]["note"] == entry[1], "level %d: %s" % [entry[0], field.notices._news])
	main.ai_controller.difficulty = before


## Two payments beside each other within a second are one number.
func _one_number() -> void:
	var loot: RaidLoot = main.raid_loot
	loot._number = {}
	loot._show({"gold": 20}, tc.global_position)
	loot._show({"gold": 20, "food": 4}, tc.global_position + Vector2(40, 0))
	expect(loot._number["pay"] == {"gold": 40, "food": 4} and loot._number["label"].text == "+4 food +40 gold", "two at once read %s" % loot._number["label"].text)
	loot._show({"gold": 20}, tc.global_position + Vector2(900, 0))
	expect(loot._number["pay"] == {"gold": 20}, "one far away is added")


func _settle() -> void:
	GameManager.players[0]["age"] = 2
	GameManager.researched_upgrades[0] = ["plan_settlers"]
	GameManager.set_modifier(0, TechData.SECOND_TOWN_KEY, 0.0)


## Settlers: only the Town card is marked, and no Camp eats its price.
func _bargain() -> void:
	_settle()
	ResourceManager._player_resources[0] = BuildingData.get_building_cost(B.TOWN_CENTER, 0).merged({"food": 500})
	var build: BuildOrders = main.deck_orders.handlers[&"build"]
	deck.open_bar(&"build")
	build._news._left = {&"build:range": 4.0, &"build:town_center": 4.0}
	main.deck_orders.refresh()
	expect(card(&"build:town_center").wanted and card(&"build:town_center").need == "" and not card(&"build:range").fresh, "the bargain is not the one mark")
	build._plan = {"kind": "beside", "crew": [1, 2, 3], "glows": true}
	expect(not build._plan_is_news(), "a Camp is praised while the Town is not paid")
	give(1000)
	expect(build._plan_is_news(), "with enough for both the Camp is held back")
	GameManager.set_modifier(0, TechData.SECOND_TOWN_KEY, 1.0)
	main.deck_orders.refresh()
	expect(not card(&"build:town_center").wanted and card(&"build:range").fresh, "the bargain is over and still marked")
	deck.close_bar()


## Its place waits for the price; on ground seen once a builder goes ahead.
func _town_waits() -> void:
	_settle()
	var build: BuildOrders = main.deck_orders.handlers[&"build"]
	var towns: Callable = func() -> int: return main._player_buildings[0].filter(func(one: BuildingBase) -> bool: return one.building_type == B.TOWN_CENTER).size()
	var before: int = towns.call()
	map.fog_of_war.reveal_all()  # Seen once; what no man of mine sees goes dark again.
	spawn(UnitData.UnitType.SCOUT, 0, Vector2i(12, 0))
	await step(0.5)
	var near: Vector2i = build.sites.snap(B.TOWN_CENTER, tc_tile() + Vector2i(12, 0), 8)
	expect(near != BuildSites.NONE, "no room for a town")
	ResourceManager._player_resources[0]["gold"] = 0
	deck.open_bar(&"build")
	await wait(0.25)
	tap(&"build:town_center")
	expect(main.deck_orders.waiting_places().size() == 1, "without the gold its place does not wait: %s" % line())
	deck.undo.clear()
	main.deck_orders.refresh()
	await wait(0.45)
	expect(build._build(B.TOWN_CENTER, near) and towns.call() == before and line().begins_with("Town Center: ") and undo_label() == "Town Center, waiting", "it does not wait: %s" % line())
	build._put_down()
	deck.close_bar()
	give(1000)
	expect(await step_until(func() -> bool: return towns.call() == before + 1, 4.0), "the gold came and no town was begun: %s" % line())
	await wait(0.45)
	tap(&"undo:last")
	await step(0.5)
	expect(towns.call() == before, "Undo left the site")
	# Dark ground that was seen: he walks, and pays when he sees it.
	var far := BuildSites.NONE
	for ring: Vector2i in BuildSites.rings(26):
		if maxi(absi(ring.x), absi(ring.y)) > 15 and build.sites.is_remembered(B.TOWN_CENTER, tc_tile() + ring):
			far = tc_tile() + ring
			break
	expect(far != BuildSites.NONE, "no dark ground that was seen")
	if far == BuildSites.NONE:
		return
	give(1000)
	var wood: int = ResourceManager.get_resource(0, "wood")
	for turn: int in 3:
		main.deck_orders.keep_tap(&"train:villager", "Villager", {"food": 90000})
	build._send_ahead(B.TOWN_CENTER, far)
	expect("Undo" in line() and own_villagers().all(func(worker: Villager) -> bool: return worker.move_target.distance_to(build.sites.center_of(B.TOWN_CENTER, far)) > 200.0), "with three waiting somebody goes there: %s" % line())
	deck.undo.clear()
	await wait(0.3)
	build._send_ahead(B.TOWN_CENTER, far)
	expect(line() == "Town Center: the builder goes there first" and ResourceManager.get_resource(0, "wood") == wood and towns.call() == before, "it says %s" % line())
	await step_until(func() -> bool: return not main.deck_orders.is_kept(&"build:town_center"), 60.0)
	expect(towns.call() == before + 1, "he came and began nothing: %s" % line())
