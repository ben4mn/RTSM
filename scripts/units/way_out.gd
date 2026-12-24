class_name WayOut
extends RefCounted
## Whoever runs leads his way around the enemies his side can see. If they hold
## him all the same he hits back until he is free, and then runs on. One look
## per think while he is on the way; no order from outside is needed.

## Nobody runs nearer than this to an enemy, in tiles. Wider circles saved nobody
## more, and riders who went around an army struck too late.
const CLEAR_TILES: float = 2.0
const CLEAR_TILES_RANGED: float = 2.5
## A way around longer than this many tiles more is none.
const LONGEST_DETOUR: int = 30
const LOOK_SECONDS: float = 0.5
const RETRY_SECONDS: float = 1.5
## So far ahead he looks, in tiles.
const AHEAD: int = 24
## Held for so long, he turns.
const HELD_SECONDS: float = 1.5
## An enemy with a blade this near beyond his reach, in world units, has hold of
## him. Whoever turned runs on when nobody is.
const GRIP: float = 20.0
## Nobody with a blade has hold of him from farther than this.
const LOOK: float = 72.0


## True while he stands and hits back.
static func step(unit: UnitBase, delta: float) -> bool:
	if unit.damage <= 0.0 or unit.unit_type == UnitData.UnitType.VILLAGER or not unit._navigation_map_typed:
		return false
	if _is_cornered(unit, delta):
		if unit.attack_cooldown <= 0.0 and unit._attack_windup_remaining < 0.0:
			var enemy: UnitBase = UnitBattleSense.enemy_in_reach(unit)
			if enemy != null:
				unit._strike(enemy)
		return true
	if unit._simulation_elapsed_seconds >= unit._way_look_at:
		unit._way_look_at = unit._simulation_elapsed_seconds + LOOK_SECONDS
		_go_around(unit)
	return false


static func _is_cornered(unit: UnitBase, delta: float) -> bool:
	if not unit._live_unit_index.other_owner_near(unit.global_position, LOOK, unit.player_owner):
		unit._held_seconds = 0.0
		unit._cornered = false
		return false
	var holders: int = 0
	var near: int = 0
	var ahead: Vector2 = _heading(unit)
	for node: Node in unit.get_nearby_units(LOOK):
		var enemy := node as UnitBase
		if enemy == null or enemy.is_ranged or not Marching.is_threat(enemy, unit.player_owner):
			continue
		var way: Vector2 = enemy.global_position - unit.global_position
		if way.length() > enemy.strike_reach(unit) + GRIP:
			continue
		near += 1
		# One as fast as he is, right behind him, does not hold him.
		if enemy.attack_target == unit and (enemy.speed > unit.speed * 1.05 or way.dot(ahead) > 0.0):
			holders += 1
	if unit._cornered:
		unit._cornered = near > 0
	else:
		unit._held_seconds = unit._held_seconds + delta if holders > 0 else maxf(0.0, unit._held_seconds - delta)
		unit._cornered = unit._held_seconds >= HELD_SECONDS
	if not unit._cornered and near == 0:
		unit._held_seconds = 0.0
	return unit._cornered


static func _heading(unit: UnitBase) -> Vector2:
	if unit.path_index < unit.path.size():
		return unit.path[unit.path_index] - unit.global_position
	return unit.move_target - unit.global_position


static func _go_around(unit: UnitBase) -> void:
	var map: Node2D = unit._get_navigation_map()
	var from: Vector2i = map.world_to_tile(unit.global_position)
	var circles: Array[Vector3] = _circles(unit, map, from)
	if circles.is_empty():
		return
	var left: Array[Vector2i] = []
	if unit.path_index < unit.path.size():
		for index: int in range(unit.path_index, mini(unit.path.size(), unit.path_index + AHEAD)):
			left.append(map.world_to_tile(unit.path[index]))
	else:
		left = map.pathfinding.get_tile_path(from, map.world_to_tile(unit.move_target))
	if not left.any(func(tile: Vector2i) -> bool: return _is_inside(tile, circles)):
		return
	unit._way_look_at = unit._simulation_elapsed_seconds + RETRY_SECONDS
	var route: Array[Vector2i] = map.pathfinding.get_tile_path_around(from, map.world_to_tile(unit.move_target), circles)
	if route.size() < 2 or route.size() > maxi(left.size(), unit.path.size() - unit.path_index) + LONGEST_DETOUR:
		return
	var points := PackedVector2Array()
	for tile: Vector2i in route:
		points.append(map.tile_to_world(tile))
	unit._reset_navigation()
	unit.path = points
	unit.move_target = points[-1]


## What he keeps away from. One he is close to already he may leave, not approach.
## Those who stand where he was sent are no reason for another way.
static func _circles(unit: UnitBase, map: Node2D, from: Vector2i) -> Array[Vector3]:
	var circles: Array[Vector3] = []
	var goal: Vector2i = map.world_to_tile(unit.move_target)
	for enemy: UnitBase in map.get_visible_enemy_units_for_player(unit.player_owner):
		if not is_instance_valid(enemy) or not Marching.is_threat(enemy, unit.player_owner):
			continue
		var at := Vector2(map.world_to_tile(enemy.global_position))
		var clear: float = CLEAR_TILES_RANGED if enemy.is_ranged else CLEAR_TILES
		if at.distance_to(goal) >= clear:
			circles.append(Vector3(at.x, at.y, minf(clear, at.distance_to(from))))
	return circles


static func _is_inside(tile: Vector2i, circles: Array[Vector3]) -> bool:
	return circles.any(func(circle: Vector3) -> bool: return Vector2(circle.x, circle.y).distance_squared_to(tile) < circle.z * circle.z)
