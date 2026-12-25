extends "res://tools/deck_fixture.gd"
## What the guide says to somebody who does not follow it is true as well: the
## fight, the victory, the fallen, a shrine nobody wants, a view he moves himself.
## The rival's thinking is off, so the two visitors are staged.

const T := UnitData.UnitType
const B := BuildingData.BuildingType
const Stage := GuidedStart.Stage

var level: int = 0


func _init() -> void:
	case_name = "deck_start_rusher"
	rich = false


func boot() -> bool:
	SkirmishData.town_only = false
	GameManager.selected_difficulty = level
	GameManager.guided_opening_enabled = true
	return await super()


func run_cases() -> void:
	await wait(0.4)
	await _view_is_his()
	await _sheep_and_numbers()
	await _bar_goes()
	await _men_at_home()
	await _arrows_during_the_visit()
	await _victory()
	await _all_fell()
	await _nobody_wants_the_shrine()
	await _medium()


func guide() -> GuidedStart:
	return main.deck_orders.handlers[&"start"]


func men() -> Array:
	return main._player_units[0].filter(main._is_live_owned_fighter)


func go_to(stage: int) -> void:
	main._guided_opening_active = true
	guide()._go_on(stage)
	await wait(0.5)


func said() -> String:
	return guide()._text


## Two of the rival's men, led to the shrine or put there.
func visitors(at: Vector2) -> Array:
	var two: Array = []
	for index: int in 2:
		two.append(place(T.INFANTRY, 1, at + Vector2(index * 30, 0)))
		two[index].command_stop()
	var visit: FirstVisit = guide().visit
	visit.shrine = Opening.nearest_shrine(map)
	visit.came = true
	visit.won = false
	visit._over = false
	visit._sent = two.duplicate()
	main.ai_controller._raid_units = two.duplicate()
	guide()._won_told = false
	guide()._won_left = 0.0
	return two


func _view_is_his() -> void:
	var town: Vector2 = tc.global_position
	guide()._glide_to(map.shrines[0].global_position)
	await wait(0.2)
	await look_at_place(town)
	map.note_camera_interaction()
	await wait(GuidedStart.GLIDE_SECONDS + 0.3)
	expect(map.camera.position.distance_to(town) < 120.0, "the guide takes the view away from him: %s" % (map.camera.position - town))
	guide()._shrine_shown = false
	map.note_camera_interaction()
	tap(&"army:all")
	await wait(1.0)
	expect(map.camera.position.distance_to(town) < 120.0, "he had just looked somewhere and the view goes off")


func _sheep_and_numbers() -> void:
	main.hud.show_notification("Sheep found · it follows your Scout")
	await wait(0.6)
	expect("heep" not in line() and "Sheep found / It follows your Scout" in notices(), "a sheep takes the place of the lesson: %s, %s" % [line(), notices()])
	await look_at_place(map.shrines[1].global_position)
	var site_guard: UnitBase = place(T.INFANTRY, 0, map.sacred_site.global_position)
	site_guard.command_stop()
	await wait(0.6)
	expect(card(&"army:all").badge == str(men().size() - 1), "one at the Site looks like a loss: %s of %d" % [card(&"army:all").badge, men().size()])
	remove([site_guard])


func _bar_goes() -> void:
	give(1000)
	guide().visit._over = true
	await go_to(Stage.ONE_WARRIOR)
	tap(&"pad:train")
	await wait(0.4)
	tap(&"train:infantry")
	await wait(0.4)
	expect(deck.bar_name == &"train", "it goes under his thumb")
	await wait(2.0)
	expect(deck.bar_name == &"train" and guide()._target == &"train:meet", "the next step is in the same bar: %s" % said())
	tap(&"train:meet")
	await wait(2.5)
	expect(deck.bar_name == &"train", "a bar he opened himself is taken away")
	deck.close_bar()


func _men_at_home() -> void:
	guide()._has_learned(GuidedStart.HURT)  # Whoever is hurt first is not the matter here.
	await go_to(Stage.FIRST_FIGHT)
	for man: UnitBase in men():
		man.position = tc.global_position + Vector2(100 + 25 * men().find(man), 160)
		man.command_stop()
	var two: Array = visitors(Opening.nearest_shrine(map).global_position)
	await wait(0.8)
	expect(not guide().visit.is_near() and "Enemies" not in said(), "a fight without his men: %s" % said())
	for man: UnitBase in men():
		man.position = two[0].global_position + Vector2(60 + 20 * men().find(man), 40)
	await look_at_place(two[0].global_position)
	await wait(0.6)
	expect(guide().visit.is_near() and said().begins_with("Enemies!"), "they meet: %s" % said())
	await go_to(Stage.VILLAGERS)
	expect(said().begins_with("Enemies!"), "the Villagers hide the fight: %s" % said())


