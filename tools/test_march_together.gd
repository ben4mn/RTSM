extends Node
## Who is sent with one order from different places arrives together: those ahead
## stop before the goal until most of them are there. Plain units on an emptied
## real map, stepped by hand at 20 thinks a second.

const MARCH := preload("res://scripts/main/attack_march_cohesion.gd")
const W := UnitData.UnitType.INFANTRY
const H := UnitData.UnitType.CAVALRY
const C := UnitData.UnitType.SIEGE
const SCENES: Dictionary = {
	W: preload("res://scenes/units/infantry.tscn"),
	H: preload("res://scenes/units/cavalry.tscn"),
	C: preload("res://scenes/units/siege.tscn"),
}
const GOAL := Vector2i(72, 40)
const FRONT := Vector2i(56, 40)
const HOME := Vector2i(11, 40)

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
	_test_two_halves()
	_test_riders()
	_test_late_recruits()
	_test_enemy_in_sight()
	_test_patience()
	_test_said_twice()
	_test_help_is_wanted()
	_test_other_order()
	_test_siege_behind()
	_map.free()
	if _failures.is_empty():
		print("[PASS] march_together")
		get_tree().quit(0)
	else:
		for failure: String in _failures:
			push_error("[FAIL] march_together: " + failure)
		get_tree().quit(1)


## Eight at the front and sixteen 45 tiles behind them.
func _test_two_halves() -> void:
	var gaps: Array[float] = []
	for by_hand: bool in [false, true]:
		var men: Array[UnitBase] = _group(W, 8, FRONT) + _group(W, 16, HOME)
		_send(men, by_hand)
		_step(3.0)
		if by_hand:
			_expect(MARCH.who_waits(men) == Vector2i(8, 16), "8 wait for the other 16, it says %s" % MARCH.who_waits(men))
			_expect(men.slice(0, 8).all(func(man: UnitBase) -> bool: return _tiles_to_goal(man) > 11.0), "they wait too near to the goal")
		var arrived: Array[float] = _arrivals(men, 60.0)
		print("%s: first after %.1f s, last after %.1f s" % ["together" if by_hand else "as before", arrived[0] + 3.0, arrived[-1] + 3.0])
		_expect(arrived.size() == 24, "%d of 24 arrive" % arrived.size())
		gaps.append(arrived[-1] - arrived[0])
		_clear()
	_expect(gaps[0] > 12.0, "the test proves nothing: %.1f s apart without waiting" % gaps[0])
	_expect(gaps[1] < 6.0, "the last one comes %.1f s after the first" % gaps[1])


## Nobody among them sets the pace, and they wait for each other all the same.
func _test_riders() -> void:
	var men: Array[UnitBase] = _group(H, 2, FRONT) + _group(H, 3, HOME)
	_send(men)
	_step(4.0)
	_expect(MARCH.who_waits(men) == Vector2i(2, 3), "Riders: %s" % MARCH.who_waits(men))
	var arrived: Array[float] = _arrivals(men, 40.0)
	_expect(arrived.size() == 5 and arrived[-1] - arrived[0] < 5.0, "Riders arrive %s" % [arrived])
	_clear()


func _test_late_recruits() -> void:
	var men: Array[UnitBase] = _group(W, 15, FRONT) + _group(W, 2, HOME)
	_send(men)
	for turn: int in 20:
		_step(0.5)
		_expect(MARCH.who_waits(men) == Vector2i.ZERO, "two late recruits hold up fifteen men")
	_clear()


func _test_enemy_in_sight() -> void:
	var men: Array[UnitBase] = _group(W, 4, FRONT) + _group(W, 8, HOME)
	_send(men)
	_step(3.0)
	_expect(MARCH.who_waits(men).x == 4, "four wait")
	var foe: UnitBase = _spawn(W, 1, _map.world_to_tile(men[0].global_position) + Vector2i(4, 0))
	foe.set_meta("still", true)
	_step(0.6)
	_expect(MARCH.who_waits(men) == Vector2i.ZERO, "they stand there in sight of an enemy")
	_step(2.0)
	_expect(men[0].current_state == UnitBase.State.ATTACKING or men[1].current_state == UnitBase.State.ATTACKING, "nobody goes at him")
	_clear()


## The others never come: they do not wait for ever.
func _test_patience() -> void:
	var men: Array[UnitBase] = _group(W, 2, FRONT) + _group(W, 4, HOME)
	_send(men)
	for man: UnitBase in men.slice(2):
		man.set_meta("still", true)
	_step(20.0)
	_expect(MARCH.who_waits(men).x == 2, "they give up after 20 s")
	_step(8.0)
	_expect(MARCH.who_waits(men) == Vector2i.ZERO and _tiles_to_goal(men[0]) < 12.0, "they wait for ever")
	_clear()


