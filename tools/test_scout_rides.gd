extends "res://tools/deck_fixture.gd"
## The Scout of a person in a real match: he leaves by himself, any order wins,
## the dark makes him go on, seen ground makes him stay, a hit makes him turn.

const T := UnitData.UnitType
const EXPLORE := ScoutRides.Mode.EXPLORE
const STAY := ScoutRides.Mode.STAY

var rides: ScoutRides
var scout: UnitBase


func _init() -> void:
	speed = 4.0
	scouts_ride = true


func run_cases() -> void:
	case_name = "scout_rides"
	_find()
	await _test_leaves_and_herds()
	await _test_seen_ground()
	await _test_dark_ground()
	await _test_points_in_a_row()
	await _test_stop_and_shelter()
	await _test_second_scout()
	await _test_enemy()
	await _test_hit_ends_order_and_post()
	await _test_only_own_sheep()
	await _test_fallen_tower()
	await _test_save()


func _find() -> void:
	rides = ScoutRides.of(main)
	scout = main._player_units[0].filter(func(unit: UnitBase) -> bool: return unit.unit_type == T.SCOUT)[0]


func _pick() -> void:
	map.selection_mgr.select_single(scout)


## A walkable tile so far from him that his side has or has not seen.
func _tile_that_is(seen: bool, least: float, most: float) -> Vector2i:
	var here := Vector2(map.world_to_tile(scout.global_position))
	for radius: float in range(int(least), int(most)):
		for step: int in 24:
			var tile := Vector2i(here + Vector2.from_angle(TAU * step / 24.0) * radius)
			if Rect2i(3, 3, 82, 82).has_point(tile) and map.is_tile_walkable(tile) and map.fog_of_war.is_explored(tile) == seen \
					and map.get_navigation_world_path(scout.global_position, map.tile_to_world(tile)).size() < radius * 2.0:
				return tile
	expect(false, "no tile with seen = %s near him" % seen)
	return Vector2i(here)


func _is_at(tile: Vector2i) -> bool:
	return Vector2(map.world_to_tile(scout.global_position)).distance_to(tile) <= 2.5


func _test_leaves_and_herds() -> void:
	var start: Vector2 = scout.global_position
	expect(await step_until(func() -> bool: return scout.global_position.distance_to(start) > 100.0, 5.0), "he does not leave by himself")
	expect(rides.mode_of(scout) == EXPLORE, "he leaves in mode %d" % rides.mode_of(scout))
	expect(main._player_units[1].all(func(unit: UnitBase) -> bool: return rides.mode_of(unit) == -1), "a computer's Scout is led too")
	_pick()
	await step(1.0)
	expect(rides.mode_of(scout) == EXPLORE and scout.current_state == UnitBase.State.MOVING, "looking at him stops him")
	var director: WildlifeDirector = WildlifeDirector.of(map)
	var home: int = director.get_owned_nodes(0).size()
	expect(await step_until(func() -> bool:
		return director.get_owned_nodes(0).size() > home and director.get_owned_nodes(0).all(func(sheep: WildlifeNode) -> bool: return sheep.pasture_owner == 0), 60.0), "no stray sheep comes home")


func _test_seen_ground() -> void:
	# Villagers at the berries can close the way of any unit.
	remove(own_villagers())
	await look_at_place(tc.global_position)
	_pick()
	var spot: Vector2 = open_ground()
	var place: Vector2 = world_of(spot)
	expect(map.fog_of_war.is_explored(map.world_to_tile(place)), "the tap is not on seen ground")
	tap_at(spot)
	expect(scout.move_target.distance_to(place) < 60.0, "the tap does not win at once")
	expect(await step_until(func() -> bool: return rides.mode_of(scout) == STAY, 40.0), "sent to seen ground he is in mode %d" % rides.mode_of(scout))
	var there: Vector2 = scout.global_position
	expect(there.distance_to(place) < 70.0, "he stays elsewhere, %.0f away" % there.distance_to(place))
	await step(15.0)
	expect(scout.global_position.distance_to(there) < 20.0, "the lookout leaves his place")


func _test_dark_ground() -> void:
	var tile: Vector2i = _tile_that_is(false, 8.0, 40.0)
	await look_at_place(map.tile_to_world(tile))
	_pick()
	tap_tile(tile)
	expect(Vector2(map.world_to_tile(scout.move_target)).distance_to(tile) < 2.5, "a tap into the dark does not win")
	expect(await step_until(_is_at.bind(tile), 40.0), "he does not get to the dark place")
	expect(await step_until(func() -> bool: return rides.mode_of(scout) == EXPLORE and not _is_at(tile), 6.0), "from the dark place he does not go on: mode %d" % rides.mode_of(scout))


