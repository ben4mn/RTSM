extends "res://tools/deck_fixture.gd"
## Orders without buttons for them: Army takes the whole group, a tap behind a
## fight pulls everybody back, and the town answers while the army is away.

const T := UnitData.UnitType
const S := UnitBase.State

var _sel: SelectionManager


func _init() -> void:
	speed = 1.0


func run_cases() -> void:
	case_name = "deck_orders_calm"
	_sel = map.selection_mgr
	await _test_whole_group()
	_test_away()
	await _test_pull_back()
	await _test_other_ways_back()
	await _test_town_answers()
	await _test_fight_elsewhere()


func _test_whole_group() -> void:
	# A row that starts on the screen and leaves it on the left, one step of
	# seven tiles after the other, and a second group far away.
	var middle: Vector2 = _field()
	await look_at_place(middle)
	var edge: float = world_of(Vector2.ZERO).x
	var step: float = 7.0 / sqrt(2.0) * MapData.TILE_WIDTH
	var row: Array[Node2D] = []
	for index: int in 4:
		row.append(place(T.ARCHER, 0, Vector2(edge + 60.0 - index * step, middle.y)))
	row.append(place(T.INFANTRY, 0, middle))
	row[1].hp = row[1].max_hp * 0.2
	var resting: UnitBase = place(T.INFANTRY, 0, Vector2(edge - 40.0, middle.y))
	(main.get_node("Resting") as Resting).rest([resting], tc)
	var far: UnitBase = place(T.INFANTRY, 0, Vector2(edge + 60.0 - 6 * step, middle.y))
	main.deck_orders.refresh()
	tap(&"army:all")
	expect(_same(_sel.selected, row), "Army takes the group and nobody else, took %d of %d" % [_sel.selected.size(), row.size()])
	# A row of four steps is a group, but not one place.
	expect(line() == "2 here, 3 elsewhere.", "the row is far from being together: '%s'" % line())
	await wait(0.15)
	tap(&"army:archer")
	expect(_same(_sel.selected, row.slice(0, 4)), "Archers takes those of the group, took %d" % _sel.selected.size())
	expect(snap()["army"]["hurt"] == 1 and card(&"army:hurt").badge == "1", "the hurt man of the group is counted: %s" % card(&"army:hurt").badge)
	remove([far])
	await look_at_place(middle)
	tap(&"army:all")
	expect(not line().contains("Hold Army"), "there is no second group: '%s'" % line())
	# Three men at the Sacred Site stay there from a minute before it opens, however
	# near the group stands.
	remove([row.pop_at(4)])
	var site: Node2D = map.sacred_site
	var clock: float = GameManager.game_time
	GameManager.game_time = site.victory_wake_time - 30.0
	var ring: float = site.get_capture_radius_world()
	row[0].global_position = site.global_position + Vector2(-ring - 40.0, 0)
	for index: int in range(1, 4):
		row[index].global_position = site.global_position + Vector2(-ring * 0.7, index * 4.0)
	# He stands beside the pad, they under it.
	var beside: Vector2 = Vector2((deck.geometry["pad"] as Rect2).position.x - 15.0, 300.0) - get_viewport().get_visible_rect().get_center()
	await look_at_place(row[0].global_position - beside / map.camera.zoom.x)
	for turn: int in 2:
		row.append(place(T.INFANTRY, 0, row[0].global_position + Vector2(-20 - turn * 20, 0)))
	main.deck_orders.refresh()
	tap(&"army:all")
	expect(_same(_sel.selected, [row[0], row[4], row[5]]), "guards out of view joined the group: %d" % _sel.selected.size())
	GameManager.game_time = clock
	remove(row + ([resting] as Array[Node2D]))


