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
	await _hire_not_yet()
	await _reached()
	await _hire()
	await _hire_refused()
	await _hire_waits_for_gold()
	await _rival_plan()
	_words()
	await _pause_card()


func _places() -> void:
	ResourceManager._player_resources[0]["food"] = 10
	deck.open_bar(&"upgrades")
	for screen_size: Vector2 in SCREENS:
		deck.apply_layout(Rect2(Vector2.ZERO, screen_size))
		main.deck_orders.refresh()
		var heading: Rect2 = card(&"upgrades:age").get_global_rect()
		var one: Rect2 = card(RAIDERS).get_global_rect()
		var other: Rect2 = card(SETTLERS).get_global_rect()
		expect(minf(one.size.x, other.size.x) >= 47.9 and minf(one.size.y, other.size.y) >= 47.9, "%s: too small, %s" % [screen_size, one])
		expect(other.position.x - one.end.x >= (7.9 if screen_size.x > 700 else 5.9) and heading.end.y < one.position.y, "%s: %s, %s, %s" % [screen_size, heading, one, other])
		expect(is_equal_approx(heading.position.x, one.position.x) and is_equal_approx(heading.end.x, other.end.x), "%s: not the place of the age" % screen_size)
		for id: StringName in [RAIDERS, SETTLERS]:
			for text: String in [card(id).caption] + DeckCard.break_text(card(id).note, one.size.x - 6.0, DeckCard.TEXT_MIN) + DeckCard.break_text("Ready in 40 s", one.size.x - 6.0, DeckCard.TEXT_MIN):
				expect(DeckCard._text_width(text, DeckCard.TEXT_MIN) * 0.8 <= one.size.x - 6.0, "%s: %s is cut" % [screen_size, text])
		expect(card(RAIDERS).cost == GameManager.get_age_up_cost(0, 2) and not card(RAIDERS).missing.is_empty(), "the price of Raiders: %s" % card(RAIDERS).cost)
	expect(card(RAIDERS).accessibility_name == "Raiders, double loot" and SpokenCard.describe(card(RAIDERS)).begins_with("%d food" % GameManager.get_age_up_cost(0, 2)["food"]), "a reader hears %s, %s" % [card(RAIDERS).accessibility_name, SpokenCard.describe(card(RAIDERS))])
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
	var heading: Vector2 = center(&"upgrades:age")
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
	expect(not card(HIRE).visible and not deck.owns_point(center(HIRE)), "Hire is there in the first age")
	deck.close_bar()


func _reached() -> void:
	deck.open_bar(&"upgrades")
	await wait(0.25)
	tap(RAIDERS)
	tc.advance_research(100.0)
	main.deck_orders.refresh()
	expect(not card(RAIDERS).visible and not card(&"upgrades:age").inert and card(&"upgrades:age").caption == "Age III", "after the age the bar shows %s" % card(&"upgrades:age").caption)
	expect(card(&"upgrades:age").size.y > 100.0 and not card(&"upgrades:age").cost.is_empty(), "the next age is no card of its own")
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
	expect((deck.panel(&"train") as TrainBar)._falls > 0.9, "no ring while the price is up")
	await wait(0.45)
	expect(undo_label() == "Hire", "Undo says %s" % undo_label())
	tap(&"undo:last")
	main.deck_orders.refresh()
	expect(card(HIRE).badge == "1" and ResourceManager.get_resource(0, "gold") == gold - Hire.BASE_PRICE, "Undo: %s on their way" % card(HIRE).badge)
	await hold(HIRE, 1.2)
	expect(main.hire.hired[0] + main.hire.state()["coming"].size() == 1 and "Each one costs %d more" % Hire.PRICE_STEP in line(), "a held card hired or said %s" % line())
	await step(Hire.ARRIVAL_SECONDS + 0.5)
	main.deck_orders.refresh()
	expect(card(HIRE).badge == "" and main.hire.hired[0] == 1 and undo_label() == "", "he did not come, or can still be undone")
	deck.say("", 0.0)
	var said: String = HireOrders.line(main.deck_orders.handlers[&"train"]._hire.describe(), 0, 0)
	expect(said.begins_with("Hire: %d gold again in " % Hire.BASE_PRICE), "the line says %s" % said)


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
