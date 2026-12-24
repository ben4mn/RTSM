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
	_says("Tap the shrine. The first side there gets its wood.", &"")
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
	_says("Hold Train and tap Villager twice.", &"train:villager")
	expect(card(&"pad:train").pointed, "Train glows")
	touch(0, center(&"pad:train"), true)
	await wait(0.5)
	_says("Keep holding. Tap Villager twice.", &"train:villager")
	expect(card(&"train:villager").pointed, "Villager glows")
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

	_says("Watch your Warriors. Tap Army to see them.", &"army:all")
	tap(&"army:all")
	await wait(0.5)
	expect(line() in ["They march to the shrine. Watch them go.", "Your Warriors take the shrine. Let them stand there."], "on the way: %s" % line())
	await step_until(func() -> bool: return line().begins_with("Enemies!"), 60.0)
	_says("Enemies! Your Warriors fight by themselves.", &"")
	await step_until(func() -> bool: return line().begins_with("You won."), 40.0)
	_says("You won. The shrine and its wood are yours.", &"")
	expect(GameManager.game_time < 90.0, "the first fight is won at %.0f" % GameManager.game_time)

	await wait(GuidedStart.WON_SECONDS + 0.5)
	_says("Hold Train and tap Warrior twice.", &"train:infantry")
	touch(0, center(&"pad:train"), true)
	await wait(0.5)
	tap(&"train:infantry", 1)
	await wait(0.4)
	_says("One more Warrior.", &"train:infantry")
	tap(&"train:infantry", 1)
	await wait(0.4)
	touch(0, center(&"pad:train"), false)
	await wait(0.4)

	_says("Too many enemies? Pull down here to run.", &"")
	expect(main._guided_stage == Stage.RUN, "three ordered end the step: %s" % line())
	expect(guide.beacon.visible and guide.beacon._pull, "the place behind them is marked")
	pull(screen_of(guide.beacon.global_position), Vector2(2, 70))
	await wait(0.6)
	expect(main._guided_stage == Stage.HOW_TO_WIN and not guide.beacon.visible, "they ran, and it is known: %s" % line())
	GameManager.game_time += GuidedStart.GOAL_PAUSE
	await wait(1.0)
	expect(guide._text == GuidedStart.GOAL, "goal: %s" % guide._text)
	for look: int in 200:
		await wait(0.2)
		if guide._text != GuidedStart.GOAL:
			break
		expect(guide._read < 1.0 or main.deck_orders.is_in_view(map.sacred_site.global_position), "the Site is spoken of and not shown")
	await wait(0.4)
	_says(GuidedStart.LAST_WORD, &"")
	expect(main.deck_orders.is_in_view(map.sacred_site.global_position) and guide.beacon.visible, "the Site is where he is sent")
	expect(card(LessonPlate.BUTTON).caption == "OK", "the last word can be closed")
	deck.say("Something else.")
	await wait(3.0)
	expect(line() == GuidedStart.LAST_WORD, "another sentence takes its place: %s" % line())
	await wait(GuidedStart.LAST_SECONDS + GuidedStart.GLIDE_SECONDS)
	expect(not main.deck_orders.is_in_view(map.sacred_site.global_position), "the view does not come back")
	expect(not main._guided_opening_active and not GameManager.guided_opening_enabled, "the guide ends for good")
	expect(GameManager.lessons_left.slice(0, FirstLessons.ALL.size()) == FirstLessons.ALL and GameManager.lessons_left.count(FirstLessons.SPEND) == FirstLessons.SPEND_TIMES and GuidedStart.FLEE not in GameManager.lessons_left, "the lessons follow, without running: %s" % [GameManager.lessons_left])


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
