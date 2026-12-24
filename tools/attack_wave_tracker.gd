extends Node
## Telemetry for tools/probe_joy_match.gd: how an AI attack arrives. A unit has
## arrived when it is near the target its wave was sent at, or is already
## fighting on the enemy's half of the map.

const ARRIVAL_RADIUS: float = 420.0
const TOGETHER_SECONDS: float = 6.0
const WATCH_SECONDS: float = 100.0

var waves: Array[Dictionary] = []
## Player -> second at which two of its soldiers first stood at a flank shrine.
var shrine_arrivals: Dictionary = {}
var _live: Array[Dictionary] = []
var _controllers: Array[AIController] = []


func watch(controller: AIController) -> void:
	_controllers.append(controller)
	controller.ai_attack_launched.connect(_on_launched.bind(controller))


func _on_launched(units: Array, target: Vector2, controller: AIController) -> void:
	var members: Array[WeakRef] = []
	for unit: Variant in units:
		if is_instance_valid(unit):
			members.append(weakref(unit))
	var enemy_home: Vector2 = controller._tile_to_world(controller._get_symmetric_enemy_spawn_tile())
	var record: Dictionary = {"player": controller.player_id, "t": snappedf(GameManager.game_time, 0.1), "size": members.size(), "arrivals": [],
		"defenders": _fighters(controller.enemy_id), "army": _fighters(controller.player_id)}
	waves.append(record)
	_live.append({"record": record, "members": members, "target": target, "home": controller._base_position, "enemy_home": enemy_home})


func _fighters(player: int) -> int:
	return get_parent()._player_units[player].filter(func(unit: Variant) -> bool:
		return is_instance_valid(unit) and not unit is Villager and (unit as UnitBase).unit_type != UnitData.UnitType.SCOUT and (unit as UnitBase).current_state != UnitBase.State.DEAD).size()


func _process(_delta: float) -> void:
	for controller: AIController in _controllers:
		if shrine_arrivals.has(controller.player_id):
			continue
		for shrine: Node2D in controller.game_map.shrines:
			if controller._get_fighting_units().filter(func(unit: UnitBase) -> bool: return unit.global_position.distance_to(shrine.global_position) < 120.0).size() >= 2:
				shrine_arrivals[controller.player_id] = snappedf(GameManager.game_time, 0.1)
				break
	for index: int in range(_live.size() - 1, -1, -1):
		var live: Dictionary = _live[index]
		var elapsed: float = GameManager.game_time - float(live.record.t)
		var members: Array[WeakRef] = live.members
		for member: int in range(members.size() - 1, -1, -1):
			var unit: UnitBase = members[member].get_ref() as UnitBase
			if not is_instance_valid(unit) or unit.current_state == UnitBase.State.DEAD:
				members.remove_at(member)
			elif _arrived(unit, live):
				live.record.arrivals.append(snappedf(elapsed, 0.1))
				members.remove_at(member)
		if members.is_empty() or elapsed >= WATCH_SECONDS:
			_live.remove_at(index)


func _arrived(unit: UnitBase, live: Dictionary) -> bool:
	var at: Vector2 = unit.global_position
	if at.distance_to(live.target) <= ARRIVAL_RADIUS:
		return true
	return unit.current_state == UnitBase.State.ATTACKING and at.distance_to(live.enemy_home) < at.distance_to(live.home)


## One row per wave: size sent, how many reached the target, and how many of
## those came within TOGETHER_SECONDS of the first.
func rows() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for record: Dictionary in waves:
		var arrivals: Array = record.arrivals
		var first: float = float(arrivals.min()) if not arrivals.is_empty() else -1.0
		result.append({"player": record.player, "t": record.t, "size": record.size, "army": record.army, "defenders": record.defenders, "reached": arrivals.size(), "first_arrival_after": first,
			"together": arrivals.filter(func(at: float) -> bool: return at - first <= TOGETHER_SECONDS).size()})
	return result
