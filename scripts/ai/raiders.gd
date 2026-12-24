extends RefCounted
## What the rival does with a handful of men (Medium and Hard, full-size armies).
## The three it starts with walk to a shrine in the first seconds and stay until
## it is taken. After that a small party looks for villagers away from home, so
## that the player has something to answer between two armies. Raiders turn back
## when they meet a real defence, and those on foot who are caught are lost.
## With the plan Raiders it goes for what pays: Houses, Farms and Camps in the
## open. It rides on as soon as one burns.
## The members are `ai._raid_units`.

## First party and rhythm in game seconds. A rival's plan has its own numbers.
const FROM: Dictionary = {AIController.Difficulty.MEDIUM: 60.0, AIController.Difficulty.HARD: 50.0}
const EVERY: float = 75.0
## Men per party in the first, second and third age.
const SIZE: Array = [2, 3, 5]
const LONGEST_SECONDS: float = 110.0
## Nobody leaves for a shrine later than this: a save is older than the opening.
const MARCH_UNTIL: float = 6.0
const SHRINE_RADIUS: float = 60.0
const SHRINE_CAPTURED: int = 2  # SacredSite.SiteState
const CONTACT_RADIUS: float = 320.0
const TOO_STRONG: float = 1.5
const FIT: float = 0.8
## A worker this near to a Town Center or tower stands under its arrows.
const ARROW_RADIUS: float = 170.0
const UNDER_ARROWS: float = 2000.0

var goal: Vector2 = Vector2(-1, -1)
var shrine: Node2D = null
var ai: AIController


func _init(controller: AIController) -> void:
	ai = controller


func enabled() -> bool:
	return ai._muster.enabled() and not ai._uses_compact_population_policy()


## Once per decision, before the army is counted.
func tick() -> void:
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
	if not is_instance_valid(shrine) or _is_beaten(ai._shrine.OUTMATCHED_RATIO):
		_go_home()
	elif int(shrine.get("owning_player")) == ai.player_id and int(shrine.get("state")) == SHRINE_CAPTURED:
		# From here on they are the ordinary shrine squad.
		ai._shrine.units = ai._raid_units.duplicate()
		ai._raid_units.clear()
	else:
		ai._issue_attack_orders(ai._raid_units.filter(func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.IDLE and unit.global_position.distance_to(goal) > SHRINE_RADIUS), goal)


func _send_raid() -> void:
	if ai._game_time < float(ai._plan.value("raid_from", FROM[ai.difficulty])) or ai._game_time - maxf(ai._last_raid_time, ai._last_field_attack_time) < float(ai._plan.value("raid_every", EVERY)):
		return
	if ai._attack_in_progress or ai._is_under_pressure or ai._has_recent_defense_threat() or ai._momentum.is_recovering() or ai._momentum.is_finishing():
		return
	var size: int = int((ai._plan.value("raid_size", SIZE) as Array)[clampi(GameManager.get_player_age(ai.player_id), 1, 3) - 1])
	var men: Array = ai._get_field_military([]).filter(func(unit: UnitBase) -> bool:
		return unit.unit_type != UnitData.UnitType.SIEGE and unit not in ai._shrine.units and unit.current_state in [UnitBase.State.IDLE, UnitBase.State.MOVING] and unit.hp >= unit.max_hp * FIT)
	var target: Dictionary = choose()
	if men.size() < size or target.is_empty():
		return
	men.sort_custom(func(a: UnitBase, b: UnitBase) -> bool: return a.speed > b.speed)
	ai._raid_units = men.slice(0, size)
	ai._last_raid_time = ai._game_time
	ride(ai._raid_units, target)
	ai.ai_attack_launched.emit(ai._raid_units, goal)
	ai._last_strategy_decision = "raid"


