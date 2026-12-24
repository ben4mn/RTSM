extends "res://tools/garrison_fixture.gd"
## The bell and the Watch Towers: a crew far out runs into the tower beside it,
## the tower lets it out when it is quiet there, and the town is not held up.

const SAVE := preload("res://scripts/main/solo_match_state.gd")
const U := UnitData.UnitType
const B := BuildingData.BuildingType

var far: Vector2i
var tower: BuildingBase


func run_cases() -> void:
	case_name = "bell_towers"
	await step(0.5)
	far = tc_tile() + Vector2i(20, 6)
	tower = _tower(far + Vector2i(-2, 0))
	expect(Garrison.tile_distance(tc, tower.global_position) > Garrison.BELL_RADIUS_TILES + 2.0, "the tower is too near home")
	await _test_shelter()
	await _test_full_and_all_clear()
	await _test_tower_falls()
	await _test_kept()
	await _test_save()


func _test_shelter() -> void:
	var home: Array[Villager] = own_villagers()
	var crew: Array[UnitBase] = _crew(3)
	var riders: Array[UnitBase] = _riders()
	await step(0.5)
	expect(Garrison.ring(tc), "the bell")
	expect(crew.all(func(worker: UnitBase) -> bool: return worker._garrison_target == tower) and tower.bell_active, "the crew does not run into the tower beside it")
	expect(home.all(func(worker: UnitBase) -> bool: return worker._garrison_target == tc), "those at home do not run into the Town Center")
	expect(await step_until(func() -> bool: return Garrison.count(tower) == 3, 15.0), "%d of 3 are in the tower" % Garrison.count(tower))
	expect(Garrison.bonus_arrows(tower) == 3, "they do not shoot")
	expect(tower.get_context_actions(0).any(func(action: Dictionary) -> bool: return action["id"] == Garrison.ACTION_RELEASE), "a ringing tower does not offer Out")
	# Quiet at home, riders at the tower: only the town goes back to work.
	expect(await step_until(func() -> bool: return not tc.bell_active, 45.0), "riders at a tower far away lock the town")
	expect(tower.bell_active and Garrison.count(tower) == 3 and Garrison.count(tc) == 0, "the tower let them out to the riders")
	expect(not Garrison.is_town_ringing(main._player_buildings[0]), "a tower's bell stops the work at home")
	_kill_all(riders)
	expect(await step_until(func() -> bool: return Garrison.count(tower) == 0, Garrison.ALL_CLEAR_SECONDS + 3.0) and not tower.bell_active, "no all clear at the tower")
	expect(crew.all(func(worker: UnitBase) -> bool: return worker.is_inside_tree() and worker._garrison_target == null), "somebody stayed inside")
	_kill_all(crew)
	await step(0.5)


func _test_full_and_all_clear() -> void:
	var crew: Array[UnitBase] = _crew(7)
	var archer: UnitBase = spawn_at(U.ARCHER, 0, free_tile(far + Vector2i(-3, -2)))
	expect(Garrison.enter(tower, archer), "the archer does not go in")
	# A villager put into another tower by hand is none of the bell's business.
	var other: BuildingBase = _tower(tc_tile() + Vector2i(-12, -10))
	var watchman: UnitBase = spawn_at(U.VILLAGER, 0, free_tile(tc_tile() + Vector2i(-10, -9)))
	expect(Garrison.enter(other, watchman), "the watchman does not go in")
	var riders: Array[UnitBase] = _riders()
	await step(0.5)
	Garrison.ring(tc)
	expect(crew.filter(func(worker: UnitBase) -> bool: return worker._garrison_target == tower).size() == 4 and crew.filter(func(worker: UnitBase) -> bool: return worker._garrison_target == tc).size() == 3, "four fit into the tower, three run home")
	await step_until(func() -> bool: return Garrison.count(tower) == 5, 15.0)
	Garrison.release(tc)
	expect(not tc.bell_active and not tower.bell_active and Garrison.garrisoned_units(tower) == [archer], "All clear leaves %d in the tower" % Garrison.count(tower))
	expect(Garrison.count(other) == 1, "the watchman was sent out")
	_kill_all(riders + crew + [archer, watchman])
	other.take_damage(1000000)
	await step(0.5)


func _test_tower_falls() -> void:
	var crew: Array[UnitBase] = _crew(3)
	var riders: Array[UnitBase] = _riders()
	await step(0.5)
	Garrison.ring(tc)
	expect(await step_until(func() -> bool: return Garrison.count(tower) == 3, 15.0), "the crew is not in before it falls")
	tower.take_damage(1000000)
	expect(not tower.bell_active and crew.all(func(worker: UnitBase) -> bool: return worker.is_inside_tree() and worker.hp > 0.0), "a fallen tower keeps them")
	Garrison.release(tc)
	_kill_all(riders + crew)
	await step(0.5)


