extends "res://tools/deck_fixture.gd"
## A paid site and its builder: who counts as one, the Builder card on the
## site's bar, and the news that nobody builds.

const B := BuildingData.BuildingType
const SEND := &"building:special"


func run_cases() -> void:
	case_name = "deck_foundation"
	GameManager.players[0].age = 3
	await look_at_place(tc.global_position)
	await _who_counts()
	await _touches()
	await _site_done_under_the_finger()
	await _one_from_work()
	await _news()


## A Barracks somebody paid for a moment ago, its builder on the way.
func _new_site() -> BuildingBase:
	for worker: Villager in own_villagers():
		worker.command_stop()
	map.selection_mgr.deselect_all()
	if deck.bar_name != &"build":
		deck.open_bar(&"build")
	await wait(0.3)
	tap(&"build:barracks")
	await frames(2)
	var site: BuildingBase = main._player_buildings[0].back()
	expect(site.building_type == B.BARRACKS and _builder(site) != null, "no Barracks with a builder: %s" % line())
	deck.close_bar()
	deck.undo.clear()
	return site


func _builder(site: BuildingBase) -> Villager:
	for worker: Villager in own_villagers():
		if worker.build_target == site and worker.has_active_build_order():
			return worker
	return null


func _crew(site: BuildingBase) -> int:
	return own_villagers().filter(func(worker: Villager) -> bool: return worker.build_target == site and worker.has_active_build_order()).size()


func _pick(site: BuildingBase) -> void:
	map.selection_mgr.select_single(site)
	main.deck_orders.refresh()
	await wait(0.35)


## What the site's bar says must be what the villagers do.
func _expect_open(site: BuildingBase, open: bool, when: String) -> void:
	main.deck_orders.refresh()
	expect(FoundationRescue.needs_builder(site) == open, "%s: the site %s a builder" % [when, "has" if open else "lacks"])
	expect(card(SEND).is_visible_in_tree() == open, "%s: the Builder card is %s" % [when, "missing" if open else "there"])


func _end(site: BuildingBase) -> void:
	map.selection_mgr.deselect_all()
	site.complete_instantly()
	await frames(2)


func _who_counts() -> void:
	var site: BuildingBase = await _new_site()
	var builder: Villager = _builder(site)
	await _pick(site)
	_expect_open(site, false, "on his way")
	expect(await step_until(func() -> bool: return site.build_progress > 0.02, 60.0), "he never began")
	_expect_open(site, false, "at work")
	builder.take_damage(1.0)
	expect(builder.is_auto_recovering(), "a hit does not make him run")
	_expect_open(site, false, "running from a hit")
	expect(await step_until(func() -> bool: return not builder.is_auto_recovering(), 60.0) and builder.has_active_build_order(), "he does not come back to the site")
	builder.command_move(tc.global_position)
	expect(builder.build_target == site, "this case needs a villager who remembers the site")
	_expect_open(site, true, "sent away")
	builder.command_stop()
	_expect_open(site, true, "stopped")
	builder.take_damage(1.0)
	expect(builder.is_auto_recovering(), "a second hit does not make him run")
	_expect_open(site, true, "running, but not from this job")
	# Only a living villager of mine counts.
	var foreign: Villager = main._player_units[1].filter(func(unit: UnitBase) -> bool: return unit is Villager)[0]
	foreign.build_target = site
	foreign.set_state(UnitBase.State.BUILDING)
	_expect_open(site, true, "with a villager of the rival")
	foreign.build_target = null
	foreign.command_stop()
	builder.command_build(site)
	_expect_open(site, false, "sent back")
	var progress: float = site.build_progress
	kill(builder)
	_expect_open(site, true, "after his death")
	expect(site.build_progress == progress, "the walls grew by themselves")
	var enemy_site: BuildingBase = main._spawn_building(B.HOUSE, 1, map.world_to_tile(main._player_buildings[1][0].global_position) + Vector2i(9, 9))
	enemy_site.start_construction()
	map.selection_mgr.deselect_all()
	await _pick(enemy_site)
	expect(not card(SEND).is_visible_in_tree(), "the rival's site tells who builds it")
	enemy_site.complete_instantly()
	var other: Villager = own_villagers()[0]
	map.selection_mgr.select_single(other)
	main._on_build_command(site)
	expect(_builder(site) == other, "a picked villager does not take the site over")
	expect(await step_until(func() -> bool: return site.state == BuildingBase.State.ACTIVE, 200.0), "he does not finish it")
	await _end(site)


## Only a tap that ends on the card sends somebody, and only one.
func _touches() -> void:
	var site: BuildingBase = await _new_site()
	_builder(site).command_stop()
	await _pick(site)
	var bank: Dictionary = ResourceManager.get_all_resources(0).duplicate()
	var camera: Vector2 = map.camera.position
	var at: Vector2 = center(SEND)
	touch(0, at, true)
	var event := InputEventScreenTouch.new()
	event.position = at
	event.canceled = true
	get_viewport().push_input(event, true)
	expect(_crew(site) == 0, "a touch that was taken away sent somebody")
	await drag(at, at + Vector2(0, -140))
	touch(0, at + Vector2(0, -140), false)
	expect(_crew(site) == 0, "a finger that slid off sent somebody")
	# Somebody else gets there first.
	touch(0, at, true)
	expect(_crew(site) == 0, "the press alone sent somebody")
	var first: Villager = own_villagers()[1]
	first.command_build(site)
	main.deck_orders.refresh()
	touch(0, at, false)
	expect(_crew(site) == 1 and _builder(site) == first, "a late finger sent a second one")
	first.command_stop()
	main.deck_orders.refresh()
	await wait(0.35)
	tap(SEND)
	expect(_crew(site) == 1, "one tap sent %d" % _crew(site))
	expect(ResourceManager.get_all_resources(0) == bank and map.camera.position == camera and map.selection_mgr.selected == [site], "sending costs something or moves the view")
	tap_at(at)
	expect(_crew(site) == 1, "a second tap sent %d" % _crew(site))
	await _end(site)


