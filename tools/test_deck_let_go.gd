extends "res://tools/deck_fixture.gd"
## People leave your hand by themselves, on the opened Duo at the farthest zoom.

const T := UnitData.UnitType
const S := UnitBase.State
const UP := Vector2(0, -48)
const DOWN := Vector2(0, 48)
const FARTHEST := 0.42

var _sel: SelectionManager
var _army: ArmyOrders
var _spot: Vector2


func _init() -> void:
	screen = Vector2i(867, 669)


func run_cases() -> void:
	case_name = "deck_let_go"
	map.fog_of_war.reveal_all()
	_sel = map.selection_mgr
	_army = main.deck_orders.handlers[&"army"]
	map.camera.zoom = Vector2.ONE * FARTHEST
	await look_at_place(tc.global_position)
	_spot = open_ground()
	# Nobody stands before the town.
	remove(main._player_units[0].duplicate())
	await _in_a_fight()
	# The view went along with that fight.
	await look_at_place(tc.global_position)
	await _villagers_and_scout()
	await _sent_and_gone()
	await _a_fight_keeps_them()
	await _tap_on_one_of_them()
	await _own_town()
	await _boxes()
	await _x_lets_go()
	await _by_themselves()


func _villagers_and_scout() -> void:
	var worker: Villager = place(T.VILLAGER, 0, world_of(_spot + Vector2(60, 40)))
	worker.command_stop()
	_sel.select_single(worker)
	tap_at(_spot)
	expect(worker.current_state == S.MOVING and _sel.selected.is_empty(), "a villager who walks is still picked: %s" % [_sel.selected])
	var scout: UnitBase = place(T.SCOUT, 0, world_of(_spot + Vector2(80, 40)))
	await wait(0.8)
	_sel.select_single(scout)
	tap_at(_spot)
	expect(scout.current_state == S.MOVING and _sel.selected.is_empty(), "a Scout who rides is still picked")
	await wait(0.8)
	pull(_spot + Vector2(0, 60), UP)
	pull(_spot + Vector2(90, 60), UP)
	expect(_sel.selected.is_empty() and scout.current_state == S.MOVING and scout.queued_orders.size() >= 1, "a Scout just sent does not get his stops: %d" % scout.queued_orders.size())
	remove([worker, scout])


## In peace whoever is sent leaves the hand. For a moment a pull up still means them.
func _sent_and_gone() -> void:
	var men: Array[Node2D] = _squad(3)
	await wait(0.8)
	_sel.select_many(men)
	tap_at(_spot)
	expect(_sel.selected.is_empty() and _all_move(men), "who was sent is still in the hand")
	expect(line().begins_with("3 march there."), "the line says '%s'" % line())
	var goals: Array = men.map(func(unit: UnitBase) -> Vector2: return unit.move_target)
	var orders: Array = men.map(func(unit: UnitBase) -> int: return unit.get_command_generation())
	await wait(0.15)
	tap_at(_spot + Vector2(12, 8))
	await wait(0.15)
	tap_at(_spot + Vector2(4, 2))
	expect(goals == men.map(func(unit: UnitBase) -> Vector2: return unit.move_target) and orders == men.map(func(unit: UnitBase) -> int: return unit.get_command_generation()),
		"the taps after the first changed the order")
	expect(_sel.selected.is_empty() and line().begins_with("3 march there."), "a third tap did something: '%s'" % line())
	# A quick one elsewhere is a job for nobody.
	var scout: UnitBase = place(T.SCOUT, 0, world_of(_spot + Vector2(120, 60)))
	scout.command_stop()
	tap_at(_spot + Vector2(60, 90))
	expect(scout.current_state == S.IDLE and line() == "Nobody picked. Tap Army.", "a tap in the same hurry says '%s'" % line())
	remove([scout])
	await wait(0.8)
	expect(not _sel.let_go_recently(), "a letting go is recent for too long")
	pull(_spot + Vector2(60, 100), UP)
	expect(_sel.selected.is_empty() and men.all(func(unit: UnitBase) -> bool: return unit.queued_orders.is_empty() and unit._storms and unit.move_target.distance_to(world_of(_spot + Vector2(60, 100))) < 90.0),
		"a pull up just after does not mean them: %s" % [men[0].queued_orders])
	expect(line() == "3 attack all the way.", "the line says '%s'" % line())
	await wait(5.3)
	_halt(men)
	pull(_spot + Vector2(-60, 100), UP)
	expect(_idle(men), "long after a pull up still means them")
	# Down is run, and they are gone as well.
	await wait(0.4)
	_sel.select_many(men)
	pull(_spot + Vector2(0, 100), DOWN)
	expect(_sel.selected.is_empty() and _all_move(men), "after a pull down they stay in the hand")
	remove(men)


