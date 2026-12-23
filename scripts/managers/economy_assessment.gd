class_name EconomyAssessment
extends RefCounted
## One word for what is wrong with an economy, from facts its owner can see.


static func attention(facts: Dictionary) -> String:
	var workers: int = int(facts.get("workers", 0))
	var food: int = int(facts.get("food", 0))
	var food_workers: int = int(facts.get("food_workers", 0))
	var worked_food: int = int(facts.get("worked_food", 0))
	var worker_cost: int = int(UnitData.get_unit_cost(UnitData.UnitType.VILLAGER, 0).get("food", 50))
	if workers == 0:
		if int(facts.get("queued_workers", 0)) > 0:
			return "Worker paid"
		if not bool(facts.get("active_worker_producer", false)):
			return "No workers"
		if food + int(facts.get("refund_food", 0)) < worker_cost:
			return "Lost economy"
		return "Refund!" if food < worker_cost else "Train worker"
	if food_workers == 0:
		return "Sheltering" if int(facts.get("recovering", 0)) > 0 else "No food!"
	if not bool(facts.get("permanent_food_worked", false)) and worked_food > 0 \
			and int(facts.get("nearby_food", worked_food)) <= maxi(worker_cost, food_workers * worker_cost):
		return "Food low!"
	return ""
