extends "res://tools/deck_fixture.gd"
## Everything a finger can do between a building's card and the map except the
## one tap or drop that is meant. Each of them must cost nothing and leave no
## finger behind, and the next plain tap must pay exactly once.

const B := BuildingData.BuildingType
const TOWER := &"build:watch_tower"

var _orders: BuildOrders
var _price: int = 0


func run_cases() -> void:
	case_name = "deck_build_touch"
	_orders = main.deck_orders.handlers[&"build"]
	_price = int(BuildingData.get_building_cost(B.WATCH_TOWER, 0)["wood"])
	GameManager.players[0].age = 3
	# Nobody brings anything, so every change of the bank is a purchase.
	for worker: Villager in own_villagers():
		worker.command_stop()
	await look_at_place(tc.global_position)
	deck.open_bar(&"build")
	await wait(0.3)
	await _taken_away()
	await _two_fingers()
	await _not_a_tap()
	await _any_finger_once()
	await _soon_and_twice()
	await _next_building()
	await _fog()
	await _water()
	await _mouse()
	await _numbers_change()


func _sites() -> int:
	return main._player_buildings[0].size()


func _bank() -> Dictionary:
	return ResourceManager.get_all_resources(0).duplicate()


func _light() -> void:
	if not _is_lit():
		card(TOWER).ignore_presses(0)  # Deaf after a drag that built nothing.
		tap(TOWER)
		main.deck_orders.refresh()
	expect(_is_lit(), "the Tower does not wait for a place: %s" % line())


func _is_lit() -> bool:
	return map.selection_mgr.deck_tap.is_valid()


## Where a building of this type fits, on free screen.
func _ground(type: int = B.WATCH_TOWER) -> Vector2:
	for y: int in range(126, 350, 10):
		for x: int in range(40, 700, 10):
			var point := Vector2(x, y)
			if not deck.owns_point(point) and _orders.sites.is_legal(type, _orders.sites.tile_around(type, world_of(point))):
				return point
	expect(false, "no room for %s" % BuildingData.get_building_name(type))
	return Vector2.ZERO


func _cancel(finger: int, at: Vector2) -> void:
	var event := InputEventScreenTouch.new()
	event.index = finger
	event.position = at
	event.canceled = true
	get_viewport().push_input(event, true)


## Nothing was bought, no finger is stuck, and one tap still builds one Tower.
func _expect_nothing(sites: int, bank: Dictionary, what: String) -> void:
	await frames(3)
	expect(_sites() == sites and _bank() == bank, "%s built %d and left %s of %s" % [what, _sites() - sites, _bank(), bank])
	expect((map.selection_mgr.get("_active_touch_indices") as Dictionary).is_empty(), "%s left a finger on the map" % what)
	expect(_orders._dragged == &"", "%s left a drag" % what)


func _tap_pays_once(what: String, finger: int = 0) -> void:
	_light()
	var sites: int = _sites()
	var wood: int = ResourceManager.get_resource(0, "wood")
	tap_at(_ground(), finger)
	await frames(3)
	expect(_sites() == sites + 1 and ResourceManager.get_resource(0, "wood") == wood - _price, "after %s one tap built %d for %d wood: %s" % [what, _sites() - sites, wood - ResourceManager.get_resource(0, "wood"), line()])
	expect(not _is_lit(), "after %s the card stays lit" % what)
	await _undo()


func _undo() -> void:
	await wait(0.45)
	tap(&"undo:last")
	await frames(3)
	for worker: Villager in own_villagers():
		worker.command_stop()


## The phone takes the touch: a call, a swipe from the edge.
func _taken_away() -> void:
	var sites: int = _sites()
	var bank: Dictionary = _bank()
	back_in(&"build")
	touch(0, center(&"build:house"), true)
	_cancel(0, center(&"build:house"))
	await _expect_nothing(sites, bank, "a card touch that was taken away")
	back_in(&"build")
	await drag(center(&"build:house"), _ground(B.HOUSE))
	expect(_orders.ghost.active, "no ghost under the finger")
	_cancel(0, _ground(B.HOUSE))
	await _expect_nothing(sites, bank, "a drag that was taken away")
	_light()
	touch(0, _ground(), true)
	_cancel(0, _ground())
	await _expect_nothing(sites, bank, "a map touch that was taken away")
	await _tap_pays_once("a touch that was taken away")


func _two_fingers() -> void:
	var sites: int = _sites()
	var bank: Dictionary = _bank()
	_light()
	var at: Vector2 = _ground()
	for last: int in [0, 1]:
		touch(0, at, true)
		touch(1, at + Vector2(90, 40), true)
		move(1, at + Vector2(90, 40), at + Vector2(120, 60))
		touch(1 - last, at if last == 1 else at + Vector2(120, 60), false)
		touch(last, at if last == 0 else at + Vector2(120, 60), false)
		await _expect_nothing(sites, bank, "a pinch that ends with finger %d" % last)
	expect(_is_lit(), "a pinch put the card down")
	await _tap_pays_once("a pinch")


func _not_a_tap() -> void:
	var sites: int = _sites()
	var bank: Dictionary = _bank()
	_light()
	# Looking around for a place.
	var camera: Vector2 = map.camera.position
	await drag(Vector2(500, 200), Vector2(420, 170))
	touch(0, Vector2(420, 170), false)
	await _expect_nothing(sites, bank, "a look around")
	expect(map.camera.position != camera and _is_lit(), "the map cannot be moved while a card waits")
	# Down on the map, up on a card, and the other way round.
	var at: Vector2 = _ground()
	touch(0, at, true)
	move(0, at, center(&"pad:back"))
	touch(0, center(&"pad:back"), false)
	await _expect_nothing(sites, bank, "a finger that ends on X")
	touch(0, center(&"pad:back"), true)
	move(0, center(&"pad:back"), at)
	touch(0, at, false)
	await _expect_nothing(sites, bank, "a finger that began on X")
	if deck.bar_name != &"build":
		deck.open_bar(&"build")
		await wait(0.3)
	await look_at_place(tc.global_position)
	await _tap_pays_once("a finger over the edge of the bar")


