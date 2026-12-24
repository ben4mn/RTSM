extends "res://tools/rival_fixture.gd"
## The rival leaves a lost fight early and together, does not go out against
## more than it can beat, trains against what it has seen, and lets a badly hurt
## man on foot go.

const INF_ := UnitData.UnitType.INFANTRY
const ARC := UnitData.UnitType.ARCHER
const CAV := UnitData.UnitType.CAVALRY


func run_cases() -> void:
	case_name = "rival_judgement"
	take_over(AIController.Difficulty.MEDIUM, 300.0)
	await _check_leaves_together()
	await _check_stays_when_even()
	await _check_let_go()
	await _check_answer()


func _middle() -> Vector2i:
	return map.world_to_tile(map.sacred_site.global_position)


func _place(kind: int, owner: int, count: int, offset: Vector2i) -> Array[UnitBase]:
	var result: Array[UnitBase] = []
	for index: int in count:
		result.append(spawn_at(kind, owner, free_tile(_middle() + offset, index)))
	return result


func _check_leaves_together() -> void:
	await clear_soldiers()
	var own: Array[UnitBase] = _place(INF_, 1, 5, Vector2i(1, -1))
	_place(INF_, 0, 14, Vector2i(-2, 2))
	await step(0.4)
	for unit: UnitBase in own:
		unit.command_attack_move(map.tile_to_world(_middle()))
	ai._begin_attack_wave(own, map.tile_to_world(_middle()), null)
	ai._war.tick()
	expect(own.all(func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.MOVING and not unit.attack_move and unit.move_target.distance_to(home.global_position) < 400.0), "five against many: not everybody leaves for home at once")
	expect(ai._attack_wave_units.is_empty() and ai._momentum.is_recovering(), "it would send them out again at once")
	ai._momentum.tick()
	expect(ai._momentum.would_lose(own), "it goes out against more than it can beat")


func _check_stays_when_even() -> void:
	await clear_soldiers()
	ai._momentum.restore({})
	var own: Array[UnitBase] = _place(INF_, 1, 6, Vector2i(1, -1))
	_place(INF_, 0, 6, Vector2i(-2, 2))
	await step(0.4)
	for unit: UnitBase in own:
		unit.command_attack_move(map.tile_to_world(_middle()))
	ai._begin_attack_wave(own, map.tile_to_world(_middle()), null)
	ai._war.tick()
	expect(own.all(func(unit: UnitBase) -> bool: return unit.attack_move or unit.current_state == UnitBase.State.ATTACKING) and not ai._momentum.is_recovering(), "six against six is worth a fight")


func _check_let_go() -> void:
	await clear_soldiers()
	var walker: UnitBase = _place(INF_, 1, 1, Vector2i(1, -1))[0]
	var rider: UnitBase = _place(CAV, 1, 2, Vector2i(1, -1))[0]
	var hurt: UnitBase = _place(INF_, 0, 1, Vector2i(-2, 2))[0]
	await step(0.4)
	hurt.hp = hurt.max_hp * 0.3
	hurt.command_move(tc.global_position)
	hurt._told_to_run = true
	walker.command_attack(hurt)
	rider.command_attack(hurt)
	ai._judgement.tick()
	expect(walker.attack_target != hurt, "a man on foot runs after the wounded")
	expect(rider.attack_target == hurt, "a Rider may")


func _check_answer() -> void:
	GameManager.players[1].age = 2
	for level: int in [AIController.Difficulty.MEDIUM, AIController.Difficulty.HARD, AIController.Difficulty.EASY]:
		await clear_soldiers()
		ai.difficulty = level as AIController.Difficulty
		ai._answer = preload("res://scripts/ai/answer.gd").new(ai)
		var told: Array = []
		var listen := func(kind: int, against: int) -> void: told.append([kind, against])
		ai.ai_answers.connect(listen)
		_place(ARC, 0, 7, Vector2i(-1, 2))
		_place(INF_, 1, 2, Vector2i(1, -1))
		await step(0.4)
		ai._answer.tick()
		ai._game_time += 25.0
		ai._answer.tick()
		ai._answer.tick()
		if level == AIController.Difficulty.MEDIUM:
			expect(told.is_empty(), "he speaks of Riders without a Stable")
			main._spawn_building(BuildingData.BuildingType.STABLE, 1, free_tile(map.world_to_tile(home.global_position) + Vector2i(-7, 2))).complete_instantly()
			ai._update_building_counts()
			ai._answer.tick()
		ai.ai_answers.disconnect(listen)
		if level == AIController.Difficulty.EASY:
			expect(told.is_empty() and ai._answer.arrange([INF_, ARC, CAV]) == [INF_, ARC, CAV], "Easy answers too")
			continue
		expect(told == [[CAV, ARC]], "level %d: many Archers and no word of Riders, once: %s" % [level, told])
		var riders: int = 0
		for order: int in 40:
			var kind: int = ai._answer.arrange([INF_, ARC, CAV])[0]
			ai._answer.note_order(kind)
			riders += int(kind == CAV)
		var share: float = float(ai._answer.SHARE[level])
		expect(absf(riders / 40.0 - share) < 0.06, "level %d: %d of 40 new soldiers are Riders" % [level, riders])
	ai.difficulty = AIController.Difficulty.MEDIUM
