class_name PullBack
extends RefCounted
## Who runs when a tap on the map leads out of a fight: those who are in it.
## Everybody else marches there and fights what he meets. Only what can hurt them
## makes a fight: soldiers and buildings that shoot, not a House they burn.

## An enemy this near to one of them who fights is a fight, in tiles, and one
## this near who only stands there.
const NEAR_TILES := 6.0
const BESIDE_TILES := 4.0
## Hit this short a time ago: he is still in the fight.
const HIT_SECONDS := 2.5
## No flight ends nearer to other enemies who fight, or to a building of theirs
## one knows: whoever is sent there comes to fight. On the way home only their towns and
## towers count: past a House or a Camp of theirs one runs. But among their buildings a
## way out is what lies so much farther from them than the fight does, or, from under
## their arrows, any place on the way home those do not reach.
const CLEAR_TILES := 8.0
const LEAVES_TILES := 3.0
## Nor nearer than this to those of the fight itself. More would leave no way out
## on a phone, which shows ten tiles to each side.
const FOE_TILES := 4.0
## Nor nearer to where it began: that is a step back in the fight, and they go on
## shooting.
const STEP_TILES := 4.0
## Who has only blades does not go on by that: for them a shorter way leads out.
const BLADES_STEP_TILES := 2.5
const BLADES_FOE_TILES := 3.0
## From here on nearly every place is a way out. Nearer it has to lie behind them.
const FAR_TILES := 8.0
## Straight through the enemies is none, within 45 degrees of their middle. Nor, on a
## short way, past one of them: who stands within 60 degrees of it.
const THROUGH_COSINE := 0.7071
const PAST_COSINE := 0.5
## Nor is an advance: a place so much nearer to a town of theirs than the fight is.
## Riders go round and come back, so for them it is.
const ADVANCE_TILES := 4.0
## The way there and the way to the enemies: at least about 100 degrees apart.
const AWAY_COSINE := -0.17
## Nearer than this the two sides stand among each other, and where the enemies
## are says less and less about which way is back. Then the way home does.
const MIXED_TILES := 2.0
## Who stands within this of the middle of a fight is in it.
const AT_FIGHT_TILES := 10.0
## So many men (UnitBattleSense.MANY_UNDER_ARROWS) who fight this near to a town of
## theirs are there to take it: a tap farther into their land is no way out, only one
## towards home. Fewer Riders by themselves leave to any side, through the enemies and
## past their buildings too: a raid is over sooner than one can say so.
const ASSAULT_TILES := 8.0
## Against so many times their number men on foot flee through them as well. Whoever does not
## win flees also to a far place towards home where other enemies are: first away from
## here, and there he fights.
const HOPELESS := 2
## So many times the enemies' number, and nothing that shoots against them: they win, so
## a tap sends them on, and who is in their way is fought. Only home from out there they
## run, and a pull down takes them out of any fight.
const WINNING := 3
## A building that shoots counts as so many men.
const ARROWS_COUNT := 5


## The fights `units` are in: [{"center": Vector2, "men": who is there, "against":
## the enemies in it}]. `enemies` are the visible ones who fight, `buildings` all of
## theirs: some shoot.
static func fights(units: Array, enemies: Array[UnitBase], buildings: Array) -> Array[Dictionary]:
	var against: Dictionary[UnitBase, Array] = {}
	for unit: UnitBase in units:
		var foes: Array[Node2D] = _foes_of(unit, enemies, buildings)
		if not foes.is_empty():
			against[unit] = foes
	var found: Array[Dictionary] = []
	# Measured from those in the fight: men still on their way there do not
	# move the middle.
	for group: Array in ArmyPicker.split(against.keys()):
		var center: Vector2 = middle(group)
		var theirs: Dictionary[Node2D, bool] = {}
		for unit: UnitBase in group:
			for foe: Node2D in against[unit]:
				theirs[foe] = true
		found.append({"center": center, "against": theirs.keys(), "men": units.filter(func(unit: UnitBase) -> bool:
			return unit in group or not against.has(unit) and FieldOrders.tiles_between(unit.global_position, center) <= AT_FIGHT_TILES)})
	return found


