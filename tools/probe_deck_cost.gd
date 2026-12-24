extends "res://tools/deck_fixture.gd"
## What the refresh of the deck costs with 60 soldiers. Prints milliseconds.


func run_cases() -> void:
	case_name = "deck_cost"
	var men: Array[Node2D] = []
	for index: int in 60:
		men.append(place([UnitData.UnitType.INFANTRY, UnitData.UnitType.ARCHER, UnitData.UnitType.CAVALRY][index % 3], 0, tc.global_position + Vector2(-150 + index % 10 * 30, 110 + index / 10 * 24)))
	await look_at_place(tc.global_position + Vector2(0, 100))
	map.selection_mgr.select_many(men)
	await wait(0.3)
	var orders: DeckOrders = main.deck_orders
	var cost: Dictionary = {}
	for turn: int in 40:
		for area: StringName in orders.handlers:
			var at: int = Time.get_ticks_usec()
			orders.handlers[area].tick()
			cost["tick " + area] = cost.get("tick " + area, 0.0) + (Time.get_ticks_usec() - at) / 40000.0
			at = Time.get_ticks_usec()
			var into: Dictionary = deck.snapshot.duplicate()
			orders.handlers[area].add_to_snapshot(into)
			cost["add " + area] = cost.get("add " + area, 0.0) + (Time.get_ticks_usec() - at) / 40000.0
		var before: int = Time.get_ticks_usec()
		var numbers: Dictionary = orders.build_snapshot()
		cost["snapshot"] = cost.get("snapshot", 0.0) + (Time.get_ticks_usec() - before) / 40000.0
		before = Time.get_ticks_usec()
		deck.refresh(numbers)
		cost["draw"] = cost.get("draw", 0.0) + (Time.get_ticks_usec() - before) / 40000.0
		await get_tree().process_frame
	for key: String in cost:
		if cost[key] > 0.02:
			print("[COST] %s %.3f ms" % [key, cost[key]])
	remove(men)
