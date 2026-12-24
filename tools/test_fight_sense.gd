extends Node
## What soldiers do by themselves around an order: turn to the next enemy at
## once, waste no blows on the dying, make way at a crowded target, help a
## friend, and surround a building.

const GAME_MAP: PackedScene = preload("res://scenes/map/game_map.tscn")
const HOUSE: PackedScene = preload("res://scenes/buildings/house.tscn")
const TOWN_CENTER: PackedScene = preload("res://scenes/buildings/town_center.tscn")
const SOLO_STATE: Script = preload("res://scripts/main/solo_match_state.gd")
const W: int = UnitData.UnitType.INFANTRY
const A: int = UnitData.UnitType.ARCHER
const H: int = UnitData.UnitType.CAVALRY
const SCENES: Dictionary = {
	W: preload("res://scenes/units/infantry.tscn"),
	A: preload("res://scenes/units/archer.tscn"),
	H: preload("res://scenes/units/cavalry.tscn"),
}
const STEP: float = 0.05

var _map: Node2D
var _center: Vector2
var _spawned: Array[Node] = []
var _failures: Array[String] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	AudioManager.set_all_enabled(false)
	GameManager.set_process(false)
	GameManager.initialize_game(2)
	GameManager.selected_map_seed = 101
	get_tree().current_scene = null
	_map = GAME_MAP.instantiate() as Node2D
	add_child(_map)
	await get_tree().process_frame
	_map.process_mode = Node.PROCESS_MODE_DISABLED
	(_map.get_node("FogOfWar") as FogManager).owning_player = -1
	for y: int in MapData.MAP_HEIGHT:
		for x: int in MapData.MAP_WIDTH:
			_map.pathfinding.update_tile(Vector2i(x, y), MapData.TileType.GRASS)
	_center = _map.tile_to_world(Vector2i(MapData.MAP_WIDTH / 2, MapData.MAP_HEIGHT / 2))
	for check: Callable in [
		_test_next_enemy_same_think, _test_next_enemy_order, _test_target_goes_inside, _test_queued_order_comes_first,
		_test_no_arrows_for_the_dying, _test_crowded_target, _test_order_survives_opportunity,
		_test_go_on_to_a_lost_enemy, _test_runner_is_let_go, _test_riding_through_is_no_retreat, _test_won_fight_then_walk, _test_group_keeps_good_matches, _test_charge_needs_a_way, _test_charge_during_a_swing, _test_warriors_stop_a_charge, _test_gallop_past_warriors, _test_target_dies_in_mid_gallop, _test_friends_help, _test_town_is_defended, _test_town_comes_down, _test_nobody_drifts_under_arrows, _test_undefended_town, _test_who_does_not_help, _test_run_is_saved, _test_surround, _test_room_for_everybody,
	]:
		check.call()
		_clear()
	for failure: String in _failures:
		push_error("[FAIL] fight_sense: " + failure)
	if _failures.is_empty():
		print("[PASS] fight_sense: next enemy, no wasted shots, crowded targets, helping friends, surrounding walls, room for everybody")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _test_next_enemy_same_think() -> void:
	var fighter: UnitBase = _unit(W, 0, Vector2.ZERO)
	var first: UnitBase = _unit(W, 1, Vector2(20, 0))
	var second: UnitBase = _unit(W, 1, Vector2(-40, 0))
	fighter.command_attack(first)
	fighter._auto_attack_timer = 0.3
	first.current_state = UnitBase.State.DEAD
	fighter._process(STEP)
	_expect(fighter.current_state == UnitBase.State.ATTACKING and fighter.attack_target == second, "a dead target is replaced in the same think")


