extends "res://tools/deck_fixture.gd"
## A march of two halves in a real match: the line explains who waits, the match
## server tells it, and a loaded match goes on waiting. In the own town nobody does.

const MARCH := preload("res://scripts/main/attack_march_cohesion.gd")
const T := UnitData.UnitType


func _init() -> void:
	speed = 1.0


func run_cases() -> void:
	case_name = "deck_march_waits"
	for man: Variant in main._player_units[0].duplicate():
		if main._is_live_owned_fighter(man):
			remove([man])
	var home: Vector2i = map.world_to_tile(tc.global_position)
	var goal: Vector2i = home + Vector2i(34, -34)
	var men: Array[Node2D] = _group(4, home + Vector2i(24, -24)) + _group(8, home + Vector2i(5, 5))
	await frames(3)
	map.selection_mgr.select_many(men)
	main._on_touch_attack_move_command(goal)
	expect(await step_until(func() -> bool: return MARCH.who_waits(men).x == 4, 8.0), "nobody waits: %s" % MARCH.who_waits(men))
	expect(await step_until(func() -> bool: return line() == "4 wait for the other 8.", 2.0), "the line says: %s" % line())
	# Who is hit before your eyes does not wait: nobody says so then.
	var struck: UnitBase = place(T.INFANTRY, 0, world_of(get_viewport().get_visible_rect().size * 0.5))
	struck.present_hit()
	expect(MARCH.who_waits_now(main) == Vector2i.ZERO and MARCH.who_waits(men).x == 4, "it says that %s wait while one is hit in view" % MARCH.who_waits_now(main))
	await wait(0.1)
	remove([struck])
	map.selection_mgr.select_many(men)
	expect(MARCH.who_waits_now(main) == Vector2i(4, 8), "afterwards it says %s" % MARCH.who_waits_now(main))
	var apart: String = (main.deck_orders.handlers[&"army"] as ArmyOrders).picker.apart(men.slice(0, 10), true)
	expect(apart == "6 here, 4 wait ahead.", "Army says: %s" % apart)
	expect(main.ext.snapshot_providers["march"].call(0) == [4, 8] and main.ext.snapshot_providers["march"].call(1) == null, "the server says %s" % [main.ext.snapshot_providers["march"].call(0)])
	MARCH._hear([4.0, 8.0])
	expect(MARCH._told["who"] == Vector2i(4, 8), "the other side hears %s" % MARCH._told)
	await save_and_reload()
	var loaded: Array = main._player_units[0].filter(func(unit: Variant) -> bool: return main._is_live_owned_fighter(unit))
	expect(loaded.size() == 12, "%d soldiers after loading" % loaded.size())
	await step(1.0)
	expect(MARCH.who_waits(loaded) == Vector2i(4, 8), "after loading nobody waits: %s" % MARCH.who_waits(loaded))
	expect(await step_until(func() -> bool: return MARCH.who_waits(loaded) == Vector2i.ZERO, 30.0), "they wait for ever")
	remove(loaded)
	# Home is defended by whoever comes first.
	men = _group(4, home + Vector2i(12, -4)) + _group(8, home + Vector2i(34, -34))
	await frames(3)
	map.selection_mgr.select_many(men)
	main._on_touch_attack_move_command(home + Vector2i(5, 5))
	for turn: int in 8:
		await step(0.5)
		expect(MARCH.who_waits(men) == Vector2i.ZERO, "they wait before their own town")
	remove(men)


func _group(count: int, tile: Vector2i) -> Array[Node2D]:
	var men: Array[Node2D] = []
	for ring: int in 8:
		for y: int in range(-ring, ring + 1):
			for x: int in range(-ring, ring + 1):
				if maxi(absi(x), absi(y)) == ring and men.size() < count and map.is_tile_walkable(tile + Vector2i(x, y)):
					men.append(place(T.INFANTRY, 0, map.tile_to_world(tile + Vector2i(x, y))))
	return men