## No tower: they reach the town, riders stay at their wood. The others go back
## to work, the crew stays inside until the riders leave.
func _test_kept() -> void:
	var tree: Node2D = map.get_nearest_reachable_resource_node("wood", map.tile_to_world(far))
	far = map.world_to_tile(tree.global_position)
	var crew: Array[UnitBase] = _crew(3)
	await step(0.5)
	for worker: Villager in crew:
		expect(worker.command_gather(tree), "he does not work")
	# One of the crew is not near the riders, he runs with his mates all the same.
	crew.append(spawn_at(U.VILLAGER, 0, free_tile(far + Vector2i(-7, 0))))
	var riders: Array[UnitBase] = _riders()
	var camp: BuildingBase = main._spawn_building(B.RESOURCE_CAMP, 0, free_tile(far + Vector2i(-3, -3)))
	camp.complete_instantly()
	await step(0.5)
	Garrison.ring(tc)
	expect(crew.all(func(worker: UnitBase) -> bool: return worker._garrison_target == tc), "a part of the crew does not hear the bell")
	expect(await step_until(func() -> bool: return not tc.bell_active, 60.0), "%d inside, bell %s" % [Garrison.count(tc), tc.bell_active])
	expect(crew.slice(0, 3).all(func(worker: UnitBase) -> bool: return worker.current_state == UnitBase.State.GARRISONED), "they are sent back to the riders")
	expect(own_villagers().any(func(worker: Villager) -> bool: return worker not in crew and worker.is_inside_tree()), "the town waits for the crew")
	expect(not TouchEconomy.of(main).is_waiting_for_work(crew[0]), "Back to work calls those who are kept")
	_kill_all(riders)
	expect(await step_until(func() -> bool: return Garrison.count(tc) == 0, 3.0), "the riders are gone and they stay inside")
	_kill_all(crew)
	camp.take_damage(1000000)
	await step(0.5)
	far = tc_tile() + Vector2i(20, 6)


func _test_save() -> void:
	tower = _tower(far + Vector2i(-2, 0))
	var crew: Array[UnitBase] = _crew(3)
	_riders()
	await step(0.5)
	Garrison.ring(tc)
	await step_until(func() -> bool: return Garrison.count(tower) == crew.size(), 15.0)
	# Another crew is kept in the town without a bell.
	Garrison._stand_down(tc, Garrison.garrisoned_units(tc))
	for worker: UnitBase in Garrison.garrisoned_units(tc):
		Garrison.get_director()._kept[worker] = Garrison.KEEP_SECONDS
	var kept: int = Garrison.count(tc)
	expect(kept > 0 and not tc.bell_active, "nobody is kept in the town")
	var data: Dictionary = bytes_to_var(var_to_bytes(SAVE.new().capture(main)))
	expect(SAVE.validate(data) == "", "the save is refused: %s" % SAVE.validate(data))
	main.free()
	await get_tree().process_frame
	SoloSave._pending_restore = data
	expect(await boot(), "the save does not load")
	tower = main._player_buildings[0].filter(func(entry: BuildingBase) -> bool: return entry.building_type == B.WATCH_TOWER)[0]
	expect(tower.bell_active and Garrison.count(tower) == 3, "after the save %d are inside, bell %s" % [Garrison.count(tower), tower.bell_active])
	expect(Garrison.count(tc) == kept and Garrison.get_director()._kept.size() == kept, "after the save the town keeps %d of %d" % [Garrison.get_director()._kept.size(), kept])
	for unit: Variant in main._player_units[1].duplicate():
		if not unit is Villager:
			kill(unit)
	expect(await step_until(func() -> bool: return Garrison.count(tower) == 0 and Garrison.count(tc) == 0, Garrison.ALL_CLEAR_SECONDS + 3.0), "nobody lets them out after the save")


# --- Help ---

func _tower(tile: Vector2i) -> BuildingBase:
	var building: BuildingBase = main._spawn_building(B.WATCH_TOWER, 0, free_tile(tile))
	building.complete_instantly()
	return building


func _crew(size: int) -> Array[UnitBase]:
	var crew: Array[UnitBase] = []
	for index: int in size:
		crew.append(spawn_at(U.VILLAGER, 0, free_tile(far + Vector2i(1, 1), index)))
	return crew


## Two who stand still and do not die: the case is about the shelter, not a fight.
func _riders() -> Array[UnitBase]:
	var riders: Array[UnitBase] = []
	for index: int in 2:
		var rider: UnitBase = spawn_at(U.CAVALRY, 1, free_tile(far + Vector2i(3, 2), index))
		rider.process_mode = Node.PROCESS_MODE_DISABLED
		rider.max_hp = 100000.0
		rider.hp = 100000.0
		riders.append(rider)
	return riders


func _kill_all(units: Array) -> void:
	for unit: Variant in units:
		if is_instance_valid(unit):
			kill(unit)
