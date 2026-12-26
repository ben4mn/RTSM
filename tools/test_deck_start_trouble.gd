extends "res://tools/deck_fixture.gd"
## The guided start when things go another way: ignored, done out of order,
## paused, saved, resumed from an older version, without holds, skipped, on
## every size. The rival's thinking is off, so the first fight is staged.

const T := UnitData.UnitType
const B := BuildingData.BuildingType
const Stage := GuidedStart.Stage
const SIZES: Array[Vector2i] = [Vector2i(633, 357), Vector2i(667, 375), Vector2i(740, 508), Vector2i(844, 390), Vector2i(648, 508)]

var guided: bool = true


func _init() -> void:
	case_name = "deck_start_trouble"
	rich = false


func boot() -> bool:
	SkirmishData.town_only = false
	GameManager.selected_difficulty = 0
	GameManager.guided_opening_enabled = guided
	return await super()


func run_cases() -> void:
	await wait(0.4)
	GameManager.scout_hint_done = true
	await _never_in_the_way()
	await _out_of_order()
	await _saved_and_resumed()
	await _older_save()
	await _too_early()
	await _house_when_needed()
	await _soldiers_fell()
	await _without_holds()
	await _every_size()
	await _skip()
	await _lessons()
	await _running()
	_once_more()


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


## He rushes off: trains first, sends the men by himself, never looks back.
func _out_of_order() -> void:
	expect(main._guided_stage == Stage.PICK_ARMY, "the Warriors come first")
	give(1000)
	tap(&"pad:train")
	await wait(0.4)
	for id: StringName in [&"train:villager", &"train:villager", &"train:villager", &"train:infantry", &"train:infantry", &"train:infantry"]:
		tap(id)
		await wait(0.3)
	tap(&"pad:train")
	await wait(0.4)
	expect(main._guided_stage == Stage.PICK_ARMY and card(&"army:all").pointed, "nothing is held back, and the first step waits: %s" % line())
	guide().visit._over = true
	for man: Variant in main._player_units[0]:
		if main._is_live_owned_fighter(man):
			man.command_attack_move(Opening.nearest_shrine(map).global_position)
	await wait(0.5)
	expect(main._guided_stage == Stage.SEE_TOWN or main._guided_stage == Stage.MEET, "what is done is not asked for: %s" % Stage.keys()[Stage.values().find(main._guided_stage)])


func _saved_and_resumed() -> void:
	var goal: int = guide()._villagers_goal
	guide().visit.came = true
	await save_and_reload()
	await wait(0.6)
	expect(guide().is_guiding() and guide()._villagers_goal == goal and guide().visit.came and guide().visit.is_over(), "the guide comes back with the save")
	expect(main._guided_stage == Stage.MEET, "and goes on with the first step that is not done: %d" % main._guided_stage)


## Saves from the time of the older guides: their steps, their fields.
func _older_save() -> void:
	for stage: int in [0, 3, 6, 9, 10]:
		var data: Dictionary = bytes_to_var(var_to_bytes(SAVE.new().capture(main)))
		data["ext"].erase(GuidedStart.SECTION)
		data["main"].merge({"_guided_stage": stage, "_guided_opening_active": true, "_hint_timer": 12.0, "_hints_shown": 3,
			"_opening_gather_complete": true, "_guidance_dismissed_in_match": false}, true)
		data["learning"].merge({"active": true, "lesson": "army", "deposits": {"food": 5}})
		data["manager"]["game_time"] = 200.0
		expect(SAVE.validate(data) == "", "the older save is accepted: %s" % SAVE.validate(data))
		main.free()
		await get_tree().process_frame
		SoloSave._pending_restore = data
		expect(await boot(), "the older match does not start")
		await wait(0.6)
		expect(guide().is_guiding() and main._guided_stage >= Stage.PICK_ARMY and line() != "", "old step %d goes on with a new one: %d %s" % [stage, main._guided_stage, line()])
		expect(guide().visit.is_over() and not guide().visit.came, "an old match gets a visit")


## A tap without the money is remembered, and the guide says to wait for it.
func _too_early() -> void:
	ResourceManager._player_resources[0] = {"food": 0, "wood": 500, "gold": 0}
	main._match_learning.paid_army = -guide()._soldiers_coming()
	await go_to(Stage.ONE_WARRIOR)
	tap(&"pad:train")
	await wait(0.4)
	ResourceManager._player_resources[0]["food"] = 0  # The villagers brought some.
	tap(&"train:infantry")
	await wait(0.4)
	expect(guide()._text == "Your Warrior waits for food. Then it comes by itself." and guide()._target == &"", "a tap too early: %s" % guide()._text)
	give(1000)
	await wait(0.6)
	expect(main._guided_stage == Stage.MEET, "it came: %s" % line())
	deck.close_bar()