func _follow_raid() -> void:
	if _is_beaten(TOO_STRONG) or ai._game_time - ai._last_raid_time > LONGEST_SECONDS:
		_go_home()
		return
	var free: Array = ai._raid_units.filter(func(unit: UnitBase) -> bool:
		return unit.current_state == UnitBase.State.IDLE or is_instance_valid(unit.attack_building_target) and BuildingFire.is_burning(unit.attack_building_target))
	if free.size() < ai._raid_units.size():
		ai._issue_attack_orders(free.filter(func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.IDLE), goal)
		return
	var target: Dictionary = choose()  # The first villagers are dead or gone, the first building burns.
	if target.is_empty():
		_go_home()
	else:
		ride(free, target)


## Where the next raid goes: {"position", "node" (a building in sight, or
## null)}, or {} when there is nothing worth the ride.
func choose() -> Dictionary:
	if ai.PLAN_HABITS.is_raider(ai):
		return ai._raid_answer.find_open_target(true)
	var place: Vector2 = find_target()
	return {} if place == Vector2(-1, -1) else {"position": place, "node": null}


func ride(men: Array, target: Dictionary) -> void:
	goal = target["position"]
	ai._issue_attack_orders(men, goal)
	if target["node"] is BuildingBase:
		for unit: UnitBase in men:
			unit.command_attack_building(target["node"])


func _is_beaten(ratio: float) -> bool:
	var center: Vector2 = ai._average_node_position(ai._raid_units)
	var defenders: Array = ai._get_visible_enemies().filter(func(enemy: UnitBase) -> bool:
		return enemy.damage > 0.0 and enemy.unit_type != UnitData.UnitType.VILLAGER and enemy.global_position.distance_to(center) <= CONTACT_RADIUS)
	return ai._evaluate_units_strength(defenders) > ratio * ai._evaluate_units_strength(ai._raid_units)


func _go_home() -> void:
	for unit: UnitBase in ai._raid_units:
		unit.command_move(ai._staging_point)
	ai._raid_units.clear()
	shrine = null
	ai._last_strategy_decision = "raid_retreat"


## The villager it sees or remembers who is easiest to reach away from arrows.
## Without one, the woods beside the player's town: both towns have the same.
func find_target() -> Vector2:
	var arrows: Array[Vector2] = [ai._tile_to_world(ai._get_symmetric_enemy_spawn_tile() + Vector2i(1, 1))]
	arrows.append_array(ai._enemy_town_centers.values())
	for building: BuildingBase in ai._get_visible_enemy_buildings():
		if building.tower_attack_damage > 0 and building.state == BuildingBase.State.ACTIVE:
			arrows.append(building.global_position)
	var best: Vector2 = Vector2(-1, -1)
	var best_cost: float = INF
	for entry: Dictionary in ai._raid_answer.seen_open.values():
		if bool(entry.building):
			continue
		var place: Vector2 = entry.position
		var cost: float = place.distance_to(ai._base_position)
		if arrows.any(func(from: Vector2) -> bool: return from.distance_to(place) < ARROW_RADIUS):
			cost += UNDER_ARROWS
		if cost < best_cost:
			best_cost = cost
			best = place
	if best_cost < UNDER_ARROWS:
		return best
	var trees: Node2D = ai.game_map.get_nearest_resource_node("wood", ai._base_position, ai.player_id)
	if trees == null:
		return best
	var tile: Vector2i = ai._world_to_tile(trees.global_position)
	return ai._tile_to_world(Vector2i(tile.y, tile.x))


func capture() -> Dictionary:
	return {"units": ai._raid_units.filter(func(unit: Variant) -> bool: return is_instance_valid(unit)), "goal": goal, "shrine": ai.game_map.shrines.find(shrine) if shrine != null else -1}


func restore(saved: Dictionary) -> void:
	ai._raid_units = (saved.get("units", []) as Array).filter(func(unit: Variant) -> bool: return is_instance_valid(unit))
	goal = saved.get("goal", Vector2(-1, -1))
	var index: int = int(saved.get("shrine", -1))
	shrine = ai.game_map.shrines[index] if index >= 0 and index < ai.game_map.shrines.size() else null
