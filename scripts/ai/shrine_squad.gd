extends RefCounted
## The few soldiers the rival keeps on the flank shrines. On Medium and Hard two
## of them walk out early enough to meet a player at the nearest shrine at about
## 1:45 to 2:00, and a lost squad is replaced as a whole.

## The time a small-population rival, and Easy at any size, starts to send idle soldiers.
const START_SECONDS: Dictionary = {AIController.Difficulty.EASY: 600.0, AIController.Difficulty.MEDIUM: 180.0, AIController.Difficulty.HARD: 120.0}
## The time the first squad of a full-size rival should stand at its shrine.
const ARRIVE_SECONDS: Dictionary = {AIController.Difficulty.MEDIUM: 112.0, AIController.Difficulty.HARD: 106.0}
const SQUAD_SIZE: Dictionary = {AIController.Difficulty.EASY: 2, AIController.Difficulty.MEDIUM: 3, AIController.Difficulty.HARD: 3}
## Before the first real attack only this many go, and the rest keep the house.
const EARLY_SQUAD_SIZE: int = 2
const RETRY_SECONDS: float = 60.0
const OUTMATCHED_RATIO: float = 1.6

var units: Array = []
var ai: AIController
var _retry_at: float = 0.0


func _init(controller: AIController) -> void:
	ai = controller


## Easy and small populations add idle field soldiers one by one. Returns the army without the squad.
func take_from(military: Array) -> Array:
	if _as_group():
		return military.filter(func(unit: Variant) -> bool: return unit not in units)
	units = units.filter(func(unit: Variant) -> bool: return is_instance_valid(unit) and unit in military)
	var shrine: Node2D = _pick_shrine()
	if shrine == null or ai._game_time < float(START_SECONDS.get(ai.difficulty, 180.0)):
		units.clear()
		return military
	for unit: Variant in ai._get_idle_units_from(military):
		if units.size() >= int(SQUAD_SIZE.get(ai.difficulty, 3)):
			break
		if unit not in units and unit not in ai._attack_wave_units:
			units.append(unit)
	_send(shrine.global_position)
	return military.filter(func(unit: Variant) -> bool: return unit not in units)


## A full-size Medium or Hard rival, once per decision and before the home reserve is chosen: the
## first two soldiers belong to the shrine, not to the reserve.
func tick() -> void:
	if not _as_group():
		return
	units = units.filter(func(unit: Variant) -> bool:
		return ai._is_live_tree_node(unit) and (unit as UnitBase).current_state != UnitBase.State.DEAD and unit not in ai._attack_wave_units and unit not in ai._objective_units and not ai._healing_ids.has((unit as UnitBase).get_instance_id()))
	var shrine: Node2D = _pick_shrine()
	if shrine == null:
		units.clear()
		return
	if units.is_empty():
		_form(shrine.global_position)
	elif _is_outmatched():
		for unit: UnitBase in units:
			unit.command_move(ai._staging_point)
		units.clear()
		_retry_at = ai._game_time + RETRY_SECONDS
		return
	_send(shrine.global_position)


## The first two Warriors are ordered as soon as the Barracks stands, ahead of
## the next villager and of the food saved for the next age: some openings would
## not have them until after 2:00.
func recruit_first_pair() -> void:
	if not _as_group() or ai._game_time > float(ARRIVE_SECONDS.get(ai.difficulty, 112.0)) or GameManager.get_player_age(ai.player_id) > 1:
		return
	if ai._get_fighting_units().size() + ai._count_queued_unit(UnitData.UnitType.INFANTRY) >= EARLY_SQUAD_SIZE:
		return
	var barracks: Node = ai._find_trainable_building_of_type(BuildingData.BuildingType.BARRACKS, 2)
	if barracks != null and GameManager.can_reserve_population(ai.player_id, 1) and ResourceManager.can_afford(ai.player_id, UnitData.get_unit_cost(UnitData.UnitType.INFANTRY, ai.player_id)):
		ai.ai_wants_to_train.emit(barracks, UnitData.UnitType.INFANTRY)


func _form(shrine: Vector2) -> void:
	if ai._game_time < _retry_at:
		return
	var early: bool = not ai._has_launched_field_attack
	var wanted: int = EARLY_SQUAD_SIZE if early else int(SQUAD_SIZE.get(ai.difficulty, 3))
	var free: Array = ai._get_fighting_units().filter(func(unit: UnitBase) -> bool:
		return unit.current_state in [UnitBase.State.IDLE, UnitBase.State.MOVING] and unit.unit_type != UnitData.UnitType.SIEGE and unit not in ai._attack_wave_units and unit not in ai._objective_units and unit not in ai._raid_units and not ai._healing_ids.has(unit.get_instance_id()))
	if free.size() < wanted:
		return
	free.sort_custom(func(a: UnitBase, b: UnitBase) -> bool: return a.global_position.distance_squared_to(shrine) < b.global_position.distance_squared_to(shrine))
	var arrive: float = float(ARRIVE_SECONDS.get(ai.difficulty, 112.0))
	if ai._game_time < arrive:
		var route: PackedVector2Array = ai.game_map.get_navigation_world_path(free[0].global_position, shrine, 40.0)
		var length: float = 0.0
		for index: int in range(1, route.size()):
			length += route[index].distance_to(route[index - 1])
		if ai._game_time + length / maxf(1.0, free[0].speed) < arrive:
			return
	units = free.slice(0, wanted)
	ai._issue_attack_orders(units, shrine)
	_retry_at = ai._game_time + RETRY_SECONDS


func _send(shrine: Vector2) -> void:
	var idle: Array = units.filter(func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.IDLE and unit.global_position.distance_to(shrine) > 40.0)
	if not idle.is_empty():
		ai._issue_attack_orders(idle, shrine)
		ai._last_strategy_decision = "shrine"


func _is_outmatched() -> bool:
	var center: Vector2 = ai._average_node_position(units)
	var near: Array = ai._get_visible_enemies().filter(func(enemy: UnitBase) -> bool: return enemy.damage > 0.0 and enemy.unit_type != UnitData.UnitType.VILLAGER and enemy.global_position.distance_to(center) <= 320.0)
	return ai._evaluate_units_strength(near) > OUTMATCHED_RATIO * ai._evaluate_units_strength(units)


## Soldiers who count neither as home defenders nor as the home reserve.
func detached() -> Array:
	return units if _as_group() else []


func _as_group() -> bool:
	return ai._muster.enabled() and not ai._uses_compact_population_policy()


func _pick_shrine() -> Node2D:
	if ai.game_map == null or not ("shrines" in ai.game_map):
		return null
	var best: Node2D = null
	var best_score: float = INF
	for shrine: Node2D in ai.game_map.shrines:
		if not is_instance_valid(shrine) or int(shrine.get("owning_player")) == ai.player_id:
			continue
		# The rival's shrine pays them; taking it back outranks a neutral one.
		var score: float = shrine.global_position.distance_to(ai._base_position)
		if int(shrine.get("owning_player")) >= 0:
			score *= 0.6
		if score < best_score:
			best_score = score
			best = shrine
	return best


func capture() -> Dictionary:
	return {"units": units.filter(func(unit: Variant) -> bool: return is_instance_valid(unit)), "retry_at": _retry_at}


func restore(saved: Dictionary) -> void:
	units = (saved.get("units", []) as Array).filter(func(unit: Variant) -> bool: return is_instance_valid(unit))
	_retry_at = float(saved.get("retry_at", 0.0))
