class_name FallBack
extends RefCounted
## Where soldiers stop who fall back: a short run towards the town, around the
## enemies one knows. Near a town they run right into it.

const STEP_TILES := 10.0
## Nearer than this to a town they do not stop on the way.
const TOWN_TILES := 14.0
## The way keeps this far from every enemy, unless they stand nearer already.
const ENEMY_TILES := 4.0
## A tile is this long where the field looks shortest, in world units.
const SHORT_TILE := 22.0


## Who stands together falls back together: men far apart each have a way.
static func groups(units: Array) -> Array[Array]:
	var left: Array[UnitBase] = []
	left.assign(units)
	var found: Array[Array] = []
	while not left.is_empty():
		var group: Array = [left.pop_back()]
		ArmyPicker.add_group(group, left)
		found.append(group)
	return found


## The circles (x, y, radius in tiles) nobody runs through: `enemies` who fight
## and those of the `buildings` you see that shoot.
static func dangers(map: Node2D, enemies: Array[UnitBase], buildings: Array) -> Array[Vector3]:
	var circles: Array[Vector3] = []
	for enemy: UnitBase in enemies:
		circles.append(_circle(map, enemy, ENEMY_TILES))
	for entry: Variant in buildings:
		if is_instance_valid(entry) and entry.state == BuildingBase.State.ACTIVE and entry.tower_attack_damage > 0 and map.is_entity_visible_to_player(entry, 0):
			circles.append(_circle(map, entry, entry.tower_attack_range / SHORT_TILE))
	return circles


static func _circle(map: Node2D, node: Node2D, tiles: float) -> Vector3:
	var at: Vector2 = map.world_to_tile_float(node.global_position)
	return Vector3(at.x, at.y, tiles)


## The tile on the way `from` a tile to `town` where they stop.
static func stop(map: Node2D, from: Vector2i, town: Vector2i, circles: Array[Vector3]) -> Vector2i:
	var way: Array[Vector2i] = map.pathfinding.get_tile_path_around(from, town, ScoutRoute.ahead(Vector2(from), circles))
	if way.is_empty():
		way = map.get_movement_path(from, town)
	var gone: float = 0.0
	for index: int in range(1, way.size()):
		gone += Vector2(way[index] - way[index - 1]).length()
		if gone >= STEP_TILES:
			return way[index]
	return town
