extends "res://tools/deck_fixture.gd"
## An order the line has confirmed happens: a boar that comes next is hunted, those you
## see at a raid go for the raider you tap, and who follows does not walk alone to where
## the others have just left.

const T := UnitData.UnitType
const S := UnitBase.State

var _sel: SelectionManager
var _wild: WildlifeDirector


func _init() -> void:
	screen = Vector2i(867, 669)


func run_cases() -> void:
	case_name = "deck_order_happens"
	map.fog_of_war.reveal_all()
	_sel = map.selection_mgr
	_wild = WildlifeDirector.of(map)
	remove(main._player_units[0].filter(func(unit: UnitBase) -> bool: return unit.unit_type != T.VILLAGER))
	for node: WildlifeNode in _wild.get_nodes():
		_wild._remove(node)
		node.free()
	await _a_boar_comes_next()
	await _a_boar_that_is_gone()
	await _a_raid_with_two_at_home()
	await _who_follows_turns_back()
	await _who_has_a_next_turns_back_too()
	await _a_few_who_leave_call_nobody_back()
	await _who_is_sent_after_them()
	await _two_fronts()
	await _who_is_past_the_goal_goes_on()
	await _a_stroke_toward_home()
	await _two_boars_side_by_side()
	await _no_room_for_another()
	await _the_boar_is_saved()


## A tap on one boar and a quick pull up on the next: both fall, and they go home.
func _a_boar_comes_next() -> void:
	var men: Array[Node2D] = _row(3, tc.global_position + Vector2(150, 150))
	var first: WildlifeNode = _boar(900, Vector2i(9, -1))
	var second: WildlifeNode = _boar(901, Vector2i(4, -8))
	await look_at_place(first.global_position.lerp(second.global_position, 0.5))
	_wild.think()
	await wait(0.8)
	expect(second.visible, "the second boar is not in sight")
	_sel.select_many(men)
	await frames(3)
	var from: Vector2 = men[0].global_position
	tap_at(screen_of(first.global_position))
	await frames(2)
	expect(_wild.hunt.after(first, 0) == 3, "%d hunt the first boar: '%s'" % [_wild.hunt.after(first, 0), line()])
	pull(screen_of(second.global_position), Vector2(0, -50))
	await frames(2)
	expect(line() == "Next: the boar.", "the line says '%s'" % line())
	expect(await step_until(func() -> bool: return not first.is_fighting(), 40.0), "the first boar lives")
	expect(await step_until(func() -> bool: return not second.is_fighting(), 40.0), "they stand beside the second boar and it lives")
	expect(await step_until(func() -> bool: return men[0].current_state == S.IDLE and men[0].global_position.distance_to(from) < 60.0, 30.0), "they do not come back to where they stood")
	_clear_boars()
	remove(men)


## Somebody else has felled it by then: the nearest other one close by, or they stand.
func _a_boar_that_is_gone() -> void:
	for has_other: bool in [true, false]:
		var men: Array[Node2D] = _row(3, tc.global_position + Vector2(150, 150))
		var first: WildlifeNode = _boar(902, Vector2i(9, -1))
		var second: WildlifeNode = _boar(903, Vector2i(4, -8))
		var other: WildlifeNode = _boar(904, Vector2i(6, -10)) if has_other else null
		await step(0.5)
		_wild.hunt.send(men, first)
		NextOrders.give(men, second.global_position, null)
		_wild._remove(second)
		second.free()
		expect(await step_until(func() -> bool: return not first.is_fighting(), 40.0), "the first boar lives")
		if has_other:
			expect(await step_until(func() -> bool: return not other.is_fighting(), 40.0), "they do not take the other boar close by")
		else:
			expect(await step_until(func() -> bool: return men.all(func(man: UnitBase) -> bool: return man.current_state == S.IDLE and man.queued_orders.is_empty()), 30.0), "without a boar they do not simply stand")
		_clear_boars()
		remove(men)


