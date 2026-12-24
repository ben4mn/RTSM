extends "res://tools/deck_fixture.gd"
## The guided start when things go another way: skipped, done out of order,
## paused, saved, resumed from an older version, without holds, on every size.

const T := UnitData.UnitType
const B := BuildingData.BuildingType
const Stage := GuidedStart.Stage
const SIZES: Array[Vector2i] = [Vector2i(633, 357), Vector2i(667, 375), Vector2i(740, 508), Vector2i(844, 390), Vector2i(648, 508)]

var guided: bool = true


func _init() -> void:
	case_name = "deck_start_trouble"
	rich = false


func boot() -> bool:
	GameManager.guided_opening_enabled = guided
	return await super()


func run_cases() -> void:
	await wait(0.4)
	await _never_in_the_way()
	await _out_of_order()
	await _saved_and_resumed()
	await _older_save()
	await _without_holds()
	await _every_size()
	await _skip()
	await _lessons()
	await _running()


func guide() -> GuidedStart:
	return main.deck_orders.handlers[&"start"]


func go_to(stage: int) -> void:
	main._guided_opening_active = true
	guide()._go_on(stage)
	await wait(0.4)


func _never_in_the_way() -> void:
	var plate: Rect2 = deck.panel(&"start").get_global_rect()
	expect(not deck.owns_point(plate.position + Vector2(40, 24)), "the sentence lets the map have its touches")
	var text: String = line()
	GameManager.set_paused(true)
	var read: float = guide()._read
	await wait(0.6)
	expect(guide()._read == read and line() == text, "nothing moves on while paused")
	GameManager.set_paused(false)


func _stand(type: int) -> void:
	var building: BuildingBase = main._spawn_building(type, 0, (main.deck_orders.handlers[&"build"] as BuildOrders).sites.near_home(type))
	building.start_construction()
	building._complete_construction()


func _out_of_order() -> void:
	give(1000)
	_stand(B.HOUSE)
	_stand(B.BARRACKS)
	await wait(0.5)
	expect(main._guided_stage == Stage.GATHER_FOOD, "villagers come first")
	tap(&"pad:train")
	await wait(0.4)
	tap(&"train:villager")
	await wait(0.3)
	tap(&"train:villager")
	await wait(0.5)
	expect(main._guided_stage == Stage.SEND_TO_WOOD, "a House that stands is not asked for: %s" % Stage.keys()[main._guided_stage])
	tap(&"town:wood")
	await wait(0.3)
	if main._guided_stage == Stage.SEND_TO_WOOD:
		tap(&"town:wood")
		await wait(0.5)
	expect(main._guided_stage == Stage.TRAIN_WARRIORS, "nor a Barracks: %s" % Stage.keys()[main._guided_stage])


func _saved_and_resumed() -> void:
	var goal: int = guide()._villagers_goal
	await save_and_reload()
	await wait(0.6)
	expect(guide().is_guiding() and main._guided_stage == Stage.TRAIN_WARRIORS, "the step comes back with the save")
	expect(guide()._villagers_goal == goal and line().contains("Warrior"), "and its sentence: %s" % line())


## A save from the time of the old guide: its steps, its fields, no section of ours.
func _older_save() -> void:
	var data: Dictionary = bytes_to_var(var_to_bytes(SAVE.new().capture(main)))
	data["ext"].erase(GuidedStart.SECTION)
	data["main"].merge({"_guided_stage": Stage.MOVE_MILITARY, "_guided_opening_active": true, "_hint_timer": 12.0, "_hints_shown": 3,
		"_opening_gather_complete": true, "_guidance_dismissed_in_match": false}, true)
	data["learning"].merge({"active": true, "lesson": "army", "deposits": {"food": 5}})
	expect(SAVE.validate(data) == "", "the older save is accepted: %s" % SAVE.validate(data))
	main.free()
	await get_tree().process_frame
	SoloSave._pending_restore = data
	expect(await boot(), "the older match does not start")
	await wait(0.6)
	expect(guide().is_guiding() and main._guided_stage in [Stage.SEND_TO_WOOD, Stage.TRAIN_WARRIORS], "it goes on with the next new step: %s" % Stage.keys()[main._guided_stage])


