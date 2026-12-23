class_name StandingPlaces
extends RefCounted
## Shares out the ground around a building or resource, so a crew of workers or
## a band of soldiers surrounds it instead of stacking on one spot. Places
## reserve space, never resource capacity. Claims are weak and scoped to the
## real navigation map; only choosing a new place scans them, not every frame.

const SPACING: float = 22.0
static var _claims: Dictionary = {}


static func supports(game_map: Node2D) -> bool:
	return game_map != null and game_map.has_method("tile_to_world") and game_map.has_method("world_to_tile") and game_map.has_method("is_tile_walkable") and game_map.has_method("get_navigation_world_path")


static func claim(unit: UnitBase, target: Node2D, point: Vector2) -> void:
	_claims[unit.get_instance_id()] = {"unit": weakref(unit), "target": weakref(target), "map": weakref(unit._get_navigation_map()), "point": point}


static func release(unit: UnitBase) -> void:
	_claims.erase(unit.get_instance_id())


static func occupied(unit: UnitBase) -> PackedVector2Array:
	var points := PackedVector2Array()
	var game_map: Node2D = unit._get_navigation_map()
	for id: int in _claims.keys():
		var entry: Dictionary = _claims[id]
		var holder: UnitBase = entry.unit.get_ref() as UnitBase
		if not is_instance_valid(holder) or not is_instance_valid(entry.target.get_ref()) or holder.current_state == UnitBase.State.DEAD:
			_claims.erase(id)
			continue
		if holder != unit and holder.player_owner == unit.player_owner and entry.map.get_ref() == game_map:
			points.append(entry.point)
	# Settled friendly troops and delivery finishers occupy standing space too.
	for node: Node in unit.get_tree().get_nodes_in_group("units"):
		var other := node as UnitBase
		if other == null or other == unit or other.player_owner != unit.player_owner or other.current_state == UnitBase.State.DEAD or other._get_navigation_map() != game_map:
			continue
		if not other._navigation_active:
			points.append(other.global_position)
	return points


static func pressure(point: Vector2, points: PackedVector2Array) -> float:
	var total: float = 0.0
	for other: Vector2 in points:
		total += maxf(0.0, 1.0 - point.distance_to(other) / SPACING)
	return total


static func route_length(from: Vector2, route: PackedVector2Array) -> float:
	var length: float = 0.0
	for point: Vector2 in route:
		length += from.distance_to(point)
		from = point
	return length


## `original` when its end is free, otherwise the route to the least crowded
## place within `radius` of the target, the shortest among equals.
static func spread_route(unit: UnitBase, target: Node2D, original: PackedVector2Array, radius: float) -> PackedVector2Array:
	var game_map: Node2D = unit._get_navigation_map()
	if original.is_empty() or not supports(game_map):
		return original
	if target is BuildingBase and not game_map.has_method("get_building_work_distance"):
		return original
	var from: Vector2 = unit.global_position
	var points: PackedVector2Array = occupied(unit)
	var best_pressure: float = pressure(original[-1], points)
	if best_pressure <= 0.0:
		return original
	var candidates: Array[Vector2] = _places_around(game_map, target, radius)
	var best: PackedVector2Array = original
	var best_length: float = route_length(from, original)
	candidates.sort_custom(func(a: Vector2, b: Vector2) -> bool:
		return from.distance_squared_to(a) < from.distance_squared_to(b)
	)
	for point: Vector2 in candidates:
		# Straight-line distance is a lower bound on path length. Once a free
		# endpoint is found, farther candidates cannot improve its actual route.
		if best_pressure <= 0.0 and from.distance_to(point) > best_length:
			break
		var tile: Vector2i = game_map.call("world_to_tile", point)
		if not bool(game_map.call("is_tile_walkable", tile)):
			continue
		if unit is Villager and not target is BuildingBase and not (unit as Villager)._is_world_position_visible(point):
			continue
		var crowding: float = pressure(point, points)
		if crowding > best_pressure:
			continue
		var cell_center: Vector2 = game_map.call("tile_to_world", tile)
		var route: PackedVector2Array = game_map.call("get_navigation_world_path", from, cell_center, UnitBase.NAVIGATION_POINT_TOLERANCE)
		if route.is_empty() or game_map.call("world_to_tile", route[-1]) != tile:
			continue
		if not route[-1].is_equal_approx(point):
			route.append(point)
		var length: float = route_length(from, route)
		if crowding < best_pressure or length < best_length:
			best = route
			best_pressure = crowding
			best_length = length
	return best


static func _places_around(game_map: Node2D, target: Node2D, radius: float) -> Array[Vector2]:
	var places: Array[Vector2] = []
	if target is BuildingBase:
		var building := target as BuildingBase
		var origin: Vector2i = game_map.call("world_to_tile", building.global_position)
		for dx: int in range(-1, building.footprint.x + 1):
			for dy: int in range(-1, building.footprint.y + 1):
				if dx >= 0 and dx < building.footprint.x and dy >= 0 and dy < building.footprint.y:
					continue
				var point: Vector2 = game_map.call("tile_to_world", origin + Vector2i(dx, dy))
				if float(game_map.call("get_building_work_distance", point, building.global_position, building.footprint)) <= radius:
					places.append(point)
		return places
	# Eight evenly spaced standing points fit inside the unchanged resource
	# interaction disk. A final within-tile segment preserves these sub-tile
	# endpoints instead of collapsing them back to one pathfinding cell center.
	for index: int in 8:
		places.append(target.global_position + Vector2.from_angle(TAU * float(index) / 8.0) * maxf(1.0, radius - 8.0))
	places.append(target.global_position)
	return places
