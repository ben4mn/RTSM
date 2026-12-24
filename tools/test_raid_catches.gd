extends "res://tools/rival_fixture.gd"
## A raid catches somebody: who runs is slower than who is after him, those who
## reach a shelter hide in it by themselves, and the rival's squad hunts, sets
## fire, rides on and leaves. On Easy nobody hunts villagers.

const U := UnitData.UnitType
const B := BuildingData.BuildingType


func run_cases() -> void:
	case_name = "raid_catches"
	take_over(AIController.Difficulty.MEDIUM, 300.0)
	ai.process_mode = Node.PROCESS_MODE_DISABLED
	await clear_soldiers()
	await _test_on_foot()
	await _test_archers()
	await _test_only_villagers()
	await _test_alight(U.CAVALRY, 4, B.FARM)
	await _test_alight(U.INFANTRY, 6, B.HOUSE)
	await _test_hiding()
	await _test_gentle()
	await _test_squad()


func _middle() -> Vector2i:
	return map.world_to_tile(tc.global_position.lerp(home.global_position, 0.5))


## A villager who works in the open, and `count` soldiers of ours this far behind him.
func _chase(kind: int, count: int, behind: float) -> Dictionary:
	var worker: Villager = spawn_at(U.VILLAGER, 1, free_tile(_middle()))
	var away: Vector2 = (tc.global_position - worker.global_position).normalized()
	var hunters: Array[UnitBase] = []
	for index: int in count:
		hunters.append(spawn_at(kind, 0, free_tile(map.world_to_tile(worker.global_position + away * behind), index)))
	await step(0.2)
	worker._begin_recovery()
	worker._flee_to_safety()
	for hunter: UnitBase in hunters:
		hunter.command_attack(worker)
	return {"worker": worker, "hunters": hunters}


func _is_dead(unit: Variant) -> bool:
	return not is_instance_valid(unit) or unit.current_state == UnitBase.State.DEAD


func _test_on_foot() -> void:
	# From far behind they give up after a few steps.
	var far: Dictionary = await _chase(U.INFANTRY, 1, 260.0)
	var runner: UnitBase = far["hunters"][0]
	var from: Vector2 = runner.global_position
	expect(await step_until(func() -> bool: return runner.attack_target == null, 14.0) and not _is_dead(far["worker"]), "a Warrior hunts a villager across the map")
	expect(UnitBattleSense.tiles_on_ground(runner.global_position - from) < UnitBattleSense.VILLAGER_CHASE_TILES + 1.0, "he went %.1f tiles" % UnitBattleSense.tiles_on_ground(runner.global_position - from))
	kill(runner)
	if not _is_dead(far["worker"]):
		kill(far["worker"])
	var chase: Dictionary = await _chase(U.INFANTRY, 2, 40.0)
	await step(0.5)
	var worker: Villager = chase["worker"]
	expect(worker.is_retreating() and worker.get_movement_speed() < worker.speed, "he runs at %.0f" % worker.get_movement_speed())
	expect(chase["hunters"][0].get_movement_speed() > worker.get_movement_speed() + 10.0, "a Warrior after him runs at %.0f" % chase["hunters"][0].get_movement_speed())
	expect(await step_until(func() -> bool: return _is_dead(worker), 14.0), "two Warriors never catch him")
	for hunter: UnitBase in chase["hunters"]:
		kill(hunter)


func _test_archers() -> void:
	var chase: Dictionary = await _chase(U.ARCHER, 3, 90.0)
	expect(await step_until(func() -> bool: return _is_dead(chase["worker"]), 10.0), "three Archers never hit him")
	for hunter: UnitBase in chase["hunters"]:
		kill(hunter)


func _test_only_villagers() -> void:
	var hunter: UnitBase = spawn_at(U.INFANTRY, 0, free_tile(_middle()))
	var enemy: UnitBase = spawn_at(U.ARCHER, 1, free_tile(_middle() + Vector2i(6, 0)))
	await step(0.2)
	hunter.command_attack(enemy)
	expect(is_equal_approx(hunter.get_movement_speed(), hunter.speed) and RunDown.step_of(enemy) == 0.0, "a soldier is hunted like a villager")
	kill(hunter)
	kill(enemy)


