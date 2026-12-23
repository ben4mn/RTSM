extends Node
## The deck in a real match: what replaces the old interface, the main pad,
## and two fingers working on the map and on cards at the same time.

const MAIN := preload("res://scenes/main/main.tscn")
## Open ground on the screen, away from everything one can tap.
var field_spot: Vector2

var _failures: Array[String] = []
var _main: Node2D
var _hud: CanvasLayer
var _deck: ControlDeck
var _map: Node2D


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	AudioManager.set_all_enabled(false)
	get_window().size = Vector2i(844, 390)
	GameManager.guided_opening_enabled = false
	ProjectSettings.set_setting(HudDeck.SETTING, true)
	await _start()
	_deck = _hud.get("deck")
	_expect(_deck != null, "the match has no deck")
	if _deck == null:
		return _finish()
	_test_old_interface_is_gone()
	_test_every_touch_has_an_owner()
	_test_strip()
	await _test_home()
	await _test_bars_and_back()
	await _test_two_fingers()
	_test_undo()
	await _test_pause()
	_measure()
	_main.free()
	await get_tree().process_frame

	ProjectSettings.set_setting(HudDeck.SETTING, false)
	await _start()
	_expect(_hud.get("deck") == null and _hud.get_node_or_null("Root/ControlDeck") == null, "the setting must turn the deck off")
	_expect((_hud.get("top_bar") as Control).is_visible_in_tree() and (_hud.get("build_menu_button") as Control).is_visible_in_tree()
		and (_hud.get("_strategy_overview").get("rail") as Control).is_visible_in_tree(), "the old interface must come back")
	ProjectSettings.set_setting(HudDeck.SETTING, true)
	_main.free()
	_finish()


func _start() -> void:
	_main = MAIN.instantiate()
	add_child(_main)
	for frame: int in 900:
		if _main.get("_building_placement") != null and GameManager.current_state == GameManager.GameState.PLAYING:
			break
		await get_tree().process_frame
	_hud = _main.get("hud")
	_map = _main.get("game_map")
	await _frames(10)


func _test_old_interface_is_gone() -> void:
	for field: String in HudDeck.REPLACED:
		var widget: Control = _hud.get(field)
		if widget != null:
			widget.show()
			_expect(not widget.is_visible_in_tree(), "%s is back" % field)
	_hud.apply_mobile_layout(Vector2(844, 390), Rect2(0, 0, 844, 390))
	for place: Array in [["minimap_rect", "minimap"], ["minimap_bg", "minimap"], ["_sacred_site_panel", "sacred"]]:
		_expect((_deck.geometry[place[1]] as Rect2).encloses((_hud.get(place[0]) as Control).get_global_rect()),
			"%s leaves its place: %s" % [place[0], (_hud.get(place[0]) as Control).get_global_rect()])
	_expect((_hud.get_node("Root/GameControlButtons") as Control).get_global_rect().is_equal_approx(_deck.geometry["pause"]), "the pause button left its place")
	_expect(not (_hud.get("top_bar") as Control).is_visible_in_tree(), "the old top bar is back")
	_expect(not (_hud.get("build_menu_button") as Control).is_visible_in_tree(), "the old Build button is back")
	_expect(not (_hud.get("_strategy_overview").get("rail") as Control).is_visible_in_tree(), "the old rail is back")


## Every point of the screen belongs to a card or panel one can see, or to the map.
func _test_every_touch_has_an_owner() -> void:
	var known: Array[Control] = [_deck, _hud.get("minimap_bg"), _hud.get_node("Root/GameControlButtons"), _hud.get("_sacred_site_panel"),
		_hud.get("_notification_container"), _hud.get_node_or_null("Root/BattlefieldFeedback")]
	var open: int = 0
	for y: int in range(3, 390, 12):
		for x: int in range(3, 844, 12):
			var motion := InputEventMouseMotion.new()
			motion.position = Vector2(x, y)
			motion.global_position = motion.position
			get_viewport().push_input(motion, true)
			var taker: Control = get_viewport().gui_get_hovered_control()
			if taker == null:
				open += 1
				_expect(not _deck.owns_point(Vector2(x, y)), "the deck says it owns %d,%d but takes no touch there" % [x, y])
			else:
				_expect(taker.is_visible_in_tree() and known.any(func(one: Control) -> bool: return one != null and (one == taker or one.is_ancestor_of(taker))),
					"%s takes the touch at %d,%d" % [taker.get_path(), x, y])
	_expect(open > 71 * 33 * 0.7, "only %d of %d points reach the map" % [open, 71 * 33])


