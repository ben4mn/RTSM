extends RefCounted
## One army with a horn (Medium and Hard). An attack gathers on its route, out
## of the target owner's sight, and sets off so that slow and fast soldiers land
## together. The controller keeps owning the wave: `_attack_wave_units` holds
## the members during the muster as well as during the attack.

const PLANNER := preload("res://scripts/main/group_order_planner.gd")

enum Phase { NONE, GATHER, MARCH }

## The horn sounds this long before the first soldiers can be seen. The first
## blows fall a few seconds later.
const WARNING_SECONDS: float = 9.0
const MARCH_SPEED: float = 77.0
## An army that already stands this near its next target goes on without a halt.
const AT_THE_GATES: float = 900.0
## Smaller parties are harassment and come unannounced.
const HORN_MIN_SIZE: int = 4
const GATHERED_SHARE: float = 0.85
const GATHER_RADIUS: float = 240.0
const GATHER_GRACE_SECONDS: float = 8.0
## Siege is slow: the rest waits for it, but not for longer than this.
const LATECOMER_SECONDS: float = 45.0
const CONTACT_RADIUS: float = 420.0
## A wave turns home when what it can see near it is this much stronger, or
## when it is down to LOSS_SHARE of what set off and still the weaker side.
const OUTMATCHED_RATIO: float = 1.25
const LOSS_SHARE: float = 0.5
## Fresh soldiers join a fight at the Sacred Site in groups of this size.
const JOIN_GROUP: int = 4
const JOIN_DISTANCE: float = 520.0

var phase: Phase = Phase.NONE
var stage: Vector2 = Vector2.ZERO
var target: Vector2 = Vector2.ZERO
var deadline: float = 0.0
var horn_at: float = INF
var leave_at: Dictionary = {}  # unit instance id -> game time
var departed_size: int = 0
## Soldiers of the last army who still fight at the target. They stay there while
## the next one gathers, and join it when it arrives.
var front: Array = []
var ai: AIController


func _init(controller: AIController) -> void:
	ai = controller


func enabled() -> bool:
	## Easy keeps its own small, slow waves. Fixtures without a real map have
	## no routes to gather on.
	return ai.difficulty != AIController.Difficulty.EASY and ai.game_map != null and ai.game_map.has_method("get_navigation_world_path")


func is_gathering() -> bool:
	return phase == Phase.GATHER


func cancel() -> void:
	phase = Phase.NONE
	leave_at.clear()
	horn_at = INF
	departed_size = 0
	front.clear()


## The army met somebody: nobody waits for his turn any more, and the horn
## sounds now if it has not yet.
func release() -> void:
	if phase == Phase.NONE:
		return
	if horn_at < INF:
		ai.ai_war_horn.emit(ai._average_node_position(ai._get_attack_wave_survivors()))
	ai._attack_wave_units.append_array(front.filter(func(unit: Variant) -> bool: return ai._is_live_tree_node(unit) and unit not in ai._attack_wave_units))
	front.clear()
	phase = Phase.NONE
	leave_at.clear()
	horn_at = INF


## Take over a launch. Returns false when the attack should simply set off.
func begin(units: Array, target_position: Vector2, target_node: Node) -> bool:
	if not enabled() or units.is_empty():
		return false
	var ahead: Array = units.filter(func(unit: UnitBase) -> bool: return unit.global_position.distance_to(target_position) <= AT_THE_GATES)
	units = units.filter(func(unit: UnitBase) -> bool: return unit not in ahead)
	var route: PackedVector2Array = ai.game_map.get_navigation_world_path(ai._average_node_position(ahead if units.is_empty() else units), target_position, 64.0)
	if route.size() < 2:
		return false
	cancel()
	if ahead.size() >= units.size():
		# Whoever is still at home comes with the next army.
		ai._send_attack(ahead, target_position)
		ai._begin_attack_wave(ahead, target_position, target_node)
		departed_size = ahead.size()
		return true
	front = ahead
	target = target_position
	ai._begin_attack_wave(units, target_position, target_node)
	var index: int = _stage_index(route)
	if index <= 0:
		_depart(ai._attack_wave_units.duplicate())
		return true
	stage = route[index]
	phase = Phase.GATHER
	var way: float = _length(route, 0) - _length(route, index)
	var travel: Array[float] = []
	for unit: UnitBase in ai._attack_wave_units:
		ai._thinking.send(unit, _walk.bind(unit, stage, true))
		travel.append(way / maxf(1.0, Marching.speed_of(unit)))
	travel.sort()
	var usual: float = travel[travel.size() / 2] if not travel.is_empty() else 0.0
	var longest: float = travel[-1] if not travel.is_empty() else 0.0
	deadline = ai._game_time + minf(longest + GATHER_GRACE_SECONDS, usual + LATECOMER_SECONDS)
	return true