func _without_holds() -> void:
	GameManager.hold_shortcuts_enabled = false
	await go_to(Stage.TRAIN_WARRIORS)
	expect(line().contains("tap Warrior until you have three"), "taps instead of a hold: %s" % line())
	GameManager.hold_shortcuts_enabled = true


func _every_size() -> void:
	for size: Vector2i in SIZES:
		await resize(size)
		for bar: StringName in [&"", &"train", &"build", &"upgrades"]:
			if bar == &"":
				deck.close_bar()
			else:
				deck.open_bar(bar)
			for text: String in _all_sentences():
				var label: String = "%s, bar '%s', %s" % [size, bar, text]
				var plate: LessonPlate = deck.panel(&"start")
				plate._lesson = text
				plate.show()
				deck._said_left = 0.0
				deck._show_line()
				var area: Rect2 = plate.get_global_rect()
				expect(plate._words.get_line_count() <= 2, "%s: too long" % label)
				expect(get_viewport().get_visible_rect().encloses(area), "%s: off the screen %s" % [label, area])
				for row: Dictionary in deck.describe():
					if row["id"] != String(LessonPlate.BUTTON):
						expect(not Rect2(row["rect"][0], row["rect"][1], row["rect"][2], row["rect"][3]).intersects(area.grow(-1)), "%s: covers %s" % [label, row["id"]])
	deck.close_bar()
	await resize(Vector2i(844, 390))


func _all_sentences() -> Array[String]:
	var all: Array[String] = ["To win, destroy their last Town Center or hold the Sacred Site.", "Losing a fight? Press the ground behind them and pull down. They run there.",
		"Arrows hit them. Press the ground behind them and pull down. They run there.", "Losing a fight? Press Army and pull down. They run home.",
		"The next Chevalier needs 50 more food and 20 more wood. Tap Food to send help.", "Now tap the shrine. They march there and it pays you gold."]
	for id: String in FirstLessons.ALL:
		all.append(FirstLessons.tell(id, {"hurt": 12, "squad_up": false, "wake": 60.0, "hold": 300.0, "answer": {"type": T.ARCHER, "against": T.INFANTRY, "count": 12},
			"age_ready": true, "age_name": "Age II", "age_brings": "Archers, Horsemen and 9 upgrades", "walkers": "12 villagers"})["text"])
	return all


func _skip() -> void:
	await go_to(Stage.HOW_TO_WIN)
	guide()._since -= GuidedStart.GOAL_PAUSE
	await wait(0.6)
	tap(LessonPlate.BUTTON)
	await wait(0.4)
	expect(not main._guided_opening_active and not deck.panel(&"start").visible, "one tap ends the guide")
	expect(line().begins_with("No more lessons."), "and says so: %s" % line())
	GameManager.guided_opening_enabled = true
	GameManager.lessons_left.assign(FirstLessons.ALL)
	GameManager._load_preferences()
	expect(not GameManager.guided_opening_enabled and GameManager.lessons_left.is_empty(), "for good")