## Who of `units` runs when they are all sent to `place`. `home`: the nearest
## town, Vector2.INF without one. `their_towns` and `their_buildings`: those one knows,
## and `their_arrows` are those of them that shoot.
static func runners(units: Array, enemies: Array[UnitBase], buildings: Array, home: Vector2, their_towns: Array[Vector2], place: Vector2,
		their_buildings: Array[Vector2] = [], their_arrows: Array[Vector2] = [], towns: Array[Vector2] = [home]) -> Array[Node2D]:
	var run: Array[Node2D] = []
	for fight: Dictionary in fights(units, enemies, buildings):
		# Most of them come from elsewhere, and right to this fight: that is help.
		if units.size() > fight["men"].size() * 2 and FieldOrders.tiles_between(place, fight["center"]) <= NEAR_TILES:
			continue
		if _is_raid(fight, towns):
			if FieldOrders.tiles_between(place, fight["center"]) >= BLADES_STEP_TILES \
					and not enemies.any(func(enemy: UnitBase) -> bool: return FieldOrders.tiles_between(enemy.global_position, place) < BLADES_FOE_TILES):
				run.append_array(fight["men"].filter(func(unit: UnitBase) -> bool: return unit not in run))
			continue
		if _wins(fight, enemies) and not (_is_at_home(place, towns) and not _is_at_home(fight["center"], towns)):
			continue
		var near: Array[Vector2] = their_arrows if _is_homeward(fight["center"], home, place) else their_buildings
		var clear: float = _to_nearest(near, place)
		if clear < CLEAR_TILES and clear < _to_nearest(near, fight["center"]) + LEAVES_TILES and not _leaves_arrows(fight, buildings, their_buildings, home, place):
			continue
		if _leads_out(fight, enemies, home, their_towns, place):
			for unit: UnitBase in fight["men"]:
				if unit not in run:
					run.append(unit)
	return run


## In every fight of `units` the enemies are as many as they are, or more.
static func is_losing(units: Array, enemies: Array[UnitBase], buildings: Array) -> bool:
	var found: Array[Dictionary] = fights(units, enemies, buildings)
	return not found.is_empty() and found.all(func(fight: Dictionary) -> bool: return _strength(fight, enemies) >= fight["men"].size())


static func _wins(fight: Dictionary, enemies: Array[UnitBase]) -> bool:
	return _strength(fight, enemies) * WINNING <= fight["men"].size() and not fight["against"].any(func(foe: Node2D) -> bool: return foe is BuildingBase)


## How many men they have there.
static func _strength(fight: Dictionary, enemies: Array[UnitBase]) -> int:
	return _around(fight, enemies).reduce(func(sum: int, foe: Node2D) -> int: return sum + (ARROWS_COUNT if foe is BuildingBase else 1), 0)


## Those in the fight, and who else of them is there.
static func _around(fight: Dictionary, enemies: Array[UnitBase]) -> Array[Node2D]:
	var around: Array[Node2D] = []
	around.assign(enemies.filter(func(enemy: UnitBase) -> bool: return FieldOrders.tiles_between(enemy.global_position, fight["center"]) <= AT_FIGHT_TILES))
	for foe: Node2D in fight["against"]:
		if foe not in around:
			around.append(foe)
	return around


static func _is_at_home(place: Vector2, towns: Array[Vector2]) -> bool:
	return _to_nearest(towns, place) <= FieldOrders.TOWN_FIGHT_TILES


## A few Riders by themselves out there. At home they defend it like everybody else.
static func _is_raid(fight: Dictionary, towns: Array[Vector2]) -> bool:
	if _is_at_home(fight["center"], towns):
		return false
	return fight["men"].size() < UnitBattleSense.MANY_UNDER_ARROWS and fight["men"].all(func(unit: UnitBase) -> bool: return unit.unit_type == UnitData.UnitType.CAVALRY)


## One of them has an enemy beside him who can hurt him, or is under arrows.
static func is_fight(units: Array, enemies: Array[UnitBase], buildings: Array) -> bool:
	return units.any(func(unit: UnitBase) -> bool: return not _foes_of(unit, enemies, buildings).is_empty())


static func _to_nearest(places: Array[Vector2], from: Vector2) -> float:
	return places.reduce(func(least: float, place: Vector2) -> float: return minf(least, FieldOrders.tiles_between(place, from)), INF)


## Those who fight there are under arrows, and none that one knows of reach `place`,
## which lies towards home: beside his next building he means that one.
static func _leaves_arrows(fight: Dictionary, buildings: Array, known: Array[Vector2], home: Vector2, place: Vector2) -> bool:
	if not _is_homeward(fight["center"], home, place):
		return false
	return fight["against"].any(func(foe: Node2D) -> bool: return foe is BuildingBase) and not buildings.any(func(entry: Variant) -> bool:
		return is_instance_valid(entry) and UnitBattleSense.shoots(entry) and entry.global_position.distance_to(place) <= entry.tower_attack_range \
			and (entry in fight["against"] or _to_nearest(known, entry.global_position) < 1.0))


## In the half towards home, seen from `from`. Without a town every place is.
static func _is_homeward(from: Vector2, home: Vector2, place: Vector2) -> bool:
	return not home.is_finite() or FieldOrders.on_ground(place - from).dot(FieldOrders.on_ground(home - from)) > 0.0