func _test_said_twice() -> void:
	var men: Array[UnitBase] = _group(W, 4, FRONT) + _group(W, 8, HOME)
	_send(men)
	_step(3.0)
	_expect(MARCH.who_waits(men).x == 4, "four wait")
	_send(men)
	_step(2.0)
	_expect(MARCH.who_waits(men) == Vector2i.ZERO and _tiles_to_goal(men[0]) < 13.0, "the same order once more does not send them")
	_clear()
	# Those who stand together never wait.
	men = _group(W, 8, FRONT)
	_expect(not _send(men)._gathers, "men who stand together wait")
	_clear()


## Friends fight at the goal: whoever comes goes in.
func _test_help_is_wanted() -> void:
	var men: Array[UnitBase] = _group(W, 4, FRONT + Vector2i(-6, 0)) + _group(W, 8, HOME)
	for owner: int in 2:
		_spawn(W, owner, GOAL + Vector2i(owner, 0)).set_meta("still", true)
	_send(men)
	for turn: int in 12:
		_step(0.5)
		_expect(MARCH.who_waits(men) == Vector2i.ZERO, "they wait while friends fight at the goal")
	_clear()


func _test_other_order() -> void:
	var men: Array[UnitBase] = _group(W, 4, FRONT) + _group(W, 8, HOME)
	_send(men)
	_step(3.0)
	men[0].command_move(_at(FRONT))
	var from: Vector2 = men[0].global_position
	_step(1.0)
	_expect(men[0].global_position.distance_to(from) > 30.0, "who gets another order still waits")
	_expect(MARCH.who_waits(men).x == 3, "his friends stop waiting with him")
	_clear()


## Two pieces of Siege start in front of six men.
func _test_siege_behind() -> void:
	for by_hand: bool in [false, true]:
		var siege: Array[UnitBase] = _group(C, 2, FRONT + Vector2i(-23, 0))
		var men: Array[UnitBase] = _group(W, 6, FRONT + Vector2i(-26, 0))
		_send(siege + men, by_hand)
		_step(9.0)
		var last_piece: float = siege.map(_tiles_to_goal).min()
		var first_man: float = men.map(_tiles_to_goal).min()
		_expect((last_piece > first_man + 1.0) == by_hand, "%s Siege has %.1f tiles to go, the first man %.1f" % ["by hand" if by_hand else "as before", last_piece, first_man])
		_clear()


# --- Helpers ---

func _group(type: int, count: int, tile: Vector2i) -> Array[UnitBase]:
	var men: Array[UnitBase] = []
	for index: int in count:
		@warning_ignore("integer_division")
		men.append(_spawn(type, 0, tile + Vector2i(index / 4, index % 4 - 2)))
	return men


func _send(men: Array[UnitBase], by_hand: bool = true) -> RefCounted:
	var orders: Array[Dictionary] = []
	for index: int in men.size():
		# Each has his own place there, as from the planner.
		@warning_ignore("integer_division")
		men[index].command_attack_move(_at(GOAL + Vector2i(index / 5, index % 5 - 2)))
		orders.append({"unit": men[index]})
	return MARCH.attach_group(orders, by_hand)


## When each of them came within three tiles of his place, in order.
func _arrivals(men: Array[UnitBase], limit: float) -> Array[float]:
	var arrived: Dictionary[UnitBase, float] = {}
	var clock: float = 0.0
	while clock < limit and arrived.size() < men.size():
		_step(0.1)
		clock += 0.1
		for man: UnitBase in men:
			if not arrived.has(man) and UnitBattleSense.tiles_on_ground(man.global_position - man.move_target) < 3.0:
				arrived[man] = clock
	var times: Array[float] = arrived.values()
	times.sort()
	return times


func _tiles_to_goal(man: UnitBase) -> float:
	return UnitBattleSense.tiles_on_ground(man.global_position - _at(GOAL))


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
		GameManager.game_time += 0.05
		for unit: Variant in _units.duplicate():
			if is_instance_valid(unit) and unit.current_state != UnitBase.State.DEAD and not unit.has_meta("still"):
				unit._process(0.05)


func _clear() -> void:
	for unit: Variant in _units:
		if is_instance_valid(unit):
			unit.free()
	_units.clear()
	GameManager.game_time += 5.0  # Nobody insists on an order of the case before.


func _expect(condition: bool, message: String) -> void:
	if not condition and message not in _failures:
		_failures.append(message)
