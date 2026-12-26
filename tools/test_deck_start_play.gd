extends "res://tools/deck_fixture.gd"
## The guided first match with fingers: every step, done the way its sentence
## says, on a phone of today, against the real Easy rival.

const Stage := GuidedStart.Stage

var guide: GuidedStart


func _init() -> void:
	case_name = "deck_start_play"
	rich = false
	screen = Vector2i(874, 402)


func boot() -> bool:
	SkirmishData.town_only = false
	GameManager.guided_opening_enabled = true
	GameManager.selected_difficulty = 0
	GameManager.lessons_left.clear()
	if not await super():
		return false
	guide = main.deck_orders.handlers[&"start"]
	main.ai_controller.process_mode = Node.PROCESS_MODE_INHERIT
	return true


func run_cases() -> void:
	await wait(0.6)
	_says("These Warriors are yours. Tap Army.", &"army:all")
	expect(card(LessonPlate.BUTTON).is_visible_in_tree() and card(LessonPlate.BUTTON).caption == "Skip", "Skip is there")
	for man: UnitBase in _men():
		var at: Vector2 = screen_of(man.global_position)
		expect(get_viewport().get_visible_rect().has_point(at) and not deck.owns_point(at), "a Warrior is hidden at %s" % at)
	tap(&"army:all")
	await wait(1.2)
	_says("Tap the shrine. The first side there gets %d %s." % [ShrineBonus.GIFT, ShrineBonus.kind_for(0)], &"")
	expect(map.fog_of_war.is_explored(map.world_to_tile(Opening.nearest_shrine(map).global_position)), "the first look is into the dark")
	var shrine: Node2D = Opening.nearest_shrine(map)
	expect(guide.beacon.visible and guide.beacon.global_position == shrine.global_position, "the shrine is marked")
	var place_shown: Vector2 = screen_of(shrine.global_position)
	expect(get_viewport().get_visible_rect().has_point(place_shown) and not deck.owns_point(place_shown), "the shrine is in the free part of the screen: %s" % place_shown)

	tap_at(place_shown)
	await wait(0.5)
	_says("They are on their way. Tap See town.", &"pad:look")
	expect(not guide.beacon.visible, "one thing glows at a time")
	tap(&"pad:look")
	await wait(0.5)
	_says("Hold Train and tap Villager three times.", &"train:villager")
	expect(card(&"pad:train").pointed, "Train glows")
	touch(0, center(&"pad:train"), true)
	await wait(0.5)
	_says("Keep holding. Tap Villager three times.", &"train:villager")
	expect(card(&"train:villager").pointed, "Villager glows")
	tap(&"train:villager", 1)
	await wait(0.4)
	_says("Two more Villagers.", &"train:villager")
	tap(&"train:villager", 1)
	await wait(0.4)
	_says("One more Villager.", &"train:villager")
	tap(&"train:villager", 1)
	await wait(0.4)
	give(300)
	await wait(0.4)
	_says("Keep holding. Tap Warrior.", &"train:infantry")
	tap(&"train:infantry", 1)
	await wait(0.4)
	touch(0, center(&"pad:train"), false)
	await wait(0.4)
	expect(deck.bar_name == &"", "the bar goes with the thumb")

	# He has let go: nobody asks him to hold it again.
	_says("Tap Train, then Meet. New soldiers go to your army.", &"train:meet")
	touch(0, center(&"pad:train"), true)
	await wait(0.5)
	_says("Keep holding. Tap Meet. New soldiers go to your army.", &"train:meet")
	tap(&"train:meet", 1)
	await wait(0.4)
	touch(0, center(&"pad:train"), false)
	await wait(0.4)
	expect(main.rally_mode.mode == RallyMode.Mode.ARMY and main._guided_stage == Stage.STOCK, "Meet is set and known: %s" % line())
	var stock: StringName = guide._target
	expect(stock in [&"town:food", &"town:wood", &"town:gold"] and card(stock).pointed and line().ends_with("one more villager works there."), "a stock: %s" % line())
	tap(stock)
	await wait(0.4)
	expect(main._guided_stage == Stage.FIRST_FIGHT and (guide._text == "" or guide._text.contains("tap Villager")), "while they march only idle food is named: %s" % guide._text)
	await step_until(func() -> bool:
		if not _men().is_empty():
			map.camera.position = _men()[0].global_position
		return guide._text.begins_with("Enemies!"), 60.0)
	expect(guide._text == ("Enemies! Tap one, and they all attack him." if guide._picked_soldiers() > 0 else "Enemies! Tap Army, then one of them."), "they meet: %s" % guide._text)
	# The first one badly hurt is told in the fight itself, and saved by one tap.
	await _save_until(func() -> bool: return guide._text.begins_with("You won."), 60.0)
	expect(guide._text == "You won. The shrine paid you %d %s." % [ShrineBonus.GIFT, guide.visit.shrine.paid_kind], "and win: %s" % guide._text)
	expect(GameManager.game_time < 100.0, "the first fight is won at %.0f" % GameManager.game_time)

	await wait(GuidedStart.WON_SECONDS + 0.5)
	map.camera.position = tc.global_position
	give(300)
	await wait(0.6)
	_says("A House helps the Barracks beside it. Tap Build, then House.", &"build:house")
	tap(&"pad:build")
	await wait(0.5)
	_says("Tap House. Then you choose its place.", &"build:house")
	tap(&"build:house")
	await wait(1.4)
	_says("Tap the gold square: beside a House the Barracks trains 25% faster.", &"")
	expect(deck.panel(&"start").visible and not deck.owns_point(screen_of(guide.beacon.global_position)), "the square is under a button")
	tap_at(screen_of(guide.beacon.global_position))
	await wait(0.6)
	tap(&"pad:build")
	await wait(0.6)
	expect(main._guided_stage == Stage.HOW_TO_WIN, "then how the match is won: %s" % line())
	GameManager.game_time += GuidedStart.GOAL_PAUSE
	await wait(1.0)
	await _save_until(func() -> bool: return guide._text == main.deck_orders.handlers[&"field"].goal(), 20.0)
	expect(guide._text == main.deck_orders.handlers[&"field"].goal(), "goal: %s" % guide._text)
	map.camera.position = tc.global_position
	var seen: Vector2 = map.camera.position
	await step_until(func() -> bool: return guide._text != main.deck_orders.handlers[&"field"].goal(), 120.0)
	await wait(0.4)
	_says(GuidedStart.LAST_WORD, &"army:all" if guide._picked_soldiers() < guide._soldiers() else &"")
	expect(map.camera.position == seen, "the guide takes the view to the Site")
	expect(card(LessonPlate.BUTTON).caption == "OK", "the last word can be closed")
	deck.say("Something else.")
	await wait(3.0)
	expect(line() == GuidedStart.LAST_WORD, "another sentence takes its place: %s" % line())
	await wait(GuidedStart.LAST_SECONDS)
	expect(not main._guided_opening_active and not GameManager.guided_opening_enabled, "the guide ends for good")
	expect(GameManager.lessons_left.slice(0, FirstLessons.ALL.size() - 2) == FirstLessons.ALL.filter(func(id: String) -> bool: return id not in [FirstLessons.HOUSE, FirstLessons.PAIR]) and GameManager.lessons_left.count(FirstLessons.SPEND) == FirstLessons.SPEND_TIMES and GameManager.lessons_left.has(GuidedStart.FLEE) != guide._told.has(GuidedStart.FLEE), "the lessons follow, with the moments that did not come: %s" % [GameManager.lessons_left])


