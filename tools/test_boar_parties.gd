extends "res://tools/deck_fixture.gd"
## Who may be sent at a boar, and what it costs him.

const T := UnitData.UnitType

var _wild: WildlifeDirector


func run_cases() -> void:
	case_name = "boar_parties"
	remove(main._player_units[0].filter(func(unit: UnitBase) -> bool: return main._is_live_owned_fighter(unit)))
	_wild = WildlifeDirector.of(map)
	for party: Array in [[T.INFANTRY, 1], [T.INFANTRY, 2], [T.INFANTRY, 3], [T.INFANTRY, 8], [T.CAVALRY, 1], [T.CAVALRY, 3], [T.ARCHER, 1], [T.ARCHER, 3], [T.ARCHER, 8]]:
		await _party(party[0], party[1])
	await _enemies_near()


func _new_boar() -> WildlifeNode:
	for node: WildlifeNode in _wild.get_nodes():
		if node.kind == WildlifeData.BOAR:
			_wild._remove(node)
			node.free()
	for worker: Villager in own_villagers():
		worker.command_stop()
		worker.parked = true
		worker.global_position = tc.global_position + Vector2(-60, 160)
	var boar: WildlifeNode = _wild.spawn(900, WildlifeData.BOAR, map.tile_to_world(free_tile(tc_tile() + Vector2i(12, -3))))
	_wild.think()
	return boar


func _party(type: int, count: int) -> void:
	var boar: WildlifeNode = _new_boar()
	var men: Array = []
	for index: int in count:
		men.append(spawn(type, 0, Vector2i(6, 4), index))
	await step(0.5)
	var from: float = GameManager.game_time
	expect(_wild.hunt.send(men, boar) == count, "not all go")
	var fell: bool = await step_until(func() -> bool: return not boar.is_fighting() or men.all(func(man: Variant) -> bool: return not is_instance_valid(man) or man.current_state == UnitBase.State.DEAD), 60.0)
	var alive: Array = men.filter(func(man: Variant) -> bool: return is_instance_valid(man) and man.current_state != UnitBase.State.DEAD)
	var name_of: String = "%d x %s" % [count, UnitData.get_unit_name(type, 0)]
	print("[METRIC] %s: felled %s in %.1f s, %d of %d alive, least %.0f%%" % [name_of, not boar.is_fighting(), GameManager.game_time - from, alive.size(), count, 100.0 * alive.reduce(func(so_far: float, man: UnitBase) -> float: return minf(so_far, man.hp / man.max_hp), 1.0)])
	expect(fell and not boar.is_fighting(), "%s do not fell it" % name_of)
	expect(alive.size() == count, "%s: %d fell" % [name_of, count - alive.size()])
	expect(await step_until(func() -> bool: return alive.all(func(man: UnitBase) -> bool: return man.current_state == UnitBase.State.IDLE), 20.0), "%s do not come to rest" % name_of)
	remove(alive)


## Enemies come: they turn on them, on the way there, beside the boar and on the way back.
func _enemies_near() -> void:
	for when: String in ["there", "beside", "back"]:
		var boar: WildlifeNode = _new_boar()
		var men: Array = []
		for index: int in 3:
			men.append(spawn(T.INFANTRY, 0, Vector2i(6, 4), index))
		await step(0.5)
		_wild.hunt.send(men, boar)
		if when == "beside":
			await step_until(func() -> bool: return boar.hp < boar.max_hp, 20.0)
		elif when == "back":
			await step_until(func() -> bool: return not boar.is_fighting(), 30.0)
		var foes: Array = []
		for index: int in 2:
			foes.append(spawn_at(T.INFANTRY, 1, free_tile(map.world_to_tile(men[0].global_position) + Vector2i(1, 0), index)))
		expect(await step_until(func() -> bool: return men.any(func(man: Variant) -> bool: return is_instance_valid(man) and man.current_state == UnitBase.State.ATTACKING), 3.0), "%s: enemies stand beside them and they do not fight" % when)
		remove(men + foes)