func _house_when_needed() -> void:
	var player: Dictionary = GameManager.players[0]
	var cap: int = player["population_cap"]
	guide().visit._over = true
	guide()._declined = false
	map.shrines[0].owning_player = -1
	await go_to(Stage.HOW_TO_WIN)
	expect(not line().contains("House"), "there is room and a House is asked for: %s" % line())
	player["population_cap"] = GameManager.get_committed_population(0) + GuidedStart.FEW_PLACES
	await wait(0.5)
	expect(line() == "Tap Homes to build a House. Everyone needs a place to live." and card(&"town:homes").pointed, "no room: %s" % line())
	tap(&"town:homes")
	await wait(2.0)
	expect(guide()._house_told and not line().contains("House"), "it is built and still asked for: %s" % line())
	deck.close_bar()
	player["population_cap"] = cap


func _soldiers_fell() -> void:
	for man: Variant in main._player_units[0].duplicate():
		if main._is_live_owned_fighter(man):
			kill(man)
	for building: BuildingBase in main._player_buildings[0]:
		var queue := building.get_production_queue() as ProductionQueue
		if queue != null:
			while not queue.queue.is_empty():
				main._on_cancel_queue_requested(building, 0)
	await wait(0.5)
	for shrine: Node2D in map.shrines:
		shrine.owning_player = -1
		shrine.state = shrine.SiteState.NEUTRAL
		shrine.capture_progress = 0.0
	give(500)
	await go_to(Stage.TAKE_SHRINE)
	expect(main._guided_stage == Stage.TAKE_SHRINE, "a lost shrine is not asked for")
	if main._guided_stage == Stage.TAKE_SHRINE:
		expect(line() == "Your soldiers fell. Hold Train and tap Warrior." and card(&"pad:train").pointed, "nobody is left: %s" % line())
		tap(&"pad:train")
		await wait(0.4)
		tap(&"train:infantry")
		await wait(0.4)
		expect(guide()._text == "Two more Warriors.", "one alone would lose: %s" % guide()._text)
		expect(not guide()._shrine_shown, "the new ones are not shown the way again")
		deck.close_bar()


func _without_holds() -> void:
	GameManager.hold_shortcuts_enabled = false
	place(T.INFANTRY, 0, tc.global_position + Vector2(150, 330))
	main._match_learning.paid_army = -guide()._soldiers_coming()
	await go_to(Stage.ONE_WARRIOR)
	expect(line() == "Tap Train, then Warrior.", "taps instead of a hold: %s" % line())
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
	var all: Array[String] = [main.deck_orders.handlers[&"field"].goal(), "Losing a fight? Pull down on your men: they fall back.", "Losing a fight? Pull down on Army: they fall back.",
		GuidedStart.LAST_WORD, "Pull up on a place: they attack everything on the way.", "Badly hurt! Tap Save hurt: they run home and heal.", "Hold Train and tap Meet. New soldiers go to your army.",
		"Your Barracks is gone. Hold Build and tap Barracks.", "Your soldiers fell. Hold Train and tap Warrior.", "Your Warrior waits for food. Then it comes by itself.", "Enemies! Tap one, and they all attack him.",
		PlaceLessons.HOUSE, PlaceLessons.GIFTS, PlaceLessons.SQUARE % ["Barracks", NeighbourData.gain(B.BARRACKS)]]
	for id: String in FirstLessons.ALL:
		all.append(FirstLessons.tell(id, {"house_due": true, "idle": true, "shrine_full": true, "wake": 60.0, "hold": 300.0, "answer": {"type": T.ARCHER, "against": T.INFANTRY, "count": 12},
			"spend": {"food": 1200, "says": "Hold Train and tap Villager three times.", "target": &"train:villager"},
			"age_ready": true, "age_name": "Age II", "age_brings": "Archers, Horsemen and 9 upgrades", "age_plans": "Raiders or Settlers", "walkers": "12 villagers", "first": {"text": PlaceLessons.FIRST}, "pair": {"text": PlaceLessons.BUILD % "Barracks"}})["text"])
	return all


func _skip() -> void:
	await go_to(Stage.HOW_TO_WIN)
	guide()._since -= GuidedStart.GOAL_PAUSE
	await wait(0.6)
	tap(LessonPlate.BUTTON)
	await wait(0.4)
	expect(not main._guided_opening_active and not deck.panel(&"start").visible, "one tap ends the guide")
	expect(line() == GuidedStart.SKIPPED, "and says so: %s" % line())
	await wait(3.0)
	expect(line() == GuidedStart.SKIPPED, "too short to read: %s" % line())
	GameManager.guided_opening_enabled = true
	GameManager.lessons_left.assign(FirstLessons.ALL)
	GameManager._load_preferences()
	expect(not GameManager.guided_opening_enabled and GameManager.lessons_left.is_empty(), "for good")


