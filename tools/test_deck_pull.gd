extends "res://tools/deck_fixture.gd"
## A short pull up or down from a place on the map, at the size the owner plays
## in: up is "attack all the way there", down is "run there". A finger that rests is
## "there next". Everything else stays a tap or a look round.

const T := UnitData.UnitType
const S := UnitBase.State
const UP := Vector2(4, -60)
const DOWN := Vector2(-5, 60)

var _sel: SelectionManager


func _init() -> void:
	screen = Vector2i(867, 669)
	speed = 3.0


func run_cases() -> void:
	case_name = "deck_pull"
	_sel = map.selection_mgr
	await _test_one_pull()
	await _test_not_a_pull()
	await _test_enemies()
	await _test_army_goes_together()
	await _test_waits_for_the_fight()
	await _test_two_thumbs()
	await _test_scout()
	await _test_server()
	await _test_after_a_save()


func _test_one_pull() -> void:
	var middle: Vector2 = _field()
	await look_at_place(middle)
	var man: UnitBase = place(T.INFANTRY, 0, middle - Vector2(190, 0))
	var camera: Vector2 = map.camera.position
	_sel.select_single(man)
	var spot: Vector2 = screen_of(middle + Vector2(60, 0))
	var goal: Vector2 = world_of(spot)
	# While he pulls, a small plate says what it is.
	touch(0, spot, true)
	expect(_marks().plate_shown() == "", "a resting finger already says '%s'" % _marks().plate_shown())
	move(0, spot, spot + UP * 0.5)
	expect(_marks().plate_shown() == "Attack", "a pull up says '%s'" % _marks().plate_shown())
	move(0, spot + UP * 0.5, spot + DOWN)
	expect(_marks().plate_shown() == "Run", "a pull down says '%s'" % _marks().plate_shown())
	move(0, spot + DOWN, spot + Vector2(80, 0))
	expect(_marks().plate_shown() == "", "a look round says '%s'" % _marks().plate_shown())
	move(0, spot + Vector2(80, 0), spot + UP)
	expect(map.camera.position != camera, "the map does not follow the finger")
	touch(0, spot + UP, false)
	expect(man.current_state == S.MOVING and man.attack_move and man.queued_orders.is_empty(), "an idle man does not set out at once")
	expect(man.move_target.distance_to(goal) < 60.0, "he goes %.0f away from where the pull began" % man.move_target.distance_to(goal))
	expect(line() == "1 attacks all the way." and _sel.selected.is_empty(), "the line says '%s'" % line())
	await wait(0.4)
	expect(map.camera.position.distance_to(camera) < 1.0, "the view did not spring back: %s" % (map.camera.position - camera))
	# On his way: a second place comes after the first.
	var other: Vector2 = spot + Vector2(-20, 90)
	var other_world: Vector2 = world_of(other)
	_sel.select_single(man)
	await rest(other)
	expect(man.queued_orders.size() == 1 and man.move_target.distance_to(goal) < 60.0, "a rest on the way must wait: %s" % [man.queued_orders])
	# Nobody is in the hand any more: it means those who have just left it.
	expect(_sel.selected.is_empty(), "he stays in the hand")
	await rest(other + Vector2(3, 2))
	expect(man.queued_orders.size() == 1, "the same place twice is one order, has %d" % man.queued_orders.size())
	expect(await step_until(func() -> bool: return man.queued_orders.is_empty(), 12.0), "he never goes on")
	expect(man.move_target.distance_to(other_world) < 60.0 and man.attack_move, "he goes on to the wrong place")
	# A tap replaces it all, a pull down makes him run.
	await wait(0.3)
	pull(spot, UP)
	_sel.select_single(man)
	tap_at(other)
	expect(man.queued_orders.is_empty() and man.attack_move, "a tap must replace what comes next")
	var back: Vector2 = spot + Vector2(-150, 0)
	goal = world_of(back)
	_sel.select_single(man)
	pull(back, DOWN)
	expect(_runs(man) and man.move_target.distance_to(goal) < 60.0, "a pull down does not make him run")
	expect(line() == "1 runs and does not fight.", "the line says '%s'" % line())
	# Reduced motion: the view is back at once.
	await wait(0.4)
	GameManager.reduced_motion = true
	camera = map.camera.position
	_sel.select_single(man)
	pull(spot, DOWN)
	await frames(2)
	expect(map.camera.position == camera, "with reduced motion the view must jump back")
	GameManager.reduced_motion = false
	remove([man])