## An enemy tapped by hand who dies or gets away before the soldiers are there:
## they march on to where he was last seen. The computer's soldiers stop.
func _test_go_on_to_a_lost_enemy() -> void:
	var men: Array = [_unit(W, 0, Vector2(-20, 0)), _unit(W, 0, Vector2(20, 0))]
	var runner: UnitBase = _unit(W, 1, Vector2(0, -300))
	_unit(W, 0, Vector2(40, -330))  # Sees him, and stays.
	_expect(UnitBattleSense.send_at(men, runner) == 2, "both take the order")
	runner.global_position += Vector2(0, -20)
	for man: UnitBase in men:
		man._process(STEP)
	var last: Vector2 = runner.global_position
	runner.current_state = UnitBase.State.DEAD
	for man: UnitBase in men:
		man._process(STEP)
		_expect(man.current_state == UnitBase.State.MOVING and man.attack_move and man.move_target.distance_to(last) < 30.0, "he goes on to where the enemy was last seen: state %d, %s to %s" % [man.current_state, man.move_target, last])
	_expect((men[0] as UnitBase).move_target.x < (men[1] as UnitBase).move_target.x, "side by side as they stood")
	var next: UnitBase = _unit(W, 1, Vector2(0, -30))
	(men[0] as UnitBase).command_attack(next)
	_expect(not (men[0] as UnitBase)._ordered_place.is_finite(), "a new order forgets the old place")
	next.current_state = UnitBase.State.DEAD
	var near: UnitBase = _unit(W, 1, (men[1] as UnitBase).global_position - _center + Vector2(24, 0))
	_expect(UnitBattleSense.send_at([men[1]], near) == 1, "he takes the next order on the way")
	(men[1] as UnitBase)._process(STEP)
	near.current_state = UnitBase.State.DEAD
	(men[1] as UnitBase)._process(STEP)
	_expect((men[1] as UnitBase).current_state == UnitBase.State.IDLE, "an enemy who dies in front of him leaves him there")
	# In a group he first ends the fight he is winning, and still goes after.
	var bow: UnitBase = _unit(A, 0, Vector2(300, 0))
	var beaten: UnitBase = _unit(W, 1, Vector2(330, 0))
	var tapped: UnitBase = _unit(H, 1, Vector2(300, -200))
	_unit(W, 0, Vector2(300, -240))
	bow.command_attack(beaten)
	UnitBattleSense.send_at([bow, _unit(A, 0, Vector2(290, 20))], tapped)
	_expect(bow.attack_target == beaten and bow.queued_orders.size() == 1, "he keeps the Warrior he beats and will go on")
	tapped.current_state = UnitBase.State.DEAD
	beaten.current_state = UnitBase.State.DEAD
	bow._process(STEP)
	_expect(bow.current_state == UnitBase.State.MOVING and bow.attack_move and bow.move_target.distance_to(tapped.global_position) < 40.0, "then he goes to where the tapped one was: state %d" % bow.current_state)
	var rival: UnitBase = _unit(W, 1, Vector2(0, 600))
	var prey: UnitBase = _unit(W, 0, Vector2(0, 750))
	rival.command_attack(prey)
	prey.current_state = UnitBase.State.DEAD
	rival._process(STEP)
	_expect(rival.current_state == UnitBase.State.IDLE, "the computer's soldiers keep their own rule")


func _test_next_enemy_order() -> void:
	# An Archer beats Warriors. Nearest is a Horseman, then a Warrior; an
	# Archer farther off is shooting at a friend.
	var bow: UnitBase = _unit(A, 0, Vector2.ZERO)
	var friend: UnitBase = _unit(W, 0, Vector2(0, 30))
	_unit(H, 1, Vector2(30, 0))
	var countered: UnitBase = _unit(W, 1, Vector2(50, 0))
	var shooter: UnitBase = _unit(A, 1, Vector2(70, 0))
	_expect(UnitAutoTargeting.best_unit(bow, 90.0) == countered, "without an attacker the countered type comes before the nearest")
	shooter.attack_target = friend
	_expect(UnitAutoTargeting.best_unit(bow, 90.0) == shooter, "whoever is attacking a neighbour comes first")


func _test_runner_is_let_go() -> void:
	var bow: UnitBase = _unit(A, 0, Vector2.ZERO)
	var hurt: UnitBase = _unit(W, 1, Vector2(40, 0))
	var other: UnitBase = _unit(H, 1, Vector2(60, 0))
	hurt.attack_target = bow
	hurt.current_state = UnitBase.State.ATTACKING
	bow.command_attack(hurt, false, false)
	hurt.command_move(_center + Vector2(600, 0))
	_expect(hurt.is_running_from(bow), "fixture: a Move order out of a fight means run")
	bow._auto_attack_timer = 0.0
	bow._process(STEP)
	_expect(bow.attack_target == other, "a bow turns from a man running home to one who still fights")
	bow.command_attack(hurt)
	bow._auto_attack_timer = 0.0
	bow._process(STEP)
	_expect(bow.attack_target == hurt, "unless the player ordered that target")
	other.current_state = UnitBase.State.DEAD
	_expect(UnitAutoTargeting.best_unit(bow, 90.0) == hurt, "and with nobody else there he is still a target")