func _save_until(check: Callable, seconds: float) -> void:
	await step_until(func() -> bool:
		if guide._moment == GuidedStart.HURT and card(&"army:hurt").is_visible_in_tree() and guide._badly_hurt() > 0:
			tap(&"army:hurt")
		return check.call(), seconds)


func _men() -> Array:
	return main._player_units[0].filter(main._is_live_owned_fighter)


## The sentence on the plate, which is well placed, and the one card it points at.
func _says(text: String, target: StringName) -> void:
	deck.say("", 0.0)  # An answer of the match may stand over it for a moment.
	expect(line() == text and guide._target == target, "'%s' -> %s, not '%s' -> %s" % [line(), guide._target, text, target])
	var plate: Control = deck.panel(&"start")
	var words: Label = plate._words
	expect(plate.get_global_rect().encloses(words.get_global_rect()), "%s: the words stand on the plate: %s" % [text, words.get_global_rect()])
	expect(words.get_line_count() <= 2, "%s: two lines at most: %d" % [text, words.get_line_count()])
	expect(card(LessonPlate.BUTTON).size.y >= 48.0 and card(LessonPlate.BUTTON).size.x >= 48.0, "%s: Skip is large enough" % text)
	for row: Dictionary in deck.describe():
		if row["id"] != String(LessonPlate.BUTTON):
			expect(not Rect2(row["rect"][0], row["rect"][1], row["rect"][2], row["rect"][3]).intersects(plate.get_global_rect().grow(-1)), "%s: the plate covers %s" % [text, row["id"]])