func _test_not_a_pull() -> void:
	var middle: Vector2 = _field()
	await look_at_place(middle)
	var man: UnitBase = place(T.INFANTRY, 0, middle)
	var spot: Vector2 = open_ground()
	var idle: Callable = func() -> bool: return man.current_state == S.IDLE and man.queued_orders.is_empty()
	# Nobody picked, or a villager: the map moves and stays there.
	for worker: bool in [false, true]:
		var who: UnitBase = place(T.VILLAGER, 0, middle + Vector2(40, 0)) if worker else null
		_sel.deselect_all()
		if worker:
			who.command_stop()
			_sel.select_single(who)
		var camera: Vector2 = map.camera.position
		pull(spot, UP)
		await wait(0.3)
		expect(map.camera.position.distance_to(camera) > 20.0 and idle.call(), "with %s picked a pull must only move the map" % ("a villager" if worker else "nobody"))
		if worker:
			expect(who.current_state == S.IDLE, "a pull sent the villager")
			remove([who])
	_sel.select_single(man)
	for stroke: Vector2 in [Vector2(70, 10), Vector2(50, 55), Vector2(-172, -76), Vector2(0, -180), Vector2(10, 200)]:
		await look_at_place(middle)
		var camera: Vector2 = map.camera.position
		pull(spot, stroke)
		await wait(0.2)
		expect(idle.call() and map.camera.position.distance_to(camera) > 20.0, "a stroke of %s is an order or sprang back" % stroke)
	# Slow is a look round.
	await look_at_place(middle)
	touch(0, spot, true)
	move(0, spot, spot + UP * 0.5)
	await wait(0.5)
	expect(_marks().plate_shown() == "", "the plate stays when it is too late")
	move(0, spot + UP * 0.5, spot + UP)
	touch(0, spot + UP, false)
	expect(idle.call(), "a slow look round is an order")
	# A second finger is a pinch.
	await look_at_place(middle)
	touch(0, spot, true)
	move(0, spot, spot + UP * 0.5)
	touch(1, spot + Vector2(120, 0), true)
	touch(1, spot + Vector2(120, 0), false)
	touch(0, spot + UP, false)
	expect(idle.call() and _marks().plate_shown() == "", "a pinch is an order")
	# A tap that slipped is a tap, right where it began.
	await look_at_place(middle)
	var goal: Vector2 = world_of(spot)
	pull(spot, Vector2(17, -8))
	expect(man.attack_move and man.move_target.distance_to(goal) < 60.0 and _sel.selected.is_empty(), "a slipped tap is lost")
	man.command_stop()
	_sel.deselect_all()
	await wait(0.3)
	pull(screen_of(man.get_visual_position()), Vector2(-15, 10))
	expect(_sel.selected == [man], "a slipped tap does not pick him: %s" % [_sel.selected])
	# It rested first: a pull may be slow. With people in it, it is a box.
	await look_at_place(middle)
	touch(0, spot, true)
	await wait(0.4)
	move(0, spot, spot + UP * 0.5)
	await wait(0.6)
	move(0, spot + UP * 0.5, spot + UP)
	expect(_marks().plate_shown() == "Attack", "a slow thumb gets no plate")
	touch(0, spot + UP, false)
	expect(man.attack_move, "a slow thumb gets no order")
	man.command_stop()
	_sel.select_single(man)
	var friend: UnitBase = place(T.INFANTRY, 0, world_of(spot + UP * 0.5))
	friend.command_stop()
	touch(0, spot + Vector2(-12, 0), true)
	await wait(0.4)
	move(0, spot + Vector2(-12, 0), spot + Vector2(12, -64))
	touch(0, spot + Vector2(12, -64), false)
	expect(_sel.selected == [friend] and idle.call(), "a box with people in it became an order: %s" % [_sel.selected])
	remove([man, friend])