## Four Riders have a Farm alight in about seven seconds, six Warriors a House.
func _test_alight(kind: int, count: int, target: int) -> void:
	var building: BuildingBase = main._spawn_building(target, 1, free_tile(_middle()))
	building.complete_instantly()
	var men: Array[UnitBase] = []
	for index: int in count:
		men.append(spawn_at(kind, 0, free_tile(_middle() + Vector2i(3, 0), index)))
	await step(0.2)
	for man: UnitBase in men:
		man.command_attack_building(building)
	await step_until(func() -> bool: return building.hp < building.max_hp, 8.0)
	var since: float = GameManager.game_time
	expect(await step_until(func() -> bool: return _is_dead_or_burning(building), 10.0), "%d of them need too long" % count)
	print("alight after %.1f s" % (GameManager.game_time - since))
	building.take_damage(100000)
	for man: UnitBase in men:
		kill(man)


## Without any bell he goes inside, and comes back to his work when it is over.
func _test_hiding() -> void:
	var worker: Villager = spawn(U.VILLAGER, 0, Vector2i(8, 4))
	var tree: Node2D = map.get_nearest_resource_node("wood", worker.global_position, 0)
	expect(worker.command_gather(tree), "he does not work")
	var raider: UnitBase = spawn_at(U.CAVALRY, 1, free_tile(map.world_to_tile(worker.global_position) + Vector2i(3, 1)))
	raider.process_mode = Node.PROCESS_MODE_DISABLED
	worker.take_damage(3.0)
	expect(worker._hiding and Garrison.accepts(worker._garrison_target), "he runs to %s" % worker._garrison_target)
	var slow: float = worker.get_movement_speed()
	await save_and_reload()
	worker = main._player_units[0].filter(func(unit: Variant) -> bool: return is_instance_valid(unit) and unit is Villager and unit._hiding).front()
	for unit: Variant in main._player_units[1]:
		if is_instance_valid(unit) and unit.unit_type == U.CAVALRY:
			raider = unit
			raider.process_mode = Node.PROCESS_MODE_DISABLED
	expect(worker != null, "the save forgot that he hides")
	expect(await step_until(func() -> bool: return worker.current_state == UnitBase.State.GARRISONED, 15.0), "he does not go inside")
	expect(not tc.bell_active and Garrison.is_kept(worker), "a bell rings, or he waits for a call")
	await step(3.0)
	expect(worker.current_state == UnitBase.State.GARRISONED, "he comes out while the rider is there")
	kill(raider)
	expect(await step_until(func() -> bool: return worker.current_state != UnitBase.State.GARRISONED, 5.0), "he stays inside for good")
	expect(await step_until(func() -> bool: return worker.has_active_gather_order(), 3.0), "he forgot his work")
	# The bell makes him faster.
	worker.take_damage(1.0)
	Garrison.ring(tc)
	expect(not worker._hiding and worker.get_movement_speed() > slow, "the bell does not hurry him: %.0f" % worker.get_movement_speed())
	Garrison.release(tc)
	kill(worker)


func _test_gentle() -> void:
	take_over(AIController.Difficulty.EASY, 300.0)
	ai.process_mode = Node.PROCESS_MODE_DISABLED
	ai._raiders.tick()
	var worker: UnitBase = spawn_at(U.VILLAGER, 0, free_tile(_middle()))
	var soldier: UnitBase = spawn_at(U.INFANTRY, 1, free_tile(_middle() + Vector2i(2, 0)))
	await step(2.0)
	expect(soldier.attack_target == null and worker.hp == worker.max_hp, "on Easy he hunts a villager")
	worker.command_attack(soldier)
	expect(await step_until(func() -> bool: return soldier.attack_target == worker, 4.0), "he lets himself be killed")
	kill(worker)
	# When what they burn is on fire they go on.
	var houses: Array[BuildingBase] = []
	for index: int in 2:
		houses.append(main._spawn_building(B.HOUSE, 0, free_tile(_middle() + Vector2i(1 + index * 3, -3))))
		houses[index].complete_instantly()
	await step(0.5)
	ai._attack_in_progress = true
	ai._attack_wave_units = [soldier]
	soldier.command_attack_building(houses[0])
	houses[0].hp = 60
	ai._raiders.tick()
	expect(soldier.attack_building_target == houses[1], "he stays at a House that burns")
	var barracks: BuildingBase = main._spawn_building(B.BARRACKS, 0, free_tile(_middle() + Vector2i(-1, -4)))
	barracks.complete_instantly()
	await step(0.2)
	soldier.command_attack_building(barracks)
	ai._raiders.tick()
	expect(soldier.attack_building_target == houses[1], "he breaks a Barracks with a House beside it")
	barracks.take_damage(100000)
	ai._clear_attack_wave()
	kill(soldier)
	for house: BuildingBase in houses:
		house.take_damage(100000)
	take_over(AIController.Difficulty.MEDIUM, 300.0)
	ai.process_mode = Node.PROCESS_MODE_DISABLED
	ai._raiders.tick()
	await step(0.5)


