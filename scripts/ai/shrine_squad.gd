extends RefCounted
## The few soldiers the rival sends to the flank shrines. They walk to the place
## where something is to be had next: a shrine it does not hold, or one that is
## about to be full. A squad that met too many goes home, and the next one is as
## big as what it saw there.

## The time a small-population rival, and Easy at any size, starts to send idle soldiers.
const START_SECONDS: Dictionary = {AIController.Difficulty.EASY: 300.0, AIController.Difficulty.MEDIUM: 120.0, AIController.Difficulty.HARD: 90.0}
const SQUAD_SIZE: Dictionary = {AIController.Difficulty.EASY: 2, AIController.Difficulty.MEDIUM: 3, AIController.Difficulty.HARD: 3}
## Before the first real attack only this many go, and the rest keep the house.
const EARLY_SQUAD_SIZE: int = 2
## A squad is never more than this share of the army, or SQUAD_SIZE.
const LARGEST_SHARE: float = 0.34
## It goes with this many more than it saw there.
const MARGIN: int = 1
const MEMORY_SECONDS: float = 90.0
const SIGHT: float = 320.0
## Until then the first two Warriors come before villagers and the next age.
const FIRST_PAIR_UNTIL: float = 110.0
const RETRY_SECONDS: float = 30.0
const OUTMATCHED_RATIO: float = 1.3
const MARCH_SPEED: float = 77.0
## The rival's shrine pays them: taking it is worth this much of the way.
const FOE_SHARE: float = 0.6
const AT_SHRINE: float = 40.0

var units: Array = []
var ai: AIController
var _retry_at: float = 0.0
## For each shrine [soldiers of the enemy seen there last, when].
var _seen: Array = []


func _init(controller: AIController) -> void:
	ai = controller


## Easy and small populations add idle field soldiers one by one. Returns the army without the squad.
func take_from(military: Array) -> Array:
	if _as_group():
		return military.filter(func(unit: Variant) -> bool: return unit not in units)
	units = units.filter(func(unit: Variant) -> bool: return is_instance_valid(unit) and unit in military)
	var shrine: Node2D = _pick_shrine()
	if shrine == null or ai._game_time < float(START_SECONDS.get(ai.difficulty, 120.0)):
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
	_remember()
	var shrine: Node2D = _pick_shrine()
	if units.is_empty():
		if shrine != null:
			_form(shrine)
	elif shrine == null or _is_outmatched() or ai._stand.is_alarmed():
		for unit: UnitBase in units:
			unit.command_move(ai._staging_point)
		units.clear()
		_retry_at = ai._game_time + RETRY_SECONDS
	else:
		_send(shrine.global_position)


## The first two Warriors are ordered as soon as the Barracks stands, ahead of
## the next villager and of the food saved for the next age.
func recruit_first_pair() -> void:
	if not _as_group() or ai._game_time > FIRST_PAIR_UNTIL or GameManager.get_player_age(ai.player_id) > 1:
		return
	if ai._get_fighting_units().size() + ai._count_queued_unit(UnitData.UnitType.INFANTRY) >= EARLY_SQUAD_SIZE:
		return
	var barracks: Node = ai._find_trainable_building_of_type(BuildingData.BuildingType.BARRACKS, 2)
	if barracks != null and GameManager.can_reserve_population(ai.player_id, 1) and ResourceManager.can_afford(ai.player_id, UnitData.get_unit_cost(UnitData.UnitType.INFANTRY, ai.player_id)):
		ai.ai_wants_to_train.emit(barracks, UnitData.UnitType.INFANTRY)


func _form(shrine: Node2D) -> void:
	if ai._stand.is_alarmed() or ai._game_time < _retry_at:
		return
	var wanted: int = _squad_for(shrine)
	var free: Array = ai._get_fighting_units().filter(func(unit: UnitBase) -> bool:
		return unit.current_state in [UnitBase.State.IDLE, UnitBase.State.MOVING] and unit.unit_type != UnitData.UnitType.SIEGE and unit not in ai._attack_wave_units and unit not in ai._objective_units and unit not in ai._raid_units and not ai._healing_ids.has(unit.get_instance_id()))
	if free.size() < wanted:
		return
	var goal: Vector2 = shrine.global_position
	free.sort_custom(func(a: UnitBase, b: UnitBase) -> bool: return a.global_position.distance_squared_to(goal) < b.global_position.distance_squared_to(goal))
	if shrine.owning_player == ai.player_id and ShrineBonus.seconds_until_full(shrine) * MARCH_SPEED > free[0].global_position.distance_to(goal):
		return
	units = free.slice(0, wanted)
	ai._issue_attack_orders(units, goal)