func _test_riding_through_is_no_retreat() -> void:
	var guard: UnitBase = _unit(W, 0, Vector2(40, 0))
	# The computer's: a person's soldier runs when he is told to (test_soldier_posts).
	var rider: UnitBase = _unit(H, 1, Vector2.ZERO)
	rider.command_attack(guard)
	rider.command_move(_center + Vector2(300, 0))
	rider.global_position = _center + Vector2(60, 0)
	_expect(not rider.is_running_from(guard), "a rider sent through the enemy line does not count as running, not even behind it")
	var bow: UnitBase = _unit(A, 0, Vector2(-100, -50))
	rider.global_position = _center
	rider.command_attack(guard)
	rider.command_move(_center + Vector2(-190, 0))
	_expect(not rider.is_running_from(guard) and not rider.is_running_from(bow), "nor does one sent on to other enemies")
	rider.command_attack(guard)
	rider.command_move(_center + Vector2(0, 400))
	_expect(rider.is_running_from(bow), "one that leaves them all does")
	rider._told_to_run = true
	rider.move_target = _center + Vector2(-400, 0)
	_expect(rider.is_running_from(guard) and not rider.is_running_from(bow), "and only for the enemies it gets away from")


func _test_won_fight_then_walk() -> void:
	var fighter: UnitBase = _unit(W, 0, Vector2.ZERO)
	var enemy: UnitBase = _unit(W, 1, Vector2(20, 0))
	fighter.command_attack(enemy)
	fighter.enqueue_order({"kind": "move", "position": _center + Vector2(-30, 0)})
	fighter.take_damage(1.0)
	enemy.current_state = UnitBase.State.DEAD
	for tick: int in 40:
		_step([fighter])
	_expect(fighter.current_state == UnitBase.State.IDLE and not fighter._told_to_run, "the next leg of a route after a won fight is no retreat")


func _test_group_keeps_good_matches() -> void:
	var rider: UnitBase = _unit(H, 0, Vector2.ZERO)
	var friend: UnitBase = _unit(W, 0, Vector2(0, 30))
	var bow: UnitBase = _unit(A, 1, Vector2(20, 0))
	var tapped: UnitBase = _unit(W, 1, Vector2(80, 0))
	var group: Array = [rider, friend]
	rider.command_attack(bow, false, false)
	for unit: UnitBase in group:
		UnitBattleSense.order_attack(unit, tapped, group)
	_expect(rider.attack_target == bow and friend.attack_target == tapped, "in a group order a rider finishes the Archer it is fighting")
	bow.current_state = UnitBase.State.DEAD
	rider._process(STEP)
	_expect(rider.attack_target == tapped, "then it takes the tapped enemy")
	bow.current_state = UnitBase.State.ATTACKING
	rider.command_attack(bow, false, false)
	UnitBattleSense.order_attack(rider, tapped, [rider])
	_expect(rider.attack_target == tapped, "ordered alone it goes at once")


func _chevalier(owner: int, at: Vector2) -> UnitBase:
	var rider: UnitBase = _unit(H, owner, at)
	rider._ability_kind = UnitAbilities.Kind.CHARGE
	rider._ability_ready = true
	return rider


## The player taps `enemy`, and the rider has two looks at the way there.
func _send(rider: UnitBase, enemy: UnitBase) -> void:
	UnitBattleSense.send_at([rider], enemy)
	UnitAbilities.tick(rider, STEP)
	if not UnitAbilities.is_charging(rider):
		rider._process(STEP)


func _test_charge_needs_a_way() -> void:
	var rider: UnitBase = _chevalier(0, Vector2(-70, 0))
	var across: UnitBase = _unit(A, 1, Vector2(70, 0))
	var river: Array[Vector2i] = []
	for y: int in MapData.MAP_HEIGHT:
		for x: int in MapData.MAP_WIDTH:
			if absf(_map.tile_to_world(Vector2i(x, y)).x - _center.x) < 34.0:
				river.append(Vector2i(x, y))
	for tile: Vector2i in river:
		_map.pathfinding.set_solid(tile, true)
	_send(rider, across)
	_expect(not UnitAbilities.is_charging(rider) and UnitAbilities.can_charge([rider]), "nobody gallops at an enemy across the water and the Charge is kept")
	var near: UnitBase = _unit(A, 1, Vector2(-190, 0))
	_send(rider, near)
	_expect(UnitAbilities.is_charging(rider), "a farther enemy on this bank is charged")
	_expect(across.hp == across.max_hp, "fixture: nobody was hit yet")
	for tile: Vector2i in river:
		_map.pathfinding.set_solid(tile, false)


