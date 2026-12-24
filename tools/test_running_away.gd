extends "res://tools/deck_fixture.gd"
## Fall back, marching pace, runaways and helping friends in one fight: who runs
## is no faster than he walks while an enemy is near, nobody turns round on the
## way, and those who stand beside a struck house come out while those at the
## shrine stay.

const T := UnitData.UnitType
const PAIRS: Array[Array] = [[T.INFANTRY, "Warrior"], [T.ARCHER, "Archer"], [T.CAVALRY, "Rider"]]

var _field: Vector2


func run_cases() -> void:
	case_name = "running_away"
	_field = _open_field()
	await _chases()
	await _nobody_turns()
	await _barracks_is_defended()
	await _shrine_is_kept()


## The middle of the emptiest ground near the middle of the map.
func _open_field() -> Vector2:
	var best: Vector2 = map.sacred_site.global_position
	var most: int = -1
	for step: Vector2 in [Vector2(-900, 0), Vector2(900, 0), Vector2(0, 500), Vector2(0, -500), Vector2(-600, 400), Vector2(600, -400), Vector2(600, 400), Vector2(-600, -400)]:
		var at: Vector2 = map.sacred_site.global_position + step
		var free: int = 0
		for x: int in range(-600, 601, 60):
			for y: int in range(-60, 61, 30):
				free += int(map.is_tile_walkable(map.world_to_tile(at + Vector2(x, y))))
		if free > most:
			most = free
			best = at
	return best


## One runs 1000 px, one hunts him from 50 px behind.
func _chases() -> void:
	for runner: Array in PAIRS:
		for hunter: Array in PAIRS:
			var man: UnitBase = place(runner[0], 0, _field + Vector2(-500, 0))
			var foe: UnitBase = place(hunter[0], 1, _field + Vector2(-550, 0))
			await step(0.2)
			man.command_move(_field + Vector2(500, 0))
			UnitBattleSense.run(man)
			foe.command_attack(man)
			var fastest: float = 0.0
			var hunts: float = 0.0
			var since: float = GameManager.game_time
			while GameManager.game_time - since < 8.0 and is_instance_valid(man) and man.current_state != UnitBase.State.DEAD:
				await get_tree().process_frame
				if not is_instance_valid(man) or not is_instance_valid(foe) or man.global_position.distance_to(foe.global_position) > 200.0:
					break
				if GameManager.game_time - since > 0.5:
					fastest = maxf(fastest, man.get_movement_speed())
				hunts = maxf(hunts, foe.get_movement_speed())
			var alive: bool = is_instance_valid(man) and man.current_state != UnitBase.State.DEAD
			var lost: float = 100.0 * (1.0 - man.hp / man.max_hp) if alive else 100.0
			print("[chase] %s after %s: runs %.0f, hunted at %.0f, lost %.0f %% in %.1f s" % [hunter[1], runner[1], fastest, hunts, lost, GameManager.game_time - since])
			if alive:
				expect(fastest <= man.speed + 0.5, "%s before %s runs at %.0f, he walks at %.0f" % [runner[1], hunter[1], fastest, man.speed])
			remove([man, foe])


func _nobody_turns() -> void:
	var men: Array[UnitBase] = []
	var foes: Array[UnitBase] = []
	for index: int in 8:
		men.append(place(T.INFANTRY, 0, _field + Vector2(-30, -70 + index * 20)))
		foes.append(place(T.INFANTRY, 1, _field + Vector2(30, -70 + index * 20)))
	for foe: UnitBase in foes:
		foe.command_attack_move(_field)
	await look_at_place(_field)
	await step(3.0)
	expect(men.any(func(man: UnitBase) -> bool: return man.current_state == UnitBase.State.ATTACKING), "they do not even fight")
	_army()._fall_back(men)
	var since: float = GameManager.game_time
	var turned: Array[String] = []
	while GameManager.game_time - since < 2.0:
		await get_tree().process_frame
		for man: Variant in men:
			if is_instance_valid(man) and man.current_state == UnitBase.State.ATTACKING:
				turned.append("%.1f s" % (GameManager.game_time - since))
	expect(turned.is_empty(), "within two seconds of Fall back somebody turns: %s" % [turned.slice(0, 4)])
	remove(men + foes)


## Five stand beside the Barracks while three Riders strike it.
func _barracks_is_defended() -> void:
	var tile: Vector2i = map.world_to_tile(tc.global_position) + Vector2i(9, 0)
	var barracks: BuildingBase = main._spawn_building(BuildingData.BuildingType.BARRACKS, 0, tile)
	barracks.state = BuildingBase.State.ACTIVE
	barracks.hp = barracks.max_hp
	var men: Array[UnitBase] = []
	var riders: Array[UnitBase] = []
	for index: int in 5:
		men.append(place(T.INFANTRY, 0, barracks.global_position + Vector2(-140, -60 + index * 25)))
	await step(1.0)
	for index: int in 3:
		riders.append(place(T.CAVALRY, 1, barracks.global_position + Vector2(130, -30 + index * 30)))
		riders[index].command_attack_building(barracks)
	await step(4.0)
	var fighting: int = men.filter(func(man: Variant) -> bool: return is_instance_valid(man) and man.current_state == UnitBase.State.ATTACKING).size()
	expect(fighting == 5, "%d of 5 beside the Barracks fight for it: %s" % [fighting, men.map(func(man: UnitBase) -> Array: return [man.current_state, man.global_position - barracks.global_position])])
	remove(men + riders)
	main._player_buildings[0].erase(barracks)
	barracks.queue_free()
	await frames(2)


## Four hold a shrine. A Farm burns out of their reach.
func _shrine_is_kept() -> void:
	var men: Array[UnitBase] = []
	for index: int in 4:
		men.append(place(T.INFANTRY, 0, _field + Vector2(-30 + index * 20, 0)))
	await step(1.0)
	var farm: BuildingBase = main._spawn_building(BuildingData.BuildingType.FARM, 0, map.world_to_tile(_field + Vector2(420, 60)))
	expect(farm != null, "no room for the Farm")
	farm.state = BuildingBase.State.ACTIVE
	farm.hp = farm.max_hp
	var riders: Array[UnitBase] = []
	for index: int in 2:
		riders.append(place(T.CAVALRY, 1, farm.global_position + Vector2(90, -20 + index * 40)))
		riders[index].command_attack_building(farm)
	await step(5.0)
	for man: UnitBase in men:
		expect(man.global_position.distance_to(_field) < 80.0, "one runs off to the Farm: %s" % (man.global_position - _field))
	remove(men + riders)


func _army() -> ArmyOrders:
	return main.deck_orders.handlers[&"army"]
