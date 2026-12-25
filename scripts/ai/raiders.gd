extends RefCounted
## What the rival does with a handful of men (Medium and Hard, full-size armies).
## The three it starts with walk to a shrine in the first seconds and stay until
## it is taken. After that a small party looks for villagers away from home, so
## that the player has something to answer between two armies. It goes around
## the middle, where everybody meets, and fights nobody on the way. There it hunts
## whoever has no soldiers beside him, never under arrows, sets a House, a Farm
## or a Camp on fire and rides on as soon as it burns. It leaves when more come
## than it can beat. The members are `ai._raid_units`.
## On Easy nobody raids. The men of its waves leave villagers alone (RunDown)
## and set fire to what they pass, one building after the other.

## First party and rhythm in game seconds. A rival's plan has its own numbers.
const FROM: Dictionary = {AIController.Difficulty.MEDIUM: 60.0, AIController.Difficulty.HARD: 50.0}
const EVERY: float = 75.0
## Men per party in the first, second and third age.
const SIZE: Array = [3, 4, 5]
const LONGEST_SECONDS: float = 110.0
## Nobody leaves for a shrine later than this: a save is older than the opening.
const MARCH_UNTIL: float = 6.0
const SHRINE_RADIUS: float = 60.0
const SHRINE_CAPTURED: int = 2  # SacredSite.SiteState
const CONTACT_RADIUS: float = 320.0
const TOO_STRONG: float = 1.0
## A raid goes on until soldiers are this near.
const CLOSE: float = 200.0
## Its way leads past a point this far along and this far beside the straight line.
const WAY_ALONG: float = 0.7
const WAY_BESIDE: float = 300.0
const WAY_REACHED: float = 130.0
const FIT: float = 0.8
## A worker this near to a Town Center or tower stands under its arrows.
const ARROW_RADIUS: float = 170.0
## Villagers and buildings this near to the squad are its next work.
const HUNT_RADIUS: float = 300.0
const HUNTERS_EACH: int = 2
## Weaker than this share of what he knows of, he keeps his men together.
const WEAK_SHARE: float = 0.7
const EVERYBODY_AFTER: float = 200.0
## On Hard the first party takes the short way and does not wait for its last
## man: it is there within two minutes.
const STRAIGHT_UNTIL: float = 90.0
## A party that had to turn round before it did any harm is followed by the
## next one so soon, and that one comes from the other side.
const AGAIN_SECONDS: float = 30.0

var goal: Vector2 = Vector2(-1, -1)
## Where the party goes first, INF once it was there.
var way: Vector2 = Vector2.INF
var shrine: Node2D = null
## The party on its way has struck something, and on which side it rides.
var struck: bool = true
var beside: float = 1.0
var ai: AIController


func _init(controller: AIController) -> void:
	ai = controller


func enabled() -> bool:
	return ai._muster.enabled() and not ai._uses_compact_population_policy()


## Once per decision, before the army is counted.
func tick() -> void:
	RunDown.set_gentle(ai.player_id, ai.difficulty == AIController.Difficulty.EASY)
	if ai.difficulty == AIController.Difficulty.EASY and ai._attack_in_progress:
		_ride_on(ai._attack_wave_units.filter(func(unit: Variant) -> bool: return ai._is_live_tree_node(unit)))
	if not enabled():
		return
	ai._raid_units = ai._raid_units.filter(func(unit: Variant) -> bool:
		return ai._is_live_tree_node(unit) and (unit as UnitBase).current_state != UnitBase.State.DEAD and not ai._healing_ids.has((unit as UnitBase).get_instance_id()))
	if ai._raid_units.is_empty():
		shrine = null
		if ai._game_time <= MARCH_UNTIL:
			_march_to_shrine()
		else:
			_send_raid()
	elif shrine != null:
		_hold_shrine()
	else:
		_follow_raid()


func _march_to_shrine() -> void:
	shrine = ai._plan.first_shrine()
	if shrine == null:
		return
	goal = shrine.global_position
	ai._raid_units = ai._get_fighting_units()
	ai._issue_attack_orders(ai._raid_units, goal)