## The rival's riders: villagers first, then fire, and away when soldiers come.
func _test_squad() -> void:
	var crew: Array[UnitBase] = []
	for index: int in 3:
		crew.append(spawn_at(U.VILLAGER, 0, free_tile(_middle(), index)))
	var farm: BuildingBase = main._spawn_building(B.FARM, 0, free_tile(_middle() + Vector2i(4, -2)))
	farm.complete_instantly()
	var riders: Array[UnitBase] = []
	for index: int in 3:
		riders.append(spawn_at(U.CAVALRY, 1, free_tile(_middle() + Vector2i(5, 1), index)))
	await step(0.5)
	ai._raid_units = riders.duplicate()
	ai._last_raid_time = ai._game_time
	ai._raiders.tick()
	expect(riders.all(func(rider: UnitBase) -> bool: return rider.attack_target in crew), "with villagers beside them they do something else")
	var gold: int = main.raid_loot.earned[1]["gold"]
	expect(await drive(ai._raiders.tick, func() -> bool: return crew.all(_is_dead), 25.0), "they catch nobody")
	expect(await drive(ai._raiders.tick, func() -> bool: return _is_dead_or_burning(farm), 20.0), "the Farm does not burn")
	expect(main.raid_loot.earned[1]["gold"] == gold + 3 * RaidLoot.VILLAGER_GOLD + RaidLoot.FIRE_GOLD, "the raid brought %d" % (main.raid_loot.earned[1]["gold"] - gold))
	# A Barracks brings nothing. They leave it for what does.
	var barracks: BuildingBase = main._spawn_building(B.BARRACKS, 0, free_tile(_middle() + Vector2i(-1, -4)))
	barracks.complete_instantly()
	var house: BuildingBase = main._spawn_building(B.HOUSE, 0, free_tile(_middle() + Vector2i(4, 4)))
	house.complete_instantly()
	await step(0.5)
	riders = riders.filter(func(rider: Variant) -> bool: return not _is_dead(rider))
	ai._raid_units = riders.duplicate()
	for rider: UnitBase in riders:
		rider.command_attack_building(barracks)
	ai._raiders.tick()
	expect(riders.all(func(rider: UnitBase) -> bool: return rider.attack_building_target == house), "they stay at a Barracks")
	# Soldiers of ours: more than they can beat.
	riders = riders.filter(func(rider: Variant) -> bool: return not _is_dead(rider))
	ai._raid_units = riders.duplicate()
	for index: int in 8:
		var guard: UnitBase = spawn_at(U.INFANTRY, 0, free_tile(map.world_to_tile(riders[0].global_position) + Vector2i(2, 0), index))
		guard.process_mode = Node.PROCESS_MODE_DISABLED
	await step(0.5)
	ai._raiders.tick()
	expect(ai._raid_units.is_empty() and riders.all(func(rider: UnitBase) -> bool: return rider.current_state == UnitBase.State.MOVING and not rider.attack_move), "they stay and fight an army")


func _is_dead_or_burning(building: Variant) -> bool:
	return not is_instance_valid(building) or building.state == BuildingBase.State.DESTROYED or BuildingFire.is_burning(building)
