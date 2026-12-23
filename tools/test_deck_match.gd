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
	await _test_look()
	await _test_bars_and_back()
	await _test_two_fingers()
	if _deck.panel(&"clock") != null:
		await _test_field_panels()
	await _test_undo()
	await _test_pause()
	await _test_drag_called_off()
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


func _test_look() -> void:
	var town: BuildingBase = _main.get("_player_town_center")
	var worker: Node2D = _main.get("_player_units")[0][0]
	_look_at(town.global_position)
	_expect(not _card(&"pad:look").visible, "the eye has nothing to show while one looks at the town and has no soldiers")
	_map.selection_mgr.select_single(worker)
	var zoom: float = _map.camera.zoom.x
	var away: Vector2 = town.global_position + Vector2(-900, 400)
	_look_at(away)
	_expect(_card(&"pad:look").visible and _card(&"pad:look").caption == "See town", "away from home it must say See town")
	_tap(&"pad:look")
	_expect(_shows(town.global_position), "See town did not show the town")
	_expect(_map.selection_mgr.selected == [worker] and is_equal_approx(_map.camera.zoom.x, zoom), "the eye may only move the camera")
	_map.selection_mgr.deselect_all()
	# Two soldiers far away: the button leads there and back, a double tap does not.
	var front: Vector2 = town.global_position + Vector2(1500, 500)
	var soldiers: Array[Node2D] = []
	for index: int in 2:
		soldiers.append(_spawn(UnitData.UnitType.INFANTRY, front + Vector2(index * 30, 0)))
	await _wait(0.45)
	_main.deck_orders.refresh()
	_expect(_card(&"pad:look").caption == "See army", "beside the town it must say See army")
	_tap(&"pad:look")
	_tap(&"pad:look")
	_expect(_shows(soldiers[0].global_position), "See army did not show the soldiers, or the second tap went back")
	_expect(_card(&"pad:look").caption == "See town", "and then See town")
	# A town under attack that one cannot see wins over the army.
	var second: BuildingBase = _main.call("_spawn_building", BuildingData.BuildingType.TOWN_CENTER, 0, _map.world_to_tile(town.global_position) + Vector2i(0, -16))
	if second != null:
		second.state = BuildingBase.State.ACTIVE
		_look_at(town.global_position)
		_main.home_attacked.emit(second.global_position)
		await _wait(0.45)
		_main.deck_orders.refresh()
		_expect(_card(&"pad:look").caption == "See town", "the attacked town must come before the army")
		_tap(&"pad:look")
		_expect(_shows(second.global_position), "the eye did not go to the attacked town")
		_main.get("_player_buildings")[0].erase(second)
		second.free()
	else:
		_failures.append("could not place a second town")
	for soldier: Node2D in soldiers:
		_main.get("_player_units")[0].erase(soldier)
		soldier.free()
	_look_at(town.global_position)
	await _frames(2)


## Spawns as many as the test asks for, whatever the Houses allow.
func _spawn(type: int, at: Vector2) -> Node2D:
	GameManager.players[0]["max_population"] = 300
	GameManager.players[0]["population_cap"] = 300
	var unit: Node2D = _main.call("_spawn_unit", type, 0, at)
	_expect(unit != null, "a unit was not spawned")
	return unit


func _look_at(place: Vector2) -> void:
	_map.camera.position = place
	_map._clamp_camera()
	_map.camera.reset_smoothing()
	_map.camera.force_update_scroll()
	_main.deck_orders.refresh()


func _shows(place: Vector2) -> bool:
	_map.camera.force_update_scroll()
	return get_viewport().get_visible_rect().has_point(get_viewport().get_canvas_transform() * place)


