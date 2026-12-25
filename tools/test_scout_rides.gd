extends "res://tools/deck_fixture.gd"
## The Scout of a person in a real match: he stands until he is sent and where he
## arrives, only a hit moves him, and what he finds walks home without him.

const T := UnitData.UnitType

var scout: UnitBase


func _init() -> void:
	speed = 4.0


func run_cases() -> void:
	case_name = "scout_rides"
	_find()
	await _test_waits()
	await _test_sheep_walk_home()
	await _test_stands_in_the_dark()
	await _test_hit()
	await _test_hit_and_goes_on()
	await _test_shelter()
	await _test_old_save()


func _find() -> void:
	scout = main._player_units[0].filter(func(unit: UnitBase) -> bool: return unit.unit_type == T.SCOUT)[0]


func _ride(units: Array, tile: Vector2i) -> void:
	main._dispatch_unit_movement(units, tile, false, false, false)


func _tiles_to(tile: Vector2i) -> float:
	return Vector2(map.world_to_tile(scout.global_position)).distance_to(tile)


## Walkable ground nobody has seen, so far from him.
func _dark_tile(least: int = 8) -> Vector2i:
	var here := Vector2(map.world_to_tile(scout.global_position))
	for radius: int in range(least, 50):
		for part: int in 24:
			var tile := Vector2i(here + Vector2.from_angle(TAU * part / 24.0) * radius)
			if Rect2i(3, 3, 82, 82).has_point(tile) and map.is_tile_walkable(tile) and not map.fog_of_war.is_explored(tile) \
					and map.get_navigation_world_path(scout.global_position, map.tile_to_world(tile)).size() < radius * 2.0:
				return tile
	expect(false, "no dark ground near him")
	return Vector2i(here)


func _test_waits() -> void:
	var start: Vector2 = scout.global_position
	var second: UnitBase = place(T.SCOUT, 0, tc.global_position + Vector2(60, 140))
	var there: Vector2 = second.global_position
	await step(20.0)
	expect(scout.global_position.distance_to(start) < 5.0 and second.global_position.distance_to(there) < 5.0, "a Scout rides by himself")
	remove([second])


func _test_sheep_walk_home() -> void:
	var director: WildlifeDirector = WildlifeDirector.of(map)
	var strays: Array[WildlifeNode] = director.get_nodes(WildlifeData.SHEEP).filter(func(sheep: WildlifeNode) -> bool: return sheep.owner_id < 0)
	strays.sort_custom(func(a: WildlifeNode, b: WildlifeNode) -> bool: return a.global_position.distance_to(tc.global_position) < b.global_position.distance_to(tc.global_position))
	var flock: Array[WildlifeNode] = [strays[0], strays[1]]
	_ride([scout], map.world_to_tile(flock[0].global_position))
	# Hints stand in the line by the real clock: here they would never leave it.
	expect(await step_until(func() -> bool:
		if flock.all(func(sheep: WildlifeNode) -> bool: return sheep.owner_id == 0):
			return true
		deck.say("", 0.0)
		return false, 40.0), "the Scout finds no sheep")
	expect(await step_until(func() -> bool:
		if "2 sheep walk home" in line():
			return true
		deck.say("", 0.0)
		return false, 5.0), "nobody says that they walk home: '%s'" % line())
	expect(flock.all(func(sheep: WildlifeNode) -> bool: return not sheep.is_following() and sheep.has_goal), "they wait for the Scout")
	_ride([scout], _dark_tile(15))
	expect(await step_until(func() -> bool: return flock.all(func(sheep: WildlifeNode) -> bool:
		return sheep.pasture_owner == 0 and not sheep.has_goal and FieldOrders.tiles_between(sheep.global_position, tc.global_position) < 10.0), 90.0), "the sheep do not come home by themselves")


func _test_stands_in_the_dark() -> void:
	# Villagers at the berries can close the way of any unit.
	remove(own_villagers())
	var tile: Vector2i = _dark_tile()
	_ride([scout], tile)
	expect(await step_until(func() -> bool: return _tiles_to(tile) <= 2.5 and scout.current_state == UnitBase.State.IDLE, 40.0), "he does not get to the dark place")
	await step(12.0)
	expect(_tiles_to(tile) <= 2.5, "he rides on by himself")


