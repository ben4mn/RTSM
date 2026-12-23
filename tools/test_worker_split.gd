extends "res://tools/deck_fixture.gd"
## New villagers keep the split the player made: moving three to Wood must not
## be undone by the next births, and Undo, a save and a hand-given order count.

const VILLAGER := UnitData.UnitType.VILLAGER


func _init() -> void:
	speed = 1.0
	rich = false


func run_cases() -> void:
	case_name = "worker_split"
	await _births_to(10)
	var standard: Dictionary = _jobs()
	expect(standard["wood"] >= 3 and standard["food"] >= 5, "ten villagers follow the standard split: %s" % standard)
	for time: int in 3:
		tap(&"town:wood")
		await wait(0.05)
	var moved: Dictionary = _jobs()
	expect(moved["wood"] == standard["wood"] + 3, "three taps move three to wood: %s" % moved)
	# 17 villagers by the standard split are 9 food, 6 wood, 2 gold.
	await _births_to(17)
	expect(_jobs()["wood"] == 9, "seven births later wood still has its three more: %s" % _jobs())
	expect(_jobs()["gold"] >= 1, "gold is still looked after: %s" % _jobs())

	# Undo takes the wish back as well.
	tap(&"town:food")
	await wait(0.05)
	var wish: Dictionary = main.worker_split.wanted(0)
	deck.undo.pop()
	await wait(0.05)
	expect(main.worker_split.wanted(0)["food"] == wish["food"] - 1, "Undo takes the wish back: %s after %s" % [main.worker_split.wanted(0), wish])

	# An order by hand counts like a tap on the strip.
	var before: Dictionary = main.worker_split.wanted(0)
	var hand: Villager = _on("food")[0]
	var tree: Node2D = map.get_nearest_reachable_resource_node("wood", hand.global_position, 0, {}, hand)
	map.selection_mgr.select_single(hand)
	await look_at_place(tree.global_position)
	tap_tile(map.world_to_tile(tree.global_position))
	await wait(0.05)
	expect(main.worker_split.wanted(0)["wood"] == before["wood"] + 1, "one sent to a tree by hand counts: %s after %s" % [main.worker_split.wanted(0), before])

	# The rival is left alone, and a save keeps the wish.
	expect(main.worker_split.wanted(1).values().all(func(count: int) -> bool: return count == 0), "the rival has no wishes: %s" % main.worker_split.wanted(1))
	var kept: Dictionary = main.worker_split.wanted(0)
	await save_and_reload()
	expect(main.worker_split.wanted(0) == kept, "a save keeps the split: %s, was %s" % [main.worker_split.wanted(0), kept])

	# A House or a death is not a wish.
	var builder: Villager = _on("food")[0]
	kill(_on("wood")[0])
	await wait(0.05)
	expect(main.worker_split.wanted(0) == kept, "a death changes nothing: %s" % main.worker_split.wanted(0))
	expect(is_instance_valid(builder), "the others live")


## Births as the Town Center makes them, one after another.
func _births_to(count: int) -> void:
	while own_villagers().size() < count:
		var born: UnitBase = spawn(VILLAGER, 0, Vector2i(4, 4), own_villagers().size() % 6)
		main._auto_assign_new_villager(born)
		await get_tree().process_frame


func _on(job: String) -> Array[Villager]:
	return own_villagers().filter(func(worker: Villager) -> bool: return worker.get_economy_task() == job)


func _jobs() -> Dictionary:
	return {"food": _on("food").size(), "wood": _on("wood").size(), "gold": _on("gold").size()}
