extends "res://tools/deck_fixture.gd"
## Taps that come too often, too late or beside a resting thumb. Each case was
## a tap that did something nobody meant.

const B := BuildingData.BuildingType
const U := UnitData.UnitType

var _orders: BuildOrders


func run_cases() -> void:
	case_name = "deck_stray_taps"
	map.fog_of_war.reveal_all()
	await step(1.0)
	_orders = main.deck_orders.handlers[&"build"]
	await _empty_places()
	await _notices()
	await _save_hurt()
	await _unpick()
	await _resting_thumb()
	await _burst_on_barracks()
	await _last_on_the_job()
	await _next_house()
	await _next_house_in_a_save()
	await _lit_card()


## The whole band of an open row keeps a tap, also where a card comes later, and
## says what comes there. Beside the row lies the map.
func _empty_places() -> void:
	var age: int = GameManager.players[0].age
	GameManager.players[0].age = 1
	var scout: UnitBase = spawn(U.SCOUT, 0, Vector2i(5, 3))
	for case: Array in [[&"build", &"build:stable", "Stable comes with Age II"], [&"build", &"build:watch_tower", ""], [&"train", &"train:siege", "Siege comes with Age III"], [&"train", &"train:hire", "Hire comes with Age II"]]:
		deck.open_bar(case[0])
		main.deck_orders.refresh()
		await wait(0.8)
		map.selection_mgr.select_single(scout)
		scout.command_stop()
		var order: int = scout.get_command_generation()
		expect(not card(case[1]).visible, "%s is there in Age I" % case[1])
		tap_at(card(case[1]).get_global_rect().get_center())
		await wait(0.1)
		expect(scout.get_command_generation() == order, "a tap on the empty place of %s sent the Scout away" % case[1])
		expect(case[2] == "" or line() == case[2], "the empty place of %s says '%s'" % [case[1], line()])
	deck.open_bar(&"build")
	expect(not deck.owns_point(card(&"build:house").get_global_rect().position - Vector2(4, 60)), "the map above the row is closed")
	deck.close_bar()
	remove([scout])
	GameManager.players[0].age = age
	main.deck_orders.refresh()
	await wait(0.8)


## A fresh raid card and a fresh news card both keep the tap.
func _notices() -> void:
	var lane := deck.panel(&"notices") as NoticeLane
	var soldier: UnitBase = spawn(U.INFANTRY, 0, Vector2i(5, 3))
	map.selection_mgr.select_single(soldier)
	soldier.command_stop()
	var order: int = soldier.get_command_generation()
	main.deck_orders.handlers[&"field"].notices.offer("Loom is ready", "age_up", NoticeRules.AGE)
	for turn: int in 40:
		if card(&"news:first").visible:
			break
		await wait(0.1)
	expect(card(&"news:first").visible, "no news")
	tap(&"news:first")
	expect(soldier.get_command_generation() == order, "a tap on news that just came moved the army")
	await wait(0.5)
	tap(&"news:first")
	expect(soldier.get_command_generation() == order, "a tap on news moved the army")
	expect(lane.free_places(true, false).size() < lane.free_places(false, false).size(), "a raid takes no place from the news")
	expect(lane.cards.values().all(func(each: DeckCard) -> bool: return each.mouse_filter == Control.MOUSE_FILTER_STOP), "a notice lets touches through")
	remove([soldier])


func _save_hurt() -> void:
	var soldier: UnitBase = spawn(U.INFANTRY, 0, Vector2i(5, 3))
	soldier.hp = soldier.max_hp * 0.2
	map.selection_mgr.select_single(soldier)
	main.deck_orders.refresh()
	expect(card(&"army:hurt").is_visible_in_tree(), "no Save hurt for a hurt soldier")
	soldier.hp = soldier.max_hp
	main.deck_orders.refresh()
	await wait(0.8)
	main.deck_orders.refresh()
	expect(card(&"army:hurt").is_visible_in_tree() and card(&"army:hurt").look == DeckCard.Look.GREY, "Save hurt goes away under the thumb")
	var order: int = soldier.get_command_generation()
	tap(&"army:hurt")
	expect(soldier.get_command_generation() == order, "a late tap on Save hurt became an order")
	remove([soldier])
	await wait(2.3)
	soldier = spawn(U.INFANTRY, 0, Vector2i(5, 3))
	map.selection_mgr.select_single(soldier)
	main.deck_orders.refresh()
	expect(not card(&"army:hurt").is_visible_in_tree(), "the next pad still shows Save hurt")
	remove([soldier])