## Two stand at home, three Riders fight far away and three Warriors wait in the middle. Army and a tap on the raider: those
## two go, too.
func _a_raid_with_two_at_home() -> void:
	var field: Vector2 = _open_field(tc.global_position, 34)
	var riders: Array[Node2D] = []
	for index: int in 3:
		riders.append(place(T.CAVALRY, 0, field + Vector2(index * 24, 0)))
	var far_foe: UnitBase = _foe(field + Vector2(60, 40))
	for rider: UnitBase in riders:
		rider.command_attack(far_foe)
	var middle: Array[Node2D] = _row(3, _open_field(tc.global_position, 18))
	var two: Array[Node2D] = _row(2, tc.global_position + Vector2(150, 110))
	var raider: UnitBase = _foe(tc.global_position + Vector2(-60, -170))
	await look_at_place(tc.global_position)
	await wait(0.8)
	_sel.deselect_all()
	tap(&"army:all")
	await wait(0.4)
	expect(two.all(func(man: Node2D) -> bool: return man in _sel.selected), "Army at the raid takes %d, not the two in view: '%s'" % [_sel.selected.size(), line()])
	tap_at(screen_of(raider.global_position + Vector2(0, -14)))
	await frames(3)
	expect(two.all(func(man: UnitBase) -> bool: return man.attack_target == raider), "'%s', and the two at home stand still" % line())
	# Nobody at home: the line says that they come from far away.
	remove(two)
	await frames(3)
	_sel.select_many(riders)
	await wait(0.8)
	tap_at(screen_of(raider.global_position + Vector2(0, -14)))
	await frames(2)
	expect(line() == "3 attack the Warrior, from far away.", "the line says '%s'" % line())
	remove(riders + middle + ([far_foe, raider] as Array[Node2D]))


## Eight stand under the walls, six are on the road. The eight run: the six go to where
## they are, and with them again when they go farther.
func _who_follows_turns_back() -> void:
	var field: Vector2 = _open_field(tc.global_position, 34)
	var house: BuildingBase = _house(field)
	var first: Array[Node2D] = _row(8, field + Vector2(-110, 60))
	var late: Array[Node2D] = _row(6, field.lerp(tc.global_position, 0.6))
	await frames(3)
	await look_at_place(field)
	_sel.select_many(first + late)
	_sel.attack_command.emit(house)
	_sel.order_place = house.global_position
	_sel.order_out(TapRules.Order.ATTACK, house)
	await step(1.0)
	_sel.select_many(first)
	(main.deck_orders.handlers[&"army"] as ArmyOrders)._fall_back(first)
	await frames(3)
	var place: Vector2 = first[0].move_target
	expect(late.all(func(man: UnitBase) -> bool: return FieldOrders.tiles_between(man.move_target, place) < 6.0 and man.attack_move), "those on the way walk on to the walls")
	expect(line() == "8 fall back. 6 on the way turn back too.", "the line says '%s'" % line())
	await step(1.0)
	_sel.select_many(first)
	(main.deck_orders.handlers[&"army"] as ArmyOrders)._fall_back(first)
	await frames(3)
	var farther: Vector2 = first[0].move_target
	expect(FieldOrders.tiles_between(place, farther) > 3.0 and late.all(func(man: UnitBase) -> bool: return FieldOrders.tiles_between(man.move_target, farther) < 6.0), "they wait where nobody is any more")
	await step(25.0)
	expect(late.all(func(man: UnitBase) -> bool: return man.current_state == S.IDLE and FieldOrders.tiles_between(man.global_position, field) > 12.0), "they do not wait there")
	remove(first + late)
	_raze(house)


## Everybody was told what comes next, too: that is a march of its own, and still nobody
## walks alone to the walls the others have left.
func _who_has_a_next_turns_back_too() -> void:
	var field: Vector2 = _open_field(tc.global_position, 34)
	var house: BuildingBase = _house(field)
	var first: Array[Node2D] = _row(8, field + Vector2(-110, 60))
	var late: Array[Node2D] = _row(6, field.lerp(tc.global_position, 0.6))
	await frames(3)
	await look_at_place(field)
	_send(first + late, TapRules.Order.ATTACK, house, house.global_position)
	await step(0.5)
	_send(first + late, TapRules.Order.NEXT, null, field + Vector2(0, 300))
	await step(0.5)
	expect(late.all(func(man: UnitBase) -> bool: return man.queued_orders.size() == 1), "fixture: they were told nothing for later: '%s'" % line())
	_sel.select_many(first)
	(main.deck_orders.handlers[&"army"] as ArmyOrders)._fall_back(first)
	await frames(3)
	expect(line() == "8 fall back. 6 on the way turn back too.", "with a Next the line says '%s'" % line())
	await step(20.0)
	expect(late.all(func(man: UnitBase) -> bool: return man.attack_building_target != house and FieldOrders.tiles_between(man.global_position, field) > 6.0), "with a Next %d of 6 go to the walls alone" % late.filter(func(man: UnitBase) -> bool: return man.attack_building_target == house or FieldOrders.tiles_between(man.global_position, field) <= 6.0).size())
	remove(first + late)
	_raze(house)