func _test_charge_during_a_swing() -> void:
	var rider: UnitBase = _chevalier(0, Vector2.ZERO)
	var enemy: UnitBase = _unit(A, 1, Vector2(20, 0))
	enemy.hp = 5000.0
	rider._ability_ready = false
	rider.command_attack(enemy)
	rider._process(STEP)
	_expect(rider._attack_windup_remaining >= 0.0, "fixture: the swing has started")
	var rest: float = rider.attack_cooldown
	rider._ability_ready = true
	rider._ability_timer = 0.0
	UnitAbilities.tick(rider, STEP)
	_expect(UnitAbilities.is_charging(rider) and is_equal_approx(rider.attack_cooldown, rest), "a Charge during a swing gives no second blow for free")


func _test_warriors_stop_a_charge() -> void:
	var rider: UnitBase = _chevalier(0, Vector2.ZERO)
	var warrior: UnitBase = _unit(W, 1, Vector2(20, 0))
	_send(rider, warrior)
	_expect(UnitAbilities.can_charge([rider]) and rider.attack_target == warrior, "nothing is spent on a Warrior and he fights")
	var bow: UnitBase = _unit(A, 1, Vector2(90, 0))
	_send(rider, bow)
	_expect(UnitAbilities.is_charging(rider) and rider.attack_target == bow, "he rides past the Warrior at the Archer")
	# In mid gallop he is sent at the Warrior after all.
	rider.command_attack(warrior)
	rider._perform_attack()
	var plain: float = Combat.calculate_unit_damage(rider, warrior)
	_expect(UnitAbilities.is_charging(rider) and is_equal_approx(warrior._pledged_damage, plain), "the promised blow is an ordinary one")
	var health: float = warrior.hp
	Combat.queue_melee_attack(rider, warrior)
	var hit: Node = _map.get_node("UnitsContainer").get_children().filter(func(child: Node) -> bool: return child.has_method("advance_committed_hit"))[0]
	hit.call("advance_committed_hit")
	hit.free()
	_expect(is_equal_approx(health - warrior.hp, plain) and UnitAbilities.is_charging(rider), "so is the blow, and the gallop goes on")
	_expect(UnitAbilities.pending_charge_damage(rider, bow) > 0.0, "an Archer would feel it")


## The Warriors in front hit him as he goes. He still rides on to the Archer.
func _test_gallop_past_warriors() -> void:
	for owner: int in 2:
		var rider: UnitBase = _chevalier(owner, Vector2.ZERO)
		var bow: UnitBase = _unit(A, 1 - owner, Vector2(150, 0))
		var line: Array = [_unit(W, 1 - owner, Vector2(24, 16)), _unit(W, 1 - owner, Vector2(24, -16))]
		for warrior: UnitBase in line:
			warrior.command_attack(rider)
		if owner == 0:
			rider.command_attack(line[0], false, false)
			_send(rider, bow)
			_expect(UnitAbilities.is_charging(rider), "the Archer behind can be charged")
		else:
			rider.command_attack(bow, false, false)
		for tick: int in 60:
			_step([rider] + line)
			if bow.hp < bow.max_hp:
				break
		_expect(bow.max_hp - bow.hp > 20.0, "player %d: the Warriors in front take the Charge from the Archer behind, who lost %.0f" % [owner, bow.max_hp - bow.hp])
		_clear()


func _test_target_dies_in_mid_gallop() -> void:
	var rider: UnitBase = _chevalier(0, Vector2.ZERO)
	var bow: UnitBase = _unit(A, 1, Vector2(110, 0))
	var warrior: UnitBase = _unit(W, 1, Vector2(70, 30))
	var other: UnitBase = _unit(A, 1, Vector2(115, -20))
	warrior.command_attack(rider)
	_send(rider, bow)
	_expect(UnitAbilities.is_charging(rider), "fixture: he gallops at the nearer Archer")
	for tick: int in 6:
		_step([rider])
	bow.current_state = UnitBase.State.DEAD
	for tick: int in 40:
		_step([rider])
		if other.hp < other.max_hp:
			break
	_expect(other.max_hp - other.hp > 20.0, "his target gone, he spends the gallop on a Warrior and not on the next Archer")


func _test_target_goes_inside() -> void:
	var fighter: UnitBase = _unit(W, 0, Vector2.ZERO)
	var first: UnitBase = _unit(W, 1, Vector2(20, 0))
	var second: UnitBase = _unit(W, 1, Vector2(-20, 0))
	fighter.command_attack(first)
	first.current_state = UnitBase.State.GARRISONED
	fighter._process(STEP)
	_expect(fighter.attack_target == second, "a target that went inside is replaced at once")


func _test_queued_order_comes_first() -> void:
	var fighter: UnitBase = _unit(W, 0, Vector2.ZERO)
	var first: UnitBase = _unit(W, 1, Vector2(20, 0))
	_unit(W, 1, Vector2(-40, 0))
	fighter.command_attack(first)
	fighter.enqueue_order({"kind": "move", "position": _center + Vector2(0, 200)})
	first.current_state = UnitBase.State.DEAD
	fighter._process(STEP)
	_expect(fighter.current_state == UnitBase.State.MOVING, "the player's next waypoint comes before a new enemy")


