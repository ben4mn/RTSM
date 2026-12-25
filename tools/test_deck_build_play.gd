extends "res://tools/deck_fixture.gd"
## Building with fingers in a real match: taps, a lit card, drags, Undo, the
## builder who goes, and everything that must not build.

const B := BuildingData.BuildingType

var _orders: BuildOrders


func run_cases() -> void:
	case_name = "deck_build_play"
	await resize(Vector2i(667, 375))
	await step(2.0)
	_orders = main.deck_orders.handlers[&"build"]
	GameManager.players[0].age = 3
	await _three_taps()
	await _undo_gives_back()
	await _lit_card()
	await _picked_villager()
	await _drag_to_the_front()
	await _drags_that_build_nothing()
	await _edge_scroll()
	await _too_dear_and_too_early()
	await _nobody_free()
	await _pause()
	await _holds_off()


func _count() -> int:
	return main._player_buildings[0].size()


func _last() -> BuildingBase:
	return main._player_buildings[0].back()


func _open() -> void:
	if deck.bar_name != &"build":
		deck.open_bar(&"build")
		await wait(0.25)


func _builder_of(site: BuildingBase) -> Villager:
	for worker: Villager in own_villagers():
		if worker.build_target == site:
			return worker
	return null


func _finish_sites() -> void:
	for building: BuildingBase in main._player_buildings[0]:
		if building.state == BuildingBase.State.CONSTRUCTING:
			building.complete_instantly()
	deck.undo.clear()
	await step(0.5)


func _three_taps() -> void:
	tap(&"pad:build")
	expect(deck.bar_name == &"build", "Build did not open")
	await wait(0.25)
	var before: int = _count()
	var camera: Vector2 = map.camera.position
	for entry: Array in [[&"build:house", B.HOUSE], [&"build:farm", B.FARM], [&"build:barracks", B.BARRACKS]]:
		tap(entry[0])
		await frames(2)
		expect(_last().building_type == entry[1] and _builder_of(_last()) != null, "%s has no site or no builder: %s" % [entry[0], deck.line_shown()])
	expect(_count() == before + 3, "three taps made %d sites" % (_count() - before))
	expect(map.camera.position == camera, "the camera moved")
	expect(deck.bar_name == &"build", "the bar must stay open")
	var builders: Dictionary = {}
	for site: BuildingBase in main._player_buildings[0].slice(-3):
		builders[_builder_of(site)] = true
	expect(builders.size() == 3, "each site keeps its own builder")
	expect(deck.undo.size() == 3, "%d can be undone" % deck.undo.size())
	await _finish_sites()
	expect(deck.undo.size() == 0, "a finished building cannot be undone")


func _undo_gives_back() -> void:
	await _open()
	var bank: Dictionary = ResourceManager.get_all_resources(0)
	var jobs: Dictionary = {}
	for worker: Villager in own_villagers():
		jobs[worker] = worker.gather_target if worker.has_active_gather_order() else null
	var before: int = _count()
	tap(&"build:barracks")
	await frames(2)
	var builder: Villager = _builder_of(_last())
	expect(_count() == before + 1 and builder != null, "no Barracks: %s" % deck.line_shown())
	expect(card(&"undo:last").is_visible_in_tree() and card(&"undo:last").note == "Barracks", "Undo says %s" % card(&"undo:last").note)
	await wait(0.45)
	var place: Rect2i = Rect2i(map.world_to_tile(_last().global_position), _last().footprint)
	tap(&"undo:last")
	await frames(2)
	expect(_count() == before and ResourceManager.get_resource(0, "wood") >= int(bank["wood"]), "Undo gave %d of %d wood back" % [ResourceManager.get_resource(0, "wood"), bank["wood"]])
	expect(map.pathfinding.is_walkable(place.position), "the ground is still blocked")
	expect(builder != null and builder.build_target == null and builder.gather_target == jobs[builder], "the builder did not go back to his work")