## What comes up by itself lets the finger through to the map for a moment, X
## for longer when an enemy stands under it. Then it works at once.
func _unpick() -> void:
	var soldier: UnitBase = spawn(U.INFANTRY, 0, Vector2i(5, 3))
	await wait(0.8)
	map.selection_mgr.select_single(soldier)
	snap()
	var place_of: Vector2 = card(&"pad:back").get_global_rect().get_center()
	var order: int = soldier.get_command_generation()
	expect(card(&"pad:back").is_visible_in_tree() and not deck.covers(place_of), "X is there for the finger at once")
	tap_at(place_of)
	expect(soldier.get_command_generation() > order, "a tap where X just came up is no order")
	await wait(0.8)
	map.selection_mgr.select_single(soldier)
	snap()
	await wait(0.4)
	expect(deck.covers(place_of), "X does not take touches after 0.4 s")
	tap_at(place_of)
	expect(map.selection_mgr.selected.is_empty(), "then X does not let go")
	await wait(0.8)
	var enemy: UnitBase = spawn(U.INFANTRY, 1, Vector2i(5, 3))
	enemy.set_physics_process(false)
	enemy.global_position = map.get_canvas_transform().affine_inverse() * place_of
	await frames(3)
	map.selection_mgr.select_single(soldier)
	snap()
	await wait(0.5)
	order = soldier.get_command_generation()
	tap_at(place_of)
	expect(soldier.get_command_generation() > order and map.selection_mgr.selected == [soldier], "X catches the tap on an enemy under it")
	await wait(1.4)
	tap_at(place_of)
	expect(map.selection_mgr.selected.is_empty(), "X is never there while an enemy stands under it")
	remove([soldier, enemy])




## One thumb lies on open ground; the other one still gives orders.
func _resting_thumb() -> void:
	var soldier: UnitBase = spawn(U.INFANTRY, 0, Vector2i(5, 3))
	map.selection_mgr.select_single(soldier)
	soldier.command_stop()
	var ground: Vector2 = open_ground()
	var order: int = soldier.get_command_generation()
	touch(0, ground, true)
	touch(1, ground + Vector2(40, 0), true)
	touch(1, ground + Vector2(40, 0), false)
	expect(soldier.get_command_generation() == order, "two fingers that land together gave an order")
	touch(0, ground, false)
	await wait(0.1)
	touch(0, ground, true)
	await wait(0.32)
	touch(1, ground + Vector2(40, 0), true)
	move(1, ground + Vector2(40, 0), ground + Vector2(120, 0))
	touch(1, ground + Vector2(120, 0), false)
	expect(soldier.get_command_generation() == order, "a pinch gave an order")
	touch(1, ground + Vector2(40, 0), true)
	touch(1, ground + Vector2(40, 0), false)
	expect(soldier.get_command_generation() == order + 1, "a resting thumb swallows the order of the other one")
	touch(0, ground, false)
	expect(soldier.get_command_generation() == order + 1, "the resting thumb gave an order when it left")
	remove([soldier])


func _open() -> void:
	map.selection_mgr.deselect_all()
	deck.close_bar()
	deck.open_bar(&"build")
	await wait(0.95)
	main.deck_orders.refresh()


func _sites() -> Array:
	return main._player_buildings[0].filter(func(each: BuildingBase) -> bool: return each.state == BuildingBase.State.CONSTRUCTING)


func _builders() -> Array:
	return own_villagers().filter(func(worker: Villager) -> bool: return worker.has_active_build_order())


func _finish() -> void:
	for site: BuildingBase in _sites():
		site.complete_instantly()
	await step(1.0)