func _lessons() -> void:
	ResourceManager._player_resources[0] = {"food": 0, "wood": 0, "gold": 0}
	await wait(1.5)
	main._fight_report.watching = true
	main._fight_report.set_process(false)
	deck.refresh(main.deck_orders.build_snapshot())
	guide()._told.clear()
	GameManager.lessons_left.assign([GuidedStart.HURT, FirstLessons.HOUSE])
	await look_at_place(tc.global_position)
	for index: int in 3:
		spawn(T.INFANTRY, 0, Vector2i(4, 3 + index))
	await wait(1.0)
	expect(guide()._moment == "" and guide()._lesson.is_empty(), "nobody is hurt, and no lesson comes during a fight: %s" % line())
	var hurt: UnitBase = main._player_units[0].filter(main._is_live_owned_fighter)[0]
	hurt.global_position = tc.global_position + Vector2(120, 200)
	hurt.hp = 1
	await wait(0.6)
	expect(guide()._text.begins_with("Badly hurt!") and guide()._target in [&"army:all", &"army:hurt"], "the first one badly hurt: %s" % guide()._text)
	expect(card(LessonPlate.BUTTON).caption == "OK" and GuidedStart.HURT not in GameManager.lessons_left, "told once")
	deck.open_bar(&"build")
	await wait(0.4)
	expect(not deck.panel(&"start").visible, "a sentence lies over the Build cards: %s" % line())
	deck.close_bar()
	await wait(0.4)
	expect(deck.panel(&"start").visible, "and it does not come back")
	await wait(0.4)
	tap(LessonPlate.BUTTON)
	await wait(0.4)
	expect(not deck.panel(&"start").visible, "OK closes it: %s" % line())
	hurt.hp = hurt.max_hp
	await wait(0.4)
	hurt.hp = 1
	await wait(0.6)
	expect(guide()._moment == "", "and it does not come again")
	main._fight_report.watching = false
	guide()._close_lesson()
	GameManager.lessons_left.assign([FirstLessons.AGE] as Array[String])
	give(1000)
	guide()._lesson_wait = 0.0
	# The line follows the lesson one refresh later: wait for it, not for a time.
	for look: int in 40:
		if line().begins_with("Tap Age up for Age II."):
			break
		await wait(0.1)
	expect(line().begins_with("Tap Age up for Age II."), "the second age: %s %s" % [line(), guide()._lesson])
	tap(&"town:age")
	await wait(0.5)
	expect(card(&"upgrades:age:raiders").pointed and card(&"upgrades:age:settlers").pointed and line().begins_with("Choose Raiders or Settlers."), "both plans are shown next: %s" % line())
	tap(&"upgrades:age:settlers")
	await wait(0.5)
	expect(guide()._lesson.is_empty(), "doing it ends the lesson")
	await wait(2.5)
	expect(deck.bar_name == &"upgrades", "the row closes by itself")
	deck.close_by_hand()
	GameManager.cancel_research(0, tc)
	GameManager.lessons_left.assign([FirstLessons.SPEND, FirstLessons.SPEND] as Array[String])
	give(1000)
	guide()._lesson_wait = 0.0
	await wait(1.6)
	expect("lies idle. Hold Train and tap Villager three times." in line() and card(&"pad:train").pointed, "idle food: %s" % line())
	expect(GameManager.lessons_left == [FirstLessons.SPEND], "it can come once more")
	guide()._close_lesson()
	deck.toggle_bar(&"train")
	guide()._lesson_wait = 0.0
	await wait(1.6)
	expect("Tap Villager three times." in line() and card(&"train:villager").pointed, "also in the open Train bar: %s" % line())
	guide()._close_lesson()
	deck.close_bar(true)
	main._fight_report.set_process(true)
	GameManager.lessons_left.clear()
	GameManager.save_preferences()


