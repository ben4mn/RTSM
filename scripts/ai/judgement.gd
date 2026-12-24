extends RefCounted
## Nobody on foot runs after a badly hurt man who is on his way home.

## Chased no further than this beyond the reach of the weapon.
const CHASE: float = 70.0
const HURT_SHARE: float = 0.5

var ai: AIController


func _init(controller: AIController) -> void:
	ai = controller


## Once per decision, before the army gets its orders.
func tick() -> void:
	for unit: UnitBase in ai._get_fighting_units():
		if unit.unit_type == UnitData.UnitType.CAVALRY or unit.current_state != UnitBase.State.ATTACKING or not is_instance_valid(unit.attack_target):
			continue
		if is_let_go(unit, unit.attack_target) and unit.global_position.distance_to(unit.attack_target.global_position) > unit.attack_range + CHASE:
			unit.command_attack_move(ai._attack_wave_target_position if unit in ai._attack_wave_units else unit.global_position)


static func is_let_go(unit: UnitBase, target: UnitBase) -> bool:
	return unit.unit_type != UnitData.UnitType.CAVALRY and target.hp <= target.max_hp * HURT_SHARE and target.is_running_from(unit)