## The enemies stand five tiles east of the soldiers, home lies south.
func _test_away() -> void:
	for row: Array in [[Vector2(-2, 0), true], [Vector2(-0.5, -5), false], [Vector2(-3, 5), true], [Vector2(0.5, 9), false], [Vector2(0, -9), false],
			[Vector2(4, 0), false], [Vector2(20, 0), false], [Vector2(-20, 3), true]]:
		expect(PullBack.is_away(_world(Vector2(30, 30)), _world(Vector2(35, 30)), _world(Vector2(30, 60)), _world(Vector2(30, 30) + row[0])) == row[1],
			"a place %s tiles from the soldiers leads away: %s" % [row[0], not row[1]])
	# Mixed up with them, wherever their middle is by chance: back is where home is.
	for foe: Vector2 in [Vector2(0, 0), Vector2(0.5, 0), Vector2(0, 0.7), Vector2(-0.6, 0)]:
		for row: Array in [[Vector2(0, 6), true], [Vector2(2, 6), true], [Vector2(-2, 6), true], [Vector2(0, -6), false], [Vector2(2, -6), false]]:
			expect(PullBack.is_away(_world(Vector2(30, 30)), _world(Vector2(30, 30) + foe), _world(Vector2(30, 60)), _world(Vector2(30, 30) + row[0])) == row[1],
				"in a melee with the enemies at %s a place at %s leads away: %s" % [foe, row[0], not row[1]])
	expect(PullBack.is_away(_world(Vector2(30, 30)), _world(Vector2(35, 30)), Vector2.INF, _world(Vector2(25, 30))), "without a town there is no way back")


## On the ground, in tiles.
func _from(middle: Vector2, place: Vector2) -> Vector2:
	return FieldOrders.on_ground(place - middle).snapped(Vector2(0.1, 0.1))


func _world(tile: Vector2) -> Vector2:
	return Vector2((tile.x - tile.y) * MapData.TILE_WIDTH, (tile.x + tile.y) * MapData.TILE_HEIGHT) * 0.5


## 8 Warriors and 6 Archers against 8 and 7.
func _test_pull_back() -> void:
	var middle: Vector2 = _field()
	await look_at_place(middle)
	var mine: Array[Node2D] = _line(0, middle - Vector2(50, 0), -1)
	var theirs: Array[Node2D] = _line(1, middle + Vector2(50, 0), 1)
	theirs.append(place(T.ARCHER, 1, middle + Vector2(140, 0)))
	await frames(3)
	snap()
	tap(&"army:all")
	tap_at(screen_of(theirs[0].get_visual_position()))
	await step(2.5)
	mine = _alive(mine)
	theirs = _alive(theirs)
	expect(mine.any(func(unit: UnitBase) -> bool: return unit.current_state == S.ATTACKING), "the staged fight does not start")
	# To the side they still fight.
	tap_at(screen_of(_middle(mine) + Vector2(40, -75)))
	expect(_all(mine, func(unit: UnitBase) -> bool: return unit.attack_move or unit.current_state == S.ATTACKING), "a tap to the side pulls them back")
	_sel.attack_command.emit(theirs[0])
	await step(0.5)
	mine = _alive(mine)
	var goal: Vector2 = _middle(mine) - Vector2(190, 0)
	var from: Vector2 = _middle(mine)
	tap_at(screen_of(goal))
	expect(_all(mine, _runs), "a tap behind them: %d of %d run; from their middle, in tiles, the tap was at %s and the enemies are at %s" % [mine.filter(_runs).size(), mine.size(),
		_from(from, goal), _alive(theirs).map(func(foe: Node2D) -> Vector2: return _from(from, foe.global_position))])
	expect(line() == "%d run and do not fight." % _sel.selected.size(), "the line says '%s'" % line())
	var stayed: int = 0
	for turn: int in 8:
		await step(0.25)
		stayed += _alive(mine).filter(func(unit: UnitBase) -> bool: return unit.current_state == S.ATTACKING and unit.global_position.distance_to(goal) > 120.0).size()
	mine = _alive(mine)
	expect(stayed == 0, "%d times somebody stopped to fight on the way" % stayed)
	expect(_middle(mine).x < from.x - 40.0, "they did not get away: %s to %s" % [from, _middle(mine)])
	# One tap turns them round.
	theirs = _alive(theirs)
	tap_at(screen_of(theirs[0].get_visual_position()))
	expect(_all(mine, func(unit: UnitBase) -> bool: return unit.current_state == S.ATTACKING and not unit._told_to_run), "a tap on an enemy does not turn them round: '%s', he was at %s of the screen, they at %s, %d of them picked" % [line(),
		screen_of(theirs[0].get_visual_position()), mine.map(func(unit: Node2D) -> Vector2: return screen_of(unit.get_visual_position())), _sel.selected.size()])
	# Ahead is march and fight.
	tap_at(screen_of(_middle(theirs) + Vector2(100, 20)))
	expect(not mine.any(_runs), "a tap ahead makes them run")
	remove(_alive(mine) + _alive(theirs))
	# Arrived, he stands and defends himself.
	var man: UnitBase = place(T.INFANTRY, 0, middle)
	var hunter: UnitBase = place(T.INFANTRY, 1, middle + Vector2(30, 0))
	hunter.max_hp = 9999.0
	hunter.hp = 9999.0
	_sel.select_single(man)
	man.command_attack(hunter)
	hunter.command_attack(man)
	await step(1.0)
	tap_at(screen_of(middle - Vector2(200, 0)))
	expect(_runs(man), "one man does not run")
	expect(await step_until(func() -> bool: return man.current_state != S.MOVING, 8.0), "he never arrives")
	expect(man.global_position.distance_to(middle - Vector2(200, 0)) < 50.0, "he stopped on the way")
	expect(await step_until(func() -> bool: return man.current_state == S.ATTACKING and man.attack_target == hunter, 4.0), "arrived, he does not defend himself")
	remove([man, hunter])
	# Nobody near and nobody hit: a tap behind is an ordinary march.
	var calm: UnitBase = place(T.INFANTRY, 0, middle)
	_sel.select_single(calm)
	tap_at(screen_of(middle - Vector2(200, 0)))
	expect(calm.attack_move, "without a fight he runs")
	remove([calm])