func _lit_card() -> void:
	await _open()
	var before: int = _count()
	tap(&"build:watch_tower")
	await wait(0.2)
	expect(card(&"build:watch_tower").look == DeckCard.Look.LIT and deck.line_shown() == "Tap where the Watch Tower should stand.", "the card does not wait: %s" % deck.line_shown())
	await wait(0.6)  # Late taps on the other cards are swallowed this long.
	expect(card(&"build:house").modulate.a < 0.1 and not deck.owns_point(center(&"build:house")), "the other cards must make room")
	tap(&"build:watch_tower")
	expect(card(&"build:watch_tower").look == DeckCard.Look.NORMAL and _count() == before, "a second tap must put the card down")
	tap(&"build:watch_tower")
	tap(&"pad:build")
	expect(deck.bar_name == &"" and not map.selection_mgr.deck_tap.is_valid(), "its own button closes the row and puts the card down")
	await wait(0.45)
	await _open()
	expect(card(&"build:watch_tower").look == DeckCard.Look.NORMAL, "the card is still lit when the bar opens again")
	var towns: Vector2 = tc.global_position
	await look_at_place(towns)
	tap(&"build:watch_tower")
	tap_at(screen_of(towns + Vector2(0, 40)))
	await frames(2)
	expect(_count() == before and card(&"build:watch_tower").look == DeckCard.Look.LIT and deck.line_shown().begins_with("Too close to your Town Center"),
		"on the Town Center it must explain itself and stay lit: %s" % deck.line_shown())
	expect(map.selection_mgr.selected.is_empty(), "the tap picked something")
	# Another building's card lies there, but it has faded: the map is free.
	var open: Vector2 = _open_ground(B.WATCH_TOWER, [center(&"build:town_center")])
	tap_at(open)
	await frames(2)
	expect(_count() == before + 1 and _last().building_type == B.WATCH_TOWER, "no Tower: %s" % deck.line_shown())
	expect(deck.bar_name == &"build", "the bar is gone after a place on the map")
	var bought: int = _count()
	tap_at(open)
	await frames(2)
	expect(_count() == bought and deck.bar_name == &"build" and map.selection_mgr.selected.is_empty(), "a second tap on the same spot counts")
	await wait(0.8)
	await _finish_sites()
	tap(&"build:town_center")
	tap_at(_open_ground(B.TOWN_CENTER))
	await frames(2)
	expect(_last().building_type == B.TOWN_CENTER and _last() != tc, "no second Town Center: %s" % deck.line_shown())
	# Without a pause the next card.
	before = _count()
	tap(&"build:range")
	await frames(2)
	expect(_count() == before + 1 and _last().building_type == B.ARCHERY_RANGE, "after a place for the Town the tap on Range is lost: %s" % deck.line_shown())
	await wait(0.45)
	tap(&"undo:last")
	await wait(0.45)
	tap(&"undo:last")
	await frames(2)


## A point on the screen where this type fits; `first` is tried before others.
func _open_ground(type: int, first: Array[Vector2] = []) -> Vector2:
	var points: Array[Vector2] = first.duplicate()
	for y: int in range(126, 340, 14):
		for x: int in range(60, 600, 14):
			points.append(Vector2(x, y))
	for point: Vector2 in points:
		var world: Vector2 = get_viewport().get_canvas_transform().affine_inverse() * point
		if not deck.owns_point(point) and _orders.sites.is_legal(type, _orders.sites.tile_around(type, world)):
			return point
	expect(false, "no open ground for %s" % BuildingData.get_building_name(type))
	return Vector2.ZERO


func _picked_villager() -> void:
	deck.close_bar()
	var worker: Villager = own_villagers()[2]
	map.selection_mgr.select_single(worker)
	await frames(2)
	expect(deck.bar_name == &"", "a picked villager opens nothing by himself")
	await _open()
	map.selection_mgr.deselect_all()
	tap(&"build:house")
	await frames(2)
	expect(worker.build_target == _last() and _last().building_type == B.HOUSE, "the picked villager must build")
	await _finish_sites()
	map.selection_mgr.deselect_all()
	deck.close_bar()


