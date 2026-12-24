class_name RaidWarning
## Villagers who are about to be raided: the notice and the bell are there
## before the first hit, and the bell calls these villagers however far from
## home they work (tools/bench_raid.py: after the first hit is too late).

const TILES := 9.0
const ENEMIES := 2


## The villagers in the field with two of these enemies near them. `enemies` are
## those their side can see. Who has more of his own `guards` near him than
## enemies is not counted.
static func threatened(villagers: Array, enemies: Array, guards: Array = []) -> Array[UnitBase]:
	var found: Array[UnitBase] = []
	var crew: Array[UnitBase] = []
	var places := PackedVector2Array()
	var field := Rect2()
	for villager: Variant in villagers:
		if is_instance_valid(villager) and villager is Villager and villager.current_state not in [UnitBase.State.DEAD, UnitBase.State.GARRISONED]:
			var place: Vector2 = FieldOrders.on_ground(villager.global_position)
			field = field.expand(place) if not crew.is_empty() else Rect2(place, Vector2.ZERO)
			crew.append(villager)
			places.append(place)
	field = field.grow(TILES)
	var foes: PackedVector2Array = _soldiers_in(field, enemies)
	if crew.is_empty() or foes.size() < ENEMIES:
		return found
	var friends: PackedVector2Array = _soldiers_in(field, guards)
	for index: int in crew.size():
		var near: int = _count_near(places[index], foes)
		if near >= ENEMIES and _count_near(places[index], friends) <= near:
			found.append(crew[index])
	return found


## Where the soldiers among these units stand, in tiles on the ground.
static func _soldiers_in(field: Rect2, units: Array) -> PackedVector2Array:
	var places := PackedVector2Array()
	for unit: Variant in units:
		if is_instance_valid(unit) and unit.unit_type in RallyMode.SOLDIERS and unit.current_state not in [UnitBase.State.DEAD, UnitBase.State.GARRISONED]:
			var place: Vector2 = FieldOrders.on_ground(unit.global_position)
			if field.has_point(place):
				places.append(place)
	return places


static func _count_near(place: Vector2, others: PackedVector2Array) -> int:
	var near: int = 0
	for other: Vector2 in others:
		if place.distance_squared_to(other) <= TILES * TILES:
			near += 1
	return near


## One is enough to stay inside.
static func is_soldier_near(places: Array[Vector2], enemies: Array) -> bool:
	return places.any(func(place: Vector2) -> bool:
		var ground: Vector2 = FieldOrders.on_ground(place)
		return _count_near(ground, _soldiers_in(Rect2(ground, Vector2.ZERO).grow(TILES), enemies)) > 0)


## Of several Town Centers the nearest one rings for him.
static func refuge(villager: UnitBase, towns: Array) -> BuildingBase:
	var best: BuildingBase = null
	for town: BuildingBase in towns:
		if Garrison.accepts(town) and (best == null or Garrison.tile_distance(town, villager.global_position) < Garrison.tile_distance(best, villager.global_position)):
			best = town
	return best