func _hold_shrine() -> void:
	if not is_instance_valid(shrine) or _is_beaten(ai._shrine.OUTMATCHED_RATIO, CONTACT_RADIUS):
		_go_home()
	elif int(shrine.get("owning_player")) == ai.player_id and int(shrine.get("state")) == SHRINE_CAPTURED:
		# From here on they are the ordinary shrine squad.
		ai._shrine.units = ai._raid_units.duplicate()
		ai._raid_units.clear()
	else:
		ai._issue_attack_orders(ai._raid_units.filter(func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.IDLE and unit.global_position.distance_to(goal) > SHRINE_RADIUS), goal)


func _send_raid() -> void:
	if ai._game_time < float(ai._plan.value("raid_from", FROM[ai.difficulty])) or ai._game_time - ai._last_raid_time < float(ai._plan.value("raid_every", EVERY)):
		return
	if ai._has_recent_defense_threat() or ai._war._is_site_near() or ai._war._is_site_held():
		return
	if ai._game_time > EVERYBODY_AFTER and ai._evaluate_units_strength(ai._get_fighting_units()) < ai._war.known_strength() * WEAK_SHARE:
		return  # First he needs an army again.
	var size: int = int((ai._plan.value("raid_size", SIZE) as Array)[clampi(GameManager.get_player_age(ai.player_id), 1, 3) - 1])
	var men: Array = ai._get_field_military([]).filter(func(unit: UnitBase) -> bool:
		return unit.unit_type != UnitData.UnitType.SIEGE and unit not in ai._shrine.units and unit not in ai._attack_wave_units and unit.current_state in [UnitBase.State.IDLE, UnitBase.State.MOVING] and unit.hp >= unit.max_hp * FIT)
	var target: Dictionary = choose()
	var straight: bool = ai.difficulty == AIController.Difficulty.HARD and ai._game_time <= STRAIGHT_UNTIL
	if men.size() < (size - 1 if straight else size) or target.is_empty():
		return
	men.sort_custom(func(a: UnitBase, b: UnitBase) -> bool: return a.speed > b.speed)
	_set_off(men.slice(0, size), target, straight)


## These men now, round the middle. False when there is nothing worth the ride.
func send(men: Array) -> bool:
	var target: Dictionary = choose()
	if target.is_empty():
		target = {"position": find_target(), "node": null}  # He has seen nothing yet: the woods beside the town.
	if target["position"] == Vector2(-1, -1):
		return false
	_set_off(men, target, false, ai._stand.way_round(target["position"] - ai._base_position, beside))
	return true


func _set_off(men: Array, target: Dictionary, straight: bool, by: Vector2 = Vector2.INF) -> void:
	ai._raid_units = men
	ai._last_raid_time = ai._game_time
	struck = false
	goal = target["position"]
	way = by if by.is_finite() else Vector2.INF if straight else _around(goal)
	if way.is_finite():
		_ride_to_way()
	else:
		ride(ai._raid_units, target)
	ai.ai_attack_launched.emit(ai._raid_units, goal)
	ai._last_strategy_decision = "raid"


func _follow_raid() -> void:
	struck = struck or ai._raid_units.any(func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.ATTACKING and (is_instance_valid(unit.attack_building_target) or unit.attack_target is Villager))
	var beaten: bool = _is_beaten(ai._stand.RIDE_TURNS_SHARE, CONTACT_RADIUS) if ai._stand.is_riding() else _is_beaten(TOO_STRONG, CLOSE)
	if beaten and not struck:
		ai._last_raid_time = ai._game_time + AGAIN_SECONDS - float(ai._plan.value("raid_every", EVERY))
		beside = -beside
		struck = true
		_go_home()
		return
	if beaten or ai._game_time - ai._last_raid_time > LONGEST_SECONDS:
		_go_home()
		return
	var prey: Array = _prey()
	if way.is_finite():
		if prey.is_empty() and ai._average_node_position(ai._raid_units).distance_to(way) > WAY_REACHED:
			_ride_to_way()
			return
		way = Vector2.INF
		var end: Dictionary = choose()
		if prey.is_empty() and not end.is_empty():
			ride(ai._raid_units, end)
	var busy: bool = _ride_on(ai._raid_units)
	for unit: UnitBase in ai._raid_units:
		if _is_after_somebody(unit, prey):
			busy = true
			continue
		var next: UnitBase = _nearest(unit, prey.filter(func(villager: UnitBase) -> bool:
			return ai._raid_units.filter(func(other: UnitBase) -> bool: return other.attack_target == villager).size() < HUNTERS_EACH))
		if next == null:
			next = _nearest(unit, prey)
		if next != null:
			unit.command_attack(next)
			busy = true
		elif _burns_something(unit) or unit.current_state == UnitBase.State.MOVING:
			busy = true
		else:
			var building: BuildingBase = _nearest(unit, _tinder(unit.global_position))
			if building != null:
				unit.command_attack_building(building)
				busy = true
			elif is_instance_valid(unit.attack_building_target):
				unit.command_stop()  # Nothing to earn at a Barracks.
	if busy:
		return
	var target: Dictionary = choose()  # The villagers are dead or gone, the buildings burn.
	if target.is_empty():
		_go_home()
	else:
		ride(ai._raid_units, target)