func _test_strip() -> void:
	_expect(_card(&"town:food").caption == str(int(ResourceManager.get_all_resources(0)["food"])), "Food shows %s" % _card(&"town:food").caption)
	_expect(_card(&"town:homes").caption == "%d/%d" % [GameManager.get_committed_population(0), GameManager.players[0]["population_cap"]], "Homes shows %s" % _card(&"town:homes").caption)
	_expect(not _card(&"army:all").visible and not _card(&"pad:back").visible, "Army and X have nothing to do yet")


func _test_home() -> void:
	var town: BuildingBase = _main.get("_player_town_center")
	var worker: Node2D = _main.get("_player_units")[0][0]
	_map.selection_mgr.select_single(worker)
	var zoom: float = _map.camera.zoom.x
	_map.camera.position = town.global_position + Vector2(-700, 300)
	_tap(&"pad:home")
	_expect(_map.camera.position.distance_to(town.global_position) < 200.0, "Home did not show the town")
	_expect(_map.selection_mgr.selected == [worker] and is_equal_approx(_map.camera.zoom.x, zoom), "Home may only move the camera")
	var second: BuildingBase = _main.call("_spawn_building", BuildingData.BuildingType.TOWN_CENTER, 0, _map.world_to_tile(town.global_position) + Vector2i(0, -16))
	if second != null:
		second.state = BuildingBase.State.ACTIVE
		var first_view: Vector2 = _map.camera.position
		_tap(&"pad:home")
		var second_view: Vector2 = _map.camera.position
		_expect(second_view.distance_to(second.global_position) < first_view.distance_to(second.global_position), "the second tap must show the next town")
		_tap(&"pad:home")
		_expect(_map.camera.position.distance_to(first_view) < 2.0, "the third tap must come round to the first")
		_map.camera.position = town.global_position + Vector2(-700, 300)
		_main.home_attacked.emit(second.global_position)
		_tap(&"pad:home")
		_expect(_map.camera.position.distance_to(second_view) < 2.0, "the attacked town must come first")
	else:
		_failures.append("could not place a second town")
	_map.selection_mgr.deselect_all()
	await _frames(2)


func _test_bars_and_back() -> void:
	for index: int in 3:
		_main.call("_spawn_unit", UnitData.UnitType.INFANTRY, 0, _main.get("_player_town_center").global_position + Vector2(60 + index * 20, 90))
	_main.deck_orders.refresh()
	_expect(_card(&"army:all").visible and _card(&"army:all").badge == "3", "Army must say 3, says %s" % _card(&"army:all").badge)
	_tap(&"army:all")
	_expect(_map.selection_mgr.selected.size() == 3 and _card(&"army:all").look == DeckCard.Look.LIT, "Army did not pick the three")
	_tap(&"pad:train")
	_expect(_deck.bar_name == &"train" and _card(&"train:infantry").is_visible_in_tree() and _card(&"pad:train").look == DeckCard.Look.LIT, "Train did not open")
	_tap(&"pad:build")
	_expect(_deck.bar_name == &"build" and not _card(&"train:infantry").is_visible_in_tree() and _card(&"pad:train").look == DeckCard.Look.NORMAL, "one bar at a time")
	_hud.call("_on_build_menu_pressed")
	_expect(_deck.bar_name == &"", "the Build key must close the bar it opened")
	_tap(&"town:age")
	_expect(_deck.bar_name == &"upgrades", "Age did not open Upgrades")
	_find_open_ground()
	_touch(0, field_spot, true)
	_touch(0, field_spot, false)
	await _frames(2)
	_expect(_deck.bar_name == &"upgrades" and _map.selection_mgr.selected.size() == 3, "a tap on the map closes and drops nothing")
	_tap(&"pad:back")
	_expect(_deck.bar_name == &"" and _map.selection_mgr.selected.size() == 3, "X closes the bar first")
	_main.call("_handle_escape")
	_expect(_map.selection_mgr.selected.is_empty() and GameManager.current_state == GameManager.GameState.PLAYING, "Back then lets go of the soldiers")
	_expect(not _card(&"pad:back").visible, "X has nothing left to do")
	_deck.highlight(&"train:archer")
	_expect(_card(&"pad:train").pointed, "a card in a closed bar is pointed at through its opener")
	_tap(&"pad:train")
	_expect(_card(&"train:archer").pointed and not _card(&"pad:train").pointed, "and by itself once the bar is open")
	_deck.highlight(&"")
	_deck.close_bar()