## A point of the route far enough outside the sight of the target's owner for
## the warning. 0 when the army already stands closer.
func _stage_index(route: PackedVector2Array) -> int:
	var dark: float = 0.0
	for index: int in range(route.size() - 1, 0, -1):
		if _seen_by_enemy(route[index - 1]):
			dark = 0.0
			continue
		dark += route[index].distance_to(route[index - 1])
		if dark >= MARCH_SPEED * WARNING_SECONDS:
			return index - 1
	return 0


## How far an army at `from` walks before the target's owner can see it.
func _hidden_length(from: Vector2) -> float:
	var route: PackedVector2Array = ai.game_map.get_navigation_world_path(from, target, 64.0)
	var length: float = 0.0
	for index: int in range(1, route.size()):
		length += route[index].distance_to(route[index - 1])
		if ai.game_map.is_tile_visible_to_player(ai._world_to_tile(route[index]), ai.enemy_id):
			break
	return length


func _seen_by_enemy(position: Vector2) -> bool:
	# Look a little further out than the point itself: the army fills a circle.
	for offset: Vector2 in [Vector2.ZERO, Vector2(96, 0), Vector2(-96, 0), Vector2(0, 64), Vector2(0, -64)]:
		if ai.game_map.is_tile_visible_to_player(ai._world_to_tile(position + offset), ai.enemy_id):
			return true
	return false


## Runs once per decision while a wave exists. True while it still gathers.
func tick() -> bool:
	_tick_front()
	if phase == Phase.GATHER:
		_tick_gather()
	if phase == Phase.MARCH:
		_tick_march()
	return phase == Phase.GATHER


func _tick_front() -> void:
	var goal: Vector2 = ai._attack_wave_target_position
	front = front.filter(func(unit: Variant) -> bool:
		return ai._is_live_tree_node(unit) and (unit as UnitBase).current_state != UnitBase.State.DEAD and unit not in ai._objective_units and not ai._healing_ids.has((unit as UnitBase).get_instance_id()) and (unit as UnitBase).global_position.distance_to(goal) <= AT_THE_GATES)
	if front.is_empty():
		return
	if _enemy_strength_near(ai._average_node_position(front)) > OUTMATCHED_RATIO * ai._evaluate_units_strength(front):
		walk_home(front)
		front.clear()
	elif phase == Phase.NONE and ai._get_closest_wave_distance(ai._attack_wave_units, goal) <= AT_THE_GATES:
		ai._attack_wave_units.append_array(front)
		departed_size += front.size()
		front.clear()
	else:
		ai._issue_attack_orders(front.filter(func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.IDLE), goal)


func _tick_gather() -> void:
	var members: Array = ai._get_attack_wave_survivors()
	if members.is_empty():
		ai._clear_attack_wave()
		return
	var here: Array = members.filter(func(unit: UnitBase) -> bool: return unit.global_position.distance_to(stage) <= GATHER_RADIUS)
	var fighting: bool = here.any(func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.ATTACKING)
	if fighting and here.size() * 2 >= members.size() and _enemy_strength_near(stage) > OUTMATCHED_RATIO * ai._evaluate_units_strength(here):
		retreat()
		return
	if here.size() >= ceili(float(members.size()) * GATHERED_SHARE) or ai._game_time >= deadline or (fighting and here.size() * 2 >= members.size()):
		# Whoever is still far behind goes home: he belongs to the next army.
		var ready: Array = members.filter(func(unit: UnitBase) -> bool: return unit.global_position.distance_to(stage) <= GATHER_RADIUS * 1.6)
		if ready.size() * 2 < members.size():
			retreat()
			return
		for unit: UnitBase in members:
			if unit not in ready:
				unit.command_move(ai._staging_point)
		_depart(ready)
		return
	for unit: UnitBase in members:
		if unit.current_state == UnitBase.State.IDLE and unit not in here:
			unit.command_attack_move(stage)


func _depart(units: Array) -> void:
	var node: Node = ai._get_attack_wave_target_node()
	if ai._attack_wave_target_ref != null and ai._is_attack_wave_target_valid(node):
		target = (node as Node2D).global_position
	var travel: Dictionary = {}
	var longest: float = 0.0
	# They stand together: one way for all of them, each at his own speed.
	var way: float = _length(ai.game_map.get_navigation_world_path(ai._average_node_position(units), target, 64.0), 0)
	for unit: UnitBase in units:
		var seconds: float = way / maxf(1.0, Marching.speed_of(unit))
		travel[unit.get_instance_id()] = seconds
		longest = maxf(longest, seconds)
	leave_at.clear()
	horn_at = INF
	var hidden: float = _hidden_length(ai._average_node_position(units))
	for unit: UnitBase in units:
		var id: int = unit.get_instance_id()
		leave_at[id] = ai._game_time + longest - float(travel[id])
		if units.size() >= HORN_MIN_SIZE and not ai._war.all_in:
			horn_at = minf(horn_at, float(leave_at[id]) + hidden / maxf(1.0, Marching.speed_of(unit)) - WARNING_SECONDS)
	departed_size = units.size()
	phase = Phase.MARCH
	ai._begin_attack_wave(units, target, node)
	ai.ai_attack_launched.emit(units, target)
	_tick_march()