func _drag_to_the_front() -> void:
	var front: Vector2 = tc.global_position + (map.tile_to_world(Vector2i(44, 44)) - tc.global_position).normalized() * 700.0
	var soldiers: Array[Node2D] = []
	for index: int in 3:
		soldiers.append(spawn_at(UnitData.UnitType.INFANTRY, 0, map.world_to_tile(front) + Vector2i(index, 0)))
	await step(1.0)
	map.selection_mgr.select_many(soldiers)
	await look_at_place(soldiers[0].global_position)
	await _open()
	var before: int = _count()
	var spot: Vector2 = _open_ground(B.BARRACKS)
	var from: Vector2 = center(&"build:barracks")
	await drag(from, spot + Vector2(0, BuildDrag.LIFT))
	expect(_orders.ghost.active and _orders.ghost.visible and _orders.ghost.fits, "no green ghost: %s" % _orders.ghost.reason)
	var lifted: Vector2 = screen_of(_orders.sites.center_of(B.BARRACKS, _orders.ghost.tile))
	expect(lifted.distance_to(spot) < 40.0, "the ghost floats %s from its place" % (lifted - spot))
	expect(deck.line_shown().begins_with("Builders arrive in"), "the line says: %s" % deck.line_shown())
	expect(card(&"build:barracks").look == DeckCard.Look.LIT and card(&"build:barracks").note == "Cancel", "the dragged card says %s" % card(&"build:barracks").note)
	touch(0, spot + Vector2(0, BuildDrag.LIFT), false)
	await frames(2)
	expect(_count() == before + 1 and _last().building_type == B.BARRACKS and not _orders.ghost.active, "no forward Barracks: %s" % deck.line_shown())
	var builders: int = own_villagers().filter(func(worker: Villager) -> bool: return worker.build_target == _last()).size()
	expect(deck.bar_name == &"build", "the row does not stay after the drag")
	expect(builders == 2, "%d villagers walk to the front" % builders)
	expect(map.selection_mgr.selected.size() == 3, "the soldiers must stay picked")
	await _finish_sites()
	map.selection_mgr.deselect_all()
	for soldier: Node2D in soldiers:
		kill(soldier as UnitBase)
	await look_at_place(tc.global_position)


func _drags_that_build_nothing() -> void:
	await _open()
	var before: int = _count()
	var from: Vector2 = center(&"build:house")
	for case: Array in [[center(&"build:farm"), "over the bar"], [center(&"pad:train"), "over the pad"], [from, "back on its card"],
			[(deck.geometry["minimap"] as Rect2).get_center(), "on the minimap"], [screen_of(tc.global_position) + Vector2(-60, -20) + Vector2(0, BuildDrag.LIFT), "on the Town Center"],
			[(deck.geometry["food"] as Rect2).get_center(), "over the strip"]]:
		var wood: int = ResourceManager.get_resource(0, "wood")
		if case[1] == "back on its card":
			await drag(from, Vector2(330, 150))
			move(0, Vector2(330, 150), from)
			touch(0, from, false)
		else:
			await drag(from, case[0])
			if case[1] == "on the Town Center":
				expect(not _orders.ghost.fits and deck.line_shown() == "Too close to your Town Center", "a red ghost says: %s" % deck.line_shown())
			touch(0, case[0], false)
		await frames(2)
		expect(_count() == before and ResourceManager.get_resource(0, "wood") >= wood, "a drop %s built something" % case[1])
		expect(not _orders.ghost.active and card(&"build:farm").mouse_filter == Control.MOUSE_FILTER_STOP, "a drop %s left the bar away" % case[1])


func _edge_scroll() -> void:
	await _open()
	await look_at_place(tc.global_position)
	var from: Vector2 = center(&"build:house")
	var before: Vector2 = map.camera.position
	await drag(from, Vector2(330, 160))
	expect(map.camera.position == before, "the map scrolled before the finger was at an edge")
	move(0, Vector2(330, 160), Vector2(6, 170))
	await wait(0.5)
	expect(map.camera.position.x < before.x - 60.0, "the map did not scroll at the edge")
	var there: Vector2 = map.camera.position
	touch(0, Vector2(6, 170), false)
	await wait(0.2)
	expect(map.camera.position == there, "the map scrolls on without a finger")
	deck.undo.pop()
	await look_at_place(tc.global_position)