## Told once, in the fight that needs it, and over as soon as they run.
func _running() -> void:
	for unit: Variant in main._player_units[0].duplicate():
		if main._is_live_owned_fighter(unit):
			kill(unit)
	await wait(1.0)
	guide()._told.assign([GuidedStart.HURT, GuidedStart.STORM])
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
	expect(guide()._moment == "", "a fight that goes well needs no lesson: %s" % line())
	for man: UnitBase in men:
		man.hp = man.max_hp * 0.3
	await wait(0.5)
	expect(line() == "Losing a fight? Pull down on Army: they fall back.", "nobody picked: %s" % line())
	expect(card(&"army:all").pointed and card(LessonPlate.BUTTON).caption == "OK", "Army does not glow")
	var picked: Array[Node2D] = []
	picked.assign(men)
	map.selection_mgr.select_many(picked)
	await wait(0.5)
	expect(line() == "Losing a fight? Pull down on your men: they fall back.", "picked: %s" % line())
	expect(guide().beacon.visible and guide().beacon._pull, "the men to press are not marked")
	pull(screen_of(guide().beacon.global_position), Vector2(2, 70))
	await wait(0.6)
	expect(guide()._moment == "" and not guide().beacon.visible, "they run and the lesson stays: %s" % line())
	await wait(0.6)
	expect(guide()._moment == "" and guide().is_guiding(), "it is told twice")

	# Badly beaten under a town, for one who has finished the guided start.
	guide()._end()
	guide()._told.clear()
	GameManager.lessons_left.assign([GuidedStart.FLEE])
	var town: BuildingBase = main._player_buildings[1].filter(func(entry: BuildingBase) -> bool: return entry.building_type == B.TOWN_CENTER)[0]
	for man: UnitBase in men:
		man.max_hp *= 4  # They outlive the test under its arrows.
		man.hp = man.max_hp * 0.45
		man.position = town.global_position + Vector2(-30 * men.find(man), 110)
		man.command_stop()
	await look_at_place(town.global_position + Vector2(-60, 200))
	await wait(0.5)
	expect(line().begins_with("Losing a fight? Pull down on"), "under the arrows of a town: %s" % line())
	expect(GuidedStart.FLEE not in GameManager.lessons_left, "it would come again in the next match")
	await wait(0.4)
	tap(LessonPlate.BUTTON)
	await wait(0.5)
	expect(guide()._moment == "" and not deck.panel(&"start").visible, "OK does not close it")
	main._fight_report.watching = false
	await _second_order(men, town)
	main._fight_report.set_process(true)
	remove(men)


## A second order on the map: the next one can come after it.
func _second_order(men: Array[UnitBase], town: BuildingBase) -> void:
	for man: UnitBase in men:
		man.hp = man.max_hp
		man.position = tc.global_position + Vector2(150 + men.find(man) * 30, 330)
		man.command_stop()
	remove(main._player_units[1].filter(func(one: UnitBase) -> bool: return one.global_position.distance_to(tc.global_position) < 900.0))
	await look_at_place(men[1].global_position)
	GameManager.lessons_left.assign([GuidedStart.STORM])
	guide()._told.clear()
	guide()._orders = 0
	var picked: Array[Node2D] = []
	picked.assign(men)
	map.selection_mgr.select_many(picked)
	await wait(0.4)
	tap_at(open_ground())
	await wait(0.6)
	expect(guide()._moment == "", "one order is no reason yet: %s" % line())
	map.selection_mgr.select_many(picked)
	tap_at(open_ground())
	await wait(0.6)
	expect(line() == "Pull up on a place: they attack everything on the way.", "the second order: %s" % line())
	pull(open_ground(), Vector2(2, -70))
	await wait(0.6)
	expect(guide()._moment == "" and GameManager.lessons_left.is_empty(), "done once, it is known: %s" % line())


## Who last played with older controls is guided once more, then never again.
func _once_more() -> void:
	GameManager.guided_opening_enabled = false
	GameManager.lessons_left.assign([FirstLessons.CAMP])
	GameManager.save_preferences()
	GameManager._load_preferences()
	expect(not GameManager.guided_opening_enabled and GameManager.lessons_left == [FirstLessons.CAMP], "a player of today is guided again")
	var config := ConfigFile.new()
	config.load(GameManager.PREFERENCES_PATH)
	config.set_value("onboarding", "guide_version", 2)
	config.save(GameManager.PREFERENCES_PATH)
	GameManager._load_preferences()
	expect(not GameManager.guided_opening_enabled and GameManager.lessons_left == [FirstLessons.CAMP, GuidedStart.STORM, FirstLessons.FIRST, FirstLessons.PAIR], "who knows the pictures is not told of what is new alone: %s" % [GameManager.lessons_left])
	GameManager.lessons_left.assign([FirstLessons.CAMP])
	GameManager.save_preferences()
	config.load(GameManager.PREFERENCES_PATH)
	config.set_value("onboarding", "guide_version", 3)
	config.save(GameManager.PREFERENCES_PATH)
	GameManager._load_preferences()
	expect(GameManager.lessons_left == [FirstLessons.CAMP, FirstLessons.FIRST, FirstLessons.PAIR], "who knows the pull up is not told where to build: %s" % [GameManager.lessons_left])
	config.erase_section_key("onboarding", "guide_version")
	config.save(GameManager.PREFERENCES_PATH)
	GameManager._load_preferences()
	expect(GameManager.guided_opening_enabled and GameManager.lessons_left.is_empty(), "an earlier player is not guided")
	GameManager.guided_opening_enabled = false
	GameManager.save_preferences()
	GameManager._load_preferences()
	expect(not GameManager.guided_opening_enabled, "it comes more than once")
