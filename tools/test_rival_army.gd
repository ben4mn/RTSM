extends "res://tools/rival_fixture.gd"
## One army with a horn: it gathers out of sight, warns the player about ten
## seconds ahead, lands together, and breaks off together when it is losing.

const INF_ := UnitData.UnitType.INFANTRY
const ARCHER := UnitData.UnitType.ARCHER
const CAVALRY := UnitData.UnitType.CAVALRY
const SIEGE := UnitData.UnitType.SIEGE


func run_cases() -> void:
	case_name = "rival_army"
	take_over(AIController.Difficulty.MEDIUM, 400.0)
	await _check_attack()
	await _check_small_party()
	await _check_at_the_gates()
	await _check_front()
	await _check_losing()
	_check_first_pair()
	await _check_shrine_squad()
	await _check_momentum()
	_check_easy()


func _check_attack() -> void:
	var army: Array[UnitBase] = rival_units([INF_, INF_, INF_, INF_, ARCHER, ARCHER, ARCHER, CAVALRY, CAVALRY, CAVALRY, SIEGE])
	# Two of them start on the far side of the base, as fresh recruits do.
	army.append_array(rival_units([INF_, INF_], Vector2i(7, -6)))
	var target: Vector2 = map.tile_to_world(tc_tile() + Vector2i(4, -8))
	expect(ai._muster.begin(army, target, null), "a Medium attack gathers first")
	expect(ai._muster.is_gathering() and launches.is_empty(), "nobody has set off for the target yet")
	expect(not map.is_tile_visible_to_player(map.world_to_tile(ai._muster.stage), 0), "the gathering place is out of the player's sight")
	var seen_while_gathering: Array[int] = [0]
	var arrivals: Dictionary = {}
	var seen_at: Array[float] = [-1.0]
	var watch := func() -> void:
		for unit: UnitBase in army:
			if map.is_entity_visible_to_player(unit, 0):
				if ai._muster.is_gathering():
					seen_while_gathering[0] += 1
				elif seen_at[0] < 0.0:
					seen_at[0] = GameManager.game_time
			if unit.global_position.distance_to(target) < 200.0 and not arrivals.has(unit):
				arrivals[unit] = GameManager.game_time
	await drive(ai._check_attack_or_defend, func() -> bool: return arrivals.size() >= army.size() - 1, 200.0, watch)
	expect(seen_while_gathering[0] == 0, "the player sees nothing before the army sets off")
	expect(launches.size() == 1 and horns.size() == 1, "one launch and one horn (%d, %d)" % [launches.size(), horns.size()])
	if launches.is_empty() or horns.is_empty() or arrivals.is_empty():
		return
	var first: float = arrivals.values().min()
	expect(seen_at[0] - horns[0] >= 4.0 and seen_at[0] - horns[0] <= 14.5, "the horn sounds some seconds before anyone is seen (%.1f)" % (seen_at[0] - horns[0]))
	expect(first - horns[0] >= 8.0, "and well before the first blow at the town (%.1f)" % (first - horns[0]))
	var together: int = arrivals.values().filter(func(at: float) -> bool: return at - first <= 6.0).size()
	expect(together >= ceili(launches[0].units.size() * 0.8), "the army lands together (%d of %d within 6 s)" % [together, launches[0].units.size()])
	var line: Node = deck.panel(&"minimap").get_node_or_null("WarHorn")
	expect(line != null and line.compass_name(Vector2(1, -1)) == "north-east" and line.compass_name(Vector2(-1, 0)) == "west", "directions read as on the minimap")
	var half: Vector2 = deck.panel(&"minimap").size * 0.5
	var mark: Vector2 = (line.edge_point() - half) / half
	expect(mark.x > 0.0 and is_equal_approx(absf(mark.x) + absf(mark.y), 1.0), "the mark is on the edge of the diamond on their side (%s)" % mark)
	await clear_soldiers()


func _check_small_party() -> void:
	var riders: Array[UnitBase] = rival_units([CAVALRY, CAVALRY, CAVALRY])
	expect(ai._muster.begin(riders, map.tile_to_world(tc_tile() + Vector2i(4, -8)), null), "a small party still rides together")
	await drive(ai._check_attack_or_defend, func() -> bool: return not launches.is_empty() and ai._muster.phase == ai._muster.Phase.NONE, 120.0)
	expect(launches.size() == 1 and horns.is_empty(), "three riders come without a horn")
	await clear_soldiers()


## An army that already stands in the enemy town takes its next target at once.
func _check_at_the_gates() -> void:
	var army: Array[UnitBase] = rival_units([INF_, INF_, INF_, INF_, INF_, INF_])
	var late: UnitBase = army[5]
	for index: int in 5:
		army[index].global_position = map.tile_to_world(free_tile(tc_tile() + Vector2i(9, -9), index))
	expect(ai._muster.begin(army, map.tile_to_world(tc_tile() + Vector2i(3, -3)), null) and not ai._muster.is_gathering(), "it does not walk back to gather")
	expect(launches.size() == 1 and horns.is_empty() and army[0].attack_move, "it goes on at once, without a second horn")
	expect(late not in ai._attack_wave_units, "a soldier still at home waits for the next army")
	await clear_soldiers()


