extends Node
## Where a person's soldiers stay: a run ends where they arrive, who stands idle
## keeps his place, a next order does not wait behind a wall, and who was sent
## together arrives together. Solo and on a match server.

const GAME_MAP: PackedScene = preload("res://scenes/map/game_map.tscn")
const HOUSE: PackedScene = preload("res://scenes/buildings/house.tscn")
const TOWN_CENTER: PackedScene = preload("res://scenes/buildings/town_center.tscn")
const SOLO_STATE: Script = preload("res://scripts/main/solo_match_state.gd")
const W: int = UnitData.UnitType.INFANTRY
const A: int = UnitData.UnitType.ARCHER
const H: int = UnitData.UnitType.CAVALRY
const SCENES: Dictionary = {
	W: preload("res://scenes/units/infantry.tscn"),
	A: preload("res://scenes/units/archer.tscn"),
	H: preload("res://scenes/units/cavalry.tscn"),
}
const MARCH: Script = preload("res://scripts/main/attack_march_cohesion.gd")
const STEP: float = 0.05

var _map: Node2D
var _center: Vector2
var _spawned: Array[Node] = []
var _online: bool = false
var _failures: Array[String] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	AudioManager.set_all_enabled(false)
	GameManager.set_process(false)
	GameManager.initialize_game(2)
	GameManager.selected_map_seed = 101
	get_tree().current_scene = null
	_map = GAME_MAP.instantiate() as Node2D
	add_child(_map)
	await get_tree().process_frame
	_map.process_mode = Node.PROCESS_MODE_DISABLED
	(_map.get_node("FogOfWar") as FogManager).owning_player = -1
	for y: int in MapData.MAP_HEIGHT:
		for x: int in MapData.MAP_WIDTH:
			_map.pathfinding.update_tile(Vector2i(x, y), MapData.TileType.GRASS)
	_center = _map.tile_to_world(Vector2i(MapData.MAP_WIDTH / 2, MapData.MAP_HEIGHT / 2))
	# The Sacred Site lies in the middle. It is taken already, or a next order
	# would wait for it, and here the clock of the match stands still.
	_map.sacred_site.owning_player = 0
	_map.sacred_site.capture_progress = 1.0
	for online: bool in [false, true]:
		_online = online
		NetworkSession.online = online
		NetworkSession.server_mode = online
		for check: Callable in [
			_test_run_ends_on_arrival, _test_pursuers_are_fought, _test_raiders_near_runners, _test_runners_stay_out_of_arrows, _test_other_walks_are_no_run,
			_test_one_place, _test_town_comes_down, _test_march_passes_walls, _test_march_at_a_building, _test_next_order_leaves_the_wall, _test_waiting_men_leave_walls, _test_gallop, _test_together, _test_together_until_a_fight, _test_run_apart,
		]:
			check.call()
			_clear()
	NetworkSession.online = false
	NetworkSession.server_mode = false
	_online = false
	for check: Callable in [_test_computer_keeps_its_rules, _test_saved]:
		check.call()
		_clear()
	for failure: String in _failures:
		push_error("[FAIL] soldier_posts: " + failure)
	if _failures.is_empty():
		print("[PASS] soldier_posts: runs, places, next orders, gallops, marches")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _run_to(unit: UnitBase, at: Vector2) -> void:
	unit.command_move(_center + at)
	UnitBattleSense.run(unit)


func _place(unit: UnitBase) -> Vector2:
	return unit.global_position - _center


func _live(units: Array, seconds: float) -> void:
	for tick: int in int(seconds / STEP):
		_step(units)


