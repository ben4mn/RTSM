extends "res://tools/rival_fixture.gd"
## The rival answers a raid: soldiers turn around at once, the next resources
## buy soldiers, four fighters strike something the player left open, and riders
## parked in its base stop neither its economy nor its villagers for good.

const INF_ := UnitData.UnitType.INFANTRY
const CAVALRY := UnitData.UnitType.CAVALRY


func rival_villagers() -> Array[Villager]:
	var result: Array[Villager] = []
	for unit: Variant in main._player_units[1]:
		if is_instance_valid(unit) and unit is Villager and (unit as Villager).current_state != UnitBase.State.DEAD:
			result.append(unit)
	return result


func run_cases() -> void:
	case_name = "rival_raid"
	take_over(AIController.Difficulty.HARD, 180.0)  # Later he goes to the Sacred Site.
	await step(2.0)
	expect(await raid_is_noticed(rival_villagers()[0]), "a hit on a villager from the start of the match is a raid")
	ai._raid_answer = ai.RAID_ANSWER.new(ai)
	for villager: Villager in rival_villagers():
		ai._raid_answer.watch(villager)
	ai._last_defense_threat_time = -INF
	await _check_defence_and_strike()
	await _check_holds_at_home()
	await _check_militia()
	await _check_parked_riders()


func _check_defence_and_strike() -> void:
	var barracks: BuildingBase = main._spawn_building(BuildingData.BuildingType.BARRACKS, 1, free_tile(map.world_to_tile(home.global_position) + Vector2i(-7, 2)))
	barracks.complete_instantly()
	ai._update_building_counts()
	var soldiers: Array[UnitBase] = rival_units([INF_, INF_, INF_, INF_, INF_])
	# A wood crew far from any building.
	var field: Vector2i = Vector2i(58, 30)
	var worker: UnitBase = spawn_at(UnitData.UnitType.VILLAGER, 1, free_tile(field))
	var raider: UnitBase = spawn_at(CAVALRY, 0, free_tile(field, 1))
	raider.process_mode = Node.PROCESS_MODE_DISABLED
	await step(0.3)
	expect(ai._find_defense_threats().is_empty(), "the raider is far from every building")
	worker.take_damage(3.0)
	await get_tree().process_frame
	await get_tree().process_frame
	expect(soldiers.any(func(unit: UnitBase) -> bool: return unit.attack_target == raider or unit.attack_move and unit.move_target.distance_to(raider.global_position) < 64.0), "soldiers turn on the raider at once, without waiting for the next decision")
	kill(soldiers[4])
	kill(soldiers[3])
	expect(ai._raid_answer.tick(), "soldiers come first until the army is back")
	var food: int = ResourceManager.get_resource(1, "food")
	ai._on_decision_tick()
	ai._decision_timer.stop()
	expect(barracks.get_production_queue().get_queue_size() > 0 and home.get_production_queue().queue.is_empty() and ResourceManager.get_resource(1, "food") < food, "the next resources buy soldiers, not villagers")
	barracks.get_production_queue().queue.clear()
	rival_units([INF_, CAVALRY, CAVALRY])
	expect(not ai._raid_answer.tick(), "with the army back the economy goes on")
	# A Camp the player left alone, seen earlier.
	var camp: BuildingBase = main._spawn_building(BuildingData.BuildingType.RESOURCE_CAMP, 0, free_tile(Vector2i(34, 66)))
	camp.complete_instantly()
	ai._raid_answer.seen_open[camp.get_instance_id()] = {"position": camp.global_position, "time": ai._game_time, "value": 600.0, "building": true}
	kill(raider)
	var hit_at: float = ai._raid_answer.raid_started
	ai._raid_answer.raid_started = ai._game_time - 10.0
	ai._plan.id = ai.RIVAL_PLAN.Id.MASON
	expect(not ai._raid_answer.try_strike([]) and not ai._raid_answer.answered, "the Mason keeps its few soldiers at home while it builds")
	ai._plan.id = ai.RIVAL_PLAN.Id.NONE
	ai._raid_answer.raid_started = hit_at
	await drive(ai._check_attack_or_defend, func() -> bool: return ai._raid_answer.striking, 70.0)
	expect(ai._raid_answer.striking and ai._game_time - hit_at <= 60.0, "within a minute it strikes back")
	expect(ai._attack_wave_units.size() >= 4 and ai._muster.target.distance_to(camp.global_position) < 200.0, "four or more go for the open Camp (%d)" % ai._attack_wave_units.size())
	expect(not ai._has_launched_field_attack, "the strike does not use up the first real attack")
	await clear_soldiers()


