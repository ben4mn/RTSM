class_name EmergencyLevy
extends RefCounted
## A separate, one-at-a-time Barracks order. It never changes the regular
## infantry price or turns food into wood that could fund another Farm.

const ACTION := "levy:warrior"
const FOOD_COST := 200
const FIGHTER_LIMIT := 6
const COST := {"food": FOOD_COST, "wood": 0, "gold": 0}
const FIGHTERS := [UnitData.UnitType.INFANTRY, UnitData.UnitType.ARCHER, UnitData.UnitType.CAVALRY, UnitData.UnitType.SIEGE]

static var _match_ref: WeakRef


static func install(main: Node) -> void:
	_match_ref = weakref(main)
	BuildingBase.register_context_provider("levy", _actions, _perform)


static func wood_limit(player_id: int) -> int:
	return int(UnitData.get_unit_cost(UnitData.UnitType.INFANTRY, player_id).wood)


static func blocked_reason(building: BuildingBase, player_id: int) -> String:
	if not is_instance_valid(building) or building.player_owner != player_id or building.building_type != BuildingData.BuildingType.BARRACKS:
		return "Select your Barracks"
	if building.state != BuildingBase.State.ACTIVE or building.hp <= 0 or building.is_queued_for_deletion():
		return "Barracks inactive"
	if GameManager.get_player_age(player_id) < 2:
		return "Need Feudal"
	var queue := building.get_production_queue() as ProductionQueue
	if queue == null or building.is_researching() or queue.is_training or not queue.queue.is_empty():
		return "Busy"
	var wood_needed := wood_limit(player_id)
	if ResourceManager.get_resource(player_id, "wood") >= wood_needed:
		return "Under %dW only" % wood_needed
	if not GameManager.can_reserve_population(player_id, 1):
		return "Need housing"
	var main: Node = _match_ref.get_ref() if _match_ref != null else null
	if not is_instance_valid(main) or player_id not in [0, 1] or building not in main._player_buildings[player_id]:
		return "Barracks unavailable"
	if _at_fighter_limit(main, player_id):
		return "Under %d troops" % FIGHTER_LIMIT
	var missing := FOOD_COST - ResourceManager.get_resource(player_id, "food")
	return "Need %dF" % missing if missing > 0 else ""


static func _at_fighter_limit(main: Node, player_id: int) -> bool:
	# The match roster retains living garrisoned units outside the scene tree.
	var count := 0
	for unit: UnitBase in main._player_units[player_id]:
		if not is_instance_valid(unit) or unit.player_owner != player_id or unit.current_state == UnitBase.State.DEAD or unit.hp <= 0:
			continue
		if unit.unit_type in FIGHTERS:
			count += 1
			if count >= FIGHTER_LIMIT: return true
	for producer: BuildingBase in main._player_buildings[player_id]:
		if not is_instance_valid(producer) or producer.player_owner != player_id or producer.state == BuildingBase.State.DESTROYED:
			continue
		var queue := producer.get_production_queue() as ProductionQueue
		if queue == null: continue
		for unit_type: int in queue.queue:
			if unit_type in FIGHTERS:
				count += 1
				if count >= FIGHTER_LIMIT: return true
	return false


static func short_reason(reason: String) -> String:
	return reason.replace("Under ", "<").replace(" only", "").replace("Need Feudal", "Feudal").replace("Need housing", "House")


static func details(player_id: int) -> String:
	return "From Feudal, an idle Barracks can train one for %d food when you have less than %d wood and fewer than %d fighters, including queued troops. Uses one population slot." % [FOOD_COST, wood_limit(player_id), FIGHTER_LIMIT]


static func _actions(building: BuildingBase, player_id: int) -> Array:
	if building.building_type != BuildingData.BuildingType.BARRACKS or building.state != BuildingBase.State.ACTIVE or GameManager.get_player_age(player_id) < 2:
		return []
	var stats := UnitData.get_unit_stats(UnitData.UnitType.INFANTRY, player_id)
	return [{
		"id": ACTION, "short": "Levy", "label": "Levy · %s" % stats.name,
		"icon": "res://assets/ui/icons/tech_shield.svg", "cost": COST,
		"time": stats.build_time, "progress": -1.0,
		"disabled_reason": blocked_reason(building, player_id),
		"desc": "Train one %s for food alone." % stats.name,
		"details": details(player_id),
	}]


static func _perform(building: BuildingBase, _player_id: int, _action_id: String) -> String:
	var queue := building.get_production_queue() as ProductionQueue
	return "" if queue != null and queue.enqueue_levy() else "Levy unavailable"