## The Barracks stands before the finger lifts: its Levy lies there now.
func _site_done_under_the_finger() -> void:
	var site: BuildingBase = await _new_site()
	_builder(site).command_stop()
	await _pick(site)
	ResourceManager._player_resources[0] = {"food": 900, "wood": 10, "gold": 900}
	main.deck_orders.refresh()
	touch(0, center(SEND), true)
	site.complete_instantly()
	main.deck_orders.refresh()
	await frames(2)
	var bank: Dictionary = ResourceManager.get_all_resources(0).duplicate()
	var people: int = GameManager.get_committed_population(0)
	touch(0, center(SEND), false)
	await frames(2)
	expect(ResourceManager.get_all_resources(0) == bank and GameManager.get_committed_population(0) == people, "the finger for a builder bought something: %s of %s" % [ResourceManager.get_all_resources(0), bank])
	give(5000)
	await _end(site)


## With nobody idle one leaves his work, and keeps what he carries.
func _one_from_work() -> void:
	var site: BuildingBase = await _new_site()
	for worker: Villager in own_villagers():
		worker.command_gather(map.get_nearest_reachable_resource_node("wood", worker.global_position, 0, {}, worker))
	var idle: Villager = own_villagers()[2]
	idle.command_stop()
	await _pick(site)
	tap(SEND)
	expect(_builder(site) == idle, "the idle one stays idle")
	idle.command_gather(map.get_nearest_reachable_resource_node("wood", idle.global_position, 0, {}, idle))
	for worker: Villager in own_villagers():
		worker.set("_cargo", {"wood": 3})
		worker.carried_amount = 3
	main.deck_orders.refresh()
	await wait(0.35)
	tap(SEND)
	var builder: Villager = _builder(site)
	expect(_crew(site) == 1 and builder != null and builder.get_carried_resources() == {"wood": 3}, "nobody left his trees, or he lost his wood: %s" % line())
	var trees: Node2D = builder.get("_saved_gather_target")
	await wait(0.45)
	tap(&"undo:last")
	expect(_crew(site) == 0 and builder.gather_target == trees and builder.get_carried_resources() == {"wood": 3}, "Undo does not send him back to his trees")
	tc.bell_active = true
	builder.command_stop()
	main.deck_orders.refresh()
	await wait(0.35)
	tap(SEND)
	expect(_crew(site) == 0 and line().begins_with("The bell rings"), "under the bell it says: %s" % line())
	tc.bell_active = false
	await _end(site)


## A site nobody builds is news once. A tap there leads to the Builder card.
func _news() -> void:
	var site: BuildingBase = await _new_site()
	const TEXT := "Barracks has no builder"
	await step(BuildOrders.DESERTED_SECONDS * 0.6)
	site.build_progress = 0.0
	await step(BuildOrders.DESERTED_SECONDS * 0.6)
	await wait(0.5)
	expect(TEXT not in notices(), "news about a site that has its builder")
	site.build_progress = 0.0
	_builder(site).command_stop()
	await step(BuildOrders.DESERTED_SECONDS * 0.5)
	expect(TEXT not in notices(), "the news comes at once")
	expect(await step_until(func() -> bool: return TEXT in notices(), 20.0), "nobody says that the site stands alone: %s" % [notices()])
	await wait(0.6)
	var bank: Dictionary = ResourceManager.get_all_resources(0).duplicate()
	await look_at_place(tc.global_position + Vector2(900, 0))
	tap(&"news:first")
	await wait(0.4)
	expect(map.selection_mgr.selected == [site] and deck.bar_name == &"building" and card(SEND).is_visible_in_tree(), "the news does not lead to the site")
	expect(get_viewport().get_visible_rect().has_point(screen_of(site.global_position)), "the site is not in view")
	expect(_crew(site) == 0 and ResourceManager.get_all_resources(0) == bank, "looking there already did something")
	map.selection_mgr.deselect_all()
	await wait(6.0)
	expect(TEXT not in notices(), "the same news twice")
	# Forgotten again after somebody was there, and gone when somebody comes.
	own_villagers()[0].command_build(site)
	await wait(0.6)
	own_villagers()[0].command_stop()
	(main.deck_orders.handlers[&"field"] as FieldOrders).notices = NoticeRules.new()
	expect(await step_until(func() -> bool: return TEXT in notices(), 40.0), "the second time nobody says it")
	own_villagers()[0].command_build(site)
	await wait(1.1)  # A button that goes still catches the tap meant for it for 0.3 s.
	expect(TEXT not in notices(), "the news stays though a builder comes")
	await _end(site)