func _test_no_arrows_for_the_dying() -> void:
	var dying: UnitBase = _unit(W, 1, Vector2(60, 0))
	var other: UnitBase = _unit(W, 1, Vector2(60, 30))
	dying.hp = 1.0
	var bows: Array[UnitBase] = []
	for index: int in 4:
		bows.append(_unit(A, 0, Vector2(0, index * 12.0)))
		bows[index].command_attack(dying)
	for tick: int in 30:
		_step(bows)
	_expect(dying.hp <= 0.0, "the ordered target dies")
	_expect(other.hp <= other.max_hp - 3.0 * Combat.calculate_unit_damage(bows[0], other) + 0.01, "arrows the dying target does not need go to the next one")
	for bow: UnitBase in bows:
		bow.command_move(bow.global_position + Vector2(-60, 0))
	for tick: int in 12:
		_step(bows)
	_expect(is_zero_approx(dying._pledged_damage) and is_zero_approx(other._pledged_damage), "no promised damage is left over")


func _test_crowded_target() -> void:
	var wanted: UnitBase = _unit(W, 1, Vector2.ZERO)
	var beside: UnitBase = _unit(W, 1, Vector2(-60, 0))
	for enemy: UnitBase in [wanted, beside]:
		enemy.damage = 0.0
		enemy.hp = 5000.0
	var crowd: Array[UnitBase] = []
	for index: int in 10:
		crowd.append(_unit(W, 0, Vector2(-110.0 - 14.0 * (index / 2), (index % 2) * 24.0 - 12.0)))
		crowd[index].command_attack(wanted)
	for tick: int in 120:
		_step(crowd)
	_expect(wanted.hp < 5000.0, "soldiers with room at the target hit it")
	_expect(beside.hp < 5000.0, "soldiers without room fight the enemy in front of them")
	_expect(crowd.all(func(unit: UnitBase) -> bool: return unit.global_position.distance_to(unit.attack_target.global_position) <= unit.strike_reach(unit.attack_target) + 0.5), "nobody is left waiting behind the crowd")


func _test_order_survives_opportunity() -> void:
	var bow: UnitBase = _unit(A, 0, Vector2.ZERO)
	var near: UnitBase = _unit(W, 1, Vector2(50, 0))
	var wanted: UnitBase = _unit(W, 1, Vector2(150, 0))
	near.damage = 0.0
	bow.command_attack(wanted)
	for tick: int in 10:
		_step([bow])
	_expect(near.hp < near.max_hp, "a bow on its way shoots an enemy in range")
	_expect(bow.attack_target == wanted and bow._forced_attack, "the shot on the way does not replace the order")


func _test_friends_help() -> void:
	var idle: UnitBase = _unit(W, 0, Vector2.ZERO)
	var friend: UnitBase = _unit(W, 0, Vector2(110, 0))
	var enemy: UnitBase = _unit(W, 1, Vector2(130, 0))
	idle._process(0.4)
	_expect(idle.current_state == UnitBase.State.IDLE, "a distant enemy nobody fights is left alone")
	friend.command_attack(enemy)
	idle._process(0.4)
	_expect(idle.attack_target == enemy, "an idle soldier joins a friend fighting nearby")
	enemy.hp = 5000.0
	for tick: int in 60:
		_step([idle])
	_expect(idle.global_position.distance_to(enemy.global_position) <= idle.strike_reach(enemy) + 0.5, "it gets all the way there")


## A raider at a wall or on a villager: the soldiers who stand near by do not
## watch. The computer's soldiers wait for its own answer to a raid.
func _test_town_is_defended() -> void:
	for owner: int in 2:
		var guard: UnitBase = _unit(W, owner, Vector2.ZERO)
		var house: BuildingBase = _building(HOUSE, owner, Vector2(150, 0))
		var raider: UnitBase = _unit(W, 1 - owner, Vector2(110, 0))
		guard._process(0.4)
		_expect(guard.current_state == UnitBase.State.IDLE, "a raider who only stands there is left alone")
		raider.command_attack_building(house)
		_expect(raider._get_building_attack_distance(house) <= raider.attack_range + 8.0, "the raider must stand at the wall")
		guard._process(0.4)
		_expect((guard.attack_target == raider) == (owner == 0), "player %d: whoever hits a building near by is attacked by a person's soldiers" % owner)
		_clear()
		guard = _unit(W, owner, Vector2.ZERO)
		var mate: UnitBase = _unit(A, owner, Vector2(118, 0))
		raider = _unit(W, 1 - owner, Vector2(110, 0))
		mate._told_to_run = true
		raider.command_attack(mate)
		guard._process(0.4)
		_expect((guard.attack_target == raider) == (owner == 0), "player %d: whoever hits one of ours who does not fight back is attacked" % owner)
		_clear()


