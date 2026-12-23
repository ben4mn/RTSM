extends "res://tools/garrison_fixture.gd"
## A real match in which a test drives the rival's fighting decisions itself:
## its economy stays frozen, its soldiers are the ones the test spawns.

var ai: AIController
var home: BuildingBase
var horns: Array[float] = []
var launches: Array[Dictionary] = []


func take_over(difficulty: int, at_time: float) -> void:
	ai = main.ai_controller
	ai.difficulty = difficulty as AIController.Difficulty
	ai._apply_difficulty_profile()
	ai.process_mode = Node.PROCESS_MODE_INHERIT
	ai._decision_timer.stop()
	ai._game_time = at_time
	for building: BuildingBase in main._player_buildings[1]:
		if building.building_type == BuildingData.BuildingType.TOWN_CENTER:
			home = building
	ai.ai_war_horn.connect(func(_from: Vector2) -> void: horns.append(GameManager.game_time))
	ai.ai_attack_launched.connect(func(units: Array, target: Vector2) -> void: launches.append({"t": GameManager.game_time, "units": units.duplicate(), "target": target}))


func rival_units(kinds: Array, offset: Vector2i = Vector2i(-5, 5)) -> Array[UnitBase]:
	var result: Array[UnitBase] = []
	for index: int in kinds.size():
		result.append(spawn_at(kinds[index], 1, free_tile(map.world_to_tile(home.global_position) + offset, index)))
	return result


## Runs `decide` at the rival's own pace until `done`, watching every frame.
func drive(decide: Callable, done: Callable, seconds: float, watch: Callable = Callable()) -> bool:
	var until: float = GameManager.game_time + seconds
	var next: float = 0.0
	while GameManager.game_time < until and GameManager.current_state == GameManager.GameState.PLAYING:
		if GameManager.game_time >= next:
			next = GameManager.game_time + ai._decision_interval
			decide.call()
		if watch.is_valid():
			watch.call()
		if bool(done.call()):
			return true
		await get_tree().process_frame
	return bool(done.call())


## Hits one villager with a rider beside him. True when the rival noticed a raid.
func raid_is_noticed(villager: UnitBase) -> bool:
	var before: float = ai._raid_answer.raid_started
	var raider: UnitBase = spawn_at(UnitData.UnitType.CAVALRY, 0, free_tile(map.world_to_tile(villager.global_position), 1))
	raider.process_mode = Node.PROCESS_MODE_DISABLED
	await step(0.3)
	villager.take_damage(3.0)
	var noticed: bool = ai._raid_answer.raid_started > before
	kill(raider)
	await step(0.3)
	return noticed


func clear_soldiers() -> void:
	for owner: int in 2:
		for unit: Variant in main._player_units[owner].duplicate():
			if is_instance_valid(unit) and not unit is Villager and (unit as UnitBase).unit_type != UnitData.UnitType.SCOUT:
				kill(unit)
	await step(0.5)
	ai._clear_attack_wave()
	horns.clear()
	launches.clear()
