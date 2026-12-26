extends "res://tools/deck_fixture.gd"
## A pull up sends soldiers to attack everything on their way: people first, then
## the buildings they pass, also under arrows. A tap on the same place walks past
## the buildings, and a pull down fights nobody.

const T := UnitData.UnitType
const S := UnitBase.State
const B := BuildingData.BuildingType
const UP := Vector2(4, -60)
const DOWN := Vector2(-5, 60)

var _sel: SelectionManager
var _field: Vector2


func _init() -> void:
	screen = Vector2i(867, 669)


func run_cases() -> void:
	case_name = "deck_storm"
	_sel = map.selection_mgr
	_field = _open_field()
	await _three_ways_past_a_house()
	await _people_first()
	await _under_arrows()
	await _on_the_server()
	await _after_a_save()


## The same House beside the same way: a tap leaves it, down leaves it, up burns it.
func _three_ways_past_a_house() -> void:
	for way: String in ["tap", "down", "up"]:
		var men: Array[Node2D] = _squad()
		var house: BuildingBase = _house()
		var left: Array = [house]
		await _in_hand(men)
		var spot: Vector2 = screen_of(_field + Vector2(190, 0))
		var goal: Vector2 = world_of(spot)
		match way:
			"tap": tap_at(spot)
			"down": pull(spot, DOWN)
			"up": pull(spot, UP)
		expect(_sel.selected.is_empty(), "%s: they stay in the hand" % way)
		expect(men.all(func(man: UnitBase) -> bool: return UnitBattleSense.is_storming(man) == (way == "up")), "%s: who attacks all the way is wrong" % way)
		if way == "up":
			expect(line() == "4 attack all the way.", "the line says '%s'" % line())
			expect(await step_until(func() -> bool: return _is_down(left[0]), 60.0), "they walk past the House")
		var there: Callable = func() -> bool: return men.all(func(man: UnitBase) -> bool: return man.current_state == S.IDLE and man.global_position.distance_to(goal) < 130.0)
		expect(await step_until(there, 30.0), "%s: they do not arrive: %s" % [way, men.map(func(man: UnitBase) -> Array: return [man.current_state, roundi(man.global_position.distance_to(goal))])])
		if way != "up":
			expect(not _is_down(house) and house.hp == house.max_hp, "%s: they stopped at the House" % way)
		expect(not men.any(UnitBattleSense.is_storming), "%s: it does not end where the way ends" % way)
		_clear(men, [house])


## A soldier who comes while they burn it is next, then they finish the House.
func _people_first() -> void:
	var men: Array[Node2D] = _squad()
	var house: BuildingBase = _house()
	var left: Array = [house]  # They are freed when they fall.
	await _in_hand(men)
	pull(screen_of(_field + Vector2(190, 0)), UP)
	expect(await step_until(func() -> bool: return men.any(func(man: UnitBase) -> bool: return man.attack_building_target == left[0]), 20.0), "nobody strikes the House")
	var foe: UnitBase = place(T.INFANTRY, 1, house.global_position + Vector2(-60, 40))
	left.append(foe)
	expect(await step_until(func() -> bool: return men.any(func(man: UnitBase) -> bool: return man.attack_target == left[1]), 4.0), "they burn on while a soldier stands there")
	expect(await step_until(func() -> bool: return (not is_instance_valid(left[1]) or left[1].current_state == S.DEAD) and _is_down(left[0]), 60.0), "one of the two is left")
	_clear(men, [house])


## By himself nobody follows under the arrows of a tower. Who attacks all the way does.
func _under_arrows() -> void:
	for storms: bool in [false, true]:
		var men: Array[Node2D] = _squad()
		var tower: BuildingBase = main._spawn_building(B.WATCH_TOWER, 1, map.world_to_tile(_field + Vector2(60, -150)))
		tower.complete_instantly()
		var reach: float = tower.tower_attack_range
		var man: UnitBase = men[0]
		man.global_position = tower.global_position + Vector2(0, reach + 20.0)
		var foe: UnitBase = place(T.VILLAGER, 1, tower.global_position + Vector2(0, reach - 40.0))
		foe.command_stop()
		man.command_attack_move(man.global_position + Vector2(-150, 60))
		if storms:
			UnitBattleSense.storm([man])
		expect(UnitBattleSense.may_follow(foe, man) == storms, "storm %s: follows him under the arrows %s" % [storms, not storms])
		expect(UnitBattleSense.may_raze(tower, man) == storms, "storm %s: goes for the tower %s" % [storms, not storms])
		remove([foe])
		_clear(men, [tower])


func _on_the_server() -> void:
	var men: Array[Node2D] = _squad()
	var house: BuildingBase = _house()
	var left: Array = [house]  # They are freed when they fall.
	await frames(3)
	var server: Node = load("res://scripts/network/network_match.gd").new()
	add_child(server)
	server.main = main
	server.game_map = map
	server._register_server_entities()
	var goal: Vector2 = _field + Vector2(190, 0)
	var order: Dictionary = {"command": "storm", "ids": men.map(func(man: UnitBase) -> int: return NetworkSession.entity_id(man)), "position": [goal.x, goal.y]}
	expect(server.execute_command(1, order) != "" and not men.any(UnitBattleSense.is_storming), "the other player commands them")
	expect(server.execute_command(0, order.merged({"position": [90000.0, 0.0]}, true)) != "", "a place off the map is accepted")
	expect(server.execute_command(0, order) == "" and men.all(UnitBattleSense.is_storming), "the server refuses it")
	expect(await step_until(func() -> bool: return _is_down(left[0]), 60.0), "on the server they walk past the House")
	server.free()
	_clear(men, [house])


func _after_a_save() -> void:
	var men: Array[Node2D] = _squad()
	await _in_hand(men)
	pull(screen_of(_field + Vector2(190, 0)), UP)
	await save_and_reload()
	_sel = map.selection_mgr
	men.assign(main._player_units[0].filter(func(unit: UnitBase) -> bool: return unit.unit_type == T.INFANTRY))
	expect(men.size() == 4 and men.all(UnitBattleSense.is_storming), "after loading they only march: %s" % [men.map(UnitBattleSense.is_storming)])
	# Any other order ends it.
	(men[0] as UnitBase).command_attack_move(_field)
	expect(not UnitBattleSense.is_storming(men[0]), "a march after it is still one")
	remove(men)


# --- Helpers ---

func _squad() -> Array[Node2D]:
	var men: Array[Node2D] = []
	for index: int in 4:
		men.append(place(T.INFANTRY, 0, _field + Vector2(-190, index * 22 - 33)))
	return men


func _in_hand(men: Array[Node2D]) -> void:
	await look_at_place(_field)
	await wait(0.8)
	_sel.select_many(men)
	await frames(3)


## Close beside the middle of the way.
func _house() -> BuildingBase:
	var house: BuildingBase = main._spawn_building(B.HOUSE, 1, map.world_to_tile(_field + Vector2(0, -70)))
	house.complete_instantly()
	return house


func _is_down(house: Variant) -> bool:
	return not is_instance_valid(house) or house.state == BuildingBase.State.DESTROYED


func _clear(men: Array[Node2D], buildings: Array) -> void:
	remove(men)
	for building: Variant in buildings:
		if is_instance_valid(building):
			main._player_buildings[1].erase(building)
			building.free()


## Open ground far from both towns, with room to the left and the right.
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
