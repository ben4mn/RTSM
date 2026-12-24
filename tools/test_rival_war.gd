extends "res://tools/rival_fixture.gd"
## One army with a head (Medium and Hard): new men wait for each other, nobody
## follows a bait, raiders among the villagers are answered, a lost battle is
## not the end, and the Sacred Site is an appointment.

const INF_ := UnitData.UnitType.INFANTRY
const ARC := UnitData.UnitType.ARCHER
const CAV := UnitData.UnitType.CAVALRY

var war: RefCounted


func _init() -> void:
	speed = 8.0


func run_cases() -> void:
	case_name = "rival_war"
	take_over(AIController.Difficulty.MEDIUM, 200.0)
	war = ai._war
	ai._last_stand.main = null  # The last charge has its own test.
	await _check_waits_for_each_other()
	await _check_bait()
	await _check_villagers_are_no_bait()
	await _check_comes_back()
	await _check_appointment()
	await _check_last_call()
	await _check_held_site()
	await _check_dead_man_waits_for_nobody()
	_check_save()


func reset(at: float) -> void:
	await clear_soldiers()
	ai._clear_attack_wave()
	ai._game_time = at
	war.restore({})
	war.known.clear()
	ai._raid_answer = ai.RAID_ANSWER.new(ai)
	ai._momentum.restore({})
	ai._shrine.units.clear()
	ai._last_defense_threat_time = -INF


func live(units: Array) -> Array:
	return units.filter(func(unit: Variant) -> bool: return is_instance_valid(unit) and unit.current_state != UnitBase.State.DEAD)


func town() -> Vector2i:
	return map.world_to_tile(home.global_position)


## An army stands before his Barracks: whoever comes out waits at the Town Center.
func _check_waits_for_each_other() -> void:
	await reset(200.0)
	var out: Vector2i = town() + Vector2i(-11, 11)
	for index: int in 12:
		spawn_at(INF_, 0, free_tile(out, index)).process_mode = Node.PROCESS_MODE_DISABLED
	var men: Array[UnitBase] = []
	for index: int in 4:
		men.append(spawn_at(INF_, 1, free_tile(town() + Vector2i(-6, 6), index)))
		await step(0.3)
		ai._check_attack_or_defend()
	await drive(ai._check_attack_or_defend, func() -> bool: return false, 12.0)
	expect(live(men).size() == 4 and men.all(func(unit: UnitBase) -> bool: return war._is_in_shelter(unit)), "four against twelve: they do not wait at the Town Center")


## Ten Riders come, turn and lead him away, three times.
## Before his first attack is due, so that he has no business out there.
func _check_bait() -> void:
	await reset(80.0)
	var mine: Array[UnitBase] = []
	for index: int in 10:
		mine.append(spawn_at(CAV, 0, free_tile(town() + Vector2i(-24, 24), index)))
	var his: Array[UnitBase] = rival_units([INF_, INF_, INF_, INF_, INF_, INF_, INF_, INF_, INF_, INF_, ARC, ARC, ARC, ARC])
	await step(0.4)
	var near: Vector2 = map.tile_to_world(town() + Vector2i(-8, 8))
	var far: Vector2 = map.tile_to_world(town() + Vector2i(-30, 30))
	var farthest: Array[float] = [0.0]
	var watch := func() -> void:
		for unit: UnitBase in live(his):
			farthest[0] = maxf(farthest[0], UnitBattleSense.tiles_on_ground(unit.global_position - near))
	for time: int in 3:
		for unit: UnitBase in live(mine):
			unit.command_move(near)
		await drive(ai._check_attack_or_defend, func() -> bool: return live(mine).any(func(unit: UnitBase) -> bool: return unit.global_position.distance_to(near) < 150.0), 20.0, watch)
		for unit: UnitBase in live(mine):
			unit.command_move(far)
		await drive(ai._check_attack_or_defend, func() -> bool: return false, 10.0, watch)
	var lost: int = 14 - live(his).size()
	var killed: int = 10 - live(mine).size()
	expect(lost <= killed, "baited three times he lost %d and killed %d" % [lost, killed])
	expect(farthest[0] <= war.LEASH_TILES + 6.0, "somebody followed %.0f tiles" % farthest[0])