## An army at its edge is met by everybody together, not by one after another.
func _check_holds_at_home() -> void:
	ai._raid_answer = ai.RAID_ANSWER.new(ai)
	var town: Vector2i = map.world_to_tile(home.global_position)
	var defenders: Array[UnitBase] = rival_units([INF_, INF_, INF_, INF_])
	var edge: UnitBase = null
	for distance: int in range(4, 14):
		var spot: Vector2i = free_tile(town + Vector2i(-distance, distance))
		if map.tile_to_world(spot).distance_to(home.global_position) > 150.0:
			edge = spawn_at(INF_, 0, spot)
			break
	edge.process_mode = Node.PROCESS_MODE_DISABLED
	await step(0.3)
	var near: Array = ai._find_defense_threats()
	expect(near == [edge] and not ai._raid_answer.should_hold(near, defenders), "one soldier at the edge is attacked")
	for index: int in 11:
		var outward: Vector2 = (edge.global_position - home.global_position).normalized() * 200.0
		var other: UnitBase = spawn_at(INF_, 0, free_tile(map.world_to_tile(edge.global_position + outward), index))
		other.process_mode = Node.PROCESS_MODE_DISABLED
	await step(0.3)
	expect(ai._raid_answer.should_hold([edge], defenders), "with an army behind him the soldiers wait at the Town Center")
	await clear_soldiers()


func _check_militia() -> void:
	ai._raid_answer = ai.RAID_ANSWER.new(ai)
	for index: int in 8:
		spawn_at(UnitData.UnitType.VILLAGER, 1, free_tile(map.world_to_tile(home.global_position) + Vector2i(-3, 6), index))
	await step(0.5)
	var rider: UnitBase = spawn_at(CAVALRY, 0, free_tile(map.world_to_tile(home.global_position) + Vector2i(-2, 7), 3))
	await step(0.3)
	ai._check_attack_or_defend()
	var hands: int = rival_villagers().filter(func(villager: Villager) -> bool: return villager.attack_target == rider).size()
	expect(hands >= 5 and not home.bell_active, "several villagers turn on a lone rider and the bell stays silent (%d)" % hands)
	var gone: bool = await drive(func() -> void:
		ai._raid_answer.tick()
		ai._check_attack_or_defend(), func() -> bool: return not is_instance_valid(rider) or rider.current_state == UnitBase.State.DEAD, 40.0)
	expect(gone, "they bring the rider down")
	ai._raid_answer.tick()
	expect(rival_villagers().all(func(villager: Villager) -> bool: return villager.current_state != UnitBase.State.ATTACKING), "and put their tools back in their hands")


func _check_parked_riders() -> void:
	ai._raid_answer = ai.RAID_ANSWER.new(ai)
	ai._game_time += 200.0
	ai._last_defense_threat_time = -INF
	for index: int in 5:
		var rider: UnitBase = spawn_at(CAVALRY, 0, free_tile(map.world_to_tile(home.global_position) + Vector2i(-3, 4), index))
		rider.max_hp = 100000.0
		rider.hp = 100000.0
		rider.process_mode = Node.PROCESS_MODE_DISABLED
	await step(0.3)
	ai._check_attack_or_defend()
	expect(home.bell_active, "five riders ring the bell")
	var decide := func() -> void:
		ai._raid_answer.tick()
		ai._assign_idle_villagers()
		ai._check_attack_or_defend()
	await drive(decide, func() -> bool: return false, 15.0)
	expect(Garrison.count(home) >= 4, "villagers shelter first (%d)" % Garrison.count(home))
	await drive(decide, func() -> bool: return false, 40.0)
	var working: int = rival_villagers().filter(func(villager: Villager) -> bool: return villager.current_state == UnitBase.State.GATHERING or villager._dropoff_route_active).size()
	expect(home.bell_active and working >= 4, "with the riders still there, villagers are back at safe work (%d of %d)" % [working, rival_villagers().size()])