## Sent at a man, or with an enemy soldier near or in view, they stay. A building
## that does not shoot needs nobody.
func _a_fight_keeps_them() -> void:
	var men: Array[Node2D] = _squad(3)
	var worker: UnitBase = place(T.VILLAGER, 1, world_of(_spot + Vector2(50, -40)))
	worker.command_stop()
	worker.set_process(false)
	await wait(0.8)
	_sel.select_many(men)
	tap_at(screen_of(worker.get_visual_position()))
	expect(_sel.selected.size() == 3 and men[0].attack_target == worker, "sent at a man they leave the hand")
	remove([worker])
	var house: BuildingBase = main._spawn_building(BuildingData.BuildingType.HOUSE, 1, map.world_to_tile(world_of(_spot + Vector2(100, 60))))
	house.complete_instantly()
	await wait(0.4)
	_halt(men)
	_sel.select_many(men)
	tap_at(screen_of(Garrison.footprint_center(house)))
	expect(_sel.selected.is_empty() and men.all(func(unit: UnitBase) -> bool: return unit._ordered_id == house.get_instance_id() and UnitBattleSense.holds_building_order(unit)), "a House needs a hand: %d picked" % _sel.selected.size())
	expect(line() == "3 attack the House.", "the line says '%s'" % line())
	main._player_buildings[1].erase(house)
	house.free()
	_halt(men)
	var foe: UnitBase = place(T.INFANTRY, 1, world_of(_spot + Vector2(75, 10)))
	foe.set_process(false)
	await frames(3)
	_sel.select_many(men)
	tap_at(_spot)
	expect(_sel.selected.size() == 3, "with an enemy in view they leave the hand")
	remove(men + ([foe] as Array[Node2D]))


func _tap_on_one_of_them() -> void:
	var men: Array[Node2D] = _squad(3)
	await wait(0.6)
	var him: Vector2 = screen_of(men[0].get_visual_position())
	_sel.deselect_all()
	tap_at(him)
	expect(_sel.selected.size() == 1, "a tap does not pick him: %s" % [_sel.selected])
	tap_at(him)
	expect(_sel.selected.size() == 3, "a double tap takes %d of his kind" % _sel.selected.size())
	tap_at(him)
	expect(_sel.selected.size() == 3, "a third quick tap undoes the double tap")
	await wait(0.6)
	tap_at(him)
	expect(_sel.selected.is_empty() and _idle(men), "a tap on one of them does not let go")
	remove(men)


func _stop(men: Array[Node2D]) -> void:
	for man: UnitBase in men:
		man.command_stop()


func _own_town() -> void:
	var men: Array[Node2D] = _squad(3)
	var house: Vector2 = screen_of(tc.global_position + Vector2(0, -20))
	await wait(0.8)
	_sel.select_many(men)
	tap_at(house)
	expect(_sel.selected.is_empty() and _all_move(men), "in peace the town is no ground for soldiers: %s" % [_sel.selected])
	await wait(0.8)
	tap_at(house)
	expect(_sel.selected == [tc], "with nobody picked the town does not answer: %s" % [_sel.selected])
	var worker: Villager = place(T.VILLAGER, 0, world_of(_spot + Vector2(-60, 0)))
	worker.command_stop()
	await frames(3)
	_sel.select_many(men)
	# Where the bar of the town stood the map is deaf for a moment.
	await wait(0.8)
	tap_at(screen_of(worker.get_visual_position()))
	expect(_sel.selected == [worker], "a villager does not answer in peace: %s" % [_sel.selected])
	# She only walks past there, to a place or to her work (small 3:53).
	var trees: ResourceNode = map.get_nearest_resource_node("wood", worker.global_position + Vector2(400, 0), 0, worker)
	for way: Callable in [worker.command_move.bind(worker.global_position + Vector2(300, 0)), worker.command_gather.bind(trees)]:
		_stop(men)
		way.call()
		await wait(0.8)
		_sel.select_many(men)
		tap_at(screen_of(worker.get_visual_position() + Vector2(0, -8)))
		expect(_sel.selected.is_empty() and _all_move(men), "a villager who walks past there is meant: %s" % [_sel.selected])
	worker.command_stop()
	var foe: UnitBase = place(T.INFANTRY, 1, world_of(_spot + Vector2(0, 150)))
	foe.set_process(false)
	foe.hp = 99999.0
	await frames(3)
	_sel.select_many(men)
	tap_at(house)
	expect(_sel.selected.size() == 3 and _all_move(men), "with an enemy on the screen the town must be ground")
	# The Scout answers all the same (first 1:02), but not while they fight before his eyes.
	var scout: UnitBase = place(T.SCOUT, 0, world_of(_spot + Vector2(-60, -90)))
	for fights: bool in [false, true]:
		_stop(men)
		await wait(0.8)
		_sel.select_many(men)
		for man: UnitBase in (men if fights else ([] as Array[Node2D])):
			man.command_attack(foe)
		scout.command_move(scout.global_position + Vector2(200, 0))
		await frames(4)
		tap_at(screen_of(scout.get_visual_position() + Vector2(0, -8)))
		if fights:
			expect(scout not in _sel.selected, "in a fight he watches a tap means the Scout and not the way out")
		else:
			expect(_sel.selected == [scout], "with an enemy in view the Scout under the finger does not answer: %s" % [_sel.selected])
		scout.command_stop()
	remove([scout])
	remove(men + ([worker, foe] as Array[Node2D]))


