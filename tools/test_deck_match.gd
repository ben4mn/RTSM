extends "res://tools/deck_fixture.gd"
## The deck in a real match: what replaces the old interface, the main pad,
## and two fingers working on the map and on cards at the same time.

## Open ground on the screen, away from everything one can tap.
var field_spot: Vector2

var _hud: CanvasLayer


func _init() -> void:
	speed = 1.0
	rich = false


func run_cases() -> void:
	case_name = "deck_match"
	_hud = main.hud
	_test_old_interface_is_gone()
	_test_every_touch_has_an_owner()
	_test_strip()
	await _test_look()
	await _test_bars_and_back()
	await _test_two_fingers()
	await _test_field_panels()
	await _test_undo()
	await _test_pause()
	await _test_drag_called_off()
	_measure()
	main.free()
	await get_tree().process_frame

	ProjectSettings.set_setting(HudDeck.SETTING, false)
	await boot()
	_hud = main.hud
	expect(deck == null and _hud.get_node_or_null("Root/ControlDeck") == null, "the setting must turn the deck off")
	expect((_hud.get("top_bar") as Control).is_visible_in_tree() and (_hud.get("build_menu_button") as Control).is_visible_in_tree()
		and (_hud.get("_strategy_overview").get("rail") as Control).is_visible_in_tree(), "the old interface must come back")
	ProjectSettings.set_setting(HudDeck.SETTING, true)


func _test_old_interface_is_gone() -> void:
	for field: String in HudDeck.REPLACED:
		var widget: Control = _hud.get(field)
		if widget != null:
			widget.show()
			expect(not widget.is_visible_in_tree(), "%s is back" % field)
	_hud.apply_mobile_layout(Vector2(844, 390), Rect2(0, 0, 844, 390))
	expect(not (_hud.get_node("Root/GameControlButtons") as Control).is_visible_in_tree(), "the old pause button is back")
	for panel: Array in [[&"minimap", "minimap"], [&"clock", "pause"], [&"sacred", "sacred"], [&"notices", "notices"]]:
		expect(deck.panel(panel[0]).get_global_rect().is_equal_approx(deck.geometry[panel[1]]), "%s left its place" % panel[0])
	expect(not (_hud.get("top_bar") as Control).is_visible_in_tree(), "the old top bar is back")
	expect(not (_hud.get("build_menu_button") as Control).is_visible_in_tree(), "the old Build button is back")
	expect(not (_hud.get("_strategy_overview").get("rail") as Control).is_visible_in_tree(), "the old rail is back")


## Every point of the screen belongs to a card or panel one can see, or to the map.
func _test_every_touch_has_an_owner(least: float = 0.7) -> void:
	var open: int = 0
	var takers: Dictionary[String, int] = {}
	for y: int in range(3, 390, 12):
		for x: int in range(3, 844, 12):
			var motion := InputEventMouseMotion.new()
			motion.position = Vector2(x, y)
			motion.global_position = motion.position
			get_viewport().push_input(motion, true)
			var taker: Control = get_viewport().gui_get_hovered_control()
			if taker == null:
				open += 1
				expect(not deck.owns_point(Vector2(x, y)), "the deck says it owns %d,%d but takes no touch there" % [x, y])
			else:
				var owner_name: String = String(deck.get_path_to(taker)).get_slice("/", 0)
				takers[owner_name] = takers.get(owner_name, 0) + 1
				expect(taker.is_visible_in_tree() and deck.is_ancestor_of(taker),
					"%s takes the touch at %d,%d" % [taker.get_path(), x, y])
	expect(open > 71 * 33 * least, "only %d of %d points reach the map, the rest: %s" % [open, 71 * 33, takers])


func _test_strip() -> void:
	expect(card(&"town:food").caption == str(int(ResourceManager.get_all_resources(0)["food"])), "Food shows %s" % card(&"town:food").caption)
	expect(card(&"town:homes").caption == "%d/%d" % [GameManager.get_committed_population(0), GameManager.players[0]["population_cap"]], "Homes shows %s" % card(&"town:homes").caption)
	expect(not card(&"army:all").visible and not card(&"pad:back").visible, "Army and X have nothing to do yet")