## Added while he follows his own idea, the first point starts at once and the
## last one decides.
func _test_points_in_a_row() -> void:
	for last_is_seen: bool in [true, false]:
		if rides.mode_of(scout) != EXPLORE:
			_pick()
			main._on_move_command(_tile_that_is(false, 6.0, 60.0))
			expect(await step_until(func() -> bool: return rides.mode_of(scout) == EXPLORE, 60.0), "he does not explore on")
		var first: Vector2i = _tile_that_is(not last_is_seen, 5.0, 60.0)
		var last: Vector2i = _tile_that_is(last_is_seen, 9.0, 60.0)
		_pick()
		main._on_queue_order_command(map.tile_to_world(first), null)
		main._on_queue_order_command(map.tile_to_world(last), null)
		await frames(3)
		expect(Vector2(map.world_to_tile(scout.move_target)).distance_to(first) < 2.5 and scout.queued_orders.size() == 1, "an added point does not replace his own way: %d wait" % scout.queued_orders.size())
		expect(await step_until(_is_at.bind(first), 60.0), "he leaves out the first point")
		expect(await step_until(_is_at.bind(last), 60.0), "he leaves out the last point")
		expect(await step_until(func() -> bool: return rides.mode_of(scout) == (STAY if last_is_seen else EXPLORE), 6.0), "after a last point with seen = %s he is in mode %d" % [last_is_seen, rides.mode_of(scout)])


func _test_stop_and_shelter() -> void:
	expect(rides.mode_of(scout) == EXPLORE, "he does not explore before the shelter")
	Garrison.order_garrison([scout], tc)
	expect(await step_until(func() -> bool: return scout.current_state == UnitBase.State.GARRISONED, 60.0), "he does not get inside")
	await step(3.0)
	expect(scout.current_state == UnitBase.State.GARRISONED, "he leaves the shelter by himself")
	Garrison.ungarrison(tc)
	expect(await step_until(func() -> bool: return scout.current_state == UnitBase.State.MOVING, 5.0) and rides.mode_of(scout) == EXPLORE, "after the shelter he does not go on")
	_pick()
	main._stop_selected_units()
	await step(8.0)
	expect(rides.mode_of(scout) == STAY and scout.current_state == UnitBase.State.IDLE, "Stop does not keep him")


func _test_second_scout() -> void:
	var second: UnitBase = place(T.SCOUT, 0, scout.global_position + Vector2(40, 0))
	_pick()
	main._on_move_command(_tile_that_is(false, 6.0, 60.0))
	expect(await step_until(func() -> bool: return rides.mode_of(scout) == EXPLORE, 60.0), "the first does not explore on")
	expect(rides.mode_of(second) == EXPLORE and second.current_state == UnitBase.State.MOVING, "a new Scout waits for orders")
	# Never to the same place, from the first look on.
	for look: int in 24:
		await step(0.25)
		var one: ScoutRides.Ride = rides._rides[scout.get_instance_id()]
		var two: ScoutRides.Ride = rides._rides[second.get_instance_id()]
		expect(one.goal == ScoutRoute.NONE or one.goal != two.goal, "both ride to cell %d" % one.goal)
	expect(scout.move_target.distance_to(second.move_target) > 200.0, "two Scouts ride the same way, goals %.0f apart" % scout.move_target.distance_to(second.move_target))
	remove([second])


func _test_enemy() -> void:
	await step(2.0)
	var ahead: PackedVector2Array = scout.get_remaining_navigation_path()
	expect(ahead.size() > 5, "he has no way ahead of him")
	var enemy: UnitBase = place(T.INFANTRY, 1, ahead[mini(6, ahead.size() - 1)])
	enemy.set_process(false)
	var closest: float = INF
	for look: int in 40:
		await step(0.25)
		closest = minf(closest, scout.global_position.distance_to(enemy.global_position))
	expect(closest > 60.0, "he rides into an enemy, %.0f away" % closest)
	expect(scout.global_position.distance_to(enemy.global_position) > closest + 60.0, "he does not get away from the enemy")
	expect(await step_until(func() -> bool: return rides.mode_of(scout) == EXPLORE and scout.current_state == UnitBase.State.MOVING, 2.0), "he does not go on elsewhere")
	remove([enemy])
	# A hit by somebody he cannot see turns him round.
	await step(ScoutRides.RUN_SECONDS + 0.5)
	expect(await step_until(func() -> bool: return scout.get_remaining_navigation_path().size() > 5, 20.0), "he has no way ahead of him before the hit")
	var way: Vector2 = scout.global_position.direction_to(scout.get_remaining_navigation_path()[1])
	var there: Vector2 = scout.global_position
	scout.take_damage(5.0)
	await step(2.5)
	expect((scout.global_position - there).dot(way) < 60.0, "a hit does not turn him: %.0f on" % (scout.global_position - there).dot(way))