func _test_run_ends_on_arrival() -> void:
	var man: UnitBase = _unit(W, 0, Vector2.ZERO)
	var friend: UnitBase = _unit(W, 0, Vector2(10, 30))
	var enemy: UnitBase = _unit(W, 1, Vector2(24, 0))
	enemy.hp = 5000.0
	enemy.damage = 0.01
	for one: UnitBase in [man, friend]:
		one.command_attack(enemy)
	enemy.command_attack(man)
	_live([man, friend, enemy], 1.0)
	_run_to(man, Vector2(-100, 0))
	var fought: bool = false
	for tick: int in 60:
		enemy.global_position = man.global_position + Vector2(20, 0) if man.current_state == UnitBase.State.MOVING else _center + Vector2(24, 0)
		if tick % 10 == 0 and man.current_state == UnitBase.State.MOVING:
			man.respond_to_attacker(enemy)
		_step([man])
		fought = fought or man.current_state == UnitBase.State.ATTACKING
	_expect(not fought and man.current_state == UnitBase.State.IDLE and _place(man).distance_to(Vector2(-100, 0)) < 24.0, "a runner turned on the way: at %s, state %d" % [_place(man), man.current_state])
	_expect(not man._told_to_run, "arriving ends the run")
	friend.command_attack(enemy)
	enemy.command_attack(friend)
	_live([man, friend, enemy], 6.0)
	_expect(_place(man).distance_to(Vector2(-100, 0)) < 24.0 and friend.current_state == UnitBase.State.ATTACKING, "he walked back into the fight he ran from: %s" % _place(man))


func _test_pursuers_are_fought() -> void:
	var man: UnitBase = _unit(W, 0, Vector2.ZERO)
	var pursuer: UnitBase = _unit(W, 1, Vector2(24, 0))
	pursuer.hp = 5000.0
	pursuer.damage = 0.01
	pursuer.command_attack(man)
	_run_to(man, Vector2(-240, 0))
	_live([man, pursuer], 8.0)
	_expect(man.attack_target == pursuer and _place(man).distance_to(Vector2(-240, 0)) < 40.0, "who follows him is fought where he arrives: %s, state %d" % [_place(man), man.current_state])


func _test_raiders_near_runners() -> void:
	var man: UnitBase = _unit(W, 0, Vector2.ZERO)
	_run_to(man, Vector2(-60, 0))
	_live([man], 2.0)
	# Five tiles along a side of a tile, and five straight across the screen.
	for step: Vector2 in [Vector2(160, 80), Vector2(5.0 * 64.0 / sqrt(2.0), 0)]:
		var villager: UnitBase = _unit(W, 0, Vector2(-60, 0) + step)
		villager.unit_type = UnitData.UnitType.VILLAGER
		villager.hp = 5000.0
		var raider: UnitBase = _unit(W, 1, Vector2(-60, 0) + step + Vector2(-20, 0))
		raider.hp = 5000.0
		raider.damage = 0.01
		raider.command_attack(villager)
		_live([man, raider], 6.0)
		_expect(man.attack_target == raider and raider.hp < 5000.0, "raiders five tiles away hit villagers and nobody comes: %s from %s" % [_place(man), step])
		raider.current_state = UnitBase.State.DEAD
		villager.current_state = UnitBase.State.DEAD
		_live([man], 6.0)
		_expect(man.current_state == UnitBase.State.IDLE and _place(man).distance_to(Vector2(-60, 0)) < 30.0, "the raid is over and he does not go back to his place: %s" % _place(man))


func _test_runners_stay_out_of_arrows() -> void:
	var town: BuildingBase = _building(TOWN_CENTER, 1, Vector2(200, 0))
	_expect(town.tower_attack_damage > 0, "fixture: the town shoots")
	var outside: Vector2 = town.global_position - _center - Vector2(town.tower_attack_range + 40.0, 0)
	var man: UnitBase = _unit(W, 0, outside + Vector2(120, 0))
	_run_to(man, outside)
	_live([man], 5.0)
	var guard: UnitBase = _unit(W, 1, outside + Vector2(62, 0))
	guard.hp = 5000.0
	_live([man], 6.0)
	_expect(town.global_position.distance_to(man.global_position) > town.tower_attack_range, "he went back under the arrows: %.0f of %.0f" % [town.global_position.distance_to(man.global_position), town.tower_attack_range])
	guard.global_position = man.global_position + Vector2(20, 0)
	_live([man], 1.0)
	_expect(man.attack_target == guard, "whoever comes out to him is fought")


