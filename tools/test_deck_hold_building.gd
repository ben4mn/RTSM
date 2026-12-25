extends "res://tools/deck_fixture.gd"
## An order to attack a building holds until it falls: also when it goes out of
## sight on the way, past those who strike nobody, and after a fight with those
## who strike.

const T := UnitData.UnitType
const S := UnitBase.State
const B := BuildingData.BuildingType

var _sel: SelectionManager
var _men: Array[Node2D] = []
var _field: Vector2


func _init() -> void:
	speed = 2.0


func run_cases() -> void:
	case_name = "deck_hold_building"
	_sel = map.selection_mgr
	_field = _open_field()
	await _out_of_sight_on_the_way()
	await _past_the_others()
	await _hit_back_and_return()
	await _those_beside_him_help()
	await _under_arrows()
	await _after_a_save()
	await _no_way()


## A friend saw it, and he is gone. Another House stands beside the men.
func _out_of_sight_on_the_way() -> void:
	var house: BuildingBase = _house(_field + Vector2(170, 0), 60)
	var other: BuildingBase = _house(_field + Vector2(-170, 40), 5000)
	var friend: UnitBase = place(T.INFANTRY, 0, house.global_position + Vector2(-50, 30))
	friend.command_stop()
	await _men_at(_field + Vector2(-230, 0))
	expect(map.is_entity_visible_to_player(house, 0), "fixture: nobody sees the House")
	_sel.attack_command.emit(house)
	await frames(2)
	expect(_men.all(func(man: UnitBase) -> bool: return man._ordered_id == house.get_instance_id() and UnitBattleSense.holds_building_order(man)), "fixture: they do not go for it")
	remove([friend])
	expect(await step_until(func() -> bool: return _fell(house), 60.0), "it goes out of sight and they forget it: %s" % [_men.map(func(man: UnitBase) -> Array: return [man.current_state, man.global_position - _field])])
	expect(other.hp == 5000, "they stopped at the House beside them")
	_clear([house, other])


func _past_the_others() -> void:
	var house: BuildingBase = _house(_field + Vector2(170, 0), 60)
	await _men_at(_field + Vector2(-230, 0))
	var foe: UnitBase = _foe(_field + Vector2(-60, 30), 2.0)
	foe.set_process(false)
	_march_at(house)
	var fought: Array[int] = [0]
	await step_until(func() -> bool:
		fought[0] += int(_men.any(func(man: UnitBase) -> bool: return man.attack_target == foe))
		return _fell(house), 60.0)
	expect(_fell(house) and fought[0] == 0, "one who strikes nobody holds them up")
	remove([foe])
	_clear([house])


func _hit_back_and_return() -> void:
	var house: BuildingBase = _house(_field + Vector2(170, 0), 400)
	await _men_at(_field + Vector2(-230, 0))
	var foe: UnitBase = _foe(_field + Vector2(-60, 10), 2.0)
	foe.hp = 60.0
	_march_at(house)
	foe.command_attack(_men[0])
	expect(await step_until(func() -> bool: return not is_instance_valid(foe) or foe.current_state == S.DEAD, 40.0), "he strikes them and they walk on")
	expect(house.hp > 0, "fixture: the House fell first")
	expect(await step_until(func() -> bool: return _men.any(func(man: UnitBase) -> bool: return man.attack_building_target == house), 30.0), "after the fight they do not return to the House")
	# While they hit it.
	var second: UnitBase = _foe(house.global_position + Vector2(-90, 20), 2.0)
	second.hp = 60.0
	second.command_attack(_men[0])
	expect(await step_until(func() -> bool: return not is_instance_valid(second) or second.current_state == S.DEAD, 40.0), "at the wall he strikes them and nobody answers")
	expect(await step_until(func() -> bool: return _fell(house), 60.0), "they do not finish the House")
	_clear([house])


## Two strike one of three at a wall: the others do not go on hitting the wall.
func _those_beside_him_help() -> void:
	var house: BuildingBase = _house(_field + Vector2(170, 0), 3000)
	await _men_at(house.global_position + Vector2(-110, 20))
	_sel.attack_command.emit(house)
	await step(3.0)
	expect(_men.all(func(man: UnitBase) -> bool: return man.attack_building_target == house), "fixture: not all are at the wall")
	var foe: UnitBase = _foe((_men[0] as UnitBase).global_position + Vector2(-26, 10), 2.0)
	foe.command_attack(_men[0])
	expect(await step_until(func() -> bool: return _men.all(func(man: UnitBase) -> bool: return man.attack_target == foe), 4.0), "one is struck and the others go on hitting the wall")
	foe.hp = 1.0
	expect(await step_until(func() -> bool: return _men.all(func(man: UnitBase) -> bool: return man.attack_building_target == house), 8.0), "after that not all return to the wall")
	_clear([house])


