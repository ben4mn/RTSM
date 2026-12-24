extends "res://tools/deck_fixture.gd"
## An order for later: each group sets out by itself when it is done, and an
## attack begins with four.

const T := UnitData.UnitType
const S := UnitBase.State
const BESIDE_PX := 80.0

var _field: Vector2


func _init() -> void:
	speed = 1.0


func run_cases() -> void:
	case_name = "deck_next_groups"
	map.fog_of_war.reveal_all()
	_field = _open_field()
	await _fighters_follow()
	await _hitting_a_wall_holds_nobody()
	await _takers_follow()
	await _an_attack_begins_with_four()
	await _two_wait_for_the_rest()


## Three are done, two are still at grips with somebody who does not fall.
func _fighters_follow() -> void:
	var men: Array[Node2D] = _row(5, _field, 24)
	var foe: UnitBase = _foe(_field + Vector2(150, 0))
	foe.set_process(false)
	await frames(3)
	# They came from a run and do not go into the fight of the others.
	for unit: UnitBase in men.slice(0, 3):
		unit._ran_here = true
		unit._post = unit.global_position
	for unit: UnitBase in men.slice(3):
		unit.global_position = foe.global_position + Vector2(-20, 0)
		unit.command_attack(foe)
	var goal: Vector2 = _field + Vector2(-220, 60)
	NextOrders.give(men, goal, null)
	expect(await step_until(func() -> bool: return men.slice(0, 3).all(func(unit: UnitBase) -> bool: return unit.queued_orders.is_empty()), 5.0), "those who are done wait for those who fight")
	expect(men.slice(3).all(func(unit: UnitBase) -> bool: return unit.attack_target == foe and unit.queued_orders.size() == 1), "those who fight leave it")
	foe.hp = 1.0
	expect(await step_until(func() -> bool: return men.slice(3).all(func(unit: UnitBase) -> bool: return unit.queued_orders.is_empty()), 15.0), "after the fight they do not follow")
	remove(men)


func _hitting_a_wall_holds_nobody() -> void:
	var men: Array[Node2D] = _row(5, _field, 24)
	var house: BuildingBase = _house(_field + Vector2(150, 0))
	house.max_hp = 9999
	house.hp = 9999
	await frames(3)
	men[4].command_attack_building(house)
	NextOrders.give(men, _field + Vector2(-220, 60), null)
	expect(await step_until(func() -> bool: return men.slice(0, 4).all(func(unit: UnitBase) -> bool: return unit.queued_orders.is_empty()), 3.0), "one at a wall keeps four from going")
	expect(men[4].attack_building_target == house and men[4].queued_orders.size() == 1, "he leaves the wall")
	remove(men)
	_raze(house)


## A shrine is taken by those who stand at it. The others go on.
func _takers_follow() -> void:
	var shrine: Node2D = map.shrines[0]
	shrine.owning_player = -1
	shrine.capture_progress = 0.0
	var at: Vector2 = shrine.global_position
	var men: Array[Node2D] = _row(2, at + Vector2(10, 10), 14)
	men.append_array(_row(4, at + Vector2(shrine.get_capture_radius_world() + BESIDE_PX, 0), 20))
	await frames(3)
	NextOrders.give(men, at + Vector2(0, 260), null)
	expect(await step_until(func() -> bool: return men.slice(2).all(func(unit: UnitBase) -> bool: return unit.queued_orders.is_empty()), 6.0), "those outside wait for the shrine")
	expect(men[0].queued_orders.size() == 1 and shrine.capture_progress < 1.0, "they leave the shrine before it is theirs")
	expect(await step_until(func() -> bool: return men.slice(0, 2).all(func(unit: UnitBase) -> bool: return unit.queued_orders.is_empty()), 60.0), "the two never follow")
	expect(shrine.owning_player == 0 and shrine.capture_progress >= 1.0, "they left at %.2f" % shrine.capture_progress)
	remove(men)


func _an_attack_begins_with_four() -> void:
	var house: BuildingBase = _house(_field + Vector2(170, 0))
	house.max_hp = 9999
	house.hp = 9999
	var men: Array[Node2D] = _row(4, _field, 24)
	var late: UnitBase = place(T.INFANTRY, 0, _field + Vector2(-420, 0))
	await frames(3)
	late.command_attack_move(_field)
	await frames(2)
	NextOrders.give(men + ([late] as Array[Node2D]), house.global_position, house)
	expect(await step_until(func() -> bool: return men.all(func(unit: UnitBase) -> bool: return unit.attack_building_target == house), 1.5), "four on the spot wait for one more")
	expect(late.queued_orders.size() == 1, "the late one does not come first")
	expect(await step_until(func() -> bool: return late.attack_building_target == house, 20.0), "the late one never comes after")
	remove(men + ([late] as Array[Node2D]))
	_raze(house)


## Two are no group: they wait, and then all attack together.
func _two_wait_for_the_rest() -> void:
	var house: BuildingBase = _house(_field + Vector2(170, 0))
	house.max_hp = 9999
	house.hp = 9999
	var men: Array[Node2D] = _row(2, _field + Vector2(-60, 0), 24)
	var late: Array[Node2D] = _row(3, _field + Vector2(-240, 0), 24)
	await frames(3)
	for unit: UnitBase in late:
		unit.command_attack_move(_field + Vector2(0, 20))
	for unit: UnitBase in men:
		unit.command_attack_move(_field)
	await frames(2)
	NextOrders.give(men + late, house.global_position, house)
	expect(await step_until(func() -> bool: return men.all(func(unit: UnitBase) -> bool: return unit.attack_building_target == house), 20.0), "they never begin")
	var with_them: int = late.filter(func(unit: UnitBase) -> bool: return unit.queued_orders.is_empty()).size()
	expect(with_them >= 2, "two begin a siege alone, %d of the others are with them" % with_them)
	remove(men + late)
	_raze(house)


# --- Helpers ---

func _row(count: int, at: Vector2, gap: float) -> Array[Node2D]:
	var men: Array[Node2D] = []
	for index: int in count:
		men.append(place(T.INFANTRY, 0, at + Vector2(0, (index - count * 0.5) * gap)))
	return men


func _foe(at: Vector2) -> UnitBase:
	var foe: UnitBase = place(T.INFANTRY, 1, at)
	foe.damage = 0.0
	foe.max_hp = 9999.0
	foe.hp = 9999.0
	foe.command_stop()
	return foe


func _house(at: Vector2) -> BuildingBase:
	var house: BuildingBase = main._spawn_building(BuildingData.BuildingType.HOUSE, 1, map.world_to_tile(at))
	house.complete_instantly()
	return house


func _raze(building: BuildingBase) -> void:
	main._player_buildings[1].erase(building)
	building.free()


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
