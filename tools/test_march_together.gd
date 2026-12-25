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
	_test_under_fire()
	_test_patience()
	_test_said_twice()
	_test_help_is_wanted()
	_test_other_order()
	_test_siege_behind()
	_test_said_three_times()
	_test_two_armies()
	_test_other_places()
	_test_own_site_attacked()
	_test_free_site()
	_test_their_last_minute()
	_test_three_parts()
	_test_no_way()
	_test_next_order()
	_test_one_siege()
	_test_count()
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


## Who has been told to go does not stop again at the next impatient tap, nor
## after they have waited long enough.
func _test_said_three_times() -> void:
	var men: Array[UnitBase] = _group(W, 4, FRONT) + _group(W, 8, HOME)
	_send(men)
	_step(3.0)
	_expect(MARCH.who_waits(men).x == 4, "four wait")
	for tap: int in 3:
		_send(men)
		_step(1.5)
		_expect(MARCH.who_waits(men) == Vector2i.ZERO, "tap %d on the same place stops them again" % (tap + 2))
	_clear()
	men = _group(W, 2, FRONT) + _group(W, 4, HOME)
	_send(men)
	for man: UnitBase in men.slice(2):
		man.set_meta("still", true)
	_step(27.5)
	_expect(MARCH.who_waits(men) == Vector2i.ZERO, "they wait longer than the limit")
	_send(men)
	_step(1.0)
	_expect(MARCH.who_waits(men) == Vector2i.ZERO, "they waited to the limit and the same order makes them wait again")
	_clear()


## Another army that waits elsewhere changes nothing about that.
func _test_two_armies() -> void:
	var men: Array[UnitBase] = _group(W, 4, FRONT) + _group(W, 8, HOME)
	var others: Array[UnitBase] = _group(W, 4, FRONT + Vector2i(0, 24)) + _group(W, 8, HOME + Vector2i(0, 24))
	_send(men)
	_send(others, true, GOAL + Vector2i(0, 24))
	_step(4.0)
	_expect(MARCH.who_waits(men).x == 4 and MARCH.who_waits(others).x == 4, "both armies wait")
	_send(men)
	_step(1.0)
	_expect(MARCH.who_waits(men) == Vector2i.ZERO, "the first army does not go when it is told again")
	_expect(MARCH.who_waits(others).x == 4, "the other army goes with it")
	_clear()


## A thumb that corrects the place does not begin the wait anew each time.
func _test_other_places() -> void:
	var men: Array[UnitBase] = _group(W, 2, FRONT) + _group(W, 4, HOME)
	for man: UnitBase in men.slice(2):
		man.set_meta("still", true)
	var waited: float = 0.0
	for turn: int in 9:
		_send(men, true, GOAL + Vector2i(0, 4 if turn % 2 == 0 else -4))
		for tick: int in 10:
			_step(0.5)
			waited += 0.5 if MARCH.who_waits(men).x > 0 else 0.0
	_expect(waited > 5.0 and waited <= MARCH.WAIT_SECONDS + 1.0, "they stood for %.1f s" % waited)
	_clear()


## The enemy takes his own shrine or Site, and nobody of his is there.
func _test_own_site_attacked() -> void:
	for site: Node2D in [_map.shrines[0], _map.sacred_site]:
		var before: Vector2 = site.global_position
		site.global_position = _at(GOAL)
		for held: bool in [false, true]:
			site.owning_player = 0 if held else -1
			site.state = site.SiteState.CAPTURED if held else site.SiteState.NEUTRAL
			site.capture_progress = 1.0 if held else 0.0
			site._being_neutralized = held
			var men: Array[UnitBase] = _group(W, 4, FRONT) + _group(W, 8, HOME)
			_enemy_in_sight()
			_send(men)
			_step(3.0)
			_expect((MARCH.who_waits(men).x == 0) == held, "%s, %s: %s" % [site.name, "his own" if held else "nobody's", MARCH.who_waits(men)])
			_clear()
		site.owning_player = -1
		site.state = site.SiteState.NEUTRAL
		site.capture_progress = 0.0
		site._being_neutralized = false
		site.global_position = before


