class_name PullBack
extends RefCounted
## Whether a place on the map leads soldiers out of the fight they are in. An
## order there means run, not march and fight.

## An enemy this near to one of them is a fight, in tiles.
const NEAR_TILES := 6.0
## Hit this short a time ago: he is still in the fight.
const HIT_SECONDS := 2.5
## The place must be this much farther from the enemies than the soldiers are.
const FARTHER_TILES := 2.0


## One answer for all `units`. `enemies` are the visible ones who fight,
## `buildings` may shoot.
static func leads_away(units: Array, enemies: Array[UnitBase], buildings: Array, place: Vector2) -> bool:
	# Measured from those in the fight: men still on their way there do not
	# move the middle.
	var fighting: Dictionary[Node2D, bool] = {}
	var against: Dictionary[Node2D, bool] = {}
	for unit: UnitBase in units:
		for foe: Node2D in _foes_of(unit, enemies, buildings):
			fighting[unit] = true
			against[foe] = true
	return not against.is_empty() and is_away(_middle(fighting.keys()), _middle(against.keys()), place)


## Farther from the enemies than now, and not past them or to the side.
static func is_away(group: Vector2, enemies: Vector2, place: Vector2) -> bool:
	return FieldOrders.tiles_between(place, enemies) >= FieldOrders.tiles_between(group, enemies) + FARTHER_TILES \
		and FieldOrders.on_ground(place - group).dot(FieldOrders.on_ground(enemies - group)) < 0.0


static func _foes_of(unit: UnitBase, enemies: Array[UnitBase], buildings: Array) -> Array[Node2D]:
	var foes: Array[Node2D] = []
	for enemy: UnitBase in enemies:
		if FieldOrders.tiles_between(enemy.global_position, unit.global_position) <= NEAR_TILES:
			foes.append(enemy)
	if unit.current_state == UnitBase.State.ATTACKING:
		for target: Variant in [unit.attack_target, unit.attack_building_target]:
			if is_instance_valid(target) and target not in foes:
				foes.append(target)
	if unit.get_seconds_since_hit() <= HIT_SECONDS:
		for entry: Variant in buildings:
			if is_instance_valid(entry) and entry.state == BuildingBase.State.ACTIVE \
					and unit.global_position.distance_to(entry.global_position) <= entry.tower_attack_range and entry not in foes:
				foes.append(entry)
	return foes


static func _middle(nodes: Array) -> Vector2:
	return nodes.reduce(func(sum: Vector2, node: Node2D) -> Vector2: return sum + node.global_position, Vector2.ZERO) / nodes.size()
