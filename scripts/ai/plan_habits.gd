extends RefCounted
## What the rival does with the two plans (Plans): which one it takes, and who
## of a rival with Raiders rides out, and where to.


## The Mason and everybody who opens with two Town Centers settle, as does a
## beginner's rival. The others raid.
static func choice(ai: AIController) -> String:
	if GameManager.get_player_age(ai.player_id) + 1 != TechData.PLAN_AGE:
		return ""
	return "settlers" if ai.get_opening_strategy() in ["two_tc_boom", "adaptive"] else "raiders"


static func is_raider(ai: AIController) -> bool:
	return GameManager.has_research(ai.player_id, "plan_raiders")


## Riders; with Raiders the Warriors go where a kingdom has too few of them.
static func raid_party(ai: AIController, idle: Array) -> Array:
	var riders: Array = idle.filter(func(unit: UnitBase) -> bool: return unit.unit_type == UnitData.UnitType.CAVALRY)
	if riders.size() >= ai.RAID_PARTY_SIZE or not is_raider(ai):
		return riders
	return idle.filter(func(unit: UnitBase) -> bool: return unit.unit_type == UnitData.UnitType.INFANTRY)


## Raiders go for what pays and lies open: {"position" ((-1, -1): nowhere),
## "node" (a building in sight, or null)}.
static func raid_target(ai: AIController) -> Dictionary:
	if is_raider(ai) and ai._raid_answer.enabled():
		var open: Dictionary = ai._raid_answer.find_open_target(true)
		return open if not open.is_empty() else {"position": Vector2(-1, -1), "node": null}
	return {"position": ai._find_raid_target(), "node": null}


static func send(ai: AIController, party: Array, goal: Dictionary) -> void:
	ai._issue_attack_orders(party, goal["position"])
	if goal["node"] is BuildingBase:
		for unit: UnitBase in party:
			unit.command_attack_building(goal["node"])