func _test_two_fingers() -> void:
	var army: Vector2 = _center(&"army:all")
	_tap(&"army:all")
	var fighters: Array = _map.selection_mgr.selected.duplicate()
	# A card is held, the other thumb gives an order on the map.
	_reset(fighters)
	_touch(0, _center(&"pad:train"), true)
	_touch(1, field_spot, true)
	await _frames(2)
	_touch(1, field_spot, false)
	await _frames(2)
	_expect(_moving(fighters), "a map tap beside a held card gave no order")
	_expect(_deck.held_ids() == [&"pad:train"], "the card lost its finger: %s" % [_deck.held_ids()])
	_touch(0, _center(&"pad:train"), false)
	_expect(_deck.bar_name == &"train", "and the card still answers")
	_deck.close_bar()
	# The map finger is first, and a card is tapped before it lifts.
	_reset(fighters)
	await _frames(20)
	_touch(0, field_spot + Vector2(20, 20), true)
	_tap(&"pad:build", 1)
	_touch(0, field_spot + Vector2(20, 20), false)
	await _frames(2)
	_expect(_moving(fighters), "a card tapped during a map tap swallowed the order")
	_expect(_deck.bar_name == &"build", "the card tapped during a map tap did not answer")
	_deck.close_bar()
	# Army is tapped while the map finger is down: the tap commands the army.
	_map.selection_mgr.deselect_all()
	_reset(fighters)
	await _frames(20)
	_touch(0, field_spot, true)
	_tap(&"army:all", 1)
	_touch(0, field_spot, false)
	await _frames(2)
	_expect(_map.selection_mgr.selected.size() == 3 and _moving(fighters), "Army and a map tap together must send the army")
	# One finger pans the map while another holds a card.
	var from: Vector2 = _map.camera.position
	_touch(0, field_spot, true)
	_touch(1, army, true)
	for step: int in 8:
		_drag(0, field_spot + Vector2(-15 * (step + 1), 0), Vector2(-15, 0))
		await get_tree().process_frame
	_expect(_map.camera.position.distance_to(from) > 20.0, "the map did not pan beside a held card")
	_expect(_deck.held_ids() == [&"army:all"], "the pan took the card's finger")
	_touch(0, field_spot - Vector2(120, 0), false)
	_touch(1, army, false)
	await _frames(2)
	_expect(_map.selection_mgr.get("_active_touch_indices").is_empty(), "a finger was left behind on the map")
	# A drag from a card ends where the finger lifts, unless that is the deck.
	var heard: Array[String] = []
	_deck.register_handler(&"army", func(_id: StringName, args: Dictionary) -> void: heard.append(String(args["kind"])))
	for target: Vector2 in [field_spot, _center(&"pad:home"), (_deck.geometry["minimap"] as Rect2).get_center()]:
		_touch(0, army, true)
		_drag(0, target, target - army)
		_touch(0, target, false)
	_expect(heard == ["drag_start", "drop", "drag_start", "drag_cancel", "drag_start", "drop"], "drops: %s" % [heard])
	_main.deck_orders.add_handler(&"army", ArmyOrders.new())


