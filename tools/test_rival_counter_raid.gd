extends "res://tools/rival_fixture.gd"
## While the player's army is away a few Riders of the rival go round a corner of
## the map to his villagers: not when his men are at home, not more than a third,
## also while he attacks. The player is warned before the first hit, and a few men
## at home are a good answer. A party on its way is in the save.

const U := UnitData.UnitType
const CODEC: GDScript = preload("res://scripts/main/solo_match_state.gd")

var raid: RefCounted
var crew: Array[UnitBase] = []


func run_cases() -> void:
	case_name = "rival_counter_raid"
	take_over(AIController.Difficulty.MEDIUM, 50.0)
	ai.process_mode = Node.PROCESS_MODE_DISABLED
	raid = ai._counter_raid
	ai._plan.id = ai.RIVAL_PLAN.Id.MASON
	await _check_when()
	await _check_who()
	await _check_ride()
	await _check_guard()
	await _check_save()
	_check_corners()


## On every map there is a way round both ends of it, also where a river runs across.
func _check_corners() -> void:
	for archetype: int in MapData.MAP_ARCHETYPES:
		for seed_value: int in [7, 33, 101, 521, 4103]:
			var generator := MapGenerator.new(seed_value, archetype)
			generator.generate()
			for near_end: bool in [true, false]:
				expect(raid.CORNERS.any(func(depth: int) -> bool: return not MapData.is_obstacle(generator.get_tile(Vector2i.ONE * (depth if near_end else MapData.MAP_WIDTH - 1 - depth)))),
					"%s seed %d has no way round its %s end" % [MapData.get_archetype_name(archetype), seed_value, "near" if near_end else "far"])


func reset(at: float) -> void:
	await clear_soldiers()
	ai._game_time = at
	ai._war.known.clear()
	ai._raid_units.clear()
	ai._shrine.units.clear()
	ai._raid_answer.seen_open.clear()
	raid.restore({})


func town() -> Vector2i:
	return map.world_to_tile(home.global_position)


## The player's soldiers, as the rival saw them last. They stand still.
func seen(count: int, tile: Vector2i) -> Array[UnitBase]:
	var men: Array[UnitBase] = []
	for index: int in count:
		var man: UnitBase = spawn_at(U.INFANTRY, 0, free_tile(tile, index))
		man.process_mode = Node.PROCESS_MODE_DISABLED
		men.append(man)
		ai._war.known[man.get_instance_id()] = [ai._evaluate_unit_combat_strength(man), man.global_position, ai._game_time]
	return men


func many(kind: int, count: int) -> Array:
	var kinds: Array = []
	kinds.resize(count)
	kinds.fill(kind)
	return kinds


func _check_when() -> void:
	await reset(110.0)
	rival_units(many(U.INFANTRY, 9) + many(U.CAVALRY, 3))
	seen(5, tc_tile() + Vector2i(4, 0))
	expect(not raid.is_town_open() and not raid.tick(), "nobody goes while the player's men are at home")
	await reset(110.0)
	rival_units(many(U.INFANTRY, 9) + many(U.CAVALRY, 3))
	expect(not raid.is_town_open(), "nor while he does not know where they are")
	seen(8, town() + Vector2i(-9, 0))
	expect(raid.is_town_open(), "with the player's men in his town theirs is open")
	ai.difficulty = AIController.Difficulty.EASY
	expect(not raid.tick(), "nobody on Easy")
	ai.difficulty = AIController.Difficulty.HARD
	expect(raid.can_spare_them(), "on Hard three of twelve can be spared against eight")
	seen(12, town() + Vector2i(-9, 0))
	expect(not raid.can_spare_them() and not raid.tick(), "but not while twenty stand in his town")
	ai.difficulty = AIController.Difficulty.MEDIUM
	expect(raid.can_spare_them(), "on Medium they go also then")
	ai._game_time = 60.0
	expect(not raid.tick(), "nor in the first minute")


func _check_who() -> void:
	await reset(110.0)
	rival_units(many(U.INFANTRY, 6) + many(U.CAVALRY, 3))
	seen(8, town() + Vector2i(-9, 0))
	ai._raiders.tick()
	expect(raid.is_on() and ai._raid_units.size() == 3 and ai._raid_units.all(func(unit: UnitBase) -> bool: return unit.unit_type == U.CAVALRY), "three of nine go, the Riders, while he is attacked (%d)" % ai._raid_units.size())
	expect(launches.size() == 1 and (launches[0].target as Vector2).distance_to(tc.global_position) < 1000.0, "they go to the player's town")
	expect(ai._raid_units.all(func(unit: UnitBase) -> bool: return unit.move_target.distance_to(raid.corner_place(0)) < 200.0 or unit.move_target.distance_to(raid.corner_place(1)) < 200.0), "round a corner of the map")
	await reset(96.0)
	rival_units(many(U.INFANTRY, 9))
	seen(8, town() + Vector2i(-9, 0))
	expect(raid.tick() and not raid.is_on() and raid.wants_riders(), "without Riders he wants some and waits")
	ai._game_time = 130.0
	seen(8, town() + Vector2i(-9, 0))
	ai._raiders.tick()
	expect(not raid.is_on(), "on foot nobody goes past the army beside him")
	await reset(130.0)
	rival_units(many(U.INFANTRY, 9))
	seen(8, town() + Vector2i(-26, 26))
	ai._raiders.tick()
	expect(raid.is_on() and ai._raid_units.size() == 3, "then three Warriors go")
	await reset(110.0)
	rival_units(many(U.INFANTRY, 1) + many(U.CAVALRY, 2))
	seen(8, town() + Vector2i(-9, 0))
	expect(not raid.tick(), "with three men nobody goes")
	await reset(110.0)
	rival_units(many(U.INFANTRY, 2) + many(U.CAVALRY, 2))
	seen(8, town() + Vector2i(-9, 0))
	expect(not raid.tick(), "nor with four: two would be half of them")
	await reset(200.0)
	rival_units(many(U.INFANTRY, 9))
	for index: int in 3:
		spawn_at(U.CAVALRY, 1, free_tile(map.world_to_tile(raid.corner_place(0)), index))
	seen(8, town() + Vector2i(-9, 0))
	raid.set_off_at = 120.0
	raid.side = 1
	ai._raiders.tick()
	expect(not raid.is_on(), "Riders who turned round come home first and do not cross the map to the other corner")


