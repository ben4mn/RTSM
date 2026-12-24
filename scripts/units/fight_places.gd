class_name FightPlaces
extends RefCounted
## Everybody who strikes has a place of his own. Who stands in somebody's
## picture, friend or enemy, steps to the free place next to him from which he
## still reaches what he fights. He walks there while he goes on striking.

## About half a figure's width, in world units. A horse is long.
const WIDTHS: Dictionary = {
	UnitData.UnitType.CAVALRY: 23.0,
	UnitData.UnitType.SCOUT: 23.0,
	UnitData.UnitType.SIEGE: 27.0,
}
const WIDTH_ON_FOOT: float = 19.0
const WIDEST: float = 27.0
## Figures are taller than wide: one behind the other hides more of him.
const VIEW := Vector2(1.0, 0.7)
const LOOK_SECONDS: float = 0.25
## Steps in any direction, for bows and at a wall,
const STEPS: Array[float] = [22.0, 44.0]
const DIRECTIONS: int = 12
## and along the ring round the man he strikes, at arm's length or closer.
const RING_STEPS: Array[float] = [20.0, -20.0, 40.0, -40.0, 60.0, -60.0]
const RINGS: Array[float] = [0.95, 0.7]
const FARTHEST: float = 60.0
## One man in the way counts more than several a little too near. So much is no
## reason to move,
const BEARABLE: float = 0.05
## and a new place has to be better by this much, more for a longer way.
const BETTER: float = 0.03
const WAY_COST: float = 0.001
## Nobody walks through the man he fights.
const BODY: float = 22.0
## Whom he strikes may stand this near, as a share of his reach.
const FOE_SHARE: float = 0.7
const SPEED_SHARE: float = 1.0
## Room is not flight: a bow gives way to an enemy only when he stands in him, and
## slowly. Else Archers get away from Warriors and Riders.
const BOW_SPEED_SHARE: float = 0.5


## One think of a man in reach of his target.
static func step(unit: UnitBase, delta: float) -> void:
	if unit.stance == UnitBase.Stance.STAND_GROUND and not unit.attack_move and not unit._forced_attack:
		return
	if unit._simulation_elapsed_seconds >= unit._place_look_at:
		unit._place_look_at = unit._simulation_elapsed_seconds + LOOK_SECONDS
		_look(unit)
	if not unit._fight_place.is_finite():
		return
	var next: Vector2 = unit.global_position.move_toward(unit._fight_place, unit.speed * (BOW_SPEED_SHARE if unit.is_ranged else SPEED_SHARE) * delta)
	if next == unit._fight_place or not unit._is_standable(next) or not _reaches(unit, next):
		unit._fight_place = Vector2.INF
	if unit._is_standable(next) and _reaches(unit, next):
		unit.global_position = next


static func _look(unit: UnitBase) -> void:
	var here: Vector2 = unit.global_position
	var width: float = _width(unit)
	var foe: UnitBase = unit.attack_target if unit.attack_building_target == null and not unit.is_ranged else null
	var reach: float = unit.strike_reach(foe)
	# x, y: where he stands or goes. z: how far off one has to be.
	var others := PackedVector3Array()
	for node: Node in unit.get_nearby_units(FARTHEST + (width + WIDEST) / VIEW.y):
		var other := node as UnitBase
		if other == null or other == unit or other.current_state in [UnitBase.State.DEAD, UnitBase.State.GARRISONED]:
			continue
		var place: Vector2 = other._fight_place if other._fight_place.is_finite() and other.current_state == UnitBase.State.ATTACKING else other.global_position
		if unit.is_ranged and other.player_owner != unit.player_owner:
			continue
		var apart: float = width + _width(other)
		others.append(Vector3(place.x, place.y, apart if other != foe else minf(apart, reach * FOE_SHARE)))
	var going: bool = unit._fight_place.is_finite() and _reaches(unit, unit._fight_place)
	var best: Vector2 = unit._fight_place if going else here
	var least: float = _crowding(best, others)
	if least <= BEARABLE:
		return
	if not going:
		unit._fight_place = Vector2.INF
	least -= BETTER
	for place: Vector2 in _ring(here, foe.global_position, reach) if foe != null else _round(here):
		var crowding: float = _crowding(place, others) + here.distance_to(place) * WAY_COST
		if crowding < least and _reaches(unit, place) and _walks_past(unit, place) and unit._is_standable(place):
			least = crowding
			unit._fight_place = place


static func _round(here: Vector2) -> PackedVector2Array:
	var places := PackedVector2Array()
	for length: float in STEPS:
		for index: int in DIRECTIONS:
			places.append(here + Vector2.from_angle(TAU * index / DIRECTIONS) * length)
	return places


static func _ring(here: Vector2, foe: Vector2, reach: float) -> PackedVector2Array:
	var places := PackedVector2Array()
	var angle: float = foe.angle_to_point(here)
	for ring: float in RINGS:
		for length: float in RING_STEPS:
			places.append(foe + Vector2.from_angle(angle + length / reach) * reach * ring)
	return places


static func _crowding(place: Vector2, others: PackedVector3Array) -> float:
	var sum: float = 0.0
	for other: Vector3 in others:
		var inside: float = maxf(0.0, 1.0 - ((place - Vector2(other.x, other.y)) * VIEW).length() / other.z)
		sum += inside * inside
	return sum


static func _reaches(unit: UnitBase, place: Vector2) -> bool:
	if unit.attack_building_target != null:
		return unit._wall_distance_from(place, unit.attack_building_target) <= unit.attack_range + UnitBase.WALL_REACH
	var away: float = place.distance_to(unit.attack_target.global_position)
	if unit.is_ranged and away < unit.global_position.distance_to(unit.attack_target.global_position) - 1.0:
		return false
	return away <= unit.strike_reach(unit.attack_target)


static func _walks_past(unit: UnitBase, place: Vector2) -> bool:
	if unit.attack_building_target != null:
		return true
	var foe: Vector2 = unit.attack_target.global_position
	return Geometry2D.get_closest_point_to_segment(foe, unit.global_position, place).distance_to(foe) >= minf(BODY, unit.global_position.distance_to(foe) - 0.1)


static func _width(unit: UnitBase) -> float:
	return WIDTHS.get(unit.unit_type, WIDTH_ON_FOOT)