func _burns_something(unit: UnitBase) -> bool:
	return is_instance_valid(unit.attack_building_target) and unit.attack_building_target.building_type in RaidLoot.PAYING_BUILDINGS


## He is at grips with a soldier, or hunts a villager who can still be hunted.
func _is_after_somebody(unit: UnitBase, prey: Array) -> bool:
	return is_instance_valid(unit.attack_target) and (not unit.attack_target is Villager or unit.attack_target in prey)


## The villagers one sees near the squad who are not under arrows.
func _prey() -> Array:
	var center: Vector2 = ai._average_node_position(ai._raid_units)
	var arrows: Array[Vector2] = _arrows()
	return ai._get_visible_enemies().filter(func(enemy: UnitBase) -> bool:
		return enemy is Villager and enemy.global_position.distance_to(center) <= HUNT_RADIUS and not _is_under(enemy.global_position, arrows))


## Who strikes a building that burns already takes the next one, if there is one
## near. True when somebody has one that does not burn yet.
func _ride_on(units: Array) -> bool:
	var busy: bool = false
	for unit: UnitBase in units:
		if not _burns_something(unit) and (ai._raid_units.has(unit) or not is_instance_valid(unit.attack_building_target)):
			continue
		if _burns_something(unit) and not BuildingFire.is_burning(unit.attack_building_target):
			busy = true
			continue
		var next: BuildingBase = _nearest(unit, _tinder(unit.global_position))
		if next != null:
			unit.command_attack_building(next)
			busy = true
		elif unit in ai._raid_units:
			unit.command_stop()
	return busy


## What pays, does not burn yet and is in sight near this place.
func _tinder(place: Vector2) -> Array:
	var arrows: Array[Vector2] = _arrows()
	return ai._get_visible_enemy_buildings().filter(func(building: BuildingBase) -> bool:
		return building.building_type in RaidLoot.PAYING_BUILDINGS and building.state == BuildingBase.State.ACTIVE and not BuildingFire.is_burning(building) \
			and building.global_position.distance_to(place) <= HUNT_RADIUS and not _is_under(building.global_position, arrows))


static func _nearest(unit: UnitBase, places: Array) -> Node2D:
	var best: Node2D = null
	for node: Node2D in places:
		if best == null or unit.global_position.distance_squared_to(node.global_position) < unit.global_position.distance_squared_to(best.global_position):
			best = node
	return best


## Where the next raid goes: {"position", "node" (a building in sight, or
## null)}, or {} when there is nothing worth the ride.
func choose() -> Dictionary:
	var open: Dictionary = ai._raid_answer.find_open_target(true)
	if (open.is_empty() or _is_guarded(open["position"])):
		# Where his soldiers are not.
		var other: Dictionary = ai._war._choose(_strength(), ai._raid_units)
		if not other.is_empty() and not _is_guarded(other["position"]):
			return other
	if not open.is_empty() or ai.PLAN_HABITS.is_raider(ai):
		return open
	var place: Vector2 = find_target()
	return {} if place == Vector2(-1, -1) else {"position": place, "node": null}