func _test_other_walks_are_no_run() -> void:
	var man: UnitBase = _unit(W, 0, Vector2.ZERO)
	var enemy: UnitBase = _unit(W, 1, Vector2(20, 0))
	enemy.hp = 5000.0
	man.command_attack(enemy)
	_live([man], 0.5)
	man.command_move(_center + Vector2(-120, 0))
	_expect(not man._told_to_run, "a walk nobody ordered counts as a run")
	enemy.current_state = UnitBase.State.DEAD
	_live([man], 4.0)
	_expect(not man._ran_here and man._post.is_finite(), "where it ends he keeps the long leash")


## One after another they stand a little farther away. Each kill used to move his
## place along.
func _test_one_place() -> void:
	var man: UnitBase = _unit(W, 0, Vector2.ZERO)
	man.hp = 5000.0
	man._process(STEP)
	var line: Array = []
	for index: int in 16:
		line.append(_unit(W, 1, Vector2(40.0 + 16.0 * index, 0)))
		line[index].hp = 1.0
		line[index].damage = 0.0
	var farthest: float = 0.0
	for tick: int in 500:
		_step([man])
		farthest = maxf(farthest, _place(man).x)
	_expect(line[0].hp <= 0.0 and line[1].hp <= 0.0, "fixture: he fights those near his place")
	_expect(farthest <= man._get_auto_chase_leash() + 4.0, "he goes %.0f from his place, the leash is %.0f" % [farthest, man._get_auto_chase_leash()])
	_expect(line[15].hp > 0.0, "the row leads him away")
	_expect(man.current_state == UnitBase.State.IDLE and _place(man).length() < 30.0, "with nobody left he does not go back: %s, state %d" % [_place(man), man.current_state])
	# On the way back his eyes are open.
	man.global_position = _center + Vector2(120, 0)
	man._leave_target()
	_expect(man.current_state == UnitBase.State.MOVING, "fixture: on the way back")
	var late: UnitBase = _unit(W, 1, Vector2(60, 10))
	late.hp = 1.0
	_live([man], 5.0)
	_expect(late.hp <= 0.0 and _place(man).length() < 30.0, "on the way back he passes an enemy: %s" % _place(man))
	man.command_attack_move(_center + Vector2(0, 160))
	_live([man], 6.0)
	_expect(man._post.distance_to(_center + Vector2(0, 160)) < 16.0, "a new order is a new place")


func _test_town_comes_down() -> void:
	var man: UnitBase = _unit(W, 0, Vector2(-70, 0))
	var houses: Array = [_building(HOUSE, 1, Vector2.ZERO), _building(HOUSE, 1, Vector2(120, 0)), _building(HOUSE, 1, Vector2(240, 0))]
	for house: BuildingBase in houses:
		house.hp = 1
	man.command_attack_building(houses[0])
	_live([man], 25.0)
	_expect(houses.all(func(house: Variant) -> bool: return not is_instance_valid(house) or house.hp <= 0), "the town does not come down after one order, he is at %s" % _place(man))
	_expect(_place(man).x > 100.0, "he goes home from a town he took: %s" % _place(man))


## Who marches fights people on the way and leaves the walls beside his road
## alone. Where the march ends he takes down what stands there.
func _test_march_passes_walls() -> void:
	var beside: BuildingBase = _building(HOUSE, 1, Vector2(0, 60))
	var last: BuildingBase = _building(HOUSE, 1, Vector2(420, 60))
	for house: BuildingBase in [beside, last]:
		house.max_hp = 100000
		house.hp = 100000
	var men: Array[UnitBase] = [_unit(W, 0, Vector2(-200, 0)), _unit(A, 0, Vector2(-230, 10))]
	var foe: UnitBase = _unit(W, 1, Vector2(150, 0))
	foe.damage = 0.0
	_march(men, Vector2(380, 0))
	var at_wall: bool = false
	for tick: int in 260:
		_step(men)
		at_wall = at_wall or men.any(func(man: UnitBase) -> bool: return man.attack_building_target == beside)
	_expect(not at_wall and beside.hp == 100000, "on the march they stop at a wall")
	_expect(foe.hp <= 0.0, "on the march they pass a man")
	_expect(men.all(func(man: UnitBase) -> bool: return man.attack_building_target == last), "at the end of the march they leave the house alone: %s, %s" % [_place(men[0]), _place(men[1])])