func _test_undo() -> void:
	var undone: Array[String] = []
	_expect(_card(&"undo:last") != null and not _card(&"undo:last").is_visible_in_tree(), "Undo shows with nothing to undo")
	_hud.call("show_action_undo", "House", 8.0, func() -> void: undone.append("house"))
	_expect(_card(&"undo:last").is_visible_in_tree(), "Undo does not show")
	_tap(&"undo:last")
	_expect(undone == ["house"] and not _card(&"undo:last").is_visible_in_tree(), "Undo did not undo")


func _test_pause() -> void:
	_touch(0, _center(&"army:all"), true)
	_main.call("_on_pause_requested")
	_expect(_deck.held_ids().is_empty(), "a pause must let go of the cards")
	_touch(0, _center(&"army:all"), false)
	await _frames(3)
	_tap(&"pad:train")
	_expect(_deck.bar_name == &"", "the deck answered under the pause menu")
	_main.call("_on_resume_requested")
	await _frames(3)
	_tap(&"pad:train")
	_expect(_deck.bar_name == &"train", "the deck is dead after a pause")


func _find_open_ground() -> void:
	for y: int in range(130, 300, 20):
		for x: int in range(200, 640, 20):
			var spot := Vector2(x, y)
			var world: Vector2 = get_viewport().get_canvas_transform().affine_inverse() * spot
			var clear: bool = not _deck.owns_point(spot) and _map.pathfinding.is_walkable(_map.world_to_tile(world))
			for offset: Vector2 in [Vector2.ZERO, Vector2(40, 0), Vector2(-40, 0), Vector2(0, 40), Vector2(0, -40)]:
				clear = clear and _map.selection_mgr.call("_get_node_at", world + offset, true) == null
			if clear:
				field_spot = spot
				return
	_failures.append("no open ground on the screen")


## The deck refreshes 5 times a second, so 1 ms here is 5 ms in every second.
func _measure() -> void:
	for index: int in 100:
		_main.call("_spawn_unit", UnitData.UnitType.INFANTRY, 0, _main.get("_player_town_center").global_position + Vector2(200 + index * 4, 200))
	var started: int = Time.get_ticks_usec()
	for turn: int in 50:
		_main.deck_orders.refresh()
	var each: float = float(Time.get_ticks_usec() - started) / 50000.0
	print("[METRIC] deck refresh with 100 soldiers: %.3f ms" % each)
	_expect(each < 3.0, "a refresh costs %.2f ms" % each)


func _reset(fighters: Array) -> void:
	for unit: UnitBase in fighters:
		unit.command_stop()


func _moving(fighters: Array) -> bool:
	return fighters.all(func(unit: UnitBase) -> bool: return unit.current_state != UnitBase.State.IDLE)


func _card(id: StringName) -> DeckCard:
	return _deck.card(id)


func _center(id: StringName) -> Vector2:
	return _card(id).get_global_rect().get_center()


func _tap(id: StringName, index: int = 0) -> void:
	_expect(_card(id).is_visible_in_tree(), "%s is not there to tap" % id)
	_touch(index, _center(id), true)
	_touch(index, _center(id), false)


func _touch(index: int, at: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = at
	event.pressed = pressed
	get_viewport().push_input(event, true)


func _drag(index: int, at: Vector2, relative: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = at
	event.relative = relative
	get_viewport().push_input(event, true)


func _frames(count: int) -> void:
	for frame: int in count:
		await get_tree().process_frame


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)


func _finish() -> void:
	Engine.time_scale = 1.0
	if _failures.is_empty():
		print("[PASS] deck_match")
	for failure: String in _failures:
		push_error("[FAIL] deck_match: " + failure)
	get_tree().quit(0 if _failures.is_empty() else 1)