## Soldiers who stand in an enemy town take it down, house after house. Whoever
## waits outside goes on waiting, and so does whoever was told to run.
func _test_town_comes_down() -> void:
	var first: BuildingBase = _building(HOUSE, 1, Vector2.ZERO)
	var near: UnitBase = _unit(W, 0, Vector2(-110, 0))
	var behind: UnitBase = _unit(W, 0, Vector2(-190, 0))
	var outside: UnitBase = _unit(W, 0, Vector2(-330, 0))
	var runner: UnitBase = _unit(W, 0, Vector2(-110, 20))
	runner._told_to_run = true
	_expect(near._get_building_attack_distance(first) > near.attack_range + 24.0 and near._get_building_attack_distance(first) < UnitBattleSense.RAZE_RADIUS and behind._get_building_attack_distance(first) > UnitBattleSense.RAZE_RADIUS, "places: %.0f and %.0f from the wall" % [near._get_building_attack_distance(first), behind._get_building_attack_distance(first)])
	for man: UnitBase in [behind, near, outside, runner]:
		man._process(0.4)
	_expect(near.attack_building_target == first, "who stands beside a house attacks it")
	_expect(behind.current_state == UnitBase.State.IDLE and outside.current_state == UnitBase.State.IDLE and runner.current_state == UnitBase.State.IDLE, "nobody else does")
	for tick: int in 4:
		for man: UnitBase in [behind, outside, runner]:
			man._process(0.4)
	_expect(behind.attack_building_target == first, "a friend joins him")
	_expect(outside.current_state == UnitBase.State.IDLE and runner.current_state == UnitBase.State.IDLE, "who waits outside or was told to run does not")
	first.max_hp = 100000
	first.hp = 100000
	for tick: int in 120:
		_step([near, behind])
	var villager: UnitBase = _unit(W, 1, near.global_position - _center + Vector2(-50, 0))
	villager.unit_type = UnitData.UnitType.VILLAGER
	villager.damage = 0.0
	near._process(0.4)
	near._process(0.4)
	_expect(near.attack_target == villager, "anybody in sight comes before a wall")
	villager.current_state = UnitBase.State.DEAD
	near._process(0.4)
	_expect(near.attack_building_target == first, "and then the wall again")
	for tick: int in 40:
		_step([near, behind])
	var second: BuildingBase = _building(HOUSE, 1, Vector2(-250, 0))
	first.state = BuildingBase.State.DESTROYED
	for man: UnitBase in [near, behind]:
		man._process(STEP)
		_expect(man.attack_building_target == second, "one house has fallen: on to the next, %.0f away" % man._get_building_attack_distance(second))
	second.state = BuildingBase.State.DESTROYED
	near._process(0.4)
	_expect(near.current_state == UnitBase.State.IDLE, "nothing is left: state %d, wall %s, enemy %s" % [near.current_state, near.attack_building_target, near.attack_target])
	_clear()
	# The computer's soldiers go where it sends them.
	_building(HOUSE, 0, Vector2.ZERO)
	var rival: UnitBase = _unit(W, 1, Vector2(-110, 0))
	for tick: int in 4:
		rival._process(0.4)
	_expect(rival.current_state == UnitBase.State.IDLE, "the computer picks its targets itself")