static func _leads_out(fight: Dictionary, enemies: Array[UnitBase], home: Vector2, their_towns: Array[Vector2], place: Vector2) -> bool:
	var center: Vector2 = fight["center"]
	var far: float = FieldOrders.tiles_between(place, center)
	var blades: bool = fight["men"].all(func(unit: UnitBase) -> bool: return unit.unit_type in [UnitData.UnitType.INFANTRY, UnitData.UnitType.CAVALRY])
	if far < (BLADES_STEP_TILES if blades else STEP_TILES):
		return false
	if fight["men"].size() >= UnitBattleSense.MANY_UNDER_ARROWS and not _is_homeward(center, home, place) \
			and their_towns.any(func(town: Vector2) -> bool: return FieldOrders.tiles_between(town, center) <= ASSAULT_TILES):
		return false
	var around: Array[Node2D] = _around(fight, enemies)
	var clear: float = BLADES_FOE_TILES if blades else FOE_TILES
	var goes_home: bool = far >= FAR_TILES and _is_homeward(center, home, place) and _strength(fight, enemies) >= fight["men"].size()
	if enemies.any(func(enemy: UnitBase) -> bool: return FieldOrders.tiles_between(enemy.global_position, place) < (clear if enemy in around else 0.0 if goes_home else CLEAR_TILES)):
		return false
	var way: Vector2 = FieldOrders.on_ground(place - center)
	if far >= FAR_TILES:
		if _cosine(center, middle(around), home, place) > THROUGH_COSINE \
				and not (_is_homeward(center, home, place) and around.filter(func(foe: Node2D) -> bool: return foe is UnitBase).size() >= fight["men"].size() * HOPELESS):
			return false
		return fight["men"].all(func(unit: UnitBase) -> bool: return unit.unit_type == UnitData.UnitType.CAVALRY) or not their_towns.any(func(town: Vector2) -> bool:
			return FieldOrders.tiles_between(town, place) < FieldOrders.tiles_between(town, center) - ADVANCE_TILES)
	# Past none of them, and not into those who come behind them.
	return is_away(center, middle(fight["against"]), home, place) and not around.any(func(foe: Node2D) -> bool:
		var to_him: Vector2 = FieldOrders.on_ground(foe.global_position - center)
		return to_him.length() > MIXED_TILES and way.normalized().dot(to_him.normalized()) > PAST_COSINE)


## The way to `place` leads away from the middle of the enemies.
static func is_away(group: Vector2, enemies: Vector2, home: Vector2, place: Vector2) -> bool:
	return _cosine(group, enemies, home, place) <= AWAY_COSINE


## 1 when the way to `place` leads straight at the enemies, -1 straight away.
static func _cosine(group: Vector2, enemies: Vector2, home: Vector2, place: Vector2) -> float:
	var ahead: Vector2 = FieldOrders.on_ground(enemies - group)
	if home.is_finite():
		ahead += FieldOrders.on_ground(group - home).normalized() * maxf(0.0, MIXED_TILES - ahead.length())
	return FieldOrders.on_ground(place - group).normalized().dot(ahead.normalized())


static func _foes_of(unit: UnitBase, enemies: Array[UnitBase], buildings: Array) -> Array[Node2D]:
	var foes: Array[Node2D] = []
	for enemy: UnitBase in enemies:
		if FieldOrders.tiles_between(enemy.global_position, unit.global_position) <= (NEAR_TILES if enemy.current_state == UnitBase.State.ATTACKING else BESIDE_TILES):
			foes.append(enemy)
	if unit.current_state == UnitBase.State.ATTACKING:
		for target: Variant in [unit.attack_target, unit.attack_building_target]:
			if is_instance_valid(target) and target not in foes and _can_hurt(target):
				foes.append(target)
	if unit.get_seconds_since_hit() <= HIT_SECONDS:
		for entry: Variant in buildings:
			if is_instance_valid(entry) and entry.state == BuildingBase.State.ACTIVE \
					and unit.global_position.distance_to(entry.global_position) <= entry.tower_attack_range and entry not in foes:
				foes.append(entry)
	return foes


static func _can_hurt(target: Node2D) -> bool:
	if target is BuildingBase:
		return UnitBattleSense.shoots(target)
	return target is UnitBase and target.damage > 0.0 and (target.unit_type != UnitData.UnitType.VILLAGER or target.current_state == UnitBase.State.ATTACKING)


static func middle(nodes: Array) -> Vector2:
	return nodes.reduce(func(sum: Vector2, node: Node2D) -> Vector2: return sum + node.global_position, Vector2.ZERO) / nodes.size()
