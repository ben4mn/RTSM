extends RefCounted
## What a match shows about the way you played, for the explanation after a
## defeat. It only counts. FirstLessons holds the lessons.

var paid_army: int = 0
var army_losses: int = 0
var worker_losses: int = 0
var army_replacements: int = 0
var worker_replacements: int = 0
var objective_contests: int = 0
var objective_captures: int = 0
var _contesting: bool = false


func observe_training(unit: UnitBase) -> void:
	if unit.unit_type == UnitData.UnitType.VILLAGER:
		if worker_replacements < worker_losses:
			worker_replacements += 1
	elif _is_fighter(unit.unit_type):
		paid_army += 1
		if army_replacements < army_losses:
			army_replacements += 1


func observe_loss(unit: UnitBase) -> void:
	if unit.unit_type == UnitData.UnitType.VILLAGER:
		worker_losses += 1
	elif _is_fighter(unit.unit_type):
		army_losses += 1


func observe_capture(player_id: int) -> void:
	if player_id == 0:
		objective_captures += 1


## Counts each time your units enter a fight for the ring.
func observe_site(units: Array, site: Variant) -> void:
	var contesting: bool = false
	if is_instance_valid(site) and str(site.get_status().get("phase", "")) == "contested":
		var radius: float = site.get_capture_radius_world()
		for unit: Variant in units:
			if is_instance_valid(unit) and unit is UnitBase and unit.current_state != UnitBase.State.DEAD and unit.global_position.distance_to(site.global_position) <= radius:
				contesting = true
				break
	if contesting and not _contesting:
		objective_contests += 1
	_contesting = contesting


func get_summary() -> Dictionary:
	return {"paid_army": paid_army, "army_losses": army_losses, "worker_losses": worker_losses, "army_replacements": army_replacements,
		"worker_replacements": worker_replacements, "objective_contests": objective_contests, "objective_captures": objective_captures}


static func _is_fighter(unit_type: int) -> bool:
	return unit_type != UnitData.UnitType.VILLAGER and int(UnitData.UNITS.get(unit_type, {}).get("damage", 0)) > 0