## Two of eight are led out: the others fight on, and those on the way come, with the same
## order or with another one. When the others leave as well, nobody comes any more.
func _a_few_who_leave_call_nobody_back() -> void:
	var field: Vector2 = _open_field(tc.global_position, 34)
	var house: BuildingBase = _house(field)
	var first: Array[Node2D] = _row(8, field + Vector2(-110, 60))
	var late: Array[Node2D] = _row(4, field.lerp(tc.global_position, 0.6))
	var others: Array[Node2D] = _row(3, field.lerp(tc.global_position, 0.7))
	await frames(3)
	for men: Array[Node2D] in [first + late, others]:
		_sel.select_many(men)
		_sel.attack_command.emit(house)
		_sel.order_place = house.global_position
		_sel.order_out(TapRules.Order.ATTACK, house)
	await step(1.0)
	_sel.select_many(first.slice(0, 2))
	(main.deck_orders.handlers[&"army"] as ArmyOrders)._fall_back(first.slice(0, 2))
	await frames(3)
	expect((late + others).all(func(man: UnitBase) -> bool: return UnitBattleSense.holds_building_order(man) or man.attack_building_target == house), "two leave and those on the way turn back")
	_sel.select_many(first.slice(2))
	(main.deck_orders.handlers[&"army"] as ArmyOrders)._fall_back(first.slice(2))
	await frames(3)
	expect(others.all(func(man: UnitBase) -> bool: return not UnitBattleSense.holds_building_order(man) and man.attack_building_target != house), "the last have left, and people of another order still come alone")
	expect(late.all(func(man: UnitBase) -> bool: return not UnitBattleSense.holds_building_order(man)), "the last have left, and those on the way still come")
	remove(first + late + others)
	_raze(house)


## Three are sent after the eight who fight there, with an order of their own. The eight
## run, and the three with them. Ten are an army of their own and go on; so do three when
## those who run have fought somewhere else, or when half of the eight stay.
func _who_is_sent_after_them() -> void:
	for case: Array in [[3, 0.0, 8], [10, 0.0, 8], [3, 620.0, 8], [3, 0.0, 4]]:
		var field: Vector2 = _open_field(tc.global_position, 34)
		var house: BuildingBase = _house(field)
		var aside: Vector2 = (tc.global_position - field).normalized().orthogonal() * case[1]
		var first: Array[Node2D] = _row(8, field + aside + Vector2(-110, 60))
		var late: Array[Node2D] = _row(case[0], field.lerp(tc.global_position, 0.6))
		await frames(3)
		_send(first, TapRules.Order.MARCH, null, field + aside + Vector2(-110, 60))
		await step(0.5)
		_send(late, TapRules.Order.MARCH, null, field + Vector2(-60, 60))
		await step(0.5)
		var leave: Array[Node2D] = first.slice(0, case[2])
		_sel.select_many(leave)
		(main.deck_orders.handlers[&"army"] as ArmyOrders)._fall_back(leave)
		await frames(3)
		var there: Vector2 = first[0].move_target
		var turned: int = late.filter(func(man: UnitBase) -> bool: return FieldOrders.tiles_between(man.move_target, there) < 6.0).size()
		expect(turned == (3 if case == [3, 0.0, 8] else 0), "%d come and %d of the eight, %d px beside, leave: %d turn back: '%s'" % [case[0], case[2], case[1], turned, line()])
		remove(first + late)
		_raze(house)


