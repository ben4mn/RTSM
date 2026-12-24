extends Node
## How soldiers get about: they march through empty land and walk in sight of an
## enemy, a runner goes around the enemies and hits back when they hold him, and
## idle men go to a friend who fights. Plain units on an emptied real map,
## stepped by hand at 20 thinks a second.

const MARCH := preload("res://scripts/main/attack_march_cohesion.gd")
const W := UnitData.UnitType.INFANTRY
const A := UnitData.UnitType.ARCHER
const H := UnitData.UnitType.CAVALRY
const SCENES: Dictionary = {
	W: preload("res://scenes/units/infantry.tscn"),
	A: preload("res://scenes/units/archer.tscn"),
	H: preload("res://scenes/units/cavalry.tscn"),
	UnitData.UnitType.SIEGE: preload("res://scenes/units/siege.tscn"),
}

var _map: Node2D
var _units: Array[UnitBase] = []
var _failures: Array[String] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	AudioManager.set_all_enabled(false)
	GameManager.set_process(false)
	get_tree().current_scene = null
	GameManager.initialize_game(2)
	GameManager.selected_map_seed = 101
	GameManager.current_state = GameManager.GameState.PLAYING
	_map = load("res://scenes/map/game_map.tscn").instantiate()
	add_child(_map)
	await get_tree().process_frame
	_map.propagate_call("set_process", [false])
	(_map.get_node("FogOfWar") as FogManager).owning_player = -1
	for y: int in MapData.MAP_HEIGHT:
		for x: int in MapData.MAP_WIDTH:
			_map.pathfinding.update_tile(Vector2i(x, y), MapData.TileType.GRASS)
	_test_pace()
	_test_group()
	_test_way_around()
	await _test_held()
	_test_help()
	_test_site()
	_map.free()
	if _failures.is_empty():
		print("[PASS] marching")
		get_tree().quit(0)
	else:
		for failure: String in _failures:
			push_error("[FAIL] marching: " + failure)
		get_tree().quit(1)


func _test_pace() -> void:
	var foot: float = UnitData.UNITS[W]["speed"] * Marching.PACE[W]
	_expect(absf(UnitData.UNITS[UnitData.UnitType.SIEGE]["speed"] * Marching.PACE[UnitData.UnitType.SIEGE] - foot) < 1.0, "Siege does not keep up with men on foot")
	for type: int in SCENES:
		var man: UnitBase = _spawn(type, 0, Vector2i(20, 20))
		var start: Vector2 = man.global_position
		man.command_attack_move(_at(Vector2i(60, 20)))
		_step(4.0)
		var way: float = man.global_position.distance_to(start)
		var pace: float = {H: 1.2, UnitData.UnitType.SIEGE: 1.83}.get(type, 1.4)
		_expect(absf(way - man.speed * pace * 4.0) < 12.0, "%s came %.0f in 4 s" % [man.get_unit_type(), way])
		var foe: UnitBase = _spawn(W, 1, _map.world_to_tile(man.global_position) + Vector2i(2 if type == UnitData.UnitType.SIEGE else 4, 0))
		foe.set_meta("still", true)
		_step(0.3)
		_expect(is_equal_approx(man.get_movement_speed(), man.speed), "he goes on at %.0f in sight of an enemy" % man.get_movement_speed())
		_clear()


## One of them sees somebody: everybody walks, also who sees nobody himself.
func _test_group() -> void:
	var front: UnitBase = _spawn(W, 0, Vector2i(30, 30))
	var back: UnitBase = _spawn(W, 0, Vector2i(18, 30))
	var rider: UnitBase = _spawn(H, 0, Vector2i(18, 32))
	var orders: Array[Dictionary] = []
	for man: UnitBase in _units:
		man.command_attack_move(_at(Vector2i(70, 30)))
		orders.append({"unit": man})
	MARCH.attach_group(orders)
	_step(1.0)
	_expect(is_equal_approx(back.get_movement_speed(), back.speed * 1.4) and is_equal_approx(rider.get_movement_speed(), back.speed * 1.4), "together they march at %.0f and %.0f" % [back.get_movement_speed(), rider.get_movement_speed()])
	var foe: UnitBase = _spawn(W, 1, _map.world_to_tile(front.global_position) + Vector2i(4, 0))
	foe.set_meta("still", true)
	_step(0.3)
	_expect(is_equal_approx(back.get_movement_speed(), back.speed) and is_equal_approx(rider.get_movement_speed(), back.speed), "the last ones go on at %.0f and %.0f" % [back.get_movement_speed(), rider.get_movement_speed()])
	_clear()