func _test_hit() -> void:
	var there: Vector2 = scout.global_position
	var enemy: UnitBase = place(T.INFANTRY, 1, there + Vector2(150, 0))
	enemy.set_process(false)
	await step(2.0)
	expect(scout.global_position.distance_to(there) < 5.0, "he runs from somebody who only stands there")
	scout.take_damage(3.0)
	expect(await step_until(func() -> bool: return FieldOrders.tiles_between(scout.global_position, enemy.global_position) > ScoutRides.CLOSE_TILES + 1.0, 8.0), "hit, he stays near the enemy")
	expect(await step_until(func() -> bool: return scout.current_state == UnitBase.State.IDLE, 12.0), "he does not stop running")
	there = scout.global_position
	await step(12.0)
	expect(scout.global_position.distance_to(there) < 5.0, "after a run he does not stand")
	remove([enemy])
	# A hit by somebody he cannot see turns him round.
	_ride([scout], _dark_tile(12))
	await step(1.0)
	var way: PackedVector2Array = scout.get_remaining_navigation_path()
	expect(way.size() > 3, "he has no way ahead of him before the hit")
	var ahead: Vector2 = scout.global_position.direction_to(way[1])
	there = scout.global_position
	scout.take_damage(3.0)
	await step(2.5)
	expect((scout.global_position - there).dot(ahead) < 60.0, "a hit does not turn him: %.0f on" % (scout.global_position - there).dot(ahead))
	scout.hp = scout.max_hp


## What he was to do next outlives a run (small, round 13: he forgot it and stood for two
## minutes). Hit on the way there he has nothing more to do.
func _test_hit_and_goes_on() -> void:
	scout.command_stop()
	var home: Vector2 = tc.global_position
	scout.global_position = map.tile_to_world(free_tile(tc_tile() + Vector2i(9, -9)))
	var enemy: UnitBase = place(T.INFANTRY, 1, scout.global_position + Vector2(150, 0))
	enemy.set_process(false)
	await step(1.0)
	var goal: Vector2 = map.tile_to_world(free_tile(tc_tile() + Vector2i(12, 6)))
	scout.command_move(scout.global_position + Vector2(100, 0))
	expect(NextOrders.give([scout], goal, null) == 1, "fixture: he takes no second order")
	scout.take_damage(3.0)
	expect(await step_until(func() -> bool: return FieldOrders.tiles_between(scout.global_position, enemy.global_position) > ScoutRides.CLOSE_TILES + 1.0, 8.0), "hit, he stays near the enemy")
	expect(scout.queued_orders.size() == 1 or scout.move_target.distance_to(goal) < 100.0, "he forgets his second order as he runs")
	expect(await step_until(func() -> bool: return scout.global_position.distance_to(goal) < 100.0, 60.0), "he does not go on: %.0f from it, %.0f from home" % [scout.global_position.distance_to(goal), scout.global_position.distance_to(home)])
	remove([enemy])
	scout.hp = scout.max_hp
	scout.command_stop()


func _test_shelter() -> void:
	Garrison.order_garrison([scout], tc)
	expect(await step_until(func() -> bool: return scout.current_state == UnitBase.State.GARRISONED, 90.0), "he does not get inside")
	Garrison.ungarrison(tc)
	await step(2.0)
	var there: Vector2 = scout.global_position
	await step(8.0)
	expect(scout.global_position.distance_to(there) < 30.0, "out of the shelter he rides off")


## Before the Scouts waited for orders a save told how each one rode.
func _test_old_save() -> void:
	var sent: UnitBase = place(T.SCOUT, 0, tc.global_position + Vector2(60, 140))
	var goal: Vector2i = _dark_tile(12)
	_ride([scout, sent], goal)
	await step(0.5)
	expect(scout.current_state == UnitBase.State.MOVING, "he does not ride before the save")
	main.ext.save_handlers[ScoutRides.SECTION]["capture"] = func(codec: RefCounted) -> Dictionary:
		return {"rides": [{"unit": codec.encode(scout), "mode": ScoutRides.RODE_BY_HIMSELF, "into_dark": false}, {"unit": codec.encode(sent), "mode": 1, "into_dark": true}], "towns": []}
	var here: Vector2 = scout.global_position
	await save_and_reload()
	await step(2.0)
	var scouts: Array = main._player_units[0].filter(func(unit: UnitBase) -> bool: return unit.unit_type == T.SCOUT)
	scouts.sort_custom(func(a: UnitBase, b: UnitBase) -> bool: return a.global_position.distance_to(here) < b.global_position.distance_to(here))
	expect(scouts.size() == 2 and scouts[0].current_state == UnitBase.State.IDLE and scouts[0].global_position.distance_to(here) < 40.0, "in an old save he rides on by himself")