## Nobody is there to wait for: to a shrine each goes at his own pace, to the Sacred
## Site they go on together. With an enemy in sight, or on a Site he holds, they wait.
func _test_free_site() -> void:
	for site: Node2D in [_map.shrines[0], _map.sacred_site]:
		var before: Vector2 = site.global_position
		site.global_position = _at(GOAL)
		for case: String in ["free", "guarded", "his"]:
			site.owning_player = 1 if case == "his" else -1
			if case == "guarded":
				_enemy_in_sight()
			var men: Array[UnitBase] = _group(W, 4, FRONT) + _group(H, 2, FRONT + Vector2i(-4, 0)) + _group(W, 8, HOME)
			_send(men)
			_step(3.0)
			var waits: bool = case == "guarded" or case == "his" and site == _map.sacred_site
			_expect((MARCH.who_waits(men).x > 0) == waits, "%s, %s: %s wait" % [site.name, case, MARCH.who_waits(men)])
			if case == "free":
				_expect((men[4].get_attack_march() == null) == (site != _map.sacred_site), "%s: the pace of the Riders" % site.name)
				_step(12.0)
				_expect(men.slice(0, 6).all(func(man: UnitBase) -> bool: return _tiles_to_goal(man) < 4.0), "%s: those in front are not there" % site.name)
			_clear()
		site.owning_player = -1
		site.global_position = before


## The enemy wins in less than a minute: nobody waits for anybody.
func _test_their_last_minute() -> void:
	var site: Node2D = _map.sacred_site
	var before: Vector2 = site.global_position
	site.global_position = _at(GOAL)
	site.owning_player = 1
	site.state = site.SiteState.CAPTURED
	site.capture_progress = 1.0
	site.clock_ticking = true
	for left: float in [120.0, 50.0]:
		site.victory_timer = site.victory_hold_time - left
		var men: Array[UnitBase] = _group(W, 4, FRONT) + _group(W, 8, HOME)
		_send(men)
		_step(3.0)
		_expect((MARCH.who_waits(men).x > 0) == (left > 60.0), "with %d s left on their clock: %s" % [left, MARCH.who_waits(men)])
		_clear()
	site.owning_player = -1
	site.state = site.SiteState.NEUTRAL
	site.capture_progress = 0.0
	site.clock_ticking = false
	site.victory_timer = 0.0
	site.global_position = before


## Three parts: the first waits for the second, and both go without the third.
func _test_three_parts() -> void:
	var men: Array[UnitBase] = _group(W, 6, FRONT) + _group(W, 6, FRONT + Vector2i(-18, 0)) + _group(W, 6, HOME)
	_send(men)
	var longest: float = _longest_wait(men, 60.0)
	var arrived: int = men.filter(func(man: UnitBase) -> bool: return _tiles_to_goal(man) < 6.0).size()
	print("three parts: waited %.1f s" % longest)
	_expect(longest > 2.0 and longest <= MARCH.WAIT_SECONDS + 1.0, "three parts wait %.1f s" % longest)
	_expect(arrived == 18, "%d of 18 arrive" % arrived)
	_clear()


## Water around the second part.
func _test_no_way() -> void:
	var ring: Array[Vector2i] = []
	for y: int in range(-7, 8):
		for x: int in range(-7, 8):
			if maxi(absi(x), absi(y)) == 7:
				ring.append(HOME + Vector2i(x, y))
	for tile: Vector2i in ring:
		_map.pathfinding.update_tile(tile, MapData.TileType.WATER)
	var men: Array[UnitBase] = _group(W, 4, FRONT) + _group(W, 8, HOME)
	_send(men)
	var longest: float = _longest_wait(men, 45.0)
	print("no way: waited %.1f s" % longest)
	_expect(longest <= MARCH.WAIT_SECONDS + 1.0, "they wait %.1f s for people who cannot come" % longest)
	_expect(men.slice(0, 4).all(func(man: UnitBase) -> bool: return _tiles_to_goal(man) < 6.0), "who can get there does not")
	_clear()
	for tile: Vector2i in ring:
		_map.pathfinding.update_tile(tile, MapData.TileType.GRASS)


## A pull up while they wait changes nothing, and is done afterwards.
func _test_next_order() -> void:
	var men: Array[UnitBase] = _group(W, 4, FRONT) + _group(W, 8, HOME)
	_send(men)
	_step(3.0)
	var next: Vector2 = _at(GOAL + Vector2i(0, 20))
	NextOrders.give(men, next, null)
	_step(1.0)
	_expect(MARCH.who_waits(men).x == 4, "a next order ends the wait: %s" % MARCH.who_waits(men))
	_step(75.0)
	_expect(men.all(func(man: UnitBase) -> bool: return UnitBattleSense.tiles_on_ground(man.global_position - next) < 7.0), "the next order is not done")
	_clear()