func _send(goal: Vector2) -> void:
	var idle: Array = units.filter(func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.IDLE and unit.global_position.distance_to(goal) > AT_SHRINE)
	if not idle.is_empty():
		ai._issue_attack_orders(idle, goal)
		ai._last_strategy_decision = "shrine"


func _is_outmatched() -> bool:
	var center: Vector2 = ai._average_node_position(units)
	return ai._evaluate_units_strength(_soldiers_near(center)) > OUTMATCHED_RATIO * ai._evaluate_units_strength(units)


func _soldiers_near(place: Vector2) -> Array:
	return ai._get_visible_enemies().filter(func(enemy: UnitBase) -> bool: return enemy.damage > 0.0 and enemy.unit_type not in [UnitData.UnitType.VILLAGER, UnitData.UnitType.SCOUT] and enemy.global_position.distance_to(place) <= SIGHT)


## Whoever stands at a shrine sees who comes; what nobody sees any more fades.
func _remember() -> void:
	var shrines: Array = ai.game_map.shrines
	_seen.resize(shrines.size())
	for index: int in shrines.size():
		var place: Vector2 = shrines[index].global_position
		var there: int = _soldiers_near(place).size()
		if there > 0 or units.any(func(unit: UnitBase) -> bool: return unit.global_position.distance_to(place) <= AT_SHRINE * 2.0):
			_seen[index] = [there, ai._game_time]


## How many should go there.
func _squad_for(shrine: Node2D) -> int:
	var least: int = int(SQUAD_SIZE.get(ai.difficulty, 3)) if ai._has_launched_field_attack else EARLY_SQUAD_SIZE
	var index: int = ai.game_map.shrines.find(shrine)
	var seen: Variant = _seen[index] if index < _seen.size() else null
	return maxi(least, int(seen[0]) + MARGIN) if seen is Array and ai._game_time - float(seen[1]) <= MEMORY_SECONDS else least


## Soldiers who count neither as home defenders nor as the home reserve.
func detached() -> Array:
	return units if _as_group() else []


func _as_group() -> bool:
	return ai._muster.enabled() and not ai._uses_compact_population_policy()


## Where the squad, or the next one from home, has something to gain soonest.
## Null when more stand at every shrine than it can send.
func _pick_shrine() -> Node2D:
	if ai.game_map == null or not ("shrines" in ai.game_map):
		return null
	var from: Vector2 = ai._base_position if units.is_empty() else ai._average_node_position(units)
	var most: int = maxi(int(SQUAD_SIZE.get(ai.difficulty, 3)), ceili(ai._get_fighting_units().size() * LARGEST_SHARE))
	var best: Node2D = null
	var best_score: float = INF
	for shrine: Node2D in _wanted_shrines():
		if units.is_empty() and _as_group() and _squad_for(shrine) > most:
			continue
		var way: float = shrine.global_position.distance_to(from)
		var wait: float = maxf(0.0, ShrineBonus.seconds_until_full(shrine) * MARCH_SPEED - way)
		if shrine.owning_player == ai.enemy_id:
			way *= FOE_SHARE
		# One it does not hold pays gold from the moment it is taken.
		var score: float = way + (wait if shrine.owning_player == ai.player_id else wait * 0.25)
		if score < best_score:
			best_score = score
			best = shrine
	return best


## The Mason keeps to the shrine nearest to its town until its army has marched.
func _wanted_shrines() -> Array:
	var shrines: Array = ai.game_map.shrines.filter(func(shrine: Variant) -> bool: return is_instance_valid(shrine))
	if ai._plan.id != ai._plan.Id.MASON or ai._has_launched_field_attack:
		return shrines
	shrines.sort_custom(func(a: Node2D, b: Node2D) -> bool: return a.global_position.distance_to(ai._base_position) < b.global_position.distance_to(ai._base_position))
	return shrines.slice(0, 1)


func capture() -> Dictionary:
	return {"units": units.filter(func(unit: Variant) -> bool: return is_instance_valid(unit)), "retry_at": _retry_at, "seen": _seen}


func restore(saved: Dictionary) -> void:
	units = (saved.get("units", []) as Array).filter(func(unit: Variant) -> bool: return is_instance_valid(unit))
	_retry_at = float(saved.get("retry_at", 0.0))
	_seen = saved.get("seen", [])