## His straight way leads through four enemies.
func _test_way_around() -> void:
	var man: UnitBase = _spawn(W, 0, Vector2i(30, 30))
	for index: int in 4:
		_spawn(W, 1, Vector2i(38, 27 + index * 2)).set_meta("still", true)
	# Somebody of his side sees them.
	_spawn(W, 0, Vector2i(38, 36)).set_meta("still", true)
	man.command_move(_at(Vector2i(50, 30)))
	UnitBattleSense.run(man)
	var nearest: float = INF
	for tick: int in 700:
		_step(0.05)
		for foe: UnitBase in _units:
			if foe.player_owner == 1:
				nearest = minf(nearest, UnitBattleSense.tiles_on_ground(foe.global_position - man.global_position))
	# Out of a blade's reach, and no farther: a wide circle strikes too late.
	_expect(nearest > 1.6 and nearest < 4.0, "he ran past an enemy at %.1f tiles" % nearest)
	_expect(man.global_position.distance_to(_at(Vector2i(50, 30))) < 8.0, "he arrives, %s" % man.global_position)
	_clear()


## Riders outrun him. He turns after a while, and runs on when they are dead.
func _test_held() -> void:
	var man: UnitBase = _spawn(W, 0, Vector2i(20, 40))
	man.max_hp = 2000.0
	man.hp = 2000.0
	var riders: Array = [_spawn(H, 1, Vector2i(18, 40)), _spawn(H, 1, Vector2i(18, 41))]
	for rider: UnitBase in riders:
		rider.hp = 20.0
		rider.command_attack(man)
	man.command_move(_at(Vector2i(70, 40)))
	UnitBattleSense.run(man)
	_step(1.0)
	_expect(riders.all(func(rider: UnitBase) -> bool: return rider.hp == 20.0), "he does not turn at once")
	await _step_and_land(14.0)
	_expect(riders.all(func(rider: Variant) -> bool: return not is_instance_valid(rider) or rider.current_state == UnitBase.State.DEAD), "he hits those who hold him")
	_expect(man.current_state == UnitBase.State.MOVING and man._told_to_run and not man._cornered, "then he runs on")
	await _step_and_land(20.0)
	_expect(man.global_position.distance_to(_at(Vector2i(70, 40))) < 12.0, "he gets home, %s" % man.global_position)
	_clear()


## Friends 250 away go to him within 0.4 s. Who was told to run does not.
func _test_help() -> void:
	var friend: UnitBase = _spawn(W, 0, Vector2i(40, 40))
	var foe: UnitBase = _spawn(W, 1, Vector2i(40, 40))
	foe.global_position = friend.global_position + Vector2(20, 0)
	var helper: UnitBase = _spawn(W, 0, Vector2i(40, 40))
	helper.global_position = friend.global_position + Vector2(-230, 0)
	var beside: UnitBase = _spawn(W, 0, Vector2i(40, 40))
	beside.global_position = friend.global_position + Vector2(-330, 0)
	var ran: UnitBase = _spawn(W, 0, Vector2i(40, 40))
	ran.global_position = friend.global_position + Vector2(-230, 32)
	ran._told_to_run = true
	ran._post = ran.global_position
	ran._ran_here = true
	friend.command_attack(foe)
	foe.command_attack(friend)
	_step(0.45)
	_expect(helper.current_state == UnitBase.State.ATTACKING and helper.attack_target == foe, "he helps his friend")
	_step(0.4)
	_expect(beside.current_state == UnitBase.State.ATTACKING, "the one beside the helper stays behind")
	_expect(ran.current_state == UnitBase.State.IDLE, "who ran stays")
	_clear()


## Who holds the Sacred Site goes no farther than he can hit from its ring.
func _test_site() -> void:
	var site: Node2D = _map.sacred_site
	var guard: UnitBase = _spawn(W, 0, _map.world_to_tile(site.global_position))
	var friend: UnitBase = _spawn(W, 0, Vector2i.ZERO)
	friend.global_position = site.global_position + Vector2(site.get_capture_radius_world() + 30.0, 0)
	var foe: UnitBase = _spawn(W, 1, Vector2i.ZERO)
	foe.global_position = friend.global_position + Vector2(20, 0)
	friend.command_attack(foe)
	foe.command_attack(friend)
	site.owning_player = 0
	_step(0.5)
	_expect(guard.current_state == UnitBase.State.IDLE, "he holds the Site")
	site.owning_player = 1
	_step(0.5)
	_expect(guard.current_state == UnitBase.State.ATTACKING, "it is not his: he helps")
	_clear()


func _spawn(type: int, owner: int, tile: Vector2i) -> UnitBase:
	var unit: UnitBase = SCENES[type].instantiate()
	unit.player_owner = owner
	_map.get_node("UnitsContainer").add_child(unit)
	unit.global_position = _at(tile)
	unit.set_process(false)
	_units.append(unit)
	return unit


func _at(tile: Vector2i) -> Vector2:
	return _map.tile_to_world(tile)


func _step(seconds: float) -> void:
	for tick: int in maxi(1, roundi(seconds / 0.05)):
		for unit: Variant in _units.duplicate():
			if is_instance_valid(unit) and unit.current_state != UnitBase.State.DEAD and not unit.has_meta("still"):
				unit._process(0.05)


## Blows land on the next frame.
func _step_and_land(seconds: float) -> void:
	for tick: int in roundi(seconds / 0.05):
		_step(0.05)
		if tick % 4 == 0:
			await get_tree().process_frame


func _clear() -> void:
	for unit: Variant in _units:
		if is_instance_valid(unit):
			unit.free()
	_units.clear()


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
