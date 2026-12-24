class_name PullBack
extends RefCounted
## Whether a tap on the map leads soldiers out of the fight they are in. Only then
## it means run. Any other place is a march that fights what it meets.

## An enemy this near to one of them who fights is a fight, in tiles, and one
## this near who only stands there.
const NEAR_TILES := 6.0
const BESIDE_TILES := 4.0
## Hit this short a time ago: he is still in the fight.
const HIT_SECONDS := 2.5
## No flight ends nearer to an enemy one sees, or nearer to where it began: that
## is a step back in the fight, and they go on shooting.
const CLEAR_TILES := 4.0
const STEP_TILES := 4.0
## The way there and the way to the enemies: at least about 100 degrees apart.
const AWAY_COSINE := -0.17
## Nearer than this the two sides stand among each other, and where the enemies
## are says less and less about which way is back. Then the way home does.
const MIXED_TILES := 2.0
## Who stands within this of the middle of the fight is there. Without more than
## half of the picked there it is somebody else's fight, and they march.
const AT_FIGHT_TILES := 10.0


## The fight `units` are in, {"center": Vector2, "against": the enemies in it}, or
## {} when more than half of them are elsewhere. `enemies` are the visible ones
## who fight, `buildings` may shoot.
static func fight_of(units: Array, enemies: Array[UnitBase], buildings: Array) -> Dictionary:
	# Measured from those in the fight: men still on their way there do not
	# move the middle.
	var fighting: Dictionary[Node2D, bool] = {}
	var against: Dictionary[Node2D, bool] = {}
	for unit: UnitBase in units:
		for foe: Node2D in _foes_of(unit, enemies, buildings):
			fighting[unit] = true
			against[foe] = true
	if against.is_empty():
		return {}
	var center: Vector2 = middle(fighting.keys())
	var there: int = units.filter(func(unit: UnitBase) -> bool: return FieldOrders.tiles_between(unit.global_position, center) <= AT_FIGHT_TILES).size()
	return {"center": center, "against": against.keys()} if there * 2 > units.size() else {}


## One answer for all `units`. `home`: the nearest town, Vector2.INF without one.
static func leads_away(units: Array, enemies: Array[UnitBase], buildings: Array, home: Vector2, place: Vector2) -> bool:
	var fight: Dictionary = fight_of(units, enemies, buildings)
	if fight.is_empty():
		return false
	var center: Vector2 = fight["center"]
	if FieldOrders.tiles_between(place, center) < STEP_TILES or not is_away(center, middle(fight["against"]), home, place):
		return false
	var way: Vector2 = FieldOrders.on_ground(place - center)
	for enemy: Node2D in (fight["against"] as Array) + enemies:
		var to_him: Vector2 = FieldOrders.on_ground(enemy.global_position - center)
		if FieldOrders.tiles_between(enemy.global_position, place) < CLEAR_TILES:
			return false
		# Past him, or into those who come behind him.
		if to_him.length() > MIXED_TILES and to_him.length() <= AT_FIGHT_TILES and way.dot(to_him) > 0.0:
			return false
	return true


## The way to `place` leads away from the middle of the enemies.
static func is_away(group: Vector2, enemies: Vector2, home: Vector2, place: Vector2) -> bool:
	var ahead: Vector2 = FieldOrders.on_ground(enemies - group)
	if home.is_finite():
		ahead += FieldOrders.on_ground(group - home).normalized() * maxf(0.0, MIXED_TILES - ahead.length())
	return FieldOrders.on_ground(place - group).normalized().dot(ahead.normalized()) <= AWAY_COSINE


static func _foes_of(unit: UnitBase, enemies: Array[UnitBase], buildings: Array) -> Array[Node2D]:
	var foes: Array[Node2D] = []
	for enemy: UnitBase in enemies:
		if FieldOrders.tiles_between(enemy.global_position, unit.global_position) <= (NEAR_TILES if enemy.current_state == UnitBase.State.ATTACKING else BESIDE_TILES):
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


static func middle(nodes: Array) -> Vector2:
	return nodes.reduce(func(sum: Vector2, node: Node2D) -> Vector2: return sum + node.global_position, Vector2.ZERO) / nodes.size()