## The few who still fight in the enemy town stay there while the next army
## gathers at home, join it when it comes, and leave alone when they are losing.
func _check_front() -> void:
	var army: Array[UnitBase] = rival_units([INF_, INF_, INF_, INF_, INF_, INF_, INF_, INF_])
	var target: Vector2 = map.tile_to_world(tc_tile() + Vector2i(5, -7))
	var ahead: Array[UnitBase] = [army[0], army[1]]
	for index: int in 2:
		ahead[index].global_position = map.tile_to_world(free_tile(tc_tile() + Vector2i(7, -9), index))
		ahead[index].max_hp = 100000.0
		ahead[index].hp = 100000.0
	var home_side: bool = ai._muster.begin(army, target, null) and ai._muster.is_gathering()
	expect(home_side and ai._attack_wave_units.size() == 6 and ahead.all(func(unit: UnitBase) -> bool: return unit not in ai._attack_wave_units), "only the soldiers at home gather")
	expect(ai._muster.capture().front.size() == 2, "a save remembers who is still in the town")
	var farthest: Array[float] = [0.0]
	await drive(ai._check_attack_or_defend, func() -> bool: return ahead[0] in ai._attack_wave_units, 200.0, func() -> void:
		for unit: UnitBase in ahead:
			farthest[0] = maxf(farthest[0], unit.global_position.distance_to(target)))
	expect(farthest[0] < 600.0, "the two in the town never walk back to gather (%.0f)" % farthest[0])
	expect(ahead.all(func(unit: UnitBase) -> bool: return unit in ai._attack_wave_units), "and they join the army when it arrives")
	await clear_soldiers()
	army = rival_units([INF_, INF_, INF_, INF_, INF_, INF_])
	army[0].global_position = map.tile_to_world(free_tile(tc_tile() + Vector2i(7, -9)))
	ai._muster.begin(army, target, null)
	for index: int in 5:
		spawn_at(CAVALRY, 0, free_tile(tc_tile() + Vector2i(8, -10), index)).process_mode = Node.PROCESS_MODE_DISABLED
	await step(0.3)
	ai._muster.tick()
	expect(army[0].current_state == UnitBase.State.MOVING and army[0].move_target.distance_to(home.global_position) < 420.0 and ai._muster.is_gathering(), "a lone soldier against five riders goes home, and the others still gather")
	await clear_soldiers()


func _check_losing() -> void:
	var army: Array[UnitBase] = rival_units([INF_, INF_, INF_, INF_, INF_, INF_])
	var field: Vector2i = Vector2i(40, 46)
	for index: int in army.size():
		army[index].global_position = map.tile_to_world(free_tile(field, index))
	ai._begin_attack_wave(army, map.tile_to_world(tc_tile()), null)
	ai._muster.departed_size = army.size()
	for index: int in 12:
		spawn_at(CAVALRY, 0, free_tile(field + Vector2i(-2, 2), index)).process_mode = Node.PROCESS_MODE_DISABLED
	await step(0.5)
	expect(ai._muster.is_losing(), "six Warriors facing twelve Horsemen are losing")
	ai._check_attack_or_defend()
	var alive: Array = army.filter(func(unit: Variant) -> bool: return is_instance_valid(unit) and unit.current_state != UnitBase.State.DEAD)
	expect(not ai._attack_in_progress and alive.size() >= 5, "the attack is called off while most still live")
	for unit: UnitBase in alive:
		expect(unit.current_state == UnitBase.State.MOVING and not unit.attack_move and unit.move_target.distance_to(home.global_position) < 420.0, "everyone walks home at the same moment")
	await clear_soldiers()


## With a Barracks up, the first two Warriors come before the next villager.
func _check_first_pair() -> void:
	ai.difficulty = AIController.Difficulty.HARD
	ai._game_time = 60.0
	var barracks: BuildingBase = main._spawn_building(BuildingData.BuildingType.BARRACKS, 1, free_tile(map.world_to_tile(home.global_position) + Vector2i(-7, 2)))
	barracks.complete_instantly()
	GameManager.increase_population_cap(1, 20)
	ai._update_building_counts()
	home.get_production_queue().queue.clear()
	ResourceManager.initialize_player(1, {"food": 60, "wood": 30, "gold": 0})
	ai._saving_for_age_up = true
	ai._on_decision_tick()
	ai._decision_timer.stop()
	expect(barracks.get_production_queue().get_queue_size() == 1 and home.get_production_queue().queue.is_empty(), "the food for one recruit buys a Warrior for the shrine")
	barracks.get_production_queue().queue.clear()
	ResourceManager.initialize_player(1, {"food": 1000, "wood": 1000, "gold": 1000})
	ai.difficulty = AIController.Difficulty.MEDIUM