func _all_work() -> Array[Villager]:
	var crew: Array[Villager] = own_villagers()
	while crew.size() < 6:
		crew.append(spawn(U.VILLAGER, 0, Vector2i(5, 2)) as Villager)
	for index: int in crew.size():
		crew[index].command_stop()
		crew[index].command_gather(map.get_nearest_resource_node(["food", "wood", "gold"][index % 3], tc.global_position, 0))
	return crew


func _burst_on_barracks() -> void:
	_all_work()
	await _open()
	for turn: int in 5:
		tap(&"build:barracks")
		await wait(0.15)
	expect(_sites().size() == 1 and _builders().size() == 1, "five quick taps made %d Barracks with %d builders" % [_sites().size(), _builders().size()])
	expect(line() == "Barracks is on its way", "it says: %s" % line())
	main.deck_orders.refresh()
	expect(card(&"build:barracks").badge == "1", "the card counts '%s' on their way" % card(&"build:barracks").badge)
	# Undone, the next tap is a new one at once.
	deck.undo.pop()
	expect(_sites().is_empty(), "Undo left the Barracks")
	tap(&"build:barracks")
	expect(_sites().size() == 1, "after Undo a tap builds no Barracks: %s" % line())
	await _finish()


## While somebody builds, the last one on a job is left there.
func _last_on_the_job() -> void:
	var crew: Array[Villager] = own_villagers()
	remove(crew.slice(2))
	crew.resize(2)
	crew[0].command_gather(map.get_nearest_resource_node("food", tc.global_position, 0))
	crew[1].command_gather(map.get_nearest_resource_node("wood", tc.global_position, 0))
	await _open()
	tap(&"build:house")
	expect(_builders().size() == 1, "with nobody building the last one on a job must go")
	tap(&"build:barracks")
	expect(_builders().size() == 1 and line() == "The last one on each job stays. Train a villager.", "%d build, and it says: %s" % [_builders().size(), line()])
	await _finish()


func _next_house() -> void:
	_all_work()
	await _open()
	tap(&"build:house")
	var builder: Villager = _builders()[0]
	await wait(0.95)
	tap(&"build:house")
	expect(_sites().size() == 2 and _builders() == [builder], "a second House took %d villagers" % _builders().size())
	expect(line() in ["House is next for the same builder", "House at home is next for the same builder"], "it says: %s" % line())
	expect(not FoundationRescue.needs_builder(_sites()[0]), "the first site lost its builder")
	builder.build_target.complete_instantly()
	await step(2.0)
	main.deck_orders.refresh()
	expect(_sites().size() == 1 and builder.build_target == _sites()[0], "he did not go on to the next House")
	await _finish()


func _next_house_in_a_save() -> void:
	_all_work()
	await _open()
	tap(&"build:house")
	await wait(0.95)
	tap(&"build:house")
	expect(_sites().size() == 2 and _builders().size() == 1, "no House waits")
	await save_and_reload()
	_orders = main.deck_orders.handlers[&"build"]
	map.fog_of_war.reveal_all()
	expect(_sites().size() == 2 and _builders().size() == 1, "after loading %d sites, %d builders" % [_sites().size(), _builders().size()])
	var builder: Villager = _builders()[0]
	builder.build_target.complete_instantly()
	await step(2.0)
	main.deck_orders.refresh()
	expect(_sites().size() == 1 and builder.build_target == _sites()[0], "a loaded match forgets the next House")
	await _finish()


## The Tower card is lit. A late thumb on the place of another card builds nothing.
func _lit_card() -> void:
	_all_work()
	GameManager.players[0].age = 3
	await _open()
	var place_of_house: Vector2 = center(&"build:house")
	var before: int = main._player_buildings[0].size()
	_orders._light(&"build:watch_tower")  # As when it knows no place itself.
	expect((deck.panel(&"build") as DeckBar).alone == &"build:watch_tower", "the Tower card is not lit")
	tap_at(place_of_house)
	expect(main._player_buildings[0].size() == before, "a tap where House was built a Tower there")
	expect(deck.owns_point(place_of_house), "the bar lets the late tap through")
	await wait(0.65)
	expect(not deck.owns_point(place_of_house), "the map under the bar stays closed")
	deck.close_bar()
