extends "res://tools/deck_fixture.gd"
## Proves the fixture: every finger reaches its card or tile, every reader says
## what the screen says, and a saved match comes back.

const U := UnitData.UnitType


func run_cases() -> void:
	case_name = "deck_fixture"
	await _reads()
	await _taps_and_holds()
	await _commands_the_map()
	await _saves()


func _reads() -> void:
	expect(snap().has("fighting") and snap().has("army"), "the snapshot is empty")
	deck.say("Hello")
	expect(line() == "Hello", "the line says %s" % line())
	main.hud.show_notification("Research complete: Forging")
	await wait(0.5)
	expect(notices() == (["Forging is ready"] as Array[String]), "the notices are %s" % [notices()])
	var food: int = ResourceManager.get_resource(0, "food")
	give(100)
	expect(ResourceManager.get_resource(0, "food") == food + 100, "nothing was given")
	expect(undo_label() == "", "nothing was done yet, Undo offers %s" % undo_label())


func _taps_and_holds() -> void:
	var queue: ProductionQueue = tc.get_production_queue()
	tap(&"pad:train")
	expect(deck.bar_name == &"train", "a tap does not open Train")
	await wait(0.25)
	tap(&"train:villager")
	expect(queue.queue.size() == 1, "one tap, %d in the queue" % queue.queue.size())
	await wait(0.4)
	expect(undo_label() != "", "Undo has nothing to say")
	tap(&"undo:last")
	expect(queue.queue.is_empty(), "Undo did not take it back")
	await hold(&"train:villager", 1.2)
	expect(queue.queue.size() > 1, "holding trains %d" % queue.queue.size())
	# One thumb rests on Villager, the other closes the bar.
	await chord(&"train:villager", &"pad:train")
	expect(deck.bar_name == &"", "the second thumb is dead")
	while not queue.queue.is_empty():
		queue.cancel_last()


func _commands_the_map() -> void:
	var men: Array[UnitBase] = [spawn(U.INFANTRY, 0, Vector2i(5, 5)), spawn(U.INFANTRY, 0, Vector2i(5, 5), 1)]
	var home: Vector2 = men[0].global_position
	await look_at_place(home)
	tap(&"army:all")
	expect(map.selection_mgr.selected.size() == 2, "Army picks %d" % map.selection_mgr.selected.size())
	var goal: Vector2i = map.world_to_tile(world_of(open_ground()))
	tap_tile(goal)
	expect(men[0].move_target.distance_to(map.tile_to_world(goal)) < 90.0, "a tapped tile sends them to %s, not %s" % [men[0].move_target, map.tile_to_world(goal)])
	await step(0.5)
	for unit: UnitBase in men:
		unit.command_stop()
	await drag_to_tile(&"army:all", goal)
	expect(men[0].move_target.distance_to(map.tile_to_world(goal)) < 90.0, "a drag to a tile sends them to %s" % men[0].move_target)
	remove([men[1]])
	expect(not is_instance_valid(men[1]) and main._player_units[0].has(men[0]), "the wrong one was removed")
	var archer: UnitBase = place(U.ARCHER, 0, home)
	expect(archer.global_position.distance_to(home) < 60.0, "the archer stands at %s" % archer.global_position)


func _saves() -> void:
	var before: Array = [main._player_units[0].size(), ResourceManager.get_resource(0, "wood")]
	var old: ControlDeck = deck
	await save_and_reload()
	expect(not is_instance_valid(old) and [main._player_units[0].size(), ResourceManager.get_resource(0, "wood")] == before, "the match came back different: %s" % [before])
	tap(&"pad:build")
	expect(deck.bar_name == &"build", "the deck is dead after a reload")
	deck.close_bar()
	await resize(Vector2i(667, 375))
	expect(get_viewport().get_visible_rect().encloses(card(&"pad:build").get_global_rect()), "the deck keeps its old size")