## An armed enemy who only comes close ends neither.
func _test_hit_ends_order_and_post() -> void:
	for on_the_way: bool in [false, true]:
		scout.command_stop()
		await step(0.5)
		expect(rides.mode_of(scout) == STAY, "Stop does not keep him")
		if on_the_way:
			_pick()
			main._on_move_command(_tile_that_is(true, 25.0, 60.0))
			await step(0.5)
		var before: int = rides.mode_of(scout)
		var enemy: UnitBase = place(T.INFANTRY, 1, scout.global_position + Vector2(150, 0))
		enemy.set_process(false)
		await step(0.6)
		expect(rides.mode_of(scout) == before, "an enemy who comes close ends his order")
		scout.take_damage(3.0)
		await step(0.5)
		expect(rides.mode_of(scout) == EXPLORE and scout.current_state == UnitBase.State.MOVING, "hit, he does not leave: mode %d" % rides.mode_of(scout))
		expect(await step_until(func() -> bool: return WildlifeData.tile_distance(scout.global_position, enemy.global_position) > ScoutRides.CLOSE_TILES + 1.0, 8.0), "hit, he stays near the enemy")
		remove([enemy])
	scout.hp = scout.max_hp


## Sheep that he meets beside the rival's town stay there.
func _test_only_own_sheep() -> void:
	var director: WildlifeDirector = WildlifeDirector.of(map)
	var sheep: WildlifeNode = director.get_nodes(WildlifeData.SHEEP).back()
	var tile: Vector2i = free_tile(Vector2i(52, 26))
	sheep.global_position = map.tile_to_world(tile)
	director._claim(sheep, 0, null)
	scout.global_position = map.tile_to_world(free_tile(tile, 3))
	scout.command_stop()
	rides._rides.erase(scout.get_instance_id())
	expect(director.count_followers(scout) == 0, "a sheep follows before the test")
	director._start_follow(sheep, scout)
	await step(8.0)
	expect(rides.mode_of(scout) == EXPLORE, "he does not explore beside the sheep")
	expect(director.count_followers(scout) == 0 and Vector2(map.world_to_tile(sheep.global_position)).distance_to(tile) < 6.0, "he drags a sheep from the rival's side away")


func _test_fallen_tower() -> void:
	var tower: BuildingBase = main._spawn_building(BuildingData.BuildingType.WATCH_TOWER, 1, tc_tile() + Vector2i(12, 0))
	tower.set_process(false)
	var guard: UnitBase = place(T.VILLAGER, 0, tower.global_position + Vector2(60, 60))
	guard.set_process(false)
	var id: int = tower.get_instance_id()
	expect(await step_until(func() -> bool: return rides._towns[0].has(id), 5.0), "a tower in sight is not known")
	tower.take_damage(100000.0)
	await step(4.0)
	expect(not rides._towns[0].has(id), "he keeps away from a tower that fell")
	remove([guard])


func _test_save() -> void:
	var lookout: UnitBase = place(T.SCOUT, 0, tc.global_position + Vector2(60, 140))
	await step(0.5)
	lookout.command_stop()
	await step(1.0)
	expect(rides.mode_of(lookout) == STAY and rides.mode_of(scout) == EXPLORE, "before the save: %d and %d" % [rides.mode_of(lookout), rides.mode_of(scout)])
	await save_and_reload()
	expect(await _modes_after_loading() == [EXPLORE, STAY], "after loading the modes are %s" % [await _modes_after_loading()])
	# A save from before: nobody moves by himself.
	var section: Dictionary = main.ext.save_handlers[ScoutRides.SECTION]
	main.ext.save_handlers.erase(ScoutRides.SECTION)
	expect(not section.is_empty(), "the rides are not saved")
	await save_and_reload()
	expect(await _modes_after_loading() == [STAY, STAY], "in an old save the modes are %s" % [await _modes_after_loading()])
	_find()
	var fresh: UnitBase = place(T.SCOUT, 0, tc.global_position + Vector2(60, 140))
	await step(1.0)
	expect(rides.mode_of(fresh) == EXPLORE, "a Scout trained in an old save waits for orders")


func _modes_after_loading() -> Array:
	rides = ScoutRides.of(main)
	await step(1.0)
	var modes: Array = main._player_units[0].filter(func(unit: UnitBase) -> bool: return unit.unit_type == T.SCOUT).map(rides.mode_of)
	modes.sort()
	return modes