func _test_nobody_drifts_under_arrows() -> void:
	var town: BuildingBase = _building(TOWN_CENTER, 1, Vector2.ZERO)
	var reach: float = town.tower_attack_range
	var tower: BuildingBase = _building(HOUSE, 1, Vector2(-reach - 130.0, 0))
	var man: UnitBase = _unit(W, 0, tower.global_position - _center + Vector2(-50, 0))
	_expect(UnitBattleSense.send_at([man], tower) == 1, "he takes the order")
	for tick: int in 200:
		_step([man])
	_expect(tower.hp < tower.max_hp, "he hits what he was sent at")
	tower.state = BuildingBase.State.DESTROYED
	var least: float = INF
	for tick: int in 400:
		_step([man])
		least = minf(least, man.global_position.distance_to(town.global_position))
	_expect(man.attack_building_target == null and least > reach, "he goes on to the Town Center by himself: %.0f from it, it reaches %.0f" % [least, reach])
	# Nor after a man who runs under its arrows, whom he chose himself.
	var lure: UnitBase = _unit(W, 1, Vector2(-reach - 60.0, 0))
	lure.damage = 0.0
	lure.max_hp = 100000.0
	lure.hp = lure.max_hp
	man.command_stop()
	man.position = _center + Vector2(-reach - 110.0, 0)
	for tick: int in 20:
		_step([man])
	_expect(man.attack_target == lure, "he fights who stands outside the arrows")
	lure.command_move(_center + Vector2(-reach + 40.0, 0))
	for tick: int in 300:
		_step([man, lure])
		least = minf(least, man.global_position.distance_to(town.global_position))
	_expect(least > reach - 8.0 and man.attack_target != lure, "he follows under the arrows: %.0f of %.0f" % [least, reach])
	# An order leads there.
	man.command_attack(lure)
	for tick: int in 200:
		_step([man])
	_expect(man.attack_target == lure and lure.hp < lure.max_hp, "an order is an order")
	UnitBattleSense.send_at([man], town)
	for tick: int in 400:
		_step([man])
	_expect(town.hp < town.max_hp, "and so is one at the Town Center")


## Twenty Warriors at a Town Center nobody defends.
func _test_undefended_town() -> void:
	var town: BuildingBase = _building(TOWN_CENTER, 1, Vector2.ZERO)
	var man: UnitBase = _unit(W, 0, Vector2(-200, 0))
	Combat.deal_damage_to_building(man, town)
	var alone: float = town.max_hp - town.hp
	var seconds: float = town.max_hp / (alone * 20.0 * man.attack_speed)
	_expect(seconds <= 30.0, "it takes 20 Warriors %.0f s" % seconds)
	_unit(A, 1, Vector2(100, 60))
	town.hp = town.max_hp
	Combat.deal_damage_to_building(man, town)
	_expect((town.max_hp - town.hp) * 2.0 < alone, "a defended one stands longer: %d and %.0f" % [town.max_hp - town.hp, alone])


func _test_who_does_not_help() -> void:
	var friend: UnitBase = _unit(W, 0, Vector2(110, 0))
	var enemy: UnitBase = _unit(W, 1, Vector2(130, 0))
	friend.command_attack(enemy)
	var guard: UnitBase = _unit(W, 0, Vector2.ZERO)
	guard.stance = UnitBase.Stance.STAND_GROUND
	guard._process(0.4)
	_expect(guard.current_state == UnitBase.State.IDLE, "Stand Ground stays at its post")
	var runner: UnitBase = _unit(W, 0, Vector2(100, 10))
	runner.command_attack(enemy)
	runner.command_move(_center + Vector2(0, 10))
	UnitBattleSense.run(runner)
	runner.global_position = _center + Vector2(0, 10)
	for tick: int in 40:  # He steps aside: the guard stands there already.
		runner._process(STEP)
	_expect(runner.current_state == UnitBase.State.IDLE, "a soldier who ran does not go back into his friend's fight")
	runner.command_stop()
	runner._process(0.4)
	runner._process(0.4)
	_expect(runner.attack_target == enemy, "its next order ends the running")
	var town: BuildingBase = _building(TOWN_CENTER, 0, Vector2(-100, 0))
	var hurt: UnitBase = _unit(W, 0, Vector2(0, -20))
	hurt.hp = hurt.max_hp * 0.3
	# `Resting` decides it for the player's soldiers.
	hurt.is_resting = true
	hurt._process(0.4)
	_expect(Garrison.tile_distance(town, hurt.global_position) <= Garrison.HOME_HEAL_RADIUS_TILES, "the hurt soldier stands at home")
	_expect(hurt.current_state == UnitBase.State.IDLE, "a badly hurt soldier resting at home stays there")
	hurt.is_resting = false
	hurt._process(0.4)
	_expect(hurt.attack_target == enemy, "nobody told him to rest, so he helps")
	var rival_home: BuildingBase = _building(TOWN_CENTER, 1, Vector2(360, 0))
	var rival: UnitBase = _unit(W, 1, Vector2(240, -20))
	rival.hp = rival.max_hp * 0.3
	rival._process(0.4)
	_expect(Garrison.tile_distance(rival_home, rival.global_position) <= Garrison.HOME_HEAL_RADIUS_TILES and rival.current_state == UnitBase.State.IDLE, "a badly hurt rival at home stays there without being told")


class FakeMain extends Node:
	var _player_units: Array[Array] = [[], []]


