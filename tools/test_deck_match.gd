extends "res://tools/deck_fixture.gd"
## The deck in a real match: its panels, the main pad,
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
	_test_panels_in_place()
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


func _test_panels_in_place() -> void:
	for panel: Array in [[&"minimap", "minimap"], [&"clock", "pause"], [&"sacred", "sacred"], [&"notices", "notices"]]:
		expect(deck.panel(panel[0]).get_global_rect().is_equal_approx(deck.geometry[panel[1]]), "%s left its place" % panel[0])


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
	# A mouse that rests on a button calls up its bubble, which would lie over the next look.
	var away := InputEventMouseMotion.new()
	away.position = Vector2(422, 150)
	away.global_position = away.position
	get_viewport().push_input(away, true)
	expect(open > 71 * 33 * least, "only %d of %d points reach the map, the rest: %s" % [open, 71 * 33, takers])


func _test_strip() -> void:
	expect(card(&"town:food").caption == str(int(ResourceManager.get_all_resources(0)["food"])), "Food shows %s" % card(&"town:food").caption)
	expect(card(&"town:homes").caption == "%d/%d" % [GameManager.get_committed_population(0), GameManager.players[0]["population_cap"]], "Homes shows %s" % card(&"town:homes").caption)
	expect(not card(&"army:all").visible and not card(&"pad:back").visible, "Army and X have nothing to do yet")


## See town is always there and only ever leads to a town.
func _test_look() -> void:
	var town: BuildingBase = main.get("_player_town_center")
	var worker: Node2D = main.get("_player_units")[0][0]
	map.selection_mgr.select_single(worker)
	var zoom: float = map.camera.zoom.x
	for from: Vector2 in [town.global_position, town.global_position + Vector2(-900, 400)]:
		_look_at(from)
		expect(card(&"pad:look").visible and card(&"pad:look").caption == "See town", "See town is not there at %s" % from)
		tap(&"pad:look")
		expect(_shows(town.global_position), "See town did not show the town")
		expect(map.selection_mgr.selected == [worker] and is_equal_approx(map.camera.zoom.x, zoom), "See town may only move the camera")
		await wait(0.45)
	map.selection_mgr.deselect_all()
	# Soldiers far away change nothing about it.
	var soldiers: Array[Node2D] = []
	for index: int in 2:
		soldiers.append(place(UnitData.UnitType.INFANTRY, 0, town.global_position + Vector2(1500 + index * 30, 500)))
	main.deck_orders.refresh()
	expect(card(&"pad:look").caption == "See town", "with an army far away it says %s" % card(&"pad:look").caption)
	tap(&"pad:look")
	expect(_shows(town.global_position), "it led to the army")
	# With two towns it goes on to the other one, and a double tap does not come back.
	var second: BuildingBase = main.call("_spawn_building", BuildingData.BuildingType.TOWN_CENTER, 0, map.world_to_tile(town.global_position) + Vector2i(18, -18))
	if second != null:
		second.state = BuildingBase.State.ACTIVE
		await wait(0.45)
		tap(&"pad:look")
		tap(&"pad:look")
		expect(_shows(second.global_position), "a second tap does not go on to the next town")
		await wait(0.45)
		tap(&"pad:look")
		expect(_shows(town.global_position), "a third tap does not come round to the capital")
		_look_at(town.global_position + Vector2(-1500, 500))
		main.home_attacked.emit(second.global_position)
		await wait(0.45)
		tap(&"pad:look")
		expect(_shows(second.global_position), "it did not go to the attacked town first")
		main.get("_player_buildings")[0].erase(second)
		second.free()
	else:
		failures.append("could not place a second town")
	for soldier: Node2D in soldiers:
		main.get("_player_units")[0].erase(soldier)
		soldier.free()
	await wait(0.45)
	_look_at(town.global_position)
	await frames(2)


func _look_at(place: Vector2) -> void:
	map.camera.position = place
	map._clamp_camera()
	map.camera.reset_smoothing()
	map.camera.force_update_scroll()
	main.deck_orders.refresh()


## In the part of the screen no button covers.
func _shows(place: Vector2) -> bool:
	map.camera.force_update_scroll()
	var at: Vector2 = get_viewport().get_canvas_transform() * place
	return get_viewport().get_visible_rect().has_point(at) and not deck.covers(at)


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
	await wait(0.4)
	field_spot = open_ground()
	touch(0, field_spot, true)
	touch(0, field_spot, false)
	await frames(2)
	expect(deck.bar_name == &"" and map.selection_mgr.selected.size() == 3, "an order on the map leaves Upgrades open or drops somebody")
	await wait(0.8)
	tap(&"town:age")
	expect(card(&"pad:back").caption == "3 picked", "X in peace says %s over a bar" % card(&"pad:back").caption)
	tap(&"pad:back")
	expect(deck.bar_name == &"" and map.selection_mgr.selected.is_empty(), "one tap on X in peace does not empty his hands")
	tap(&"pad:train")
	expect(card(&"pad:back").caption == "Close", "X with nobody picked says %s" % card(&"pad:back").caption)
	tap(&"pad:back")
	expect(deck.bar_name == &"", "X does not close the bar")
	await wait(0.2)
	tap(&"army:all")
	expect(card(&"pad:back").caption == "3 picked", "X says whom it lets go of: %s" % card(&"pad:back").caption)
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


## In a fight X closes the bar first. A tap for a bar that went by itself does nothing.
func _test_back_guard() -> void:
	var enemy: UnitBase = spawn(UnitData.UnitType.INFANTRY, 1, Vector2i(5, 5))
	enemy.set_process(false)
	var seen: Vector2 = map.camera.position
	await look_at_place(enemy.global_position)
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
	tap(&"pad:back")
	expect(picked.call() == 0, "X must let go of them")
	remove([enemy])
	await look_at_place(seen)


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
	map.selection_mgr.select_many(Array(fighters, TYPE_OBJECT, &"Node2D", null))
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
	expect(map.selection_mgr.selected.is_empty() and _moving(fighters), "Army and a map tap together must send the army")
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
	# A slide to a neighbour on the pad is neither a tap nor a drag. Straight down it is a pull.
	var build: Vector2 = center(&"pad:build")
	var train: Vector2 = center(&"pad:train")
	touch(0, army, true)
	move(0, army, train)
	touch(0, train, false)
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
	deck.undo.push("House", 8.0, func() -> void: undone.append("house"))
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

	# What the small map asks the army.
	func _their_towns() -> Array[Vector2]:
		return []

	func can_send() -> bool:
		return false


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