func _arrows_during_the_visit() -> void:
	for man: Variant in main.ai_controller._raid_units:
		man.position = Opening.nearest_shrine(map).global_position
		man.command_stop()
	var town: BuildingBase = main._player_buildings[1].filter(func(entry: BuildingBase) -> bool: return entry.building_type == B.TOWN_CENTER)[0]
	for man: UnitBase in men():
		man.position = town.global_position + Vector2(-30 * men().find(man), 110)
		man.command_stop()
		man.hp = man.max_hp * 0.45
	main._fight_report.set_process(false)
	main._fight_report.watching = true
	guide()._told.assign([GuidedStart.HURT])
	await look_at_place(town.global_position + Vector2(-60, 200))
	await wait(0.5)
	expect(said().begins_with("Losing a fight?"), "he is not told to run: %s" % said())
	main._fight_report.watching = false
	main._fight_report.set_process(true)
	for man: UnitBase in men():
		man.hp = man.max_hp
		man.position = tc.global_position + Vector2(100 + 25 * men().find(man), 160)
		man.command_stop()
	await wait(0.5)


func _victory() -> void:
	await go_to(Stage.VILLAGERS)
	guide()._villagers_goal = guide()._villagers() + 2
	remove(main.ai_controller._raid_units.duplicate())
	main.ai_controller._raid_units.clear()
	await wait(0.4)
	var two: Array = visitors(Opening.nearest_shrine(map).global_position)
	main.ai_controller._raid_units.clear()
	await wait(0.6)
	expect(guide().visit.is_over() and not guide().visit.won, "called away counts as beaten")
	remove(two)
	two = visitors(Opening.nearest_shrine(map).global_position)
	# A third one still strikes his men: nothing is won yet.
	var third: UnitBase = place(T.INFANTRY, 1, men()[0].global_position + Vector2(90, 0))
	third.set_process(false)
	third.max_hp = 100000
	third.hp = 100000
	for man: UnitBase in two:
		kill(man)
	await wait(0.8)
	expect(guide().visit.won and not said().begins_with("You won."), "with an enemy beside his men it says: %s" % said())
	remove([third])
	await wait(0.6)
	expect(said().begins_with("You won."), "the victory is not told at once: %s" % said())
	expect("Keep your men" not in said(), "nobody stands there: %s" % said())
	await wait(GuidedStart.WON_SECONDS)
	expect("Villager" in said(), "and then the step goes on: %s" % said())


func _all_fell() -> void:
	give(1000)
	var two: Array = visitors(Opening.nearest_shrine(map).global_position)
	for man: UnitBase in two:
		kill(man)
	for man: UnitBase in men():
		kill(man)
	await wait(0.8)
	expect("You won" not in said() and said().begins_with("Your soldiers fell."), "all are dead and he hears: %s" % said())


func _nobody_wants_the_shrine() -> void:
	for index: int in 3:
		place(T.INFANTRY, 0, tc.global_position + Vector2(100 + 30 * index, 160)).command_stop()
	for shrine: Node2D in map.shrines:
		shrine.owning_player = -1
		shrine.state = shrine.SiteState.NEUTRAL
		shrine.capture_progress = 0.0
	guide().visit._over = false
	guide().visit.came = false
	await go_to(Stage.TAKE_SHRINE)
	tap(&"army:all")
	await wait(1.0)
	expect("shrine" in said(), "the shrine is asked for: %s" % said())
	guide()._asked = GuidedStart.IGNORED_SECONDS
	guide()._villagers_goal = guide()._villagers() + 2
	await wait(0.5)
	expect(main._guided_stage == Stage.SEE_TOWN or main._guided_stage == Stage.VILLAGERS, "it is asked for all match long: %d" % main._guided_stage)
	expect("on their way" not in said(), "nobody is on his way: %s" % said())
	await go_to(Stage.FIRST_FIGHT)
	expect(main._guided_stage != Stage.FIRST_FIGHT and "shrine" not in said(), "and once more: %s" % said())


## A rival who sends his own three at once needs more than three to beat.
func _medium() -> void:
	level = 1
	main.free()
	await get_tree().process_frame
	expect(await boot(), "the second match does not start")
	give(1000)
	await wait(0.6)
	tap(&"army:all")
	await wait(0.5)
	expect(said() == "Hold Train and tap Warrior three times.", "three go into an even fight: %s" % said())
	tap(&"pad:train")
	await wait(0.4)
	for index: int in 3:
		tap(&"train:infantry")
		await wait(0.3)
	expect("Villager" in said(), "nothing to do while they train: %s" % said())
	guide()._villagers_goal = guide()._villagers()
	for look: int in 300:
		await wait(0.1)
		expect("small map" not in said(), "he is sent to the small map while the view is on its way")
		if "shrine" in said():
			break
	await wait(2.0)
	expect("Tap the shrine." in said() and deck.bar_name == &"train", "the shrine is shown and the row stays his: %s, %s" % [said(), deck.bar_name])
	var shrine: Node2D = Opening.nearest_shrine(map)
	for index: int in 3:
		place(T.INFANTRY, 0, tc.global_position + Vector2(100 + 30 * index, 160))
	for man: UnitBase in men():
		man.position = shrine.global_position + Vector2(20 * men().find(man) - 50, 10)
		man.command_stop()
	await look_at_place(shrine.global_position)
	await go_to(Stage.FIRST_FIGHT)
	expect(main._guided_stage == Stage.FIRST_FIGHT and (said() == "" or said().to_lower().contains("tap villager")), "they stand there and he is told to watch: %s" % said())
	var foe: UnitBase = place(T.INFANTRY, 1, shrine.global_position + Vector2(60, 0))
	foe.max_hp = 5000
	foe.hp = 5000
	await wait(0.8)
	expect(said().begins_with("Enemies!"), "they fight: %s" % said())
	remove([foe])