func _boxes() -> void:
	var men: Array[Node2D] = _squad(3)
	var other: UnitBase = place(T.ARCHER, 0, world_of(_spot + Vector2(-90, 0)))
	other.command_stop()
	await wait(0.8)
	_sel.select_many(men)
	await _box(_spot + Vector2(-40, 60), _spot + Vector2(60, 120))
	expect(_sel.selected.is_empty() and _idle(men), "an empty box keeps them")
	_sel.select_many(men)
	await _box(_spot + Vector2(-125, -30), _spot + Vector2(-60, 35))
	expect(_sel.selected == [other], "a box picks exactly who is in it: %s" % [_sel.selected])
	# The owner's: a long rest, then slowly down.
	_sel.select_many(men)
	await _box(_spot + Vector2(0, 40), _spot + Vector2(-19, 122))
	expect(_sel.selected.is_empty() and _idle(men), "a slow stroke down after a rest became an order")
	# The same in a hurry: in peace there is nothing to run from.
	_sel.select_many(men)
	touch(0, _spot + Vector2(0, 40), true)
	await wait(0.6)
	move(0, _spot + Vector2(0, 40), _spot + Vector2(0, 90))
	touch(0, _spot + Vector2(0, 90), false)
	expect(_sel.selected.is_empty() and _idle(men), "a quick stroke down after a rest became an order in peace")
	# A thumb that drifts a little gives its order.
	_sel.select_many(men)
	await _box(_spot, _spot + Vector2(12, 12))
	expect(_sel.selected.is_empty() and _all_move(men), "a drifting thumb lost its order")
	remove(men + ([other] as Array[Node2D]))


## One cell beside Save hurt. It lets go, whatever is open.
func _x_lets_go() -> void:
	var men: Array[Node2D] = _squad(3)
	await wait(0.8)
	_sel.select_many(men)
	snap()
	var x: DeckCard = card(&"pad:back")
	expect(x.caption == "3 picked" and x.size == card(&"army:hurt").size, "X says %s, %s large" % [x.caption, x.size])
	tap(&"pad:train")
	tap(&"pad:back")
	expect(deck.bar_name == &"train" and _sel.selected.is_empty(), "X does not let go, or closes the row")
	tap_at(x.get_global_rect().get_center())
	expect(_idle(men), "a second tap on X became an order")
	deck.close_bar()
	remove(men)


func _by_themselves() -> void:
	var men: Array[Node2D] = _squad(3)
	await wait(0.8)
	_sel.select_many(men)
	await wait(5.5)
	expect(_sel.selected.size() == 3, "they are let go too early")
	# A finger on a card does not count, one that is down holds them.
	tap(&"pad:train")
	tap(&"pad:train")
	touch(0, center(&"army:infantry"), true)
	await wait(3.0)
	expect(_sel.selected.size() == 3, "they went from under a finger")
	touch(0, center(&"army:infantry"), false)
	_sel.select_many(men)
	await wait(5.0)
	map.camera.position += Vector2(30, 0)
	touch(0, _spot, true)
	move(0, _spot, _spot + Vector2(40, 0))
	move(0, _spot + Vector2(40, 0), _spot + Vector2(80, 0))
	touch(0, _spot + Vector2(80, 0), false)
	await wait(5.0)
	expect(_sel.selected.size() == 3, "moving the map does not count")
	await wait(3.5)
	expect(_sel.selected.is_empty(), "they stay picked for ever")
	await look_at_place(tc.global_position)
	var before: String = line()
	expect(before == "" or not before.contains("Nobody"), "it is said before anybody asks: '%s'" % before)
	tap_at(_spot)
	expect(line() == "Nobody picked. Tap Army.", "the first tap that finds nobody says '%s'" % line())
	expect(_idle(men), "a tap for nobody moved somebody")
	# He looks at a place far from them: Army picks them for it and stays there.
	var far: Vector2 = tc.global_position + Vector2(2600, 0)
	await look_at_place(far)
	_sel.select_many(men)
	await wait(11.0)
	expect(_sel.selected.is_empty(), "far away they stay picked for ever")
	tap_at(open_ground())
	var view: Vector2 = map.camera.position
	tap(&"army:all")
	expect(_sel.selected.size() == 3 and map.camera.position == view, "Army leads away from the place he looks at")
	await look_at_place(tc.global_position)
	var worker: Villager = place(T.VILLAGER, 0, world_of(_spot))
	worker.command_stop()
	_sel.select_single(worker)
	await wait(11.0)
	expect(_sel.selected.is_empty(), "a villager stays picked for ever")
	remove(men + ([worker] as Array[Node2D]))