func _test_enemies() -> void:
	var middle: Vector2 = _field()
	await look_at_place(middle)
	var man: UnitBase = place(T.INFANTRY, 0, middle)
	var foes: Array[Node2D] = []
	for index: int in 2:
		var foe: UnitBase = place(T.VILLAGER, 1, middle + Vector2(70, -40 + index * 80))
		foe.command_stop()
		foes.append(foe)
	await frames(3)
	_sel.select_single(man)
	tap_at(screen_of(foes[0].get_visual_position()))
	expect(man.attack_target == foes[0], "the tap does not attack")
	await rest(screen_of(foes[1].get_visual_position()))
	expect(man.attack_target == foes[0] and man.queued_orders.size() == 1 and man.queued_orders[0]["kind"] == "attack", "a rest on an enemy is not the next attack: %s" % [man.queued_orders])
	expect(line() == "Next: the Villager.", "the line says '%s'" % line())
	foes[0].take_damage(9999.0)
	expect(await step_until(func() -> bool: return man.attack_target == foes[1], 3.0), "he does not turn to the next enemy")
	# Down on the enemy he is at grips with: nobody runs into him.
	await wait(0.3)
	pull(screen_of(foes[1].get_visual_position()), DOWN)
	var nearer: float = FieldOrders.tiles_between(man.global_position, tc.global_position) - FieldOrders.tiles_between(man.move_target, tc.global_position)
	expect(_runs(man) and nearer > 4.0, "a pull down on the enemy makes him run %.1f tiles nearer to the town" % nearer)
	man.command_stop()
	# The next enemy is gone when his turn comes: on to where he stood.
	var stood: Vector2 = foes[1].global_position
	man.global_position = middle - Vector2(60, 0)
	_sel.select_single(man)
	tap_at(screen_of(middle - Vector2(150, 0)))
	await rest(screen_of(foes[1].get_visual_position()))
	remove([foes[1]])
	_sel.select_single(man)
	expect(await step_until(func() -> bool: return man.queued_orders.is_empty(), 12.0) and man.attack_move and man.move_target.distance_to(stood) < 60.0, "he does not march to where the enemy stood")
	remove([man])


## Riders are twice as quick as Warriors. The second leg starts as one group.
func _test_army_goes_together() -> void:
	var middle: Vector2 = _field()
	await look_at_place(middle)
	var men: Array[Node2D] = []
	for index: int in 4:
		men.append(place(T.INFANTRY, 0, middle + Vector2(-170, index * 22 - 33)))
		men.append(place(T.CAVALRY, 0, middle + Vector2(-100, index * 22 - 33)))
		men.append(place(T.ARCHER, 0, middle + Vector2(-210, index * 22 - 33)))
	await frames(3)
	_sel.select_many(men)
	var first: Vector2 = middle + Vector2(60, 0)
	var second: Vector2 = middle + Vector2(60, 100)
	# They run there each at his own speed, and still go on together.
	pull(screen_of(first), DOWN)
	expect(men.all(_runs), "not all run")
	await wait(0.3)
	await rest(screen_of(second))
	expect(men.all(func(unit: UnitBase) -> bool: return unit.queued_orders.size() == 1), "not all wait with the order")
	expect(await step_until(func() -> bool: return men.any(func(unit: UnitBase) -> bool: return unit.queued_orders.is_empty()), 20.0), "nobody sets out")
	expect(men.all(func(unit: UnitBase) -> bool: return unit.queued_orders.is_empty()), "%d of 12 set out alone" % men.filter(func(unit: UnitBase) -> bool: return unit.queued_orders.is_empty()).size())
	expect(men.all(func(unit: UnitBase) -> bool: return unit.attack_move and not unit._told_to_run and unit.move_target.distance_to(second) < 150.0), "the second leg is not march and fight for all")
	var goals: Array = men.map(func(unit: UnitBase) -> Vector2: return unit.move_target.round())
	expect(goals.all(func(goal: Vector2) -> bool: return goals.count(goal) == 1), "two of them share one place")
	expect(await step_until(func() -> bool: return men.all(func(unit: UnitBase) -> bool: return unit.current_state == S.IDLE), 20.0), "they never arrive")
	# One of them far away does not hold up those who stand idle.
	men[0].global_position = middle + Vector2(-400, 0)
	men[0].command_move(second)
	await wait(0.3)
	_sel.select_many(men)
	await rest(screen_of(first))
	expect(men.slice(1).all(func(unit: UnitBase) -> bool: return unit.current_state == S.MOVING), "idle men wait for one who is far away")
	expect(men[0].queued_orders.size() == 1 and await step_until(func() -> bool: return men[0].queued_orders.is_empty(), 25.0) and men[0].move_target.distance_to(first) < 150.0, "the late one never comes after")
	remove(men)


