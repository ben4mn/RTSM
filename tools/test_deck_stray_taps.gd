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
	await _notices()
	await _save_hurt()
	await _unpick()
	await _resting_thumb()
	await _burst_on_barracks()
	await _last_on_the_job()
	await _next_house()
	await _next_house_in_a_save()
	await _lit_card()
	await _wood()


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


## Every tap in a burst keeps X deaf, so it closes one thing.
func _unpick() -> void:
	var card_x: DeckCard = card(&"pad:back")
	expect(card_x.deaf_again_msec == ControlDeck.BACK_GUARD_MSEC, "X does not stay deaf in a burst")
	var heard: Array[int] = [0]
	var probe := DeckCard.new(&"probe")
	probe.deaf_again_msec = 300
	probe.size = Vector2(60, 60)
	probe.position = Vector2(300, 150)
	deck.add_child(probe)
	probe.acted.connect(func(_id: StringName, _args: Dictionary) -> void: heard[0] += 1)
	probe.ignore_presses(300)
	for turn: int in 4:
		await wait(0.2)
		tap_at(probe.get_global_rect().get_center())
	expect(heard[0] == 0, "a tap in the burst got through: %d" % heard[0])
	await wait(0.4)
	tap_at(probe.get_global_rect().get_center())
	expect(heard[0] == 1, "after a pause the card stays deaf")
	probe.free()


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
	expect(line() == "House is next for the same builder", "it says: %s" % line())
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
	tap(&"build:watch_tower")
	expect((deck.panel(&"build") as DeckBar).alone == &"build:watch_tower", "the Tower card is not lit")
	tap_at(place_of_house)
	expect(main._player_buildings[0].size() == before, "a tap where House was built a Tower there")
	expect(deck.owns_point(place_of_house), "the bar lets the late tap through")
	await wait(0.65)
	expect(not deck.owns_point(place_of_house), "the map under the bar stays closed")
	deck.close_bar()


func _wood() -> void:
	await _open()
	var wood: int = ResourceManager.get_resource(0, "wood")
	var gold: int = ResourceManager.get_resource(0, "gold")
	tap(&"build:buy_wood")
	expect(card(&"build:buy_wood").caption == "+80 wood", "the card says %s" % card(&"build:buy_wood").caption)
	expect(ResourceManager.get_resource(0, "wood") >= wood + 80, "no wood came")
	expect(undo_label().contains("80 wood"), "Undo names '%s'" % undo_label())
	await wait(0.5)
	tap(&"undo:last")
	# The villagers go on working meanwhile.
	expect(absi(ResourceManager.get_resource(0, "wood") - wood) < 60 and absi(ResourceManager.get_resource(0, "gold") - gold) < 60, "Undo did not give the gold back")