## The House stands under the arrows of another building. Who strikes them from
## deeper under it leads nobody off the wall, who stands beside them does.
func _under_arrows() -> void:
	var house: BuildingBase = _house(_field + Vector2(100, 0), 5000)
	var shooter: BuildingBase = _house(_field + Vector2(330, 0), 5000)
	shooter.tower_attack_damage = 1
	shooter.tower_attack_range = 320.0
	await _men_at(house.global_position + Vector2(70, 0))
	_sel.attack_command.emit(house)
	await step(3.0)
	expect(_men.all(func(man: UnitBase) -> bool: return man.attack_building_target == house), "fixture: not all are at the wall")
	var from: Vector2 = (_men[0] as UnitBase).global_position
	var bow: UnitBase = _foe(from.move_toward(shooter.global_position, 150.0), 2.0)
	bow.attack_range = 200.0
	bow.command_attack(_men[0])
	var health: float = _men[0].hp
	var left: Array[int] = [0]
	await step_until(func() -> bool:
		left[0] += int(_men.any(func(man: UnitBase) -> bool: return man.attack_target == bow))
		return false, 4.0)
	expect(_men[0].hp < health, "fixture: he does not strike")
	expect(left[0] == 0, "they follow him deeper under the arrows")
	remove([bow])
	var foe: UnitBase = _foe(from.move_toward(shooter.global_position, 24.0), 2.0)
	foe.command_attack(_men[0])
	expect(await step_until(func() -> bool: return _men.any(func(man: UnitBase) -> bool: return man.attack_target == foe), 4.0), "under arrows nobody answers the one beside them")
	remove([foe])
	_clear([house, shooter])


func _after_a_save() -> void:
	var house: BuildingBase = _house(_field + Vector2(170, 0), 60)
	await _men_at(_field + Vector2(-230, 0))
	_march_at(house)
	await step(0.5)
	await save_and_reload()
	var soldiers: Array = main._player_units[0].filter(func(unit: Variant) -> bool: return is_instance_valid(unit) and unit.unit_type == T.INFANTRY and unit._ordered_place.is_finite())
	expect(soldiers.size() == 3 and soldiers.all(func(unit: UnitBase) -> bool: return UnitBattleSense.holds_building_order(unit)), "after loading they forget the House: %d" % soldiers.size())
	_sel = map.selection_mgr
	_men.assign(soldiers)
	for entry: Variant in main._player_buildings[1].duplicate():
		if is_instance_valid(entry) and entry.building_type == B.HOUSE and entry.global_position.distance_to(_field) < 250.0:
			_clear([entry])


## Water all round it.
func _no_way() -> void:
	var house: BuildingBase = _house(_field + Vector2(170, 0), 60)
	var corner: Vector2i = map.world_to_tile(house.global_position)
	var ring: Array[Vector2i] = []
	for x: int in range(-2, house.footprint.x + 2):
		for y: int in range(-2, house.footprint.y + 2):
			if x < 0 or y < 0 or x >= house.footprint.x or y >= house.footprint.y:
				ring.append(corner + Vector2i(x, y))
	for tile: Vector2i in ring:
		map.pathfinding.set_solid(tile, true)
	await _men_at(_field + Vector2(20, 0))
	await step(0.6)
	_sel.attack_command.emit(house)
	expect(await step_until(func() -> bool: return line().begins_with("No way to the House"), 25.0), "nobody gets there and the line says '%s'" % line())
	for tile: Vector2i in ring:
		map.pathfinding.set_solid(tile, false)
	_clear([house])


# --- Helpers ---

func _men_at(at: Vector2) -> void:
	for index: int in 3:
		_men.append(place(T.INFANTRY, 0, at + Vector2(0, index * 24 - 24)))
	for man: UnitBase in _men:
		man.max_hp = 9999.0
		man.hp = 9999.0
	await look_at_place(_field)
	await step(0.5)
	_sel.select_many(_men)


func _march_at(house: BuildingBase) -> void:
	for man: UnitBase in _men:
		man.command_attack_move(house.global_position)
	UnitBattleSense.aim(_men, map.world_to_tile(house.global_position))


func _house(at: Vector2, health: int) -> BuildingBase:
	var house: BuildingBase = main._spawn_building(B.HOUSE, 1, free_tile(map.world_to_tile(at)))
	house.complete_instantly()
	house.max_hp = maxi(house.max_hp, health)
	house.hp = health
	return house


func _fell(house: Variant) -> bool:
	return not is_instance_valid(house) or house.hp <= 0


func _foe(at: Vector2, strength: float) -> UnitBase:
	var foe: UnitBase = place(T.INFANTRY, 1, at)
	foe.damage = strength
	foe.max_hp = 9999.0
	foe.hp = 9999.0
	foe.command_stop()
	return foe


func _clear(houses: Array) -> void:
	remove(_men)
	_men.clear()
	for house: Variant in houses:
		if is_instance_valid(house):
			main._player_buildings[1].erase(house)
			house.free()


func _open_field() -> Vector2:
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