func _test_other_ways_back() -> void:
	var middle: Vector2 = _field()
	await look_at_place(middle)
	var men: Array[Node2D] = [place(T.INFANTRY, 0, middle), place(T.INFANTRY, 0, middle + Vector2(0, 20)), place(T.ARCHER, 0, middle - Vector2(40, 0))]
	var enemy: UnitBase = place(T.INFANTRY, 1, middle + Vector2(60, 0))
	var second: UnitBase = place(T.INFANTRY, 1, middle + Vector2(60, 20))
	# Somebody who is still on his way does not count as the middle of the fight.
	var late: UnitBase = place(T.INFANTRY, 0, middle - Vector2(500, 0))
	await frames(3)
	snap()
	tap(&"army:all")
	await wait(0.15)
	await drag_card(&"army:infantry", screen_of(middle - Vector2(200, 0)))
	expect(_all([men[0], men[1]], _runs), "a type dropped behind the fight does not pull back")
	_stop(men)
	_sel.select_many(men + ([late] as Array[Node2D]))
	tap_at(screen_of(middle - Vector2(200, 0)))
	expect(_all(men, _runs), "one who is far behind keeps the others in the fight")
	_stop(men)
	await drag_card(&"army:infantry", screen_of(middle + Vector2(150, 40)))
	expect(not men[0].current_state == S.IDLE and not _runs(men[0]), "a type dropped ahead runs")
	# They have closed round him, and he stands on the side of their home.
	_stop(men)
	enemy.global_position = middle - Vector2(12, 0)
	enemy.command_stop()
	_sel.select_many(men)
	tap_at(screen_of(middle - Vector2(200, 0)))
	expect(_all(men, _runs), "in a melee a tap towards home does not pull back")
	remove(men + ([enemy, second, late] as Array[Node2D]))


func _test_town_answers() -> void:
	var men: Array[Node2D] = [place(T.INFANTRY, 0, _field()), place(T.INFANTRY, 0, _field() + Vector2(30, 0))]
	var guard: UnitBase = place(T.INFANTRY, 0, tc.global_position + Vector2(150, 60))
	guard.command_stop()
	await look_at_place(tc.global_position)
	var house: Vector2 = screen_of(tc.global_position + Vector2(0, -20))
	_sel.select_many(men)
	tap_at(house)
	expect(_sel.selected.is_empty() and _all(men, func(unit: UnitBase) -> bool: return unit.attack_move), "the own town is not ground for soldiers in the hand: %s" % [_sel.selected])
	_stop(men)
	await wait(0.8)
	tap_at(house)
	expect(_sel.selected == [tc], "the town does not answer with nobody in the hand: %s" % [_sel.selected])
	_sel.select_many(men)
	tap_at(screen_of(guard.get_visual_position()))
	expect(_sel.selected == [guard] and _idle(men), "a soldier at home does not answer: %s" % [_sel.selected])
	var worker: Villager = place(T.VILLAGER, 0, tc.global_position + Vector2(-150, 60))
	worker.command_stop()
	await frames(3)
	_sel.select_many(men)
	tap_at(screen_of(worker.get_visual_position()))
	expect(_sel.selected == [worker] and _idle(men), "a villager does not answer: %s" % [_sel.selected])
	_sel.select_many(men)
	tap_at(open_ground())
	expect(_sel.selected.is_empty() and _all(men, func(unit: UnitBase) -> bool: return unit.attack_move), "plain ground is no order any more")
	# One of them in view and an enemy too, and the town is ground again.
	var foe: UnitBase = place(T.INFANTRY, 1, tc.global_position + Vector2(-190, 90))
	foe.set_process(false)
	await frames(3)
	_stop(men)
	_sel.select_many(men + ([guard] as Array[Node2D]))
	tap_at(house)
	expect(_sel.selected.size() == 3 and guard.current_state == S.MOVING, "with one of them in view the town must stay ground")
	remove(men + ([guard, worker, foe] as Array[Node2D]))