func _check_shrine_squad() -> void:
	ai._game_time = 60.0
	ai._has_launched_field_attack = false
	for site: Node2D in map.shrines:
		site.fill = 1.0
	var soldiers: Array[UnitBase] = rival_units([INF_, INF_])
	var shrine: Node2D = ai._shrine._pick_shrine()
	await drive(ai._check_attack_or_defend, func() -> bool: return shrine.payments > 0, 90.0)
	expect(shrine.payments == 1 and shrine.owning_player == 1, "the first two soldiers take the wood of a full shrine")
	var next: Node2D = ai._shrine._pick_shrine()
	expect(next != shrine, "and go on to the other one")
	next.owning_player = 1
	next.state = 2
	next.fill = 0.0
	shrine.fill = 0.6
	expect(ai._shrine._pick_shrine() == shrine, "with both held they stand where the next wood comes")
	next.owning_player = 0
	expect(ai._shrine._pick_shrine() == next, "a shrine of the enemy draws them")
	ai._plan.id = ai._plan.Id.MASON
	expect(ai._shrine._wanted_shrines().size() == 1, "the Mason keeps to one until its army marches")
	ai._plan.id = ai._plan.Id.NONE
	for unit: UnitBase in soldiers:
		kill(unit)
	var lone: Array[UnitBase] = rival_units([INF_])
	ai._game_time = 300.0
	ai._check_attack_or_defend()
	expect(ai._shrine.units.is_empty() and lone[0] not in ai._shrine.units, "a lost squad is not replaced by one soldier")
	ai._shrine._seen = [[4, 300.0], [4, 300.0]]
	expect(ai._shrine._squad_for(shrine) == 5, "the next squad is bigger than what it saw")
	expect(ai._shrine._pick_shrine() == null, "and nobody goes while it cannot be")
	ai._game_time = 300.0 + ai._shrine.MEMORY_SECONDS + 1.0
	expect(ai._shrine._pick_shrine() != null, "until that is long ago")
	await clear_soldiers()


## Who saw a much bigger army gathers at home. Who is much stronger goes for the
## Town Center and lets the rest follow.
func _check_momentum() -> void:
	await clear_soldiers()
	var momentum: RefCounted = ai._momentum
	momentum.restore({})
	var home: Vector2 = ai._muster.home_point()
	var foes: Array[UnitBase] = []
	for index: int in 8:
		foes.append(spawn_at(INF_, 0, free_tile(map.world_to_tile(home) + Vector2i(-6, 6), index)))
	var own: Array[UnitBase] = rival_units([INF_, INF_])
	await step(0.3)
	ai._game_time = 400.0
	momentum.tick()
	expect(momentum.is_recovering() and not momentum.is_finishing(), "two against eight: it recovers")
	var saved: Dictionary = momentum.capture()
	momentum.restore({})
	expect(not momentum.is_recovering(), "a save without it starts fresh")
	momentum.restore(saved)
	expect(momentum.is_recovering(), "a save remembers the rest")
	own.append_array(rival_units([INF_, INF_, INF_, INF_, INF_, INF_]))
	await step(0.3)
	# The two sides stand near enough to trade the first blows.
	for unit: UnitBase in own:
		unit.hp = unit.max_hp
	momentum.tick()
	expect(not momentum.is_recovering(), "with an army again the rest is over")
	for foe: UnitBase in foes.slice(2):
		kill(foe)
	own.append_array(rival_units([INF_, INF_, INF_, INF_, INF_, INF_, INF_, INF_, INF_]))
	await step(0.3)
	ai._game_time += momentum.MEMORY_SECONDS + 1.0
	momentum.tick()
	expect(momentum.is_finishing(), "sixteen against two: it goes for the end")
	expect((ai._find_enemy_target_selection().position as Vector2).distance_to(tc.global_position) < 200.0, "and marches on the Town Center")
	ai._begin_attack_wave(own.slice(0, 8), tc.global_position)
	momentum.send_followers(own)
	expect(ai._attack_wave_units.size() == own.size(), "whoever is at home follows")
	momentum.restore({})
	await clear_soldiers()
	own = rival_units([INF_, INF_, INF_, INF_, INF_, INF_, INF_, INF_, INF_, INF_, INF_, INF_, INF_, INF_])
	await step(0.3)
	momentum.tick()
	expect(not momentum.is_finishing(), "from home it does not know that nobody is left")
	spawn_at(INF_, 1, free_tile(tc_tile() + Vector2i(3, 0)))
	await step(0.3)
	momentum.tick()
	expect(momentum.is_finishing(), "a town without soldiers is taken")
	ai._clear_attack_wave()
	momentum.restore({})
	await clear_soldiers()


func _check_easy() -> void:
	ai.difficulty = AIController.Difficulty.EASY
	var army: Array[UnitBase] = rival_units([INF_, INF_, INF_, INF_, INF_])
	expect(not ai._muster.begin(army, map.tile_to_world(tc_tile()), null) and not ai._attack_in_progress, "Easy attacks as it always did")
	expect(not ai._raid_answer.enabled(), "Easy keeps its own raid behaviour")
