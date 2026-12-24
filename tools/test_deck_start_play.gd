extends "res://tools/deck_fixture.gd"
## The guided first match with fingers: every step, done the way its sentence
## says, on a small phone.

var guide: GuidedStart


func _init() -> void:
	case_name = "deck_start_play"
	rich = false
	screen = Vector2i(667, 375)


func boot() -> bool:
	GameManager.guided_opening_enabled = true
	GameManager.lessons_left.clear()
	if not await super():
		return false
	guide = main.deck_orders.handlers[&"start"]
	return true


func run_cases() -> void:
	await wait(0.6)
	expect(line().begins_with("Tap Train, then Villager."), "first sentence: %s" % line())
	expect(card(&"pad:train").pointed, "Train glows")
	expect(card(LessonPlate.BUTTON).is_visible_in_tree() and card(LessonPlate.BUTTON).caption == "Skip", "Skip is there")
	expect(not card(&"town:idle").is_visible_in_tree(), "no Idle button for the Scout alone")
	_check_plate("first")

	tap(&"pad:train")
	await wait(0.5)
	expect(line().begins_with("Tap Villager twice."), "with Train open: %s" % line())
	expect(card(&"train:villager").pointed, "Villager glows")
	_check_plate("over the bar")
	tap(&"train:villager")
	await wait(0.5)
	expect(line() == "Good. One more Villager.", "after one: %s" % line())
	give(100)
	tap(&"train:villager")
	await wait(0.5)
	expect(line().begins_with("Tap Homes"), "homes: %s" % line())
	expect(card(&"town:homes").pointed, "Homes glows")

	tap(&"town:homes")
	await wait(3.6)
	expect(line().begins_with("Tap Wood"), "wood: %s" % line())
	expect(card(&"town:wood").pointed, "Wood glows")
	var cutters: int = snap()["workers"]["wood"]
	tap(&"town:wood")
	await wait(0.5)
	expect(snap()["workers"]["wood"] == cutters + 1, "one villager went")
	if snap()["workers"]["wood"] < 2:
		await wait(3.2)
		expect(line().begins_with("Tap Wood. One more"), "one is not two: %s" % line())
		tap(&"town:wood")
		await wait(0.5)

	ResourceManager._player_resources[0] = {"food": 0, "wood": 20, "gold": 0}
	await wait(3.2)
	expect(line().begins_with("A Barracks needs ") and line().ends_with(" more wood. Tap Wood to send more villagers."), "no wood: %s" % line())
	expect(card(&"town:wood").pointed, "Wood glows again")
	give(600)
	await wait(0.4)
	expect(line() == "Soldiers come from a Barracks. Tap Build, then Barracks.", "barracks: %s" % line())
	expect(card(&"pad:build").pointed, "Build glows")
	tap(&"pad:build")
	await wait(0.5)
	expect(card(&"build:barracks").pointed, "Barracks glows")
	tap(&"build:barracks")
	await wait(3.6)
	expect(line() == "They build your Barracks. Drag the map to look around.", "while it is built: %s" % line())
	await step_until(func() -> bool: return line().begins_with("Tap Train, then hold"), 90.0)
	expect(line() == "Tap Train, then hold Warrior until you have three.", "warriors: %s" % line())
	await wait(0.3)
	tap(&"pad:train")
	await wait(0.5)
	expect(card(&"train:infantry").pointed, "Warrior glows")
	await hold(&"train:infantry", 1.3)
	await wait(0.5)
	expect(main._guided_stage == GuidedStart.Stage.TAKE_SHRINE, "three ordered end the step: %s" % line())
	await wait(3.2)
	expect(line().contains(" soldiers are ready"), "they are trained: %s" % line())
	expect(not card(&"army:all").is_visible_in_tree() or snap()["fighters"] > 0, "Army comes with the first soldier")
	await step_until(func() -> bool: return line().begins_with("Tap Army"), 90.0)
	expect(line() == "Tap Army. It picks your soldiers.", "army: %s" % line())
	expect(card(&"army:all").pointed, "Army glows")

	tap(&"army:all")
	await wait(3.6)
	expect(line() == "Now tap the shrine. They march there and it pays you gold.", "shrine: %s" % line())
	expect(guide.beacon.visible, "the shrine is marked")
	var shrine: Node2D = guide._nearest_shrine()
	var at: Vector2 = map.get_viewport().get_canvas_transform() * shrine.global_position
	expect(get_viewport().get_visible_rect().has_point(at) and not deck.owns_point(at), "the shrine is in the free part of the screen: %s" % at)
	tap_at(at)
	await wait(0.6)
	expect(main._guided_stage == GuidedStart.Stage.PULL_BACK, "the march ends the step: %d" % main._guided_stage)
	expect(guide._text == "They are on their way. Tap See town to go back home.", "the way back: %s" % guide._text)
	expect(card(&"pad:look").pointed, "See town glows")
	tap(&"pad:look")
	await wait(0.5)
	expect(not guide.beacon.visible and guide._text == "", "nothing is said after that: %s" % guide._text)
	expect(not deck.panel(&"start").visible, "the plate is gone")

	GameManager.game_time += GuidedStart.NO_BAD_FIGHT_SECONDS
	await wait(0.5)
	expect(guide._text.begins_with("Losing a fight?"), "it is told after two quiet minutes: %s" % guide._text)
	if snap()["selection"]["fighters"] == 0:
		tap(&"army:all")
		await wait(0.5)
	expect(guide._text == "Losing a fight? Press behind your men, pull down and let go. They run.", "pull back: %s" % guide._text)
	tap(&"pad:look")
	await wait(0.5)
	expect(guide.beacon.visible and guide.beacon._pull, "the place behind them is not marked")
	var behind: Vector2 = map.get_viewport().get_canvas_transform() * guide.beacon.global_position
	expect(not deck.owns_point(behind), "the place lies under a card: %s" % behind)
	pull(behind, Vector2(2, 70))
	await wait(1.0)
	expect(guide._text == "To win, destroy their last Town Center or hold the Sacred Site.", "goal: %s" % guide._text)
	expect(main.deck_orders.is_in_view(map.sacred_site.global_position), "the Site is shown")
	await wait(GuidedStart.SITE_SECONDS + GuidedStart.GLIDE_SECONDS + 0.6)
	expect(not main.deck_orders.is_in_view(map.sacred_site.global_position), "and the view comes back")
	await wait(GuidedStart.READ_SECONDS)
	expect(not main._guided_opening_active and not GameManager.guided_opening_enabled, "the guide ends for good")
	expect(GameManager.lessons_left.size() == FirstLessons.ALL.size(), "the lessons follow")


func _check_plate(label: String) -> void:
	var plate: Control = deck.panel(&"start")
	var words: Label = plate._words
	expect(plate.get_global_rect().encloses(words.get_global_rect()), "%s: the words stand on the plate: %s" % [label, words.get_global_rect()])
	expect(words.get_line_count() <= 2, "%s: two lines at most: %d" % [label, words.get_line_count()])
	expect(card(LessonPlate.BUTTON).size.y >= 48.0 and card(LessonPlate.BUTTON).size.x >= 48.0, "%s: Skip is large enough" % label)
	for row: Dictionary in deck.describe():
		if row["id"] != String(LessonPlate.BUTTON):
			expect(not Rect2(row["rect"][0], row["rect"][1], row["rect"][2], row["rect"][3]).intersects(plate.get_global_rect().grow(-1)), "%s: the plate covers %s" % [label, row["id"]])
