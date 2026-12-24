extends "res://tools/garrison_fixture.gd"
## Fire: a building below a third burns down by itself, neighbours put it out,
## an enemy soldier keeps them away, and the rules are the same for both sides.


func run_cases() -> void:
	case_name = "building fire"
	await step(1.0)
	var workers: Array[Villager] = own_villagers()

	# --- Above the line nothing burns.
	var house: BuildingBase = _house(0, tc_tile() + Vector2i(7, 1))
	house.hp = ceili(house.max_hp * BuildingFire.BURNS_BELOW) + 1
	var before: int = house.hp
	await step(4.0)
	expect(house.hp == before and not BuildingFire.is_burning(house), "a damaged house above the line keeps its health")

	# --- Neighbours come unasked, put it out and go back to their work.
	house.hp = int(house.max_hp * 0.3)
	var came: bool = await step_until(func() -> bool: return Garrison.is_being_repaired(house), 20.0)
	expect(came and house.state == BuildingBase.State.ACTIVE, "villagers nearby come by themselves")
	var crew: Array = workers.filter(func(worker: Villager) -> bool: return worker.build_target == house)
	expect(crew.size() == BuildingFire.CREW, "%d of them (came: %d)" % [BuildingFire.CREW, crew.size()])
	expect(await step_until(func() -> bool: return house.hp == house.max_hp, 40.0), "they finish the repair")
	await step(1.0)
	expect(crew.all(func(worker: Villager) -> bool: return worker.has_active_gather_order()), "and go back to their work")

	# --- A player who takes them away is not overruled.
	house.hp = int(house.max_hp * 0.3)
	await step_until(func() -> bool: return Garrison.is_being_repaired(house), 20.0)
	for worker: Villager in workers.filter(func(one: Villager) -> bool: return one.build_target == house):
		worker.command_stop()
	house.hp = int(house.max_hp * 0.3)
	await step(4.0)
	expect(not Garrison.is_being_repaired(house) and house.hp < int(house.max_hp * 0.3), "nobody is called twice to one fire")
	kill_building(house)

	# --- An enemy soldier near: nobody walks into his sword, and the house falls.
	house = _house(0, tc_tile() + Vector2i(7, 1))
	var raider: UnitBase = spawn_at(UnitData.UnitType.CAVALRY, 1, free_tile(map.world_to_tile(house.global_position) + Vector2i(3, 0)))
	raider.process_mode = Node.PROCESS_MODE_DISABLED
	raider.hp = 5000
	house.hp = int(house.max_hp * 0.3)
	var cap: int = int(GameManager.get_player(0).get("population_cap", 0)) if GameManager.has_method("get_player") else -1
	var started: float = GameManager.game_time
	await step(3.0)
	expect(not workers.any(func(worker: Villager) -> bool: return is_instance_valid(worker) and worker.build_target == house), "villagers stay away from an enemy soldier")
	var fell: bool = await step_until(func() -> bool: return not is_instance_valid(house) or house.state == BuildingBase.State.DESTROYED, 30.0)
	var took: float = GameManager.game_time - started
	expect(fell and took > 11.0 and took < 19.0, "it burns down by itself in about 15 s (%.1f)" % took)
	kill(raider)

	# --- The rival's buildings burn just the same, far from any villager.
	var far: Vector2i = Vector2i(MapData.MAP_WIDTH, MapData.MAP_HEIGHT) / 2 + Vector2i(6, 6)
	var theirs: BuildingBase = _house(1, far)
	theirs.hp = int(theirs.max_hp * 0.2)
	expect(await step_until(func() -> bool: return not is_instance_valid(theirs) or theirs.state == BuildingBase.State.DESTROYED, 20.0), "the rival's house burns down too")

	# --- A building site is no fire.
	var site: BuildingBase = main._spawn_building(BuildingData.BuildingType.HOUSE, 0, free_tile(far + Vector2i(-6, 4)))
	site.start_construction()
	await step(2.0)
	expect(site.state == BuildingBase.State.CONSTRUCTING and site.hp >= 1 and not BuildingFire.is_burning(site), "an unfinished house does not burn")


func _house(owner: int, near: Vector2i) -> BuildingBase:
	var house: BuildingBase = main._spawn_building(BuildingData.BuildingType.HOUSE, owner, free_tile(near))
	house.complete_instantly()
	return house


func kill_building(building: BuildingBase) -> void:
	building.take_damage(building.hp)