func _test_look() -> void:
	var town: BuildingBase = main.get("_player_town_center")
	var worker: Node2D = main.get("_player_units")[0][0]
	_look_at(town.global_position)
	expect(not card(&"pad:look").visible, "the eye has nothing to show while one looks at the town and has no soldiers")
	map.selection_mgr.select_single(worker)
	var zoom: float = map.camera.zoom.x
	var away: Vector2 = town.global_position + Vector2(-900, 400)
	_look_at(away)
	expect(card(&"pad:look").visible and card(&"pad:look").caption == "See town", "away from home it must say See town")
	tap(&"pad:look")
	expect(_shows(town.global_position), "See town did not show the town")
	expect(map.selection_mgr.selected == [worker] and is_equal_approx(map.camera.zoom.x, zoom), "the eye may only move the camera")
	map.selection_mgr.deselect_all()
	# Two soldiers far away: the button leads there and back, a double tap does not.
	var front: Vector2 = town.global_position + Vector2(1500, 500)
	var soldiers: Array[Node2D] = []
	for index: int in 2:
		soldiers.append(place(UnitData.UnitType.INFANTRY, 0, front + Vector2(index * 30, 0)))
	await wait(0.45)
	main.deck_orders.refresh()
	expect(card(&"pad:look").caption == "See army", "beside the town it must say See army")
	tap(&"pad:look")
	tap(&"pad:look")
	expect(_shows(soldiers[0].global_position), "See army did not show the soldiers, or the second tap went back")
	expect(card(&"pad:look").caption == "See town", "and then See town")
	# A town under attack that one cannot see wins over the army.
	var second: BuildingBase = main.call("_spawn_building", BuildingData.BuildingType.TOWN_CENTER, 0, map.world_to_tile(town.global_position) + Vector2i(0, -16))
	if second != null:
		second.state = BuildingBase.State.ACTIVE
		_look_at(town.global_position)
		main.home_attacked.emit(second.global_position)
		await wait(0.45)
		main.deck_orders.refresh()
		expect(card(&"pad:look").caption == "See town", "the attacked town must come before the army")
		tap(&"pad:look")
		expect(_shows(second.global_position), "the eye did not go to the attacked town")
		main.get("_player_buildings")[0].erase(second)
		second.free()
	else:
		failures.append("could not place a second town")
	for soldier: Node2D in soldiers:
		main.get("_player_units")[0].erase(soldier)
		soldier.free()
	_look_at(town.global_position)
	await frames(2)


func _look_at(place: Vector2) -> void:
	map.camera.position = place
	map._clamp_camera()
	map.camera.reset_smoothing()
	map.camera.force_update_scroll()
	main.deck_orders.refresh()


func _shows(place: Vector2) -> bool:
	map.camera.force_update_scroll()
	return get_viewport().get_visible_rect().has_point(get_viewport().get_canvas_transform() * place)