func _in_a_fight() -> void:
	var men: Array[Node2D] = _squad(3)
	var foe: UnitBase = place(T.INFANTRY, 1, world_of(_spot + Vector2(50, -40)))
	foe.set_process(false)
	foe.hp = 99999.0
	await frames(3)
	_sel.select_many(men)
	await _box(_spot + Vector2(-40, 60), _spot + Vector2(60, 120))
	expect(_sel.selected.size() == 3, "an empty box in a fight drops the army")
	tap_at(screen_of(men[0].get_visual_position()))
	expect(_sel.selected.size() == 3, "a tap on one of them in a fight drops the army")
	tap_at(_spot + Vector2(-20, -20))
	tap_at(_spot + Vector2(-20, -20))
	expect(_sel.selected.size() == 3, "hammering on the ground in a fight drops the army")
	# From up here one sees far: who stands by himself well away from the fight answers.
	var other: UnitBase = place(T.ARCHER, 0, world_of(_spot + Vector2(-150, 40)))
	other.set_process(false)
	await frames(3)
	_sel.select_many(men)
	var orders: Array = men.map(func(man: UnitBase) -> int: return man.orders_given)
	tap_at(screen_of(other.get_visual_position()))
	expect(_sel.selected.size() == 1 and other in _sel.selected and men.map(func(man: UnitBase) -> int: return man.orders_given) == orders, "a soldier far from the fight does not answer, or it stops: '%s'" % line())
	other.global_position = world_of(_spot + Vector2(-40, 20))
	await wait(0.8)
	_sel.select_many(men)
	tap_at(screen_of(other.get_visual_position()))
	expect(_sel.selected.size() == 3 and other not in _sel.selected, "in a fight a tap on another soldier is no order")
	for unit: UnitBase in men:
		unit.command_stop()
		unit.set_process(false)
	_sel.select_many(men)
	await wait(11.5)
	expect(_sel.selected.size() == 3, "with an enemy beside them they are let go")
	# A raid on the screen, farther from them than ten tiles, is not theirs.
	other.global_position = world_of(_spot + Vector2(250, 60))
	other.set_process(true)
	foe.global_position = world_of(_spot + Vector2(250, 20))
	await frames(3)
	expect(FieldOrders.tiles_between(foe.global_position, men[0].global_position) > ArmyOrders.ENEMY_TILES, "this enemy is too near for the case")
	_sel.deselect_all()
	_sel.select_many(men)
	await wait(5.0)
	expect(_sel.selected.size() == 3, "with a raid on the screen they are let go too early")
	await wait(3.0)
	expect(_sel.selected.is_empty(), "a raid far from them keeps them for ever")
	remove(men + ([foe, other] as Array[Node2D]))


# --- Helpers ---

func _squad(count: int) -> Array[Node2D]:
	var men: Array[Node2D] = []
	for index: int in count:
		var unit: UnitBase = place(T.INFANTRY, 0, world_of(_spot + Vector2(-20 + index * 22, -55)))
		unit.command_stop()
		men.append(unit)
	return men


## A finger that rests, then draws slowly.
func _box(from: Vector2, to: Vector2) -> void:
	touch(0, from, true)
	await wait(0.6)
	for part: int in 10:
		move(0, from.lerp(to, part / 10.0), from.lerp(to, (part + 1) / 10.0))
		await wait(0.06)
	touch(0, to, false)


func _halt(men: Array[Node2D]) -> void:
	for unit: UnitBase in men:
		unit.command_stop()


func _idle(men: Array[Node2D]) -> bool:
	return men.all(func(unit: UnitBase) -> bool: return unit.current_state == S.IDLE)


func _all_move(men: Array[Node2D]) -> bool:
	return men.all(func(unit: UnitBase) -> bool: return unit.current_state == S.MOVING)