func _lessons() -> void:
	ResourceManager._player_resources[0] = {"food": 0, "wood": 0, "gold": 0}
	await wait(1.5)
	GameManager.lessons_left.assign(FirstLessons.ALL)
	await look_at_place(tc.global_position)
	for index: int in 3:
		var soldier: UnitBase = spawn(T.INFANTRY, 0, Vector2i(4, 3 + index))
		soldier.hp = 1
	main._fight_report.watching = true
	main._fight_report.set_process(false)
	await wait(1.6)
	expect(guide()._lesson.is_empty(), "no lesson during a fight")
	main._fight_report.watching = false
	await wait(1.6)
	expect(guide()._text.begins_with("3 soldiers are badly hurt."), "hurt soldiers: %s" % guide()._text)
	expect(card(LessonPlate.BUTTON).caption == "OK" and FirstLessons.HURT not in GameManager.lessons_left, "told once")
	tap(LessonPlate.BUTTON)
	await wait(0.4)
	expect(not deck.panel(&"start").visible, "OK closes it")
	guide()._lesson_wait = 0.0
	await wait(1.4)
	expect(guide()._lesson.get("id", "") != FirstLessons.HURT, "and it does not come again")
	guide()._close_lesson()
	GameManager.lessons_left.assign([FirstLessons.AGE] as Array[String])
	give(1000)
	guide()._lesson_wait = 0.0
	await wait(1.4)
	expect(line().begins_with("You can pay for Age II."), "the second age: %s %s %s %s" % [line(), guide()._lesson, guide()._is_busy(), guide()._facts(GameManager.lessons_left)])
	tap(&"town:age")
	await wait(0.5)
	expect(guide()._lesson.is_empty(), "doing it ends the lesson")
	main._fight_report.set_process(true)
	GameManager.lessons_left.clear()
	GameManager.save_preferences()


## Told once, in the fight that needs it, and over as soon as they run.
func _running() -> void:
	for unit: Variant in main._player_units[0].duplicate():
		if main._is_live_owned_fighter(unit):
			kill(unit)
	await wait(1.0)
	guide()._run_told = false
	main._guided_opening_active = true
	guide()._go_on(Stage.HOW_TO_WIN)
	var men: Array[UnitBase] = []
	for index: int in 3:
		men.append(place(T.INFANTRY, 0, tc.global_position + Vector2(150 + index * 30, 330)))
	await look_at_place(men[1].global_position)
	main._fight_report.set_process(false)
	main._fight_report._fights.clear()
	main._fight_report.watching = true
	await wait(0.5)
	expect(guide()._run_from == "", "a fight that goes well needs no lesson: %s" % line())
	for man: UnitBase in men:
		man.hp = man.max_hp * 0.3
	await wait(0.5)
	expect(line() == "Losing a fight? Press Army and pull down. They run home.", "nobody picked: %s" % line())
	expect(card(&"army:all").pointed and card(LessonPlate.BUTTON).caption == "OK", "Army does not glow")
	var picked: Array[Node2D] = []
	picked.assign(men)
	map.selection_mgr.select_many(picked)
	await wait(0.5)
	expect(line() == "Losing a fight? Press the ground behind them and pull down. They run there.", "picked: %s" % line())
	expect(guide().beacon.visible and guide().beacon._pull, "the place behind them is not marked")
	pull(screen_of(guide().beacon.global_position), Vector2(2, 70))
	await wait(0.6)
	expect(guide()._run_from == "" and not guide().beacon.visible, "they run and the lesson stays: %s" % line())
	await wait(0.6)
	expect(guide()._run_from == "" and guide().is_guiding(), "it is told twice")

	# The arrows of a town, for one who has finished the guided start.
	guide()._end()
	guide()._run_told = false
	GameManager.lessons_left.assign([GuidedStart.RUN])
	var town: BuildingBase = main._player_buildings[1].filter(func(entry: BuildingBase) -> bool: return entry.building_type == B.TOWN_CENTER)[0]
	for man: UnitBase in men:
		man.hp = man.max_hp - 5
		man.position = town.global_position + Vector2(-30 * men.find(man), 110)
		man.command_stop()
	await look_at_place(town.global_position + Vector2(-60, 200))
	await wait(0.5)
	expect(line().begins_with("Arrows hit them. Press the ground"), "under the arrows of a town: %s" % line())
	expect(GuidedStart.RUN not in GameManager.lessons_left, "it would come again in the next match")
	await wait(0.4)
	tap(LessonPlate.BUTTON)
	await wait(0.5)
	expect(guide()._run_from == "" and not deck.panel(&"start").visible, "OK does not close it")
	main._fight_report.watching = false
	main._fight_report.set_process(true)
	remove(men)