## Two marches, and each has people on the way: they go to those of their own march, when
## the second falls back while the first still runs, and when one pull is for both.
func _two_fronts() -> void:
	var army: ArmyOrders = main.deck_orders.handlers[&"army"]
	for at_once: bool in [false, true]:
		var fields: Array[Vector2] = [_open_field(tc.global_position, 34), _open_field(tc.global_position + Vector2(-900, 500), 34)]
		var houses: Array[BuildingBase] = []
		var first: Array[Array] = []
		var late: Array[Array] = []
		for field: Vector2 in fields:
			houses.append(_house(field))
			first.append(_row(6, field + Vector2(-110, 60)))
			late.append(_row(4, field.lerp(tc.global_position, 0.6)))
		await step(1.0)
		for side: int in 2:
			_send(first[side] + late[side], TapRules.Order.ATTACK, houses[side], fields[side])
		await step(1.0)
		for men: Array in [first[0] + first[1]] if at_once else first:
			_sel.select_many(men)
			army._fall_back(men)
			await frames(3)
		for side: int in 2:
			expect(FieldOrders.tiles_between(late[side][0].move_target, army.falls_back_to(first[side][0])) < 6.0, "at once %s: those of march %d go to the wrong place" % [at_once, side])
		remove(first[0] + first[1] + late[0] + late[1])
		houses.map(_raze)


## Six are done at the first place and on their way to the next. Three still fight there
## and fall back: the six go on.
func _who_is_past_the_goal_goes_on() -> void:
	var goal: Vector2 = _open_field(tc.global_position, 34)
	var next: Vector2 = _open_field(tc.global_position + Vector2(-900, 500), 26)
	var back: Vector2 = (tc.global_position - goal).normalized()
	var foe: UnitBase = _foe(goal - back * 330.0)
	var stay: Array[Node2D] = _row(3, foe.global_position + Vector2(-30, 10))
	var six: Array[Node2D] = _row(6, goal + back * 170.0)
	await frames(3)
	_send(stay + six, TapRules.Order.MARCH, null, goal)
	_send(stay + six, TapRules.Order.NEXT, null, next)
	for man: UnitBase in stay:
		man._executing_queued_order = true
		man.command_attack(foe)
		man._executing_queued_order = false
	expect(await step_until(func() -> bool: return six.all(func(man: UnitBase) -> bool: return man.queued_orders.is_empty() and FieldOrders.tiles_between(man.global_position, goal) > 15.0), 60.0), "the six do not go on to the next place")
	_sel.select_many(stay)
	(main.deck_orders.handlers[&"army"] as ArmyOrders)._fall_back(stay)
	await frames(3)
	expect(six.all(func(man: UnitBase) -> bool: return FieldOrders.tiles_between(man.move_target, next) < 6.0), "who has gone on is called back: '%s'" % line())
	remove(stay + six + ([foe] as Array[Node2D]))


## A pull down on the ground behind them is the same as falling back.
func _a_stroke_toward_home() -> void:
	var field: Vector2 = _open_field(tc.global_position, 34)
	var house: BuildingBase = _house(field)
	var first: Array[Node2D] = _row(8, field + Vector2(-60, 90))
	var late: Array[Node2D] = _row(5, field.lerp(tc.global_position, 0.6))
	await look_at_place(field + Vector2(-60, 60))
	await wait(0.8)
	_send(first + late, TapRules.Order.ATTACK, house, field)
	await step(1.0)
	_sel.select_many(first)
	await frames(3)
	pull(screen_of(first[0].global_position + (tc.global_position - field).normalized() * 300.0), Vector2(0, 60))
	await frames(4)
	expect(late.all(func(man: UnitBase) -> bool: return FieldOrders.tiles_between(man.move_target, first[0].move_target) < 6.0), "they run by a stroke and the others walk on: '%s'" % line())
	remove(first + late)
	_raze(house)


