extends "res://tools/deck_fixture.gd"
## An enemy building one saw before and cannot see now is a target like any
## other: a tap sends the soldiers at it, a finger that rests on it makes it the next one, and
## the line names it. Nothing tells whether it still stands.

const T := UnitData.UnitType
const B := BuildingData.BuildingType

var _sel: SelectionManager
var _house: BuildingBase
var _men: Array[Node2D] = []


func _init() -> void:
	speed = 2.0


func run_cases() -> void:
	case_name = "deck_seen_before"
	_sel = map.selection_mgr
	await _set_up()
	await _a_tap()
	await _a_pull()
	await _a_drag()
	await _they_take_it_down()
	await _one_that_is_gone()


func _set_up() -> void:
	var tile: Vector2i = free_tile(map.world_to_tile(tc.global_position) + Vector2i(26, -26))
	_house = main._spawn_building(B.HOUSE, 1, tile)
	_house.complete_instantly()
	var scout: Node2D = place(T.INFANTRY, 0, _house.global_position + Vector2(60, 40))
	await step(1.0)
	expect(map.is_entity_visible_to_player(_house, 0), "fixture: nobody sees the House")
	remove([scout] as Array[Node2D])
	for index: int in 3:
		_men.append(place(T.INFANTRY, 0, _house.global_position + Vector2(-470 - index * 26, 60 + index * 14)))
	await step(1.5)
	expect(not map.is_entity_visible_to_player(_house, 0), "fixture: the House is in sight")


func _picked_beside() -> Vector2:
	for man: UnitBase in _men:
		man.command_stop()
	_sel.select_many(_men)
	await look_at_place(_house.global_position + Vector2(-200, 40))
	await wait(0.4)
	deck.say("", 0.0)
	return screen_of(_house.global_position + Vector2(0, -14))


func _a_tap() -> void:
	tap_at(await _picked_beside())
	expect(line() == "3 to the House.", "the line says '%s'" % line())
	expect(_men.all(func(man: UnitBase) -> bool: return man.attack_move and man._ordered_id == _house.get_instance_id()), "they do not go at the House")
	await wait(0.8)
	_sel.select_many(_men)
	tap_at(screen_of(_house.global_position + Vector2(-190, 110)))
	expect(_men.all(func(man: UnitBase) -> bool: return man.attack_move and not man._ordered_place.is_finite()), "the ground beside it is the House")


func _a_pull() -> void:
	var at: Vector2 = await _picked_beside()
	tap_at(at + Vector2(-160, 60))
	await rest(at)
	expect(line() == "Next: the House.", "after a rest the line says '%s'" % line())
	expect(_men.all(func(man: UnitBase) -> bool: return NextOrders.waits(man)), "nobody has a next order")


func _a_drag() -> void:
	await drag_card(&"army:all", await _picked_beside())
	expect(line() == "3 to the House.", "after a drag the line says '%s'" % line())


## Another House stands on their way.
func _they_take_it_down() -> void:
	var first: BuildingBase = main._spawn_building(B.HOUSE, 1, free_tile(map.world_to_tile(_house.global_position + Vector2(-150, 70))))
	first.complete_instantly()
	_house.hp = 40
	tap_at(await _picked_beside())
	var health: int = first.hp
	await step_until(func() -> bool: return not is_instance_valid(_house) or _house.hp <= 0, 40.0)
	expect(not is_instance_valid(_house) or _house.hp <= 0, "they do not take the House down: %s" % [_men.map(func(man: UnitBase) -> Vector2: return man.global_position)])
	expect(first.hp == health, "on the way they stopped at another House")
	first.complete_instantly()


## It fell while nobody looked: they go there all the same and find out.
func _one_that_is_gone() -> void:
	for man: UnitBase in _men:
		man.command_stop()
	remove(_men)
	_men.clear()
	await step(0.5)
	await _set_up()
	main._player_buildings[1].erase(_house)
	var place: Vector2 = _house.global_position
	_house.free()
	_sel.select_many(_men)
	await look_at_place(place + Vector2(-200, 40))
	await wait(0.4)
	tap_at(screen_of(place + Vector2(0, -14)))
	expect(line() == "3 to the House.", "a House that fell unseen gives itself away: '%s'" % line())
	expect(await step_until(func() -> bool: return (_men[0] as UnitBase).global_position.distance_to(place) < 110.0, 20.0), "nobody goes there")