## Lured twice he stays at home, but not while they strike his villagers.
func _check_villagers_are_no_bait() -> void:
	await reset(200.0)
	war.stay_until = 400.0
	var field: Vector2i = town() + Vector2i(-12, 12)
	var foe: UnitBase = spawn_at(CAV, 0, free_tile(field))
	foe.process_mode = Node.PROCESS_MODE_DISABLED
	var men: Array[UnitBase] = rival_units([INF_, INF_, INF_, INF_, INF_])
	await step(0.3)
	expect(war._who_answers(men, [foe], foe.global_position).is_empty(), "lured twice and he comes again")
	spawn_at(UnitData.UnitType.VILLAGER, 1, free_tile(field, 1))
	await step(0.3)
	expect(not war._who_answers(men, [foe], foe.global_position).is_empty(), "a Rider among his villagers and nobody comes")
	# An army on its way turns round for them.
	ai._begin_attack_wave(men, tc.global_position, null)
	war.task = war.Task.STRIKE
	expect(war._turn_for(men, war._heart(men), [foe]) and men.all(func(unit: UnitBase) -> bool: return unit.attack_move and unit.move_target.distance_to(foe.global_position) < 200.0), "the army marches on past them")


func _check_comes_back() -> void:
	await reset(230.0)
	var men: Array[UnitBase] = rival_units([INF_, INF_, INF_, INF_, INF_, INF_])
	var place: Vector2i = tc_tile() + Vector2i(8, -10)
	for index: int in 4:  # The other two are still on their way from home.
		men[index].global_position = map.tile_to_world(free_tile(place, index))
	var foes: Array[UnitBase] = []
	for index: int in 14:
		foes.append(spawn_at(INF_, 0, free_tile(place + Vector2i(-4, 4), index)))
		foes[index].process_mode = Node.PROCESS_MODE_DISABLED
		foes[index].max_hp = 400.0
		foes[index].hp = 400.0
	await step(1.5)
	ai._begin_attack_wave(men.slice(0, 4), map.tile_to_world(place), null)
	war.task = war.Task.STRIKE
	war.followers = men.slice(4)
	war.tick()
	expect(war.fights_lost == 1 and live(men).size() == 6 and men.all(func(unit: UnitBase) -> bool: return not unit.attack_move and unit.move_target.distance_to(home.global_position) < 500.0), "four and two against fourteen do not leave together")
	expect(ai._attack_wave_units.is_empty() and war._at_home().size() == 6, "%d of them still count as the army that is out" % ai._attack_wave_units.size())
	for foe: UnitBase in foes:
		kill(foe)
	var lost_at: Vector2 = war.lost_place
	rival_units([ARC, ARC, ARC, ARC, ARC, ARC, ARC, ARC, ARC, ARC])
	ai._game_time = 330.0
	ai._momentum.restore({})
	GameManager.game_time = maxf(GameManager.game_time, 360.0)
	var came: bool = await drive(ai._check_attack_or_defend, func() -> bool: return war.task != war.Task.HOME, 90.0)
	expect(came and ai._attack_wave_units.size() >= 6 and war.goal.distance_to(lost_at) > war.LOST_PLACE_RADIUS, "a new army does not come, or to the place where he lost")


## Shortly before the clock opens he goes there, unless much weaker.
func _check_appointment() -> void:
	await reset(255.0)
	GameManager.game_time = 255.0
	rival_units([INF_, INF_, INF_, INF_, INF_, INF_, INF_, INF_])
	await step(0.3)
	war.known = {tc.get_instance_id(): [1.0, Vector2.ZERO, 255.0]}
	expect(war._is_site_due() and war._is_site_near(), "five minutes are near and he does not know it")
	ai._check_attack_or_defend()
	expect(war.task == war.Task.SITE and war.goal.is_equal_approx(map.sacred_site.global_position), "he does not go to the Sacred Site")
	var arrived: bool = await drive(ai._check_attack_or_defend, func() -> bool: return ai._attack_wave_units.filter(func(unit: UnitBase) -> bool: return unit.global_position.distance_to(map.sacred_site.global_position) < 260.0).size() >= 6, 70.0)
	expect(arrived and GameManager.game_time <= 312.0, "six of them are not there when it opens (%.0f)" % GameManager.game_time)