## The second of two boars side by side is an order of its own.
func _two_boars_side_by_side() -> void:
	var men: Array[Node2D] = _row(3, tc.global_position + Vector2(150, 150))
	var first: WildlifeNode = _boar(910, Vector2i(9, -1))
	var pair: Array[WildlifeNode] = [_boar(911, Vector2i(5, -8)), _boar(912, Vector2i(5, -9))]
	await step(0.5)
	_wild.hunt.send(men, first)
	for boar: WildlifeNode in pair + pair.slice(1):
		NextOrders.give(men, boar.global_position, null)
	expect(men.all(func(man: UnitBase) -> bool: return man.queued_orders.size() == 2), "%d orders wait for two boars" % men[0].queued_orders.size())
	_clear_boars()
	remove(men)


## An order that does not fit any more is not confirmed.
func _no_room_for_another() -> void:
	var men: Array[Node2D] = _row(3, tc.global_position + Vector2(150, 150))
	await look_at_place(tc.global_position)
	await wait(0.8)
	_sel.select_many(men)
	await frames(3)
	for man: UnitBase in men:
		man.command_move(map.world_to_tile(tc.global_position + Vector2(-400, 150)))
	for index: int in UnitBase.MAX_QUEUED_ORDERS:
		NextOrders.give(men, tc.global_position + Vector2(-300 + index * 60, 200), null)
	pull(screen_of(tc.global_position + Vector2(190, 60)), Vector2(0, -50))
	await frames(3)
	expect(line() == "Too many orders wait already.", "the line says '%s'" % line())
	remove(men)


## The boar that comes next still does after a load.
func _the_boar_is_saved() -> void:
	var men: Array[Node2D] = _row(3, tc.global_position + Vector2(150, 150))
	var first: WildlifeNode = _boar(905, Vector2i(9, -1))
	_boar(906, Vector2i(4, -8))
	await step(0.5)
	_wild.hunt.send(men, first)
	NextOrders.give(men, _wild.by_id[906].global_position, null)
	await save_and_reload()
	_wild = WildlifeDirector.of(map)
	var second: WildlifeNode = _wild.by_id.get(906)
	expect(second != null and second.is_fighting(), "the second boar is not loaded")
	expect(await step_until(func() -> bool: return not second.is_fighting(), 60.0), "after a load nobody hunts the second boar")


# --- Helpers ---

func _send(men: Array, order: TapRules.Order, node: Node2D, at: Vector2) -> void:
	_sel.select_many(men)
	_sel._carry_out(order, node, _sel._world_to_screen(at), {}, false)


func _row(count: int, at: Vector2) -> Array[Node2D]:
	var men: Array[Node2D] = []
	for index: int in count:
		men.append(place(T.INFANTRY, 0, at + Vector2(0, (index - count * 0.5) * 22.0)))
	return men


func _boar(id: int, offset: Vector2i) -> WildlifeNode:
	return _wild.spawn(id, WildlifeData.BOAR, map.tile_to_world(free_tile(tc_tile() + offset)))


func _clear_boars() -> void:
	for node: WildlifeNode in _wild.get_nodes():
		_wild._remove(node)
		node.free()


func _foe(at: Vector2) -> UnitBase:
	var foe: UnitBase = place(T.INFANTRY, 1, at)
	foe.max_hp = 9999.0
	foe.hp = 9999.0
	foe.set_process(false)
	return foe


func _house(at: Vector2) -> BuildingBase:
	var house: BuildingBase = main._spawn_building(BuildingData.BuildingType.HOUSE, 1, map.world_to_tile(at))
	house.complete_instantly()
	house.max_hp = 9999
	house.hp = 9999
	return house


func _raze(building: BuildingBase) -> void:
	main._player_buildings[1].erase(building)
	building.free()


func _open_field(home: Vector2, far: int) -> Vector2:
	var from: Vector2i = map.world_to_tile(home)
	for more: int in 12:
		for side: int in [0, 4, -4, 8, -8, 12, -12]:
			var tile: Vector2i = from + Vector2i(far + more + side, -far - more + side)
			var clear: bool = true
			for x: int in range(-3, 4):
				for y: int in range(-3, 4):
					clear = clear and map.is_tile_walkable(tile + Vector2i(x, y))
			if clear and FieldOrders.tiles_between(map.tile_to_world(tile), map.sacred_site.global_position) > 14.0:
				return map.tile_to_world(tile)
	expect(false, "no open field")
	return home