## A march onto the ground of a building is an attack on this one.
func _test_march_at_a_building() -> void:
	var houses: Array = [_building(HOUSE, 1, Vector2(60, 0)), _building(HOUSE, 1, Vector2(190, 0))]
	var men: Array[UnitBase] = [_unit(W, 0, Vector2(-200, 0)), _unit(W, 0, Vector2(-220, 24)), _unit(W, 0, Vector2(-230, -10))]
	men[2].unit_type = UnitData.UnitType.SIEGE
	houses[1].hp = 30
	_march(men, Vector2(150, 0))
	UnitBattleSense.aim(men, _map.world_to_tile(houses[1].global_position) + Vector2i.ONE)
	NextOrders.give(men, _center + Vector2(-200, 200), null)
	var at_first: bool = false
	for tick: int in 300:
		_step(men)
		at_first = at_first or men.any(func(man: UnitBase) -> bool: return man.attack_building_target == houses[0])
	_expect(not at_first and houses[0].hp == houses[0].max_hp, "they hit another house than the one they were sent at")
	_expect(not is_instance_valid(houses[1]) or houses[1].hp <= 0, "they do not take down the house they were sent at: %s" % _place(men[0]))
	_live(men, 8.0)
	_expect(men.all(func(man: UnitBase) -> bool: return _place(man).x < 0.0), "the next order is lost: %s" % _place(men[0]))


## They take a wall down by themselves. A next order is still an order.
func _test_next_order_leaves_the_wall() -> void:
	var house: BuildingBase = _building(HOUSE, 1, Vector2.ZERO)
	house.max_hp = 100000
	house.hp = 100000
	var men: Array[UnitBase] = [_unit(W, 0, Vector2(-80, 0)), _unit(W, 0, Vector2(-80, 24))]
	_live(men, 3.0)
	_expect(men.all(func(man: UnitBase) -> bool: return man.attack_building_target == house), "fixture: both are at the wall")
	NextOrders.give(men, _center + Vector2(-400, 0), null)
	_live(men, 9.0)
	_expect(men.all(func(man: UnitBase) -> bool: return _place(man).x < -330.0), "the next order waits behind the wall: %s and %s" % [_place(men[0]), _place(men[1])])


func _test_waiting_men_leave_walls() -> void:
	var house: BuildingBase = _building(HOUSE, 1, Vector2.ZERO)
	house.max_hp = 100000
	house.hp = 100000
	var men: Array[UnitBase] = [_unit(W, 0, Vector2(-90, 0)), _unit(W, 0, Vector2(-190, 0))]
	var enemy: UnitBase = _unit(W, 1, Vector2(-210, 0))
	enemy.hp = 5000.0
	enemy.damage = 0.0
	men[1].command_attack(enemy)
	NextOrders.give(men, _center + Vector2(-90, 300), null)
	var at_wall: bool = false
	for tick: int in 60:
		_step([men[0]])
		at_wall = at_wall or men[0].attack_building_target != null
	_expect(NextOrders.waits(men[0]) and not at_wall, "a man with a next order picks a wall")
	enemy.current_state = UnitBase.State.DEAD
	_live(men, 9.0)
	_expect(men.all(func(man: UnitBase) -> bool: return _place(man).distance_to(Vector2(-90, 300)) < 70.0), "they do not get to the next order: %s and %s" % [_place(men[0]), _place(men[1])])


