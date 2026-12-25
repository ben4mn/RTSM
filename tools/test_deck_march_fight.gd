extends "res://tools/deck_fixture.gd"
## In a real match: an order at a far building brings them there together, who is
## called to the middle waits for nobody, friends who fight count under the arrows,
## the hurt go around enemies, and the healed go back to the army.

const MARCH := preload("res://scripts/main/attack_march_cohesion.gd")
const T := UnitData.UnitType
const B := BuildingData.BuildingType

var _home: Vector2i


func _init() -> void:
	speed = 4.0


func run_cases() -> void:
	case_name = "deck_march_fight"
	for man: Variant in main._player_units[0].duplicate():
		if main._is_live_owned_fighter(man):
			remove([man])
	_home = map.world_to_tile(tc.global_position)
	await _a_far_building()
	await _in_sight_of_it()
	await _somebody_walks_beside_them()
	await _a_gathering()
	await _friends_under_the_arrows()
	await _around_the_enemy()
	await _back_to_the_army()
	await _healed_later()
	await _saved_on_the_way()


func _a_far_building() -> void:
	var goal: Vector2i = _home + Vector2i(34, -34)
	var house: BuildingBase = _their_house(goal)
	var men: Array[Node2D] = _group(T.INFANTRY, 4, _home + Vector2i(22, -22)) + _group(T.INFANTRY, 8, _home + Vector2i(5, 5))
	# Somebody has to see it for an order at it.
	var eyes: UnitBase = place(T.SCOUT, 0, map.tile_to_world(goal + Vector2i(-3, 3)))
	expect(await step_until(func() -> bool: return map.is_entity_visible_to_player(house, 0), 3.0), "nobody sees the House")
	map.selection_mgr.select_many(men)
	main._on_attack_command(house)
	expect(men.all(func(man: UnitBase) -> bool: return man._ordered_id == house.get_instance_id() and UnitBattleSense.holds_building_order(man)), "the House is not their order")
	expect(await step_until(func() -> bool: return MARCH.who_waits(men) == Vector2i(4, 8), 15.0), "nobody waits before the House: %s" % MARCH.who_waits(men))
	expect(house.hp == house.max_hp, "the first strike it alone")
	# Said again they go.
	main._on_attack_command(house)
	await step(1.0)
	expect(MARCH.who_waits(men) == Vector2i.ZERO, "the same order again does not send them on")
	expect(await step_until(func() -> bool: return men.any(func(man: UnitBase) -> bool: return man.attack_building_target == house), 30.0), "nobody strikes the House")
	# Friends fight there: whoever comes goes in.
	var late: Array[Node2D] = _group(T.INFANTRY, 3, _home + Vector2i(20, -20)) + _group(T.INFANTRY, 6, _home + Vector2i(5, 5))
	house.hp = house.max_hp
	GameManager.game_time += 60.0
	map.selection_mgr.select_many(late)
	main._on_attack_command(house)
	for turn: int in 16:
		await step(0.5)
		house.hp = house.max_hp
		expect(MARCH.who_waits(late) == Vector2i.ZERO, "they wait while friends strike the House")
	remove(men + late + [eyes])
	_raze(house)


## They stand before it: each strikes at once.
func _in_sight_of_it() -> void:
	var goal: Vector2i = _home + Vector2i(34, -34)
	var house: BuildingBase = _their_house(goal)
	var men: Array[Node2D] = _group(T.INFANTRY, 4, goal + Vector2i(-4, 4))
	await step_until(func() -> bool: return map.is_entity_visible_to_player(house, 0), 3.0)
	UnitBattleSense.send_at(men, house)
	expect(men.all(func(man: UnitBase) -> bool: return man.current_state == UnitBase.State.ATTACKING and man.attack_building_target == house), "in sight of the House they march")
	remove(men)
	_raze(house)


