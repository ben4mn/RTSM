class_name TownWatch
extends RefCounted
## A person's soldiers who stand idle in their town go out by themselves to
## raiders on its other side: the nearest, a few for each raider. Not at once,
## for their player can be quicker, and not to an army: that waits for his order.

## So far round a Town Center lies its town, in tiles.
const TOWN_TILES: float = 14.0
const AFTER_SECONDS: float = 3.0
const MEN_FOR_ONE: int = 3
## More are no raid.
const MOST_RAIDERS: int = 8
const LOOK_SECONDS: float = 1.0
## Who ran home and has seen no enemy for so long there stands in his town like
## everybody else again.
const RESTED_SECONDS: float = 10.0

# What everybody asks is worked out once in a while: owner -> …
static var _map: int = 0
static var _looked_at: Dictionary[int, float] = {}
static var _towns: Dictionary[int, PackedVector2Array] = {}   # where his Town Centers stand
static var _since: Dictionary[int, Dictionary] = {}           # town -> when raiders began to strike there
static var _sent: Dictionary[int, Dictionary] = {}            # man -> where he is needed
static var _calm: Dictionary[int, Array] = {}                 # man who ran -> [since when he sees no enemy, his order then]


## He stands idle and nobody fights near him: true when he sets off.
static func calls(unit: UnitBase) -> bool:
	if unit._get_navigation_map() == null:
		return false
	if unit._ran_here:
		_forget_run(unit)
	if not _is_free(unit):
		return false
	_look(unit)
	if not _sent[unit.player_owner].has(unit.get_instance_id()):
		return false
	var post: Vector2 = unit._post if unit._post.is_finite() else unit.global_position
	unit.command_attack_move(_sent[unit.player_owner][unit.get_instance_id()])
	unit._post = post
	return true


static func _forget_run(unit: UnitBase) -> void:
	_look(unit)
	var id: int = unit.get_instance_id()
	var at_home: bool = Array(_towns[unit.player_owner]).any(func(town: Vector2) -> bool: return _is_in(town, unit.global_position))
	if not at_home or Marching.sees_enemy(unit):
		_calm.erase(id)
	elif not _calm.has(id) or _calm[id][1] != unit.get_command_generation() or _calm[id][0] > GameManager.game_time:
		_calm[id] = [GameManager.game_time, unit.get_command_generation()]
	elif GameManager.game_time - _calm[id][0] >= RESTED_SECONDS:
		_calm.erase(id)
		unit._ran_here = false


## Whoever guards a place in his town follows an enemy all over it.
static func covers(unit: UnitBase, enemy: UnitBase) -> bool:
	if unit._get_navigation_map().get_instance_id() != _map:
		return false
	for town: Vector2 in _towns.get(unit.player_owner, PackedVector2Array()):
		if _is_in(town, unit._post) and _is_in(town, enemy.global_position):
			return not _guards_ring(unit, unit._post)
	return false


## In the ring of the Sacred Site or of a shrine that is his: he holds that, also
## when a town of his lies near.
static func _guards_ring(unit: UnitBase, place: Vector2) -> bool:
	for group: StringName in [&"sacred_sites", &"shrines"]:
		for ring: Node in unit.get_tree().get_nodes_in_group(group):
			if int(ring.owning_player) == unit.player_owner and ring.global_position.distance_to(place) <= ring.get_capture_radius_world():
				return true
	return false


static func _is_in(town: Vector2, place: Vector2) -> bool:
	return UnitBattleSense.tiles_on_ground(place - town) <= TOWN_TILES


static func _is_free(unit: UnitBase) -> bool:
	return unit.current_state == UnitBase.State.IDLE and UnitBattleSense.keeps_post(unit) and unit.unit_type != UnitData.UnitType.SIEGE and unit.unit_type != UnitData.UnitType.SCOUT \
		and not unit._told_to_run and not unit._ran_here and not unit.is_resting and unit.stance != UnitBase.Stance.STAND_GROUND and unit._garrison_target == null and unit.queued_orders.is_empty()


static func _look(unit: UnitBase) -> void:
	var owner: int = unit.player_owner
	var now: float = GameManager.game_time
	var map: Node2D = unit._get_navigation_map()
	if map.get_instance_id() != _map:
		_map = map.get_instance_id()
		for cache: Dictionary in [_looked_at, _towns, _since, _sent, _calm]:
			cache.clear()
	if _looked_at.has(owner) and now >= _looked_at[owner] and now < _looked_at[owner] + LOOK_SECONDS:
		return
	_looked_at[owner] = now
	_sent[owner] = {}
	_towns[owner] = PackedVector2Array()
	for node: Node in unit.get_tree().get_nodes_in_group("buildings"):
		var building := node as BuildingBase
		if building != null and building.player_owner == owner and building.building_type == BuildingData.BuildingType.TOWN_CENTER and building.state == BuildingBase.State.ACTIVE:
			_towns[owner].append(building.global_position)
	var units: Array[Node] = unit.get_tree().get_nodes_in_group("units")
	var raiders: Array = units.filter(func(node: Node) -> bool:
		return node is UnitBase and node.player_owner != owner and node.current_state == UnitBase.State.ATTACKING and UnitBattleSense._strikes(node, owner))
	if raiders.is_empty():
		_since[owner] = {}
		return
	var free: Array = units.filter(func(node: Node) -> bool: return node is UnitBase and node.player_owner == owner and _is_free(node) and not _guards_ring(node, node.global_position))
	var busy: Array = units.filter(func(node: Node) -> bool:
		return node is UnitBase and node.player_owner == owner and node.damage > 0.0 and not node is Villager and node.current_state in [UnitBase.State.ATTACKING, UnitBase.State.MOVING])
	var since: Dictionary = {}
	for town: Vector2 in _towns[owner]:
		var here: Array = raiders.filter(func(raider: UnitBase) -> bool: return _is_in(town, raider.global_position))
		if here.is_empty():
			continue
		since[town] = _since.get(owner, {}).get(town, now)
		var ready: Array = free.filter(func(man: UnitBase) -> bool: return _is_in(town, man.global_position))
		var there: int = busy.filter(func(man: UnitBase) -> bool: return _is_in(town, man.global_position)).size()
		if now - since[town] >= AFTER_SECONDS and here.size() <= MOST_RAIDERS and ready.size() + there >= here.size():
			_send(ready, here, here.size() * MEN_FOR_ONE - there, _sent[owner])
	_since[owner] = since


## The nearest `count` of `men`, each to the raider nearest to him.
static func _send(men: Array, raiders: Array, count: int, sent: Dictionary) -> void:
	var ways: Array = []
	for man: UnitBase in men:
		var places: Array = raiders.map(func(raider: UnitBase) -> Vector2: return raider.global_position)
		places.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.distance_squared_to(man.global_position) < b.distance_squared_to(man.global_position))
		ways.append([places[0].distance_squared_to(man.global_position), man.get_instance_id(), places[0]])
	ways.sort()
	for way: Array in ways.slice(0, maxi(0, count)):
		sent[way[1]] = way[2]