func _test_gallop() -> void:
	for sent: bool in [true, false]:
		var rider: UnitBase = _unit(H, 0, Vector2.ZERO)
		rider._ability_kind = UnitAbilities.Kind.CHARGE
		rider._ability_ready = true
		var bow: UnitBase = _unit(A, 1, Vector2(70, 0))
		bow.hp = 5000.0
		if sent:
			UnitBattleSense.send_at([rider], bow)
		else:
			rider.command_attack_move(_center + Vector2(200, 0))
		var galloped: bool = false
		for tick: int in 40:
			_step([rider])
			UnitAbilities.tick(rider, 0.0)
			galloped = galloped or UnitAbilities.is_charging(rider)
		_expect(bow.hp < 5000.0 and galloped == sent, "%s he %s" % ["sent at an Archer" if sent else "on a march", "gallops" if galloped else "does not gallop"])
		_clear()


func _march(units: Array, to: Vector2) -> RefCounted:
	var orders: Array[Dictionary] = []
	for unit: UnitBase in units:
		unit.command_attack_move(_center + to)
		orders.append({"unit": unit})
	return MARCH.attach_group(orders)


func _test_together() -> void:
	# The Rider starts 20 tiles behind, and no route is like the other.
	var warrior: UnitBase = _unit(W, 0, Vector2.ZERO)
	var rider: UnitBase = _unit(H, 0, Vector2(-640, -320))
	var scout: UnitBase = _unit(H, 0, Vector2(30, 60))
	scout.unit_type = UnitData.UnitType.SCOUT
	scout.speed = 100.0
	var siege: UnitBase = _unit(W, 0, Vector2(0, 40))
	siege.unit_type = UnitData.UnitType.SIEGE
	siege.speed = 30.0
	var all: Array = [warrior, rider, scout, siege]
	_expect(_march(all, Vector2(500, 0)) != null, "no common march")
	for tick: int in 40:
		_step(all)
		for unit: UnitBase in [rider, scout]:
			_expect(is_equal_approx(unit.get_movement_speed(), Marching.speed_of(warrior)), "a fast one goes %.0f, the Warrior %.0f" % [unit.get_movement_speed(), Marching.speed_of(warrior)])
	_expect(is_equal_approx(warrior.get_movement_speed(), Marching.speed_of(warrior)) and is_equal_approx(siege.get_movement_speed(), Marching.speed_of(siege)), "Siege slows nobody and keeps its own pace")
	warrior.command_stop()
	_expect(is_equal_approx(rider.get_movement_speed(), Marching.speed_of(rider)), "with no Warrior on the way any more they hurry")
	_expect(_march([rider, scout], Vector2(500, 0)) == null, "only Riders and Scouts: nobody waits")


func _test_together_until_a_fight() -> void:
	var warrior: UnitBase = _unit(W, 0, Vector2.ZERO)
	var rider: UnitBase = _unit(H, 0, Vector2(-300, 0))
	var third: UnitBase = _unit(W, 0, Vector2(-320, 40))
	_march([warrior, rider, third], Vector2(500, 0))
	var enemy: UnitBase = _unit(W, 1, Vector2(50, 0))
	enemy.hp = 5000.0
	_live([warrior], 1.0)
	_expect(warrior.current_state == UnitBase.State.ATTACKING, "fixture: the Warrior fights")
	_expect(is_equal_approx(rider.get_movement_speed(), rider.speed), "his friends fight and the Rider still walks")


func _test_run_apart() -> void:
	var warrior: UnitBase = _unit(W, 0, Vector2.ZERO)
	var rider: UnitBase = _unit(H, 0, Vector2(0, 20))
	_march([warrior, rider], Vector2(500, 0))
	for unit: UnitBase in [warrior, rider]:
		_run_to(unit, Vector2(-500, 0))
	_expect(is_equal_approx(rider.get_movement_speed(), Marching.speed_of(rider)), "everybody runs as fast as he can")


func _test_computer_keeps_its_rules() -> void:
	var man: UnitBase = _unit(W, 1, Vector2.ZERO)
	var enemy: UnitBase = _unit(W, 0, Vector2(20, 0))
	man.command_attack(enemy, false, false)
	enemy.current_state = UnitBase.State.DEAD
	_live([man], 1.0)
	UnitBattleSense.run(man)
	_expect(not man._post.is_finite() and not man._told_to_run, "the computer's soldiers get places")
	UnitBattleSense.computer_seats.append(0)
	enemy.current_state = UnitBase.State.IDLE
	enemy._process(STEP)
	_expect(not enemy._post.is_finite(), "nor do those a computer plays in seat 0")
	UnitBattleSense.computer_seats.clear()