func _tick_march() -> void:
	# Whoever fell or went home to heal while he waited is not waited for.
	var men: Array = ai._get_attack_wave_survivors()
	for id: int in leave_at.keys():
		if not men.any(func(unit: UnitBase) -> bool: return unit.get_instance_id() == id):
			leave_at.erase(id)
	for unit: UnitBase in men:
		var id: int = unit.get_instance_id()
		# Half a decision early is closer to the plan than half a decision late.
		if leave_at.has(id) and ai._game_time + ai._decision_interval * 0.5 >= float(leave_at[id]):
			leave_at.erase(id)
			ai._issue_attack_orders([unit], ai._attack_wave_target_position)
	if ai._game_time + ai._decision_interval * 0.5 >= horn_at:
		horn_at = INF
		ai.ai_war_horn.emit(ai._average_node_position(ai._get_attack_wave_survivors()))
	if leave_at.is_empty() and horn_at == INF:
		phase = Phase.NONE


## True when the wave in the field should give up. Judged on the wave and the
## enemies around it, never on soldiers who stayed at home.
func is_losing() -> bool:
	var wave: Array = ai._get_attack_wave_survivors()
	if wave.is_empty():
		return false
	var own: float = ai._evaluate_units_strength(wave)
	var enemy: float = _enemy_strength_near(ai._average_node_position(wave))
	return enemy > own * OUTMATCHED_RATIO or (enemy > own and float(wave.size()) <= float(departed_size) * LOSS_SHARE)


## Everyone breaks off in the same moment and gathers at the Town Center.
func retreat() -> void:
	var members: Array = ai._get_attack_wave_survivors()
	members.append_array(front.filter(func(unit: Variant) -> bool: return ai._is_live_tree_node(unit) and (unit as UnitBase).current_state != UnitBase.State.DEAD))
	ai._clear_attack_wave()
	walk_home(members)
	ai._last_strategy_decision = "retreat"


func walk_home(units: Array) -> void:
	for unit: UnitBase in units:
		ai._thinking.send(unit, _walk.bind(unit, home_point(), false))


## To a place of his own near `place`.
func _walk(unit: UnitBase, place: Vector2, fights: bool) -> void:
	var one: Array[UnitBase] = [unit]
	var orders: Array[Dictionary] = PLANNER.plan(ai.game_map, one, ai._world_to_tile(place), ai._my_units, ai.player_id)
	if orders.is_empty():
		return
	var path: PackedVector2Array = orders[0].path
	if fights and path.is_empty():
		unit.command_attack_move(place)
	elif fights:
		unit.command_attack_move_path(path)
	elif path.is_empty():
		unit.command_move(place)
	else:
		unit.command_move_path(path)


## In front of the Town Center, under its arrows.
func home_point() -> Vector2:
	return ai._base_position + (ai._staging_point - ai._base_position).normalized() * 96.0


## Soldiers who are still far from the Sacred Site wait until a group of them
## can go. `committed` are the ones already sent.
func hold_back_latecomers(selected: Array, committed: Array, site: Vector2) -> Array:
	if not enabled():
		return selected
	var late: Array = selected.filter(func(unit: UnitBase) -> bool: return unit not in committed and unit.global_position.distance_to(site) > JOIN_DISTANCE)
	if late.size() >= mini(JOIN_GROUP, selected.size()):
		return selected
	return selected.filter(func(unit: UnitBase) -> bool: return unit not in late)


func _enemy_strength_near(position: Vector2) -> float:
	return ai._evaluate_units_strength(ai._get_visible_enemies().filter(func(enemy: UnitBase) -> bool:
		return enemy.unit_type != UnitData.UnitType.VILLAGER and enemy.global_position.distance_to(position) <= CONTACT_RADIUS))


static func _length(route: PackedVector2Array, from: int) -> float:
	var length: float = 0.0
	for index: int in range(from + 1, route.size()):
		length += route[index].distance_to(route[index - 1])
	return length


func capture() -> Dictionary:
	return {"phase": phase, "stage": stage, "target": target, "deadline": deadline, "horn_at": horn_at, "leave_at": leave_at.duplicate(), "departed_size": departed_size, "front": front.filter(func(unit: Variant) -> bool: return is_instance_valid(unit))}


func restore(saved: Dictionary) -> void:
	phase = int(saved.get("phase", Phase.NONE)) as Phase
	stage = saved.get("stage", Vector2.ZERO)
	target = saved.get("target", Vector2.ZERO)
	deadline = float(saved.get("deadline", 0.0))
	horn_at = float(saved.get("horn_at", INF))
	leave_at = saved.get("leave_at", {})
	departed_size = int(saved.get("departed_size", 0))
	front = (saved.get("front", []) as Array).filter(func(unit: Variant) -> bool: return is_instance_valid(unit))