func _test_waits_for_the_fight() -> void:
	var middle: Vector2 = _field()
	await look_at_place(middle)
	var men: Array[Node2D] = [place(T.INFANTRY, 0, middle), place(T.INFANTRY, 0, middle + Vector2(0, 24)), place(T.ARCHER, 0, middle - Vector2(30, 0))]
	var foe: UnitBase = place(T.INFANTRY, 1, middle + Vector2(40, 0))
	for unit: UnitBase in men + ([foe] as Array[Node2D]):
		unit.max_hp = 9999.0
		unit.hp = 9999.0
	await frames(3)
	_sel.select_many(men)
	tap_at(screen_of(foe.get_visual_position()))
	await rest(screen_of(middle + Vector2(-130, 60)))
	await step(4.0)
	expect(men.all(func(unit: UnitBase) -> bool: return unit.attack_target == foe and unit.queued_orders.size() == 1), "they leave the fight they are in")
	# One of them has lost his enemy: he helps, and does not walk off alone.
	men[0].command_stop()
	_sel.select_single(men[0])
	await wait(0.3)
	_sel.select_many(men)
	await rest(screen_of(middle + Vector2(-130, 60)))
	expect(not men[0].attack_move, "one of them leaves the others in the fight")
	foe.hp = 1.0
	expect(await step_until(func() -> bool: return not is_instance_valid(foe) or foe.current_state == S.DEAD, 5.0), "the enemy does not die")
	expect(await step_until(func() -> bool: return men.all(func(unit: UnitBase) -> bool: return unit.queued_orders.is_empty() and unit.attack_move), 1.0), "after the fight they do not go on together")
	remove(men)


## The left thumb is still on Army while the right one pulls.
func _test_two_thumbs() -> void:
	var middle: Vector2 = _field()
	await look_at_place(middle)
	var men: Array[Node2D] = [place(T.INFANTRY, 0, middle), place(T.ARCHER, 0, middle + Vector2(0, 24))]
	_sel.deselect_all()
	await frames(3)
	snap()
	var spot: Vector2 = open_ground()
	touch(0, center(&"army:all"), true)
	await frames(2)
	pull(spot, DOWN, 1)
	await frames(2)
	touch(0, center(&"army:all"), false)
	expect(_sel.selected.is_empty() and men.all(_runs), "Army held and a pull: %d picked, %d run" % [_sel.selected.size(), men.filter(_runs).size()])
	# One type under the left thumb.
	for unit: UnitBase in men:
		unit.command_stop()
	await wait(0.3)
	snap()
	touch(0, center(&"army:archer"), true)
	await frames(2)
	pull(spot, UP, 1)
	await frames(2)
	touch(0, center(&"army:archer"), false)
	expect(men[1].attack_move and men[0].current_state == S.IDLE, "a pull with Archers held is an order for the Archers")
	remove(men)


func _test_scout() -> void:
	var middle: Vector2 = _field()
	await look_at_place(middle)
	var scout: UnitBase = place(T.SCOUT, 0, middle)
	_sel.select_single(scout)
	expect(line() == "Scout picked. Tap a place or the small map.", "the line says '%s'" % line())
	var spot: Vector2 = open_ground()
	pull(spot, UP)
	pull(spot + Vector2(-60, 40), UP)
	pull(spot + Vector2(60, 60), UP)
	expect(scout.queued_orders.size() == 2, "a Scout's pull up adds a stop, has %d" % scout.queued_orders.size())
	expect(await step_until(func() -> bool: return scout.queued_orders.is_empty() and scout.current_state == S.IDLE, 20.0), "he does not go round")
	remove([scout])