func _test_bars_and_back() -> void:
	for index: int in 3:
		_spawn(UnitData.UnitType.INFANTRY, _main.get("_player_town_center").global_position + Vector2(60 + index * 20, 90))
	_main.deck_orders.refresh()
	_expect(_card(&"army:all").visible and _card(&"army:all").badge == "3", "Army must say 3, says %s" % _card(&"army:all").badge)
	_tap(&"army:all")
	_expect(_map.selection_mgr.selected.size() == 3 and _card(&"army:all").look == DeckCard.Look.PICKED, "Army did not pick the three")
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
	_expect(_card(&"pad:back").caption == "Close", "X must say Close over an open bar, says %s" % _card(&"pad:back").caption)
	_tap(&"pad:back")
	_tap(&"pad:back")
	_expect(_deck.bar_name == &"" and _map.selection_mgr.selected.size() == 3, "X closes the bar first, and its double tap drops nobody")
	_expect(_card(&"pad:back").caption == "Unpick", "and then says Unpick")
	_main.call("_handle_escape")
	_expect(_map.selection_mgr.selected.is_empty() and GameManager.current_state == GameManager.GameState.PLAYING, "Back then lets go of the soldiers")
	_expect(not _card(&"pad:back").visible, "X has nothing left to do")
	await _test_back_guard()
	_deck.highlight(&"train:archer")
	_expect(_card(&"pad:train").pointed, "a card in a closed bar is pointed at through its opener")
	_tap(&"pad:train")
	_expect(_card(&"train:archer").pointed and not _card(&"pad:train").pointed, "and by itself once the bar is open")
	_deck.highlight(&"")
	_deck.close_bar()


## X says Close or Unpick; a tap meant for the one never does the other.
func _test_back_guard() -> void:
	var picked: Callable = func() -> int: return _map.selection_mgr.selected.size()
	_tap(&"army:all")
	_tap(&"pad:train")
	_tap(&"pad:train")
	_tap(&"pad:back")
	_expect(_deck.bar_name == &"" and picked.call() == 3, "X just after Train closed its own bar dropped the army")
	await _wait(0.45)
	_tap(&"pad:train")
	_touch(0, _center(&"pad:back"), true)
	_tap(&"pad:train", 1)
	_touch(0, _center(&"pad:back"), false)
	_expect(_deck.bar_name == &"" and picked.call() == 3, "a finger that landed on Close dropped the army")
	_tap(&"pad:train")
	_tap(&"pad:back")
	_tap(&"pad:build")
	_tap(&"pad:back")
	_expect(_deck.bar_name == &"" and picked.call() == 3, "X must close the next bar at once")
	await _wait(0.45)
	_tap(&"pad:back")
	_expect(picked.call() == 0, "X must unpick once it has said so for a while")
	_main.call("_on_building_selected_for_placement", BuildingData.BuildingType.HOUSE)
	_main.deck_orders.refresh()
	_expect(_main.get("_placement_active") and _card(&"pad:back").caption == "Cancel", "X must offer to cancel the building in hand")
	_tap(&"pad:train")
	_expect(_card(&"pad:back").caption == "Close", "over a bar X says Close")
	_tap(&"pad:back")
	_expect(_deck.bar_name == &"" and _main.get("_placement_active"), "and then closes the bar, not the building in hand")
	_main.deck_orders.back()
	_expect(not _main.get("_placement_active"), "then X puts the building away")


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
	# A slide to a neighbour on the pad is neither a tap nor a drag.
	var build: Vector2 = _center(&"pad:build")
	_touch(0, army, true)
	_drag(0, build, build - army)
	_touch(0, build, false)
	_expect(heard.filter(func(kind: String) -> bool: return kind != "down").is_empty() and _deck.bar_name == &"", "a slide on the pad: %s" % [heard])
	heard.clear()
	for target: Vector2 in [field_spot, build, (_deck.geometry["minimap"] as Rect2).get_center()]:
		_touch(0, army, true)
		_drag(0, field_spot, field_spot - army)
		_drag(0, target, target - army)
		_touch(0, target, false)
	heard.assign(heard.filter(func(kind: String) -> bool: return kind != "drag_move"))
	_expect(heard == ["drag_start", "drop", "drag_start", "drag_cancel", "drag_start", "drop"], "drops: %s" % [heard])
	_main.deck_orders.add_handler(&"army", ArmyOrders.new())