func _test_bars_and_back() -> void:
	for index: int in 3:
		place(UnitData.UnitType.INFANTRY, 0, main.get("_player_town_center").global_position + Vector2(60 + index * 20, 90))
	main.deck_orders.refresh()
	expect(card(&"army:all").visible and card(&"army:all").badge == "3", "Army must say 3, says %s" % card(&"army:all").badge)
	tap(&"army:all")
	expect(map.selection_mgr.selected.size() == 3 and card(&"army:all").look == DeckCard.Look.PICKED, "Army did not pick the three")
	tap(&"pad:train")
	expect(deck.bar_name == &"train" and card(&"train:infantry").is_visible_in_tree() and card(&"pad:train").look == DeckCard.Look.LIT, "Train did not open")
	tap(&"pad:build")
	expect(deck.bar_name == &"build" and not card(&"train:infantry").is_visible_in_tree() and card(&"pad:train").look == DeckCard.Look.NORMAL, "one bar at a time")
	_hud.call("_on_build_menu_pressed")
	expect(deck.bar_name == &"", "the Build key must close the bar it opened")
	tap(&"town:age")
	expect(deck.bar_name == &"upgrades", "Age did not open Upgrades")
	field_spot = open_ground()
	touch(0, field_spot, true)
	touch(0, field_spot, false)
	await frames(2)
	expect(deck.bar_name == &"upgrades" and map.selection_mgr.selected.size() == 3, "a tap on the map closes and drops nothing")
	expect(card(&"pad:back").caption == "Close", "X must say Close over an open bar, says %s" % card(&"pad:back").caption)
	tap(&"pad:back")
	tap(&"pad:back")
	expect(deck.bar_name == &"" and map.selection_mgr.selected.size() == 3, "X closes the bar first, and its double tap drops nobody")
	expect(card(&"pad:back").caption == "Unpick", "and then says Unpick")
	main.call("_handle_escape")
	expect(map.selection_mgr.selected.is_empty() and GameManager.current_state == GameManager.GameState.PLAYING, "Back then lets go of the soldiers")
	expect(not card(&"pad:back").visible, "X has nothing left to do")
	await _test_back_guard()
	deck.highlight(&"train:archer")
	expect(card(&"pad:train").pointed, "a card in a closed bar is pointed at through its opener")
	tap(&"pad:train")
	expect(card(&"train:archer").pointed and not card(&"pad:train").pointed, "and by itself once the bar is open")
	deck.highlight(&"")
	deck.close_bar()


## X says Close or Unpick; a tap meant for the one never does the other.
func _test_back_guard() -> void:
	var picked: Callable = func() -> int: return map.selection_mgr.selected.size()
	tap(&"army:all")
	tap(&"pad:train")
	tap(&"pad:train")
	tap(&"pad:back")
	expect(deck.bar_name == &"" and picked.call() == 3, "X just after Train closed its own bar dropped the army")
	await wait(0.45)
	tap(&"pad:train")
	touch(0, center(&"pad:back"), true)
	tap(&"pad:train", 1)
	touch(0, center(&"pad:back"), false)
	expect(deck.bar_name == &"" and picked.call() == 3, "a finger that landed on Close dropped the army")
	tap(&"pad:train")
	tap(&"pad:back")
	tap(&"pad:build")
	tap(&"pad:back")
	expect(deck.bar_name == &"" and picked.call() == 3, "X must close the next bar at once")
	await wait(0.45)
	tap(&"pad:back")
	expect(picked.call() == 0, "X must unpick once it has said so for a while")
	main.call("_on_building_selected_for_placement", BuildingData.BuildingType.HOUSE)
	main.deck_orders.refresh()
	expect(main.get("_placement_active") and card(&"pad:back").caption == "Cancel", "X must offer to cancel the building in hand")
	tap(&"pad:train")
	expect(card(&"pad:back").caption == "Close", "over a bar X says Close")
	tap(&"pad:back")
	expect(deck.bar_name == &"" and main.get("_placement_active"), "and then closes the bar, not the building in hand")
	main.deck_orders.back()
	expect(not main.get("_placement_active"), "then X puts the building away")