## Sent at a building, they pass an enemy who strikes nobody: a few of an army take him
## on and the others walk on. A raid goes on.
func _somebody_walks_beside_them() -> void:
	var goal: Vector2i = _home + Vector2i(44, -44)
	var house: BuildingBase = _their_house(goal)
	for count: int in [12, 4]:
		GameManager.game_time += 60.0
		var men: Array[Node2D] = _group(T.CAVALRY if count == 4 else T.INFANTRY, count, _home + Vector2i(18, -18))
		map.selection_mgr.select_many(men)
		main._on_touch_attack_move_command(goal)
		await step(1.0)
		expect(men.all(UnitBattleSense.holds_building_order), "the House is not their order")
		var foe: UnitBase = _still(place(T.INFANTRY, 1, men[0].global_position + Vector2(-60, 10)))
		foe.max_hp = 900.0
		foe.hp = 900.0
		await step(1.0)
		var on_him: int = men.filter(func(man: UnitBase) -> bool: return man.attack_target == foe).size()
		expect(on_him == 0 if count == 4 else on_him >= 1 and on_him <= UnitBattleSense.TAKE_ON + 1, "%d of %d turn on one enemy they pass" % [on_him, count])
		expect(men.any(func(man: UnitBase) -> bool: return man.current_state == UnitBase.State.MOVING and UnitBattleSense.holds_building_order(man)), "nobody walks on")
		foe.take_damage(99999.0)
		await step(1.0)
		expect(men.all(func(man: UnitBase) -> bool: return man.current_state == UnitBase.State.MOVING and UnitBattleSense.holds_building_order(man)), "after him they do not go on to the House")
		remove(men)
	_raze(house)


## Called to a place in their middle, and from two sides to one between them.
func _a_gathering() -> void:
	var goal: Vector2i = _home + Vector2i(26, -26)
	for near: Vector2i in [Vector2i(-3, 3), Vector2i(12, -12)]:
		GameManager.game_time += 60.0
		var men: Array[Node2D] = _group(T.CAVALRY, 5, goal + near) + _group(T.CAVALRY, 3, goal + Vector2i(-20, 20))
		await frames(3)
		map.selection_mgr.select_many(men)
		main._on_touch_attack_move_command(goal)
		for turn: int in 12:
			await step(0.25)
			expect(MARCH.who_waits(men) == Vector2i.ZERO, "%s wait although the place is among them, from %s" % [MARCH.who_waits(men), near])
		remove(men)


## Five are sent at a man who flees; five friends fight somebody else beside him.
func _friends_under_the_arrows() -> void:
	var field: Vector2 = map.tile_to_world(_home + Vector2i(30, -30))
	var town: BuildingBase = main._spawn_building(B.TOWN_CENTER, 1, map.world_to_tile(field))
	town.complete_instantly()
	var reach: float = town.tower_attack_range
	for helped: bool in [false, true]:
		var prey: UnitBase = _still(place(T.INFANTRY, 1, town.global_position + Vector2(reach + 60, 0)))
		var riders: Array[Node2D] = []
		for index: int in 5:
			riders.append(place(T.CAVALRY, 0, prey.global_position + Vector2(90, index * 14 - 28)))
		var friends: Array[Node2D] = []
		var other: UnitBase = _still(place(T.INFANTRY, 1, town.global_position + Vector2(reach + 50, 110)))
		for index: int in 5 if helped else 0:
			friends.append(place(T.INFANTRY, 0, other.global_position + Vector2(12 + index * 4, 8)))
		await step_until(func() -> bool: return map.is_entity_visible_to_player(prey, 0), 3.0)
		UnitBattleSense.send_at(friends, other)
		UnitBattleSense.send_at(riders, prey)
		prey.global_position = town.global_position + Vector2(reach - 70, 0)
		var under: Callable = func() -> bool:
			for man: UnitBase in riders + friends + [prey, other]:
				man.hp = man.max_hp
			return riders.any(func(rider: UnitBase) -> bool: return rider.global_position.distance_to(town.global_position) < reach - 15.0)
		expect(await step_until(under, 6.0) == helped, "five with %d friends beside them: under the arrows %s" % [friends.size(), not helped])
		remove(riders + friends + [prey, other])
	_raze(town)