func _any_finger_once() -> void:
	for finger: int in [7, 3]:
		await _tap_pays_once("finger %d" % finger, finger)


## The bar has just made room for the map, and thumbs are fast.
func _soon_and_twice() -> void:
	for wait_frames: int in [2, 6, 18]:
		var sites: int = _sites()
		_light()
		await frames(wait_frames)
		var at: Vector2 = _ground()
		tap_at(at)
		tap_at(at + Vector2(6, 0))
		tap_at(at)
		await frames(3)
		expect(_sites() == sites + 1, "%d frames after the card three quick taps built %d" % [wait_frames, _sites() - sites])
		map.selection_mgr.deselect_all()
		if deck.bar_name != &"build":
			deck.open_bar(&"build")
			await wait(0.3)
		await _undo()


func _next_building() -> void:
	var sites: int = _sites()
	await look_at_place(tc.global_position + Vector2(0, 260))
	_light()
	tap_at(_ground())
	await wait(0.25)
	tap(&"build:town_center")
	tap_at(_ground(B.TOWN_CENTER))
	await frames(3)
	expect(_sites() == sites + 2 and main._player_buildings[0].back().building_type == B.TOWN_CENTER, "the next building needs a second try: %s" % line())
	await _undo()
	await _undo()


## The ground goes dark between the look and the order.
func _fog() -> void:
	var fog: Node = map.fog_of_war
	fog.set_process(false)
	main.set_process(false)
	var sites: int = _sites()
	var bank: Dictionary = _bank()
	var saved: Array = fog.fog_grid.duplicate(true)
	_light()
	var at: Vector2 = _ground()
	_darken()
	tap_at(at)
	await _expect_nothing(sites, bank, "a tap on ground out of sight")
	expect(line() == "You cannot see that ground" and _is_lit(), "in the dark it says: %s" % line())
	tap(TOWER)
	_restore(saved)
	at = _ground(B.HOUSE)
	back_in(&"build")
	await drag(center(&"build:house"), at)
	expect(_orders.ghost.fits, "no room at first: %s" % _orders.ghost.reason)
	_darken()
	touch(0, at, false)
	await _expect_nothing(sites, bank, "a drop on ground that went dark")
	expect(line() == "You cannot see that ground", "after the drop it says: %s" % line())
	_restore(saved)
	fog.set_process(true)
	main.set_process(true)
	await _tap_pays_once("the light came back")


func _darken() -> void:
	for y: int in MapData.MAP_HEIGHT:
		for x: int in MapData.MAP_WIDTH:
			map.fog_of_war.set_debug_tile_state(Vector2i(x, y), MapData.FogState.EXPLORED)


func _restore(grid: Array) -> void:
	for y: int in MapData.MAP_HEIGHT:
		for x: int in MapData.MAP_WIDTH:
			map.fog_of_war.set_debug_tile_state(Vector2i(x, y), grid[y][x])


## The rim of the map takes no building, though one sees it.
func _water() -> void:
	var sites: int = _sites()
	var bank: Dictionary = _bank()
	var type: int = B.WATCH_TOWER
	map.fog_of_war.reveal_all()
	for tile: Vector2i in [Vector2i(0, 30), Vector2i(-3, 30)]:
		expect(not _orders.sites.is_legal(type, tile) and _orders.sites.why_not(type, tile) == "Too close to the water", "at %s it says: %s" % [tile, _orders.sites.why_not(type, tile)])
	await look_at_place(map.tile_to_world(Vector2i(4, 30)))
	_light()
	var rim: Vector2 = screen_of(map.tile_to_world(Vector2i(-4, 30)))
	if not deck.owns_point(rim) and get_viewport().get_visible_rect().has_point(rim):
		tap_at(rim)
	await _expect_nothing(sites, bank, "a tap on the water")
	await look_at_place(tc.global_position)
	await _tap_pays_once("a tap on the water")


## At a desk the first finger is a mouse, and each click also comes as a touch.
func _mouse() -> void:
	var sites: int = _sites()
	var wood: int = ResourceManager.get_resource(0, "wood")
	_light()
	var at: Vector2 = _ground()
	for pressed: bool in [true, false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = pressed
		click.position = at
		get_viewport().push_input(click, true)
		touch(0, at, pressed)
	await frames(3)
	expect(_sites() == sites + 1 and ResourceManager.get_resource(0, "wood") == wood - _price, "one click built %d for %d wood" % [_sites() - sites, wood - ResourceManager.get_resource(0, "wood")])
	await _undo()


## Stocks and people change all the time, also under a finger.
func _numbers_change() -> void:
	var sites: int = _sites()
	back_in(&"build")
	touch(0, center(&"build:house"), true)
	for turn: int in 4:
		give(1)
		main.deck_orders.refresh()
		await frames(1)
	back_in(&"build")
	touch(0, center(&"build:house"), false)
	await frames(2)
	expect(_sites() == sites + 1, "new numbers took the finger off the card")
	await _undo()
	deck.close_bar()
	var bank: Dictionary = _bank()
	await wait(0.45)
	tap(&"pad:build")
	await _expect_nothing(sites, bank, "opening Build")
	expect(deck.bar_name == &"build", "Build did not open")