func _test_two_fingers() -> void:
	var army: Vector2 = center(&"army:all")
	tap(&"army:all")
	var fighters: Array = map.selection_mgr.selected.duplicate()
	# A card is held, the other thumb gives an order on the map.
	_reset(fighters)
	touch(0, center(&"pad:train"), true)
	touch(1, field_spot, true)
	await frames(2)
	touch(1, field_spot, false)
	await frames(2)
	expect(_moving(fighters), "a map tap beside a held card gave no order")
	expect(deck.held_ids() == [&"pad:train"], "the card lost its finger: %s" % [deck.held_ids()])
	touch(0, center(&"pad:train"), false)
	expect(deck.bar_name == &"train", "and the card still answers")
	deck.close_bar()
	# The map finger is first, and a card is tapped before it lifts.
	_reset(fighters)
	await frames(20)
	touch(0, field_spot + Vector2(20, 20), true)
	tap(&"pad:build", 1)
	touch(0, field_spot + Vector2(20, 20), false)
	await frames(2)
	expect(_moving(fighters), "a card tapped during a map tap swallowed the order")
	expect(deck.bar_name == &"build", "the card tapped during a map tap did not answer")
	deck.close_bar()
	# Army is tapped while the map finger is down: the tap commands the army.
	map.selection_mgr.deselect_all()
	_reset(fighters)
	await frames(20)
	touch(0, field_spot, true)
	tap(&"army:all", 1)
	touch(0, field_spot, false)
	await frames(2)
	expect(map.selection_mgr.selected.size() == 3 and _moving(fighters), "Army and a map tap together must send the army")
	# One finger pans the map while another holds a card.
	var from: Vector2 = map.camera.position
	touch(0, field_spot, true)
	touch(1, army, true)
	for step: int in 8:
		move(0, field_spot + Vector2(-15 * (step + 1), 0) - Vector2(-15, 0), field_spot + Vector2(-15 * (step + 1), 0))
		await get_tree().process_frame
	expect(map.camera.position.distance_to(from) > 20.0, "the map did not pan beside a held card")
	expect(deck.held_ids() == [&"army:all"], "the pan took the card's finger")
	touch(0, field_spot - Vector2(120, 0), false)
	touch(1, army, false)
	await frames(2)
	expect(map.selection_mgr.get("_active_touch_indices").is_empty(), "a finger was left behind on the map")
	# A drag from a card ends where the finger lifts, unless that is the deck.
	var heard: Array[String] = []
	deck.register_handler(&"army", func(_id: StringName, args: Dictionary) -> void: heard.append(String(args["kind"])))
	# A slide to a neighbour on the pad is neither a tap nor a drag.
	var build: Vector2 = center(&"pad:build")
	touch(0, army, true)
	move(0, build - (build - army), build)
	touch(0, build, false)
	expect(heard.filter(func(kind: String) -> bool: return kind != "down").is_empty() and deck.bar_name == &"", "a slide on the pad: %s" % [heard])
	heard.clear()
	for target: Vector2 in [field_spot, build, (deck.geometry["minimap"] as Rect2).get_center()]:
		touch(0, army, true)
		move(0, field_spot - (field_spot - army), field_spot)
		move(0, target - (target - army), target)
		touch(0, target, false)
	heard.assign(heard.filter(func(kind: String) -> bool: return kind != "drag_move"))
	expect(heard == ["drag_start", "drop", "drag_start", "drag_cancel", "drag_start", "drop"], "drops: %s" % [heard])
	main.deck_orders.add_handler(&"army", ArmyOrders.new())


## Pause, minimap and notices are deck panels too, once the field's part is in.
func _test_field_panels() -> void:
	tap(&"army:all")
	var fighters: Array = map.selection_mgr.selected.duplicate()
	_reset(fighters)
	var minimap: Vector2 = (deck.geometry["minimap"] as Rect2).get_center()
	var home: Vector2 = map.camera.position
	touch(0, field_spot, true)
	touch(1, minimap, true)
	touch(1, minimap, false)
	touch(0, field_spot, false)
	await frames(2)
	expect(deck.owns_point(minimap) and _moving(fighters), "a tap on the minimap swallowed the order of the map finger")
	_look_at(home)
	deck.panel(&"notices").refresh({"field": {"raid": {"count": "4 enemies", "where": "at home"}, "bell": "hide"}})
	expect(card(&"field:raid").is_visible_in_tree(), "the raid notice does not show")
	for area: StringName in [&"notices", &"sacred", &"clock"]:
		# News is only read: it takes no touch, so its place is the map's.
		for each: DeckCard in deck.panel(area).cards.values():
			if each.is_visible_in_tree() and each.mouse_filter != Control.MOUSE_FILTER_IGNORE:
				var middle: Vector2 = each.get_global_rect().get_center()
				expect(deck.owns_point(middle) and deck.call("_off_the_map", middle), "%s is not the deck's" % each.id)
	touch(0, center(&"army:all"), true)
	tap(&"field:pause", 1)
	expect(GameManager.current_state == GameManager.GameState.PAUSED, "pause must answer beside a held card")
	touch(0, center(&"army:all"), false)
	main.call("_on_resume_requested")
	await frames(3)