## Pause, minimap and notices are deck panels too, once the field's part is in.
func _test_field_panels() -> void:
	_tap(&"army:all")
	var fighters: Array = _map.selection_mgr.selected.duplicate()
	_reset(fighters)
	var minimap: Vector2 = (_deck.geometry["minimap"] as Rect2).get_center()
	var home: Vector2 = _map.camera.position
	_touch(0, field_spot, true)
	_touch(1, minimap, true)
	_touch(1, minimap, false)
	_touch(0, field_spot, false)
	await _frames(2)
	_expect(_deck.owns_point(minimap) and _moving(fighters), "a tap on the minimap swallowed the order of the map finger")
	_look_at(home)
	_deck.panel(&"notices").refresh({"field": {"raid": {"count": "4 enemies", "where": "at home"}, "bell": "hide"}})
	_expect(_card(&"field:raid").is_visible_in_tree(), "the raid notice does not show")
	for area: StringName in [&"notices", &"sacred", &"clock"]:
		# News is only read: it takes no touch, so its place is the map's.
		for each: DeckCard in _deck.panel(area).cards.values():
			if each.is_visible_in_tree() and each.mouse_filter != Control.MOUSE_FILTER_IGNORE:
				var middle: Vector2 = each.get_global_rect().get_center()
				_expect(_deck.owns_point(middle) and _deck.call("_off_the_map", middle), "%s is not the deck's" % each.id)
	_touch(0, _center(&"army:all"), true)
	_tap(&"field:pause", 1)
	_expect(GameManager.current_state == GameManager.GameState.PAUSED, "pause must answer beside a held card")
	_touch(0, _center(&"army:all"), false)
	_main.call("_on_resume_requested")
	await _frames(3)


func _test_undo() -> void:
	var undone: Array[String] = []
	_expect(_card(&"undo:last") != null and not _card(&"undo:last").is_visible_in_tree(), "Undo shows with nothing to undo")
	_hud.call("show_action_undo", "House", 8.0, func() -> void: undone.append("house"))
	_expect(_card(&"undo:last").is_visible_in_tree(), "Undo does not show")
	_tap(&"undo:last")
	_expect(undone.is_empty(), "Undo must be deaf while it appears")
	await _wait(0.45)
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
	_deck.close_bar()


## Whatever ends a drag, its handler hears of it and can clear its marks.
func _test_drag_called_off() -> void:
	var spy := Spy.new()
	_main.deck_orders.add_handler(&"army", spy)
	var army: Vector2 = _center(&"army:all")
	_touch(0, army, true)
	_drag(0, field_spot, field_spot - army)
	_main.call("_on_pause_requested")
	_expect(spy.heard == ["drag_start", "drag_cancel"], "a pause during a drag: %s" % [spy.heard])
	_touch(0, field_spot, false)
	_main.call("_on_resume_requested")
	await _frames(3)
	spy.heard.clear()
	_touch(0, army, true)
	_drag(0, field_spot, field_spot - army)
	GameManager.set_state(GameManager.GameState.GAME_OVER)
	_expect(spy.heard == ["drag_start", "drag_cancel"] and _deck.held_ids().is_empty(), "the end of the match during a drag: %s" % [spy.heard])
	_touch(0, field_spot, false)
	GameManager.set_state(GameManager.GameState.PLAYING)
	_main.deck_orders.add_handler(&"army", ArmyOrders.new())


class Spy extends DeckHandler:
	var heard: Array[String] = []

	func handle(_id: StringName, args: Dictionary) -> void:
		heard.append(String(args["kind"]))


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
		_spawn(UnitData.UnitType.INFANTRY, _main.get("_player_town_center").global_position + Vector2(200 + index * 4, 200))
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


func _wait(seconds: float) -> void:
	var until: int = Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame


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