## Two of five skirmish far away: an order for all five is still a march. And
## the men who hold the site are counted while you look at them, and send for
## more by a tap on its middle although one of them stands there.
func _test_fight_elsewhere() -> void:
	var middle: Vector2 = _field()
	var men: Array[Node2D] = [place(T.INFANTRY, 0, middle), place(T.INFANTRY, 0, middle + Vector2(0, 20))]
	var enemy: UnitBase = place(T.INFANTRY, 1, middle + Vector2(70, 0))
	for index: int in 3:
		men.append(place(T.INFANTRY, 0, tc.global_position + Vector2(130, 60 + index * 20)))
	await look_at_place(tc.global_position)
	_stop(men)
	enemy.command_stop()
	_sel.select_many(men)
	tap_at(open_ground())
	expect(men[4].attack_move, "a skirmish far away makes everybody run")
	remove([enemy])
	var site: Node2D = map.sacred_site
	var guard: UnitBase = place(T.INFANTRY, 0, site.global_position)
	for index: int in 2:
		men.append(place(T.INFANTRY, 0, site.global_position + Vector2(20 + index * 20, 0)))
	guard.command_stop()
	_stop(men)
	await look_at_place(site.global_position)
	main.deck_orders.refresh()
	expect(card(&"army:all").badge == "3", "a tap takes the guards you see: %s" % card(&"army:all").badge)
	men.resize(5)
	_sel.select_many(men)
	tap_at(screen_of(site.global_position))
	expect(_sel.selected.is_empty() and men[4].attack_move, "a tap on the site picks the guard instead of sending help")
	remove(men + ([guard] as Array[Node2D]))


# --- Helpers ---

## Open ground far from both towns, with room to the left and the right.
func _field() -> Vector2:
	var home: Vector2i = map.world_to_tile(tc.global_position)
	for far: int in range(16, 40, 2):
		for side: int in range(-14, 15, 2):
			var tile: Vector2i = home + Vector2i(far + side, -far + side)
			var clear: bool = true
			for x: int in range(-7, 8):
				for y: int in range(-2, 3):
					clear = clear and map.is_tile_walkable(tile + Vector2i(x + y, -x + y))
			if clear and FieldOrders.tiles_between(map.tile_to_world(tile), map.sacred_site.global_position) > 14.0:
				return map.tile_to_world(tile)
	expect(false, "no open field")
	return tc.global_position


func _line(owner: int, front: Vector2, side: int) -> Array[Node2D]:
	var men: Array[Node2D] = []
	for index: int in 8:
		men.append(place(T.INFANTRY, owner, front + Vector2(floori(index / 4.0) * 24 * side, index % 4 * 22 - 33)))
	for index: int in 6:
		men.append(place(T.ARCHER, owner, front + Vector2((56 + floori(index / 3.0) * 22) * side, index % 3 * 24 - 24)))
	return men


func _runs(unit: UnitBase) -> bool:
	return unit.current_state == S.MOVING and not unit.attack_move and unit._force_move_active


func _idle(units: Array) -> bool:
	return _all(units, func(unit: UnitBase) -> bool: return unit.current_state == S.IDLE)


func _alive(units: Array) -> Array[Node2D]:
	var living: Array[Node2D] = []
	for unit: Variant in units:
		if is_instance_valid(unit) and unit.current_state != S.DEAD:
			living.append(unit)
	return living


func _middle(units: Array) -> Vector2:
	return units.reduce(func(sum: Vector2, unit: Node2D) -> Vector2: return sum + unit.global_position, Vector2.ZERO) / units.size()


func _stop(units: Array) -> void:
	for unit: UnitBase in units:
		unit.command_stop()


func _all(units: Array, test: Callable) -> bool:
	return not units.is_empty() and units.all(test)


func _same(some: Array, others: Array) -> bool:
	return some.size() == others.size() and some.all(func(unit: Variant) -> bool: return unit in others)