func _test_undo() -> void:
	var undone: Array[String] = []
	expect(card(&"undo:last") != null and not card(&"undo:last").is_visible_in_tree(), "Undo shows with nothing to undo")
	_hud.call("show_action_undo", "House", 8.0, func() -> void: undone.append("house"))
	expect(card(&"undo:last").is_visible_in_tree(), "Undo does not show")
	tap(&"undo:last")
	expect(undone.is_empty(), "Undo must be deaf while it appears")
	await wait(0.45)
	tap(&"undo:last")
	expect(undone == ["house"] and not card(&"undo:last").is_visible_in_tree(), "Undo did not undo")


func _test_pause() -> void:
	touch(0, center(&"army:all"), true)
	main.call("_on_pause_requested")
	expect(deck.held_ids().is_empty(), "a pause must let go of the cards")
	touch(0, center(&"army:all"), false)
	await frames(3)
	tap(&"pad:train")
	expect(deck.bar_name == &"", "the deck answered under the pause menu")
	main.call("_on_resume_requested")
	await frames(3)
	tap(&"pad:train")
	expect(deck.bar_name == &"train", "the deck is dead after a pause")
	deck.close_bar()


## Whatever ends a drag, its handler hears of it and can clear its marks.
func _test_drag_called_off() -> void:
	var spy := Spy.new()
	main.deck_orders.add_handler(&"army", spy)
	var army: Vector2 = center(&"army:all")
	touch(0, army, true)
	move(0, field_spot - (field_spot - army), field_spot)
	main.call("_on_pause_requested")
	expect(spy.heard == ["drag_start", "drag_cancel"], "a pause during a drag: %s" % [spy.heard])
	touch(0, field_spot, false)
	main.call("_on_resume_requested")
	await frames(3)
	spy.heard.clear()
	touch(0, army, true)
	move(0, field_spot - (field_spot - army), field_spot)
	GameManager.set_state(GameManager.GameState.GAME_OVER)
	expect(spy.heard == ["drag_start", "drag_cancel"] and deck.held_ids().is_empty(), "the end of the match during a drag: %s" % [spy.heard])
	touch(0, field_spot, false)
	GameManager.set_state(GameManager.GameState.PLAYING)
	main.deck_orders.add_handler(&"army", ArmyOrders.new())


class Spy extends DeckHandler:
	var heard: Array[String] = []

	func handle(_id: StringName, args: Dictionary) -> void:
		heard.append(String(args["kind"]))


## The deck refreshes 5 times a second, so 1 ms here is 5 ms in every second.
func _measure() -> void:
	for index: int in 100:
		place(UnitData.UnitType.INFANTRY, 0, main.get("_player_town_center").global_position + Vector2(200 + index * 4, 200))
	var started: int = Time.get_ticks_usec()
	for turn: int in 50:
		main.deck_orders.refresh()
	var each: float = float(Time.get_ticks_usec() - started) / 50000.0
	print("[METRIC] deck refresh with 100 soldiers: %.3f ms" % each)
	expect(each < 3.0, "a refresh costs %.2f ms" % each)


func _reset(fighters: Array) -> void:
	for unit: UnitBase in fighters:
		unit.command_stop()


func _moving(fighters: Array) -> bool:
	return fighters.all(func(unit: UnitBase) -> bool: return unit.current_state != UnitBase.State.IDLE)