## The player's clock runs out: everybody comes, and the horn says where to.
func _check_last_call() -> void:
	await reset(500.0)
	GameManager.game_time = 500.0
	var site: Node2D = map.sacred_site
	site.owning_player = 0
	site.state = 2
	site.victory_timer = site.victory_hold_time - 130.0
	rival_units([INF_, INF_, INF_])
	for index: int in 14:
		spawn_at(INF_, 0, free_tile(map.world_to_tile(site.global_position), index)).process_mode = Node.PROCESS_MODE_DISABLED
	await step(0.3)
	horns.clear()
	ai._check_attack_or_defend()
	expect(war.task == war.Task.HOME, "three men go at once against fourteen")
	site.victory_timer = site.victory_hold_time - 95.0
	ai._check_attack_or_defend()
	expect(war.task == war.Task.HOME, "three men do not wait for more while there is time")
	site.victory_timer = site.victory_hold_time - 48.0
	ai._check_attack_or_defend()
	expect(war.all_in and war.task == war.Task.SITE and ai._attack_wave_units.size() == 3, "with 48 s left he stays at home")
	await drive(ai._check_attack_or_defend, func() -> bool: return not horns.is_empty(), 30.0)
	await wait(0.3)
	expect(horns.size() == 1 and notices().any(func(line: String) -> bool: return "on the Sacred Site" in line), "%d horns, or they do not say where to: %s" % [horns.size(), notices()])
	expect(site.victory_timer < site.victory_hold_time - 15.0, "he waits until it is too late")
	site.owning_player = 1
	site.state = 1
	site.victory_timer = 0.0
	ai._check_attack_or_defend()
	expect(war.all_in, "he breaks off before the Site is his")
	site.state = 2
	ai._check_attack_or_defend()
	expect(not war.all_in, "the Site is his and he still thinks of nothing else")
	site.owning_player = -1


## While the player's clock runs an army goes nowhere else.
func _check_held_site() -> void:
	await reset(420.0)
	GameManager.game_time = 420.0
	var site: Node2D = map.sacred_site
	site.owning_player = 0
	site.state = 2
	site.victory_timer = 20.0
	rival_units([INF_, INF_, INF_, INF_, INF_, INF_, INF_, INF_, INF_, INF_])
	await step(0.3)
	war.known = {tc.get_instance_id(): [war.WARRIOR_STRENGTH * 12.0, Vector2.ZERO, 420.0]}
	ai._check_attack_or_defend()
	expect(war.task == war.Task.SITE and not war.all_in, "ten men against twelve leave him the Site: %s" % war.describe())
	site.owning_player = -1
	site.victory_timer = 0.0


## One of those who wait for their turn falls: the others are not held up by him.
func _check_dead_man_waits_for_nobody() -> void:
	await reset(420.0)
	var men: Array[UnitBase] = rival_units([INF_, INF_, INF_, CAV])
	ai._begin_attack_wave(men, home.global_position + Vector2(600, 0), null)
	ai._muster.phase = ai._muster.Phase.MARCH
	ai._muster.leave_at = {men[3].get_instance_id(): ai._game_time + 60.0}
	kill(men[3])
	await step(0.3)
	ai._cleanup_references()
	ai._muster._tick_march()
	expect(ai._muster.leave_at.is_empty() and ai._muster.phase == ai._muster.Phase.NONE, "they wait for a dead man")


func _check_save() -> void:
	war.known = {tc.get_instance_id(): [12.0, Vector2(3, 4), 60.0]}
	war.lures = [1.0, 2.0]
	war.stay_until = 77.0
	var saved: Dictionary = bytes_to_var(var_to_bytes(war.capture().merged({"followers": []}, true)))
	var again: RefCounted = war.get_script().new(ai)
	again.restore(saved)
	expect(again.task == war.task and again.goal == war.goal and again.all_in == war.all_in and again.lures == war.lures and again.stay_until == 77.0, "a save forgets what the army wants")
	expect(again.known_strength() == 12.0, "a save forgets the player's army")