func _begin(at: float) -> void:
	await reset(at)
	crew.clear()
	var field: Vector2i = map.world_to_tile(raid._best_place(raid.corner_place(0), 99999.0).position)
	for index: int in 5:
		var worker: UnitBase = spawn_at(U.VILLAGER, 0, free_tile(field, index))
		crew.append(worker)
	rival_units(many(U.INFANTRY, 6) + many(U.CAVALRY, 3))
	seen(8, town() + Vector2i(-9, 0))
	ai._raiders.tick()


func _out() -> void:
	ai._war._learn()
	for id: int in ai._war.known:
		ai._war.known[id][2] = maxf(ai._war.known[id][2], ai._game_time - 5.0) if instance_from_id(id).global_position.distance_to(home.global_position) < 1500.0 else ai._war.known[id][2]
	ai._raiders.tick()


func _alive() -> int:
	return crew.filter(func(unit: Variant) -> bool: return is_instance_valid(unit) and unit.current_state != UnitBase.State.DEAD).size()


func _hurt() -> bool:
	return crew.any(func(unit: Variant) -> bool: return not is_instance_valid(unit) or unit.hp < unit.max_hp)


func _check_ride() -> void:
	await _begin(110.0)
	expect(raid.is_on(), "a party is out")
	ai.process_mode = Node.PROCESS_MODE_INHERIT
	var from: float = ai._game_time
	var warned: Array[float] = []
	var hit: Array[float] = []
	var watch := func() -> void:
		if warned.is_empty() and not RaidWarning.threatened(crew, ai._raid_units).is_empty():
			warned.append(ai._game_time)
		if hit.is_empty() and _hurt():
			hit.append(ai._game_time)
	await drive(_out, func() -> bool: return not hit.is_empty(), 80.0, watch)
	expect(not hit.is_empty() and hit[0] - from < 70.0, "they strike a villager within 70 s")
	expect(not warned.is_empty() and not hit.is_empty() and hit[0] - warned[0] >= 2.0, "and the player is warned at least two seconds before: %s, %s" % [warned, hit])
	await drive(_out, func() -> bool: return not raid.is_on(), 130.0)
	expect(not raid.is_on(), "after a while they go home")
	expect(_alive() < 5, "somebody fell (%d of 5 live)" % _alive())
	ai.process_mode = Node.PROCESS_MODE_DISABLED


## Five men stand among them.
func _check_guard() -> void:
	await _begin(110.0)
	var field: Vector2i = map.world_to_tile(raid.goal)
	var guards: Array[UnitBase] = []
	for index: int in 5:
		guards.append(spawn_at(U.INFANTRY, 0, free_tile(field, index)))
	ai.process_mode = Node.PROCESS_MODE_INHERIT
	await drive(_out, func() -> bool: return raid.leg == raid.Leg.BACK or not raid.is_on(), 90.0)
	expect(raid.leg == raid.Leg.BACK or not raid.is_on(), "five men turn them round")
	expect(_alive() == 5, "and nobody is lost (%d of 5 live)" % _alive())
	ai.process_mode = Node.PROCESS_MODE_DISABLED


func _check_save() -> void:
	await _begin(110.0)
	var corner: Vector2 = raid.corner
	var data: Dictionary = bytes_to_var(var_to_bytes(CODEC.new().capture(main)))
	expect(CODEC.validate(data) == "", "checkpoint validates (%s)" % CODEC.validate(data))
	main.free()
	await get_tree().process_frame
	SoloSave._pending_restore = data.duplicate(true)
	expect(await boot(), "the checkpoint loads")
	raid = main.ai_controller._counter_raid
	expect(raid.is_on() and raid.corner.is_equal_approx(corner) and main.ai_controller._raid_units.size() == 3, "the party is still on its way round the same corner")
	main.free()
	await get_tree().process_frame
	data.ext.rival.erase("counter_raid")
	SoloSave._pending_restore = data
	expect(CODEC.validate(data) == "" and await boot(), "a save from before this exists still loads")
	expect(not main.ai_controller._counter_raid.is_on(), "and its party is an ordinary raid")