## Enemies stand on the straight way home of two hurt men.
func _around_the_enemy() -> void:
	var from: Vector2i = _home + Vector2i(28, -28)
	var way: Array[Vector2i] = map.get_movement_path(from, _home + Vector2i(4, -4))
	var foes: Array[Node2D] = []
	for man: Node2D in _group(T.INFANTRY, 3, way[way.size() / 2], 1):
		foes.append(_still(man))
	var hurt: Array[Node2D] = _group(T.INFANTRY, 2, from)
	var eyes: UnitBase = place(T.SCOUT, 0, foes[0].global_position + Vector2(30, 0))
	await step_until(func() -> bool: return map.is_entity_visible_to_player(foes[0], 0), 3.0)
	await look_at_place(hurt[0].global_position)
	for man: UnitBase in hurt:
		man.hp = man.max_hp * 0.3
	main.deck_orders.refresh()
	var army: ArmyOrders = main.deck_orders.handlers[&"army"]
	army.handle(&"army:hurt", {"kind": &"tap"})
	var resting: Resting = main.get_node("Resting")
	expect(resting.count() == 2 and hurt.all(func(man: UnitBase) -> bool: return man.current_state == UnitBase.State.MOVING and not man.attack_move), "they do not run")
	var nearest: Array[float] = [INF]
	var stood: Array[int] = [0]
	var is_home: Callable = func() -> bool:
		for man: UnitBase in hurt:
			for foe: UnitBase in foes:
				nearest[0] = minf(nearest[0], UnitBattleSense.tiles_on_ground(man.global_position - foe.global_position))
			if man.current_state != UnitBase.State.MOVING and Garrison.tile_distance(tc, man.global_position) > Garrison.HOME_HEAL_RADIUS_TILES:
				stood[0] += 1
		return hurt.all(func(man: UnitBase) -> bool: return Garrison.tile_distance(tc, man.global_position) <= Garrison.HOME_HEAL_RADIUS_TILES)
	expect(await step_until(is_home, 60.0), "the hurt do not get home")
	print("nearest %.1f tiles, stood %d frames" % [nearest[0], stood[0]])
	expect(nearest[0] > FallBack.ENEMY_TILES - 1.0, "they run past the enemy, %.1f tiles from him" % nearest[0])
	expect(stood[0] == 0, "they stop on the way for %d frames" % stood[0])
	expect(resting.count() == 2 and hurt.all(resting.is_resting), "at home nobody knows that they rest")
	# Nobody in the way: straight home.
	remove(foes + [eyes])
	expect(FallBack.leg(map, from, _home + Vector2i(4, -4), []) == _home + Vector2i(4, -4), "a way around nobody")
	remove(hurt)
	resting.step(0.25)


func _back_to_the_army() -> void:
	var resting: Resting = main.get_node("Resting")
	var army: Array[Node2D] = _group(T.INFANTRY, 5, _home + Vector2i(26, -26))
	for mode: RallyMode.Mode in [RallyMode.Mode.TOWN, RallyMode.Mode.ARMY]:
		main.rally_mode.set_mode(mode)
		var healed: Array[Node2D] = _group(T.INFANTRY, 3, _home + Vector2i(4, 4))
		await frames(3)
		resting.rest(healed, tc)
		for man: UnitBase in healed:
			man.hp = man.max_hp * 0.5
		resting.step(0.25)
		var raider: UnitBase = null
		if mode == RallyMode.Mode.ARMY:
			raider = _still(place(T.INFANTRY, 1, healed[0].global_position + Vector2(230, 0)))
			raider.max_hp = 9000.0
			raider.hp = 9000.0
			await step_until(func() -> bool: return map.is_entity_visible_to_player(raider, 0), 2.0)
		deck.say("", 0.0)
		for man: UnitBase in healed:
			man.hp = man.max_hp
		resting.step(0.25)
		var goes: Callable = func() -> bool: return healed.all(func(man: UnitBase) -> bool: return man.current_state == UnitBase.State.MOVING and man.move_target.distance_to(army[0].global_position) < 400.0)
		if mode == RallyMode.Mode.TOWN:
			expect(not await step_until(goes, 3.0), "at town they leave for the army")
		else:
			await step(1.5)
			expect(not goes.call(), "they leave while the enemy is at home")
			# Beyond the Town Center, far from them: the town is raided all the same.
			raider.global_position = map.tile_to_world(_home + Vector2i(-6, -6))
			raider.set("_visual_position", raider.global_position)
			await step(1.5)
			expect(not goes.call(), "they leave while the enemy is on the other side of the town")
			remove([raider])
			deck.say("", 0.0)
			expect(await step_until(goes, 6.0), "healed they stay at home")
			expect(line() == "3 healed, back to the army.", "it says '%s'" % line())
			expect(map.selection_mgr.selected.is_empty(), "somebody was picked")
		remove(healed)
	main.rally_mode.set_mode(RallyMode.Mode.TOWN)
	remove(army)