func _strength() -> float:
	return ai._war.WARRIOR_STRENGTH * float((ai._plan.value("raid_size", SIZE) as Array)[clampi(GameManager.get_player_age(ai.player_id), 1, 3) - 1])


func _is_guarded(place: Vector2) -> bool:
	return ai._war.known_near(place, CONTACT_RADIUS, 30.0) > _strength() or _is_under(place, _arrows())


func _ride_to_way() -> void:
	for unit: UnitBase in ai._raid_units:
		if unit.current_state != UnitBase.State.MOVING:
			unit.command_move(way)


## Always on its own left: two rivals who raid each other do not meet.
func _around(target: Vector2) -> Vector2:
	var line: Vector2 = target - ai._base_position
	for side: float in [beside, -beside]:
		var place: Vector2 = ai._base_position + line * WAY_ALONG + line.orthogonal().normalized() * side * WAY_BESIDE
		if ai.game_map.is_world_point_walkable(place):
			return place
	return Vector2.INF


func ride(men: Array, target: Dictionary) -> void:
	goal = target["position"]
	for unit: UnitBase in men:
		if target["node"] is BuildingBase:
			unit.command_attack_building(target["node"])
		else:
			unit.command_move(goal)  # An attack-move ends behind the first scout they meet.


func _is_beaten(ratio: float, radius: float) -> bool:
	var center: Vector2 = ai._average_node_position(ai._raid_units)
	var defenders: Array = ai._get_visible_enemies().filter(func(enemy: UnitBase) -> bool:
		return enemy.damage > 0.0 and enemy.unit_type != UnitData.UnitType.VILLAGER and enemy.global_position.distance_to(center) <= radius)
	return ai._evaluate_units_strength(defenders) > ratio * ai._evaluate_units_strength(ai._raid_units)


func _go_home() -> void:
	for unit: UnitBase in ai._raid_units:
		unit.command_move(ai._staging_point)
	ai._raid_units.clear()
	shrine = null
	way = Vector2.INF
	ai._last_strategy_decision = "raid_retreat"


## The Town Centers and towers it knows of.
func _arrows() -> Array[Vector2]:
	var arrows: Array[Vector2] = [ai._tile_to_world(ai._get_symmetric_enemy_spawn_tile() + Vector2i(1, 1))]
	arrows.append_array(ai._enemy_town_centers.values())
	for building: BuildingBase in ai._get_visible_enemy_buildings():
		if building.tower_attack_damage > 0 and building.state == BuildingBase.State.ACTIVE:
			arrows.append(building.global_position)
	return arrows


static func _is_under(place: Vector2, arrows: Array[Vector2]) -> bool:
	return arrows.any(func(from: Vector2) -> bool: return from.distance_to(place) < ARROW_RADIUS)


## With nothing seen: the woods beside the player's town, both towns have the
## same. Without those, the villager it remembers best.
func find_target() -> Vector2:
	var trees: Node2D = ai.game_map.get_nearest_resource_node("wood", ai._base_position, ai.player_id)
	if trees != null:
		var tile: Vector2i = ai._world_to_tile(trees.global_position)
		return ai._tile_to_world(Vector2i(tile.y, tile.x))
	for entry: Dictionary in ai._raid_answer.seen_open.values():
		if not bool(entry.building):
			return entry.position
	return Vector2(-1, -1)


func capture() -> Dictionary:
	return {"units": ai._raid_units.filter(func(unit: Variant) -> bool: return is_instance_valid(unit)), "goal": goal, "way": way, "struck": struck, "beside": beside, "shrine": ai.game_map.shrines.find(shrine) if shrine != null else -1}


func restore(saved: Dictionary) -> void:
	ai._raid_units = (saved.get("units", []) as Array).filter(func(unit: Variant) -> bool: return is_instance_valid(unit))
	goal = saved.get("goal", Vector2(-1, -1))
	way = saved.get("way", Vector2.INF)
	struck = bool(saved.get("struck", true))
	beside = float(saved.get("beside", 1.0))
	var index: int = int(saved.get("shrine", -1))
	shrine = ai.game_map.shrines[index] if index >= 0 and index < ai.game_map.shrines.size() else null
