extends "res://tools/deck_fixture.gd"
## The camera and what covers it: Space brings the picked people to where no
## card lies, every edge of the map can be reached, a turned or folded phone
## keeps the place and the zoom, and Home shows the town.

const T := UnitData.UnitType

var _selection: SelectionManager


func _init() -> void:
	speed = 1.0


func run_cases() -> void:
	case_name = "deck_camera"
	_selection = map.selection_mgr
	main.set_process(false)
	await _test_opening()
	await _test_center()
	await _test_center_while_holding()
	_test_edges()
	await _test_other_screen()


## The first look and Home: the Town Center and a villager lie clear of the cards.
func _test_opening() -> void:
	expect(_is_clear(tc), "a card lies on the Town Center at the start")
	expect(own_villagers().any(_is_clear), "no villager can be touched at the start")
	map._set_zoom_anchored(1.6, Vector2(-1, -1), Vector2(-1, -1), true)
	await look_at_place(tc.global_position + Vector2(1500, 600))
	var fog: Array = map.fog_of_war.fog_grid.duplicate(true)
	_key(KEY_H)
	await frames(3)
	expect(_selection.selected == [tc] and _is_seen(tc), "Home does not show and pick the Town Center")
	expect(is_equal_approx(map.camera.zoom.x, 1.6), "Home changed the zoom to %s" % map.camera.zoom.x)
	expect(map.fog_of_war.fog_grid == fog, "Home lifted the fog")
	_selection.deselect_all()
	map.reset_zoom()
	await wait(0.4)


## With any bar open, at the rim of the map too.
func _test_center() -> void:
	for corner: Vector2 in [tc.global_position + Vector2(500, 200), map.tile_to_world(Vector2i(MapData.MAP_WIDTH - 3, MapData.MAP_HEIGHT - 3)), map.tile_to_world(Vector2i(2, 2))]:
		var men: Array[Node2D] = []
		for index: int in 4:
			men.append(place(T.INFANTRY, 0, corner + Vector2(index % 2 * 26, index / 2 * 22)))
			men[index].set_process(false)
		for zoom: float in [0.65, 1.6]:
			for bar: StringName in [&"", &"train", &"build"]:
				map.camera.zoom = Vector2.ONE * zoom
				await look_at_place(tc.global_position)
				_selection.select_many(men)
				if bar == &"":
					deck.close_bar()
				else:
					deck.open_bar(bar)
				await frames(2)
				var revision: int = map.get_camera_interaction_revision()
				_key(KEY_SPACE)
				await frames(3)
				map.camera.reset_smoothing()
				map.camera.force_update_scroll()
				var what: String = "corner %s, zoom %s, bar '%s'" % [corner, zoom, bar]
				expect(map.get_camera_interaction_revision() == revision + 1, "%s: Space moved the camera %d times" % [what, map.get_camera_interaction_revision() - revision])
				for unit: Node2D in men:
					expect(_is_clear(unit), "%s: a soldier lies under a card at %s" % [what, screen_of(unit.global_position)])
				expect(is_equal_approx(map.camera.zoom.x, zoom), "%s: Space changed the zoom to %s" % [what, map.camera.zoom.x])
				expect(_selection.selected == men and men.all(func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.IDLE), "%s: Space gave an order or changed the pick" % what)
				expect(deck.bar_name == bar, "%s: Space closed the bar" % what)
		deck.close_bar()
		remove(men)
	map.reset_zoom()
	await wait(0.4)
	# With nobody picked it does nothing.
	var from: Vector2 = map.camera.position
	_key(KEY_SPACE)
	await frames(2)
	expect(map.camera.position == from, "Space with nobody picked moved the camera")


## A thumb rests on a card meanwhile: it keeps its card and buys nothing.
func _test_center_while_holding() -> void:
	give(1000)
	var men: Array[Node2D] = [place(T.INFANTRY, 0, tc.global_position + Vector2(400, 100))]
	_selection.select_many(men)
	await look_at_place(tc.global_position)
	tap(&"pad:train")
	await wait(0.3)
	var food: int = ResourceManager.get_resource(0, "food")
	touch(0, center(&"train:villager"), true)
	_key(KEY_SPACE)
	await frames(3)
	expect(deck.held_ids() == [&"train:villager"], "Space took the finger from its card: %s" % [deck.held_ids()])
	expect(_is_clear(men[0]), "Space with a held card leaves the soldier under a card")
	expect(ResourceManager.get_resource(0, "food") == food, "Space bought a Villager")
	_cancel(0, center(&"train:villager"))
	expect(ResourceManager.get_resource(0, "food") == food and men[0].current_state == UnitBase.State.IDLE, "the cancelled finger bought or ordered")
	deck.close_bar()
	remove(men)


func _test_edges() -> void:
	var bounds: Rect2 = map.get("_camera_world_bounds")
	for zoom: float in [0.65, 1.6]:
		map.camera.zoom = Vector2.ONE * zoom
		for way: Array in [["camera_up", bounds.position.y, true], ["camera_down", bounds.end.y, true], ["camera_left", bounds.position.x, false], ["camera_right", bounds.end.x, false]]:
			map.camera.position = bounds.get_center()
			Input.action_press(way[0])
			map._update_camera_pan(100.0)
			Input.action_release(way[0])
			map.camera.reset_smoothing()
			map.camera.force_update_scroll()
			var reached: Vector2 = map.camera.get_screen_center_position()
			expect(absf((reached.y if way[2] else reached.x) - way[1]) < 1.1, "zoom %s: %s ends at %s, not at %s" % [zoom, way[0], reached, way[1]])
	map.reset_zoom()


func _test_other_screen() -> void:
	await wait(0.4)
	map.camera.zoom = Vector2.ONE * 1.2
	await look_at_place(tc.global_position)
	var place_before: Vector2 = map.camera.position
	var revision: int = map.get_camera_interaction_revision()
	for size: Vector2i in [Vector2i(844, 700), Vector2i(932, 390), screen]:
		get_window().size = size
		await frames(5)
		expect(map.camera.position.distance_to(place_before) < 1.1 and is_equal_approx(map.camera.zoom.x, 1.2), "%s: another screen moved the camera or changed its zoom" % size)
		expect(map.get_camera_interaction_revision() == revision, "%s: another screen counts as the player's own look" % size)
		var bounds: Rect2 = map.get("_camera_world_bounds")
		var half: Vector2 = map._get_camera_half_view_world()
		expect(map.camera.limit_left == floori(bounds.position.x - half.x) and map.camera.limit_bottom == ceili(bounds.end.y + half.y), "%s: the edges are those of the old screen" % size)


# --- Helpers ---

func _key(code: Key) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = pressed
		get_viewport().push_input(event, true)


func _cancel(finger: int, at: Vector2) -> void:
	var event := InputEventScreenTouch.new()
	event.index = finger
	event.position = at
	event.canceled = true
	get_viewport().push_input(event, true)


func _is_seen(node: Node2D) -> bool:
	return get_viewport().get_visible_rect().grow(-8.0).has_point(screen_of(node.global_position))


## On the screen, and neither feet nor body are under a card.
func _is_clear(node: Node2D) -> bool:
	return _is_seen(node) and [Vector2.ZERO, Vector2(0, -16), Vector2(-10, 0), Vector2(10, 0)].all(func(offset: Vector2) -> bool: return not deck.owns_point(screen_of(node.global_position + offset)))