class FakeMain extends Node:
	var _player_units: Array[Array] = [[], []]


func _test_saved() -> void:
	var main := FakeMain.new()
	var ran: UnitBase = _unit(W, 0, Vector2.ZERO)
	var sent: UnitBase = _unit(W, 0, Vector2(50, 0))
	var house: BuildingBase = _building(HOUSE, 1, Vector2(170, 0))
	_run_to(ran, Vector2(10, 0))
	_live([ran], 1.0)
	UnitBattleSense.send_at([sent], house)
	var place: Vector2 = sent._ordered_place
	# Sent at a man since: the building he was at is not forgotten.
	var prey: UnitBase = _unit(W, 1, Vector2(120, 0))
	UnitBattleSense.send_at([sent], prey)
	sent._may_enter_arrows = true
	sent._ordered_place = place
	sent._ordered_id = house.get_instance_id()
	main._player_units[0].assign([ran, sent])
	var codec: RefCounted = SOLO_STATE.new()
	for node: Node in [ran, sent, house, prey]:
		codec.track(node)
	var saved: Dictionary = bytes_to_var(var_to_bytes(UnitBattleSense._capture(codec, main)))
	var post: Vector2 = ran._post
	for unit: UnitBase in [ran, sent]:
		unit._post = Vector2.INF
		unit._ran_here = false
		unit._ordered_place = Vector2.INF
		unit._ordered_id = 0
		unit._before_chase = null
		unit._may_enter_arrows = false
	UnitBattleSense._restore(saved, codec)
	_expect(sent._may_enter_arrows and not ran._may_enter_arrows, "a save forgets who may go under the arrows")
	_expect(sent._before_chase != null and sent._before_chase.get_ref() == house and ran._before_chase == null, "a save forgets the building he was at before the chase")
	_expect(post.is_finite() and ran._post == post and ran._ran_here and not sent._ran_here, "his place comes back with the match")
	_expect(place.is_finite() and sent._ordered_place == place and sent._ordered_id == house.get_instance_id(), "so does the town they were sent to: %s and %s, %d and %d" % [place, sent._ordered_place, sent._ordered_id, house.get_instance_id()])
	UnitBattleSense._restore({"units": []}, codec)
	main.free()


func _unit(type: int, owner: int, at: Vector2) -> UnitBase:
	var unit: UnitBase = SCENES[type].instantiate() as UnitBase
	unit.player_owner = owner
	unit.position = _center + at
	_map.get_node("UnitsContainer").add_child(unit)
	_spawned.append(unit)
	return unit


func _building(scene: PackedScene, owner: int, at: Vector2) -> BuildingBase:
	var building := scene.instantiate() as BuildingBase
	building.player_owner = owner
	building.position = _map.tile_to_world(_map.world_to_tile(_center + at))
	_map.get_node("BuildingsContainer").add_child(building)
	building.complete_instantly()
	_map.place_building_obstacle(_map.world_to_tile(building.position), building.footprint)
	_spawned.append(building)
	return building


func _step(units: Array) -> void:
	for unit: UnitBase in units:
		if unit.current_state != UnitBase.State.DEAD:
			unit._process(STEP)
	for child: Node in _map.get_node("UnitsContainer").get_children():
		if child.has_method("advance_committed_hit"):
			child.call("advance_committed_hit")
			child.free()
		elif child.has_method("advance_projectile"):
			child.call("advance_projectile", STEP)
			if bool(child.get("finished")):
				child.free()


func _clear() -> void:
	for node: Variant in _spawned:
		if not is_instance_valid(node):
			continue
		if node is BuildingBase:
			_map.remove_building_obstacle(_map.world_to_tile(node.position), node.footprint)
		node.free()
	_spawned.clear()


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