func _test_run_is_saved() -> void:
	var main := FakeMain.new()
	var runner: UnitBase = _unit(W, 0, Vector2.ZERO)
	var other: UnitBase = _unit(W, 0, Vector2(50, 0))
	runner._told_to_run = true
	main._player_units[0].assign([runner, other])
	var codec: RefCounted = SOLO_STATE.new()
	codec.track(runner)
	codec.track(other)
	var saved: Dictionary = UnitBattleSense._capture(codec, main)
	runner._told_to_run = false
	UnitBattleSense._restore(saved, codec)
	_expect(runner._told_to_run and not other._told_to_run, "being told to run survives a save")
	main.free()


func _test_surround() -> void:
	var house: BuildingBase = _building(HOUSE, 1, Vector2.ZERO)
	house.max_hp = 100000
	house.hp = 100000
	var band: Array[UnitBase] = []
	for index: int in 9:
		band.append(_unit(W, 0, Vector2(-150.0 - 10.0 * index, 0)))
		band[index].command_attack_building(house)
	for tick: int in 200:
		_step(band)
	var middle: Vector2 = Garrison.footprint_center(house)
	var sides: Dictionary = {}
	var smallest: float = INF
	for first: int in band.size():
		var offset: Vector2 = band[first].global_position - middle
		sides[Vector2i(int(signf(offset.x)), int(signf(offset.y)))] = true
		for second: int in range(first + 1, band.size()):
			smallest = minf(smallest, band[first].global_position.distance_to(band[second].global_position))
	_expect(house.hp < 100000, "the building is hit")
	_expect(smallest >= StandingPlaces.SPACING, "soldiers do not stack at a wall (closest pair %.1f)" % smallest)
	_expect(sides.size() >= 4, "they stand on every side of it (%s)" % [sides.keys()])
	band[0].command_move(_center + Vector2(-300, 0))
	_expect(not StandingPlaces._claims.has(band[0].get_instance_id()), "a new order gives the place back")


## Five sent to one point stand beside each other, near it, and stay there; one
## who arrives alone stands on it.
func _test_room_for_everybody() -> void:
	for owner: int in 2:
		var squad: Array = []
		for index: int in 5:
			squad.append(_unit(W, owner, Vector2(-200.0 - 12.0 * index, 0.0)))
			squad[index].command_attack_move(_center)
		for _step_index: int in 260:
			_step(squad)
		var nearest: float = INF
		for a: int in squad.size():
			_expect(squad[a].current_state == UnitBase.State.IDLE, "who found his place stands still")
			_expect(squad[a].global_position.distance_to(_center) <= 100.0, "everybody stands near the place he was sent to")
			for b: int in range(a + 1, squad.size()):
				nearest = minf(nearest, squad[a].global_position.distance_to(squad[b].global_position))
		_expect(nearest >= 24.0, "nobody of side %d hides another (nearest two: %.1f)" % [owner, nearest])
		_clear()
	var lone: UnitBase = _unit(W, 1, Vector2(-120.0, 0.0))
	lone.command_attack_move(_center)
	for _step_index: int in 120:
		_step([lone])
	_expect(lone.global_position.distance_to(_center) <= 5.0, "one man alone stands where he was sent")


func _unit(type: int, owner: int, at: Vector2) -> UnitBase:
	var unit: UnitBase = SCENES[type].instantiate() as UnitBase
	unit.player_owner = owner
	unit.position = _center + at
	_map.get_node("UnitsContainer").add_child(unit)
	_spawned.append(unit)
	return unit


func _building(scene: PackedScene, owner: int, at: Vector2) -> BuildingBase:
	var building := scene.instantiate() as BuildingBase
	building.player_owner = owner
	building.position = _map.tile_to_world(_map.world_to_tile(_center + at))
	_map.get_node("BuildingsContainer").add_child(building)
	building.complete_instantly()
	_map.place_building_obstacle(_map.world_to_tile(building.position), building.footprint)
	_spawned.append(building)
	return building


func _step(units: Array) -> void:
	for unit: UnitBase in units:
		if unit.current_state != UnitBase.State.DEAD:
			unit._process(STEP)
	for child: Node in _map.get_node("UnitsContainer").get_children():
		if child.has_method("advance_committed_hit"):
			child.call("advance_committed_hit")
			child.free()
		elif child.has_method("advance_projectile"):
			child.call("advance_projectile", STEP)
			if bool(child.get("finished")):
				child.free()


func _clear() -> void:
	for node: Variant in _spawned:
		if not is_instance_valid(node):
			continue
		if node is BuildingBase:
			_map.remove_building_obstacle(_map.world_to_tile(node.position), node.footprint)
		node.free()
	_spawned.clear()


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