func _too_dear_and_too_early() -> void:
	await _open()
	var before: int = _count()
	ResourceManager._player_resources[0] = {"food": 0, "wood": 10, "gold": 0}
	GameManager.players[0].age = 1
	main.deck_orders.refresh()
	expect(card(&"build:house").missing.has("wood") and [&"build:range", &"build:stable", &"build:watch_tower"].all(func(id: StringName) -> bool: return not card(id).visible),
		"cards: %s" % card(&"build:house").missing)
	tap(&"build:house")
	expect(deck.line_shown().begins_with("House: ") and deck.line_shown().ends_with("more wood"), "too dear says: %s" % deck.line_shown())
	await drag(center(&"build:house"), Vector2(330, 170))
	expect(not _orders.ghost.active, "a building one cannot pay has no ghost")
	touch(0, Vector2(330, 170), false)
	expect(_count() == before, "something was built for nothing")
	deck.undo.clear()  # The House that waits for its wood.
	ResourceManager._player_resources[0] = {"food": 5000, "wood": 5000, "gold": 5000}
	GameManager.players[0].age = 3


func _nobody_free() -> void:
	await _open()
	await wait(0.35)  # The other cards are deaf for 0.3 s after a drop.
	var site: BuildingBase = main._spawn_building(B.HOUSE, 0, _orders.sites.near_home(B.HOUSE))
	site.start_construction()
	for worker: Villager in own_villagers():
		worker.command_build(site)
	deck.say("", 0.0)
	main.deck_orders.refresh()
	expect(card(&"build:barracks").look == DeckCard.Look.GREY and deck.line_shown() == "Everyone is building", "with nobody free: %s" % deck.line_shown())
	var before: int = _count()
	tap(&"build:barracks")
	expect(_count() == before and deck.line_shown() == "Everyone is building. Train a villager.", "and a tap says: %s" % deck.line_shown())
	var builders: Array[Villager] = own_villagers()
	for worker: Villager in builders:
		worker.command_stop()
	expect(FoundationRescue.needs_builder(site), "a site nobody builds needs a builder")
	_orders.send_builder(site)
	expect(_builder_of(site) != null, "nobody was sent")
	await _finish_sites()


func _pause() -> void:
	await _open()
	var before: int = _count()
	await drag(center(&"build:house"), Vector2(330, 150))
	main._on_pause_requested()
	await frames(2)
	touch(0, Vector2(330, 150), false)
	expect(_count() == before, "the pause let the building fall")
	main._on_resume_requested()
	await wait(0.8)
	expect(not _orders.ghost.active and (deck.panel(&"build") as DeckBar).alone == &"", "the ghost stayed after the pause")
	expect(_count() == before, "and nothing is built after it")


func _holds_off() -> void:
	GameManager.hold_shortcuts_enabled = false
	await _open()
	var before: int = _count()
	tap(&"build:house")
	await frames(1)
	expect(deck.bar_name == &"build", "a House closed the bar at once")
	_orders._light(&"build:watch_tower")  # As when it knows no place itself.
	await frames(1)
	# A slow tap counts as well.
	var spot: Vector2 = _open_ground(B.WATCH_TOWER)
	touch(0, spot, true)
	await wait(0.6)
	touch(0, spot, false)
	await frames(2)
	expect(_count() == before + 2, "with holds off: %s" % deck.line_shown())
	GameManager.hold_shortcuts_enabled = true
	await _open()
	_orders._light(&"build:watch_tower")  # As when it knows no place itself.
	spot = _open_ground(B.WATCH_TOWER)
	touch(0, spot, true)
	await wait(0.6)
	touch(0, spot, false)
	await frames(2)
	expect(_count() == before + 3, "a slow tap with holds on: %s" % deck.line_shown())
	deck.close_bar()