## What the match server makes of it, for both players.
func _test_server() -> void:
	var middle: Vector2 = _field()
	var men: Array[Node2D] = [place(T.INFANTRY, 0, middle), place(T.ARCHER, 0, middle + Vector2(0, 24))]
	var foe: UnitBase = place(T.INFANTRY, 1, middle + Vector2(70, 40))
	foe.command_stop()
	await look_at_place(middle)
	await frames(3)
	var server: Node = load("res://scripts/network/network_match.gd").new()
	add_child(server)
	server.main = main
	server.game_map = map
	server._register_server_entities()
	var ids: Array = men.map(func(unit: UnitBase) -> int: return NetworkSession.entity_id(unit))
	var first: Vector2 = middle + Vector2(-100, 0)
	var second: Vector2 = middle + Vector2(-60, 70)
	expect(server.execute_command(0, {"command": "move", "ids": ids, "position": [first.x, first.y]}) == "", "the server refuses a run")
	expect(server.execute_command(0, {"command": "queue_move", "ids": ids, "position": [second.x, second.y]}) == "", "the server refuses the next place")
	expect(server.execute_command(0, {"command": "queue_attack", "ids": ids, "target": NetworkSession.entity_id(foe)}) == "", "the server refuses the next enemy")
	expect(men.all(func(unit: UnitBase) -> bool: return unit.queued_orders.size() == 2 and unit.current_state == S.MOVING), "two orders wait on the server: %s" % [men[0].queued_orders])
	var shown: Array = server._serialize_orders(men[0].queued_orders)
	expect(shown.size() == 2 and shown[0]["kind"] == "march" and Vector2(shown[1]["position"][0], shown[1]["position"][1]).distance_to(foe.global_position) < 1.0, "the player is not shown both: %s" % [shown])
	expect(server.execute_command(0, {"command": "queue_move", "ids": ids, "position": [90000.0, 0.0]}) != "", "a place off the map is accepted")
	expect(server.execute_command(1, {"command": "queue_move", "ids": ids, "position": [first.x, first.y]}) != "", "the other player commands them")
	expect(server.execute_command(0, {"command": "queue_attack", "ids": ids, "target": ids[0]}) != "", "their own man is the next enemy")
	expect(await step_until(func() -> bool: return men.all(func(unit: UnitBase) -> bool: return unit.attack_target == foe), 15.0), "on the server they do not come to the enemy")
	server.free()
	remove(men + ([foe] as Array[Node2D]))


func _test_after_a_save() -> void:
	var middle: Vector2 = _field()
	await look_at_place(middle)
	var men: Array[Node2D] = [place(T.INFANTRY, 0, middle), place(T.CAVALRY, 0, middle + Vector2(0, 24))]
	var foe: UnitBase = place(T.VILLAGER, 1, middle + Vector2(150, 60))
	foe.command_stop()
	await frames(3)
	_sel.select_many(men)
	tap_at(screen_of(middle + Vector2(-90, 0)))
	await rest(screen_of(middle + Vector2(20, 60)))
	await rest(screen_of(foe.get_visual_position()))
	expect(men.all(func(unit: UnitBase) -> bool: return unit.queued_orders.size() == 2), "two orders wait: %s" % [men[0].queued_orders])
	await save_and_reload()
	_sel = map.selection_mgr
	men.assign(main._player_units[0].filter(func(unit: UnitBase) -> bool: return unit.unit_type in [T.INFANTRY, T.CAVALRY]))
	expect(men.size() == 2 and men.all(func(unit: UnitBase) -> bool: return unit.queued_orders.size() == 2), "the orders are not in the save")
	var left: Array = main._player_units[1].filter(func(unit: UnitBase) -> bool: return unit.global_position.distance_to(middle + Vector2(150, 60)) < 40.0)
	expect(left.size() == 1 and int(men[0].queued_orders[1]["target_id"]) == left[0].get_instance_id(), "the enemy of the last order is another one now")
	expect(await step_until(func() -> bool: return men.all(func(unit: UnitBase) -> bool: return unit.attack_target == left[0]), 30.0), "after loading they do not go on to him")
	remove(men)


# --- Helpers ---

func _marks() -> OrderMarks:
	return (main.deck_orders.handlers[&"army"] as ArmyOrders).marks


func _runs(unit: UnitBase) -> bool:
	return unit.current_state == S.MOVING and not unit.attack_move


## Open ground far from both towns, with room to the left and the right.
func _field() -> Vector2:
	var home: Vector2i = map.world_to_tile(tc.global_position)
	for far: int in range(16, 40, 2):
		for side: int in range(-14, 15, 2):
			var tile: Vector2i = home + Vector2i(far + side, -far + side)
			var clear: bool = true
			for x: int in range(-7, 8):
				for y: int in range(-3, 4):
					clear = clear and map.is_tile_walkable(tile + Vector2i(x + y, -x + y))
			if clear and FieldOrders.tiles_between(map.tile_to_world(tile), map.sacred_site.global_position) > 14.0:
				return map.tile_to_world(tile)
	expect(false, "no open field")
	return tc.global_position