## One piece of Siege and ten men, from one place: nobody waits, all arrive.
func _test_one_siege() -> void:
	var men: Array[UnitBase] = _group(C, 1, FRONT + Vector2i(-20, 0)) + _group(W, 10, FRONT + Vector2i(-23, 0))
	_send(men)
	var arrived: Array[float] = _arrivals(men, 60.0)
	print("one Siege: %s" % [arrived])
	_expect(arrived.size() == 11 and arrived[-1] - arrived[0] < 8.0, "Siege and men arrive %s" % [arrived])
	_clear()


## Under the arrows of a building, or hit a moment ago, nobody waits and nobody is
## waited for.
func _test_under_fire() -> void:
	for case: String in ["calm", "arrows", "hit"]:
		var men: Array[UnitBase] = _group(W, 4, FRONT) + _group(W, 8, HOME)
		_send(men)
		_step(3.0)
		_expect(MARCH.who_waits(men) == Vector2i(4, 8), "%s: %s wait before it begins" % [case, MARCH.who_waits(men)])
		var tower: BuildingBase = null
		if case == "arrows":
			tower = load("res://scenes/buildings/watch_tower.tscn").instantiate()
			tower.player_owner = 1
			_map.get_node("BuildingsContainer").add_child(tower)
			# So far off that nobody turns against it.
			tower.global_position = men[0].global_position + Vector2(0, -500)
			tower.complete_instantly()
			tower.set_process(false)
			tower.tower_attack_range = 620.0
		elif case == "hit":
			for man: UnitBase in men.slice(0, 4):
				man._hit_at = man._simulation_elapsed_seconds
		_step(1.0)
		_expect((MARCH.who_waits(men).x == 4) == (case == "calm"), "%s: %s wait" % [case, MARCH.who_waits(men)])
		if tower != null:
			tower.free()
		_clear()


## The number is right from the first moment, while the last of those in front
## are still walking up: it is said only once.
func _test_count() -> void:
	var men: Array[UnitBase] = _group(W, 2, FRONT) + _group(W, 4, FRONT + Vector2i(-7, 0)) + _group(W, 12, HOME)
	_send(men)
	for turn: int in 40:
		_step(0.1)
		var told: Vector2i = MARCH.who_waits(men)
		_expect(told in [Vector2i.ZERO, Vector2i(6, 12)], "it says that %s" % told)
	_expect(MARCH.who_waits(men).x == 6, "six wait")
	_clear()


# --- Helpers ---

## Beside the goal, and one of yours looks at him from outside.
func _enemy_in_sight() -> void:
	_spawn(W, 1, GOAL + Vector2i(0, 8)).set_meta("still", true)
	_spawn(W, 0, GOAL + Vector2i(0, 11)).set_meta("still", true)


## The longest any one of them stood and waited.
func _longest_wait(men: Array[UnitBase], seconds: float) -> float:
	var waited: Dictionary[UnitBase, float] = {}
	for turn: int in int(seconds / 0.25):
		_step(0.25)
		for man: UnitBase in men:
			if man.get_attack_march() != null and man.get_attack_march()._waiting.has(man.get_instance_id()):
				waited[man] = waited.get(man, 0.0) + 0.25
	return waited.values().max() if not waited.is_empty() else 0.0


func _group(type: int, count: int, tile: Vector2i) -> Array[UnitBase]:
	var men: Array[UnitBase] = []
	for index: int in count:
		@warning_ignore("integer_division")
		men.append(_spawn(type, 0, tile + Vector2i(index / 4, index % 4 - 2)))
	return men


func _send(men: Array[UnitBase], by_hand: bool = true, goal: Vector2i = GOAL) -> RefCounted:
	var orders: Array[Dictionary] = []
	for index: int in men.size():
		# Each has his own place there, as from the planner.
		@warning_ignore("integer_division")
		men[index].command_attack_move(_at(goal + Vector2i(index / 5, index % 5 - 2)))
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
	GameManager.game_time += 60.0  # Nobody insists on an order of the case before.


func _expect(condition: bool, message: String) -> void:
	if not condition and message not in _failures:
		_failures.append(message)