## A Rider needs longer than the rest at home lasts. Whoever is picked meanwhile
## stays in the hand.
func _healed_later() -> void:
	var resting: Resting = main.get_node("Resting")
	var army: Array[Node2D] = _group(T.INFANTRY, 5, _home + Vector2i(26, -26))
	main.rally_mode.set_mode(RallyMode.Mode.ARMY)
	for picked: bool in [false, true]:
		var riders: Array[Node2D] = _group(T.CAVALRY, 3, _home + Vector2i(4, 4))
		await frames(3)
		resting.rest(riders, tc)
		for rider: UnitBase in riders:
			rider.hp = rider.max_hp * 0.3
		resting.step(Resting.HOME_SECONDS + 1.0)
		await step(1.5)
		expect(resting.count() == 0 and riders.all(func(man: UnitBase) -> bool: return man.current_state == UnitBase.State.IDLE), "they leave before they are healed")
		for rider: UnitBase in riders:
			rider.hp = rider.max_hp
		if picked:
			map.selection_mgr.select_many(riders)
		var goes: Callable = func() -> bool: return riders.all(func(man: UnitBase) -> bool: return man.current_state == UnitBase.State.MOVING)
		expect(await step_until(goes, 3.0) != picked, "healed after their rest, picked %s: they %s" % [picked, "leave" if picked else "stay"])
		remove(riders)
	main.rally_mode.set_mode(RallyMode.Mode.TOWN)
	remove(army)


## Loaded in the middle of a way around, they are led on. Last: the match is new.
func _saved_on_the_way() -> void:
	var from: Vector2i = _home + Vector2i(28, -28)
	var way: Array[Vector2i] = map.get_movement_path(from, _home + Vector2i(4, -4))
	var foe: UnitBase = _still(place(T.INFANTRY, 1, map.tile_to_world(way[way.size() / 2])))
	place(T.SCOUT, 0, foe.global_position + Vector2(30, 0))
	var hurt: UnitBase = place(T.INFANTRY, 0, map.tile_to_world(from))
	hurt.hp = hurt.max_hp * 0.3
	await step_until(func() -> bool: return map.is_entity_visible_to_player(foe, 0), 3.0)
	await look_at_place(hurt.global_position)
	(main.deck_orders.handlers[&"army"] as ArmyOrders)._save_hurt()
	await step(1.0)
	await save_and_reload()
	for other: UnitBase in main._player_units[1]:
		_still(other)
	var men: Array = main._player_units[0].filter(func(unit: UnitBase) -> bool: return unit.is_resting)
	expect(men.size() == 1 and Garrison.tile_distance(tc, men[0].move_target) > Garrison.HOME_HEAL_RADIUS_TILES, "he is not on a way around")
	expect(await step_until(func() -> bool: return Garrison.tile_distance(tc, men[0].global_position) <= Garrison.HOME_HEAL_RADIUS_TILES, 60.0), "loaded, he does not get home")


# --- Helpers ---

func _still(unit: UnitBase) -> UnitBase:
	unit.set_process(false)
	unit.set_physics_process(false)
	unit.speed = 0.0
	unit.damage = 0.01
	return unit


func _their_house(tile: Vector2i) -> BuildingBase:
	var house: BuildingBase = main._spawn_building(B.HOUSE, 1, tile)
	house.complete_instantly()
	house.max_hp = 90000.0
	house.hp = 90000.0
	return house


func _raze(building: BuildingBase) -> void:
	building.take_damage(building.max_hp * 10.0)


func _group(type: int, count: int, tile: Vector2i, owner: int = 0) -> Array[Node2D]:
	var men: Array[Node2D] = []
	for ring: int in 8:
		for y: int in range(-ring, ring + 1):
			for x: int in range(-ring, ring + 1):
				if maxi(absi(x), absi(y)) == ring and men.size() < count and map.is_tile_walkable(tile + Vector2i(x, y)):
					men.append(place(type, owner, map.tile_to_world(tile + Vector2i(x, y))))
	return men
